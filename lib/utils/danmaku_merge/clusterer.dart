// Inspired by pakku.js (https://github.com/xmcp/pakku.js)
// References:
// - pakkujs/core/combine_worker.ts
// - pakkujs/core/scheduler.ts

import 'dart:collection';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/utils/danmaku_merge/models.dart';
import 'package:PiliPlus/utils/danmaku_merge/normalizer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_encoder.dart';
import 'package:PiliPlus/utils/danmaku_merge/similarity_matcher.dart';

class DanmakuClusterer {
  DanmakuClusterer({
    required this.config,
    required DanmakuPinyinEncoder pinyinEncoder,
    DanmakuPreparedText Function(String normalizedText, int featureMask)?
    prepareNormalizedText,
    DanmakuPreparedText Function(String text)? prepareText,
  }) : _matcher = DanmakuSimilarityMatcher(config: config),
       _prepareNormalized =
           prepareNormalizedText ??
           (prepareText != null
               ? ((normalized, _) => prepareText(normalized))
               : ((normalized, mask) => DanmakuClusterer.prepareNormalizedText(
                     normalized,
                     pinyinEncoder,
                     featureMask: mask,
                   )));

  static const int _noMatch = 0x7FFFFFFF;

  final DanmakuMergeConfig config;
  final DanmakuSimilarityMatcher _matcher;
  final DanmakuPreparedText Function(String normalizedText, int featureMask)
  _prepareNormalized;

  /// Prepares feature vectors from raw [text] (normalizes first).
  static DanmakuPreparedText prepareText(
    String text,
    DanmakuPinyinEncoder pinyinEncoder, {
    int featureMask = DanmakuPreparedText.featureAll,
  }) {
    final normalizedText = DanmakuNormalizer.normalize(text);
    return prepareNormalizedText(
      normalizedText,
      pinyinEncoder,
      featureMask: featureMask,
    );
  }

  /// Prepares feature vectors from an already-normalized string in a single
  /// code-unit / rune pass, computing only the features requested by
  /// [featureMask].
  static DanmakuPreparedText prepareNormalizedText(
    String normalizedText,
    DanmakuPinyinEncoder? pinyinEncoder, {
    int featureMask = DanmakuPreparedText.featureAll,
  }) {
    final strLen = normalizedText.length;
    if (strLen == 0) {
      return DanmakuPreparedText(
        normalizedText: normalizedText,
        charLength: 0,
        charPairs: DanmakuPreparedText.emptyPairs,
        gramPairs: DanmakuPreparedText.emptyPairs,
        gramSelfDot: 0,
        pinyinLength: 0,
        pinyinPairs: DanmakuPreparedText.emptyPairs,
        featureMask: featureMask,
      );
    }

    final needChar = (featureMask & DanmakuPreparedText.featureChar) != 0;
    final needGram = (featureMask & DanmakuPreparedText.featureGram) != 0;
    final needPinyin =
        (featureMask & DanmakuPreparedText.featurePinyin) != 0 &&
        pinyinEncoder != null;

    // Fast path for BMP strings (nearly all CJK/ASCII danmaku): avoid creating
    // a RuneIterator when there are no UTF-16 surrogates.
    var hasSurrogate = false;
    for (var i = 0; i < strLen; i++) {
      final cu = normalizedText.codeUnitAt(i);
      if (cu >= 0xD800 && cu <= 0xDFFF) {
        hasSurrogate = true;
        break;
      }
    }

    final Int32List runes;
    final int charLength;
    if (!hasSurrogate) {
      charLength = strLen;
      runes = Int32List(strLen);
      for (var i = 0; i < strLen; i++) {
        runes[i] = normalizedText.codeUnitAt(i);
      }
    } else {
      final list = normalizedText.runes.toList(growable: false);
      charLength = list.length;
      runes = Int32List(charLength);
      for (var i = 0; i < charLength; i++) {
        runes[i] = list[i];
      }
    }

    var gramPairs = DanmakuPreparedText.emptyPairs;
    var gramSelfDot = 0;
    if (needGram) {
      final gramBuf = Int32List(charLength);
      var previous = runes[charLength - 1] % DanmakuSimilarityMatcher.hashMod;
      for (var i = 0; i < charLength; i++) {
        final current = runes[i] % DanmakuSimilarityMatcher.hashMod;
        gramBuf[i] = previous * DanmakuSimilarityMatcher.hashMod + current;
        previous = current;
      }
      gramPairs = DanmakuSimilarityMatcher.buildSortedPairs(
        gramBuf,
        charLength,
      );
      for (var i = 1; i < gramPairs.length; i += 2) {
        final c = gramPairs[i];
        gramSelfDot += c * c;
      }
    }

    var pinyinLength = 0;
    var pinyinPairs = DanmakuPreparedText.emptyPairs;
    if (needPinyin) {
      // Each rune emits at most 2 pinyin tokens.
      final pinyinBuf = Int32List(charLength << 1);
      var write = 0;
      for (var i = 0; i < charLength; i++) {
        write = pinyinEncoder.writeRuneTokens(runes[i], pinyinBuf, write);
      }
      pinyinLength = write;
      pinyinPairs = DanmakuSimilarityMatcher.buildSortedPairs(
        pinyinBuf,
        pinyinLength,
      );
    }

    // Build charPairs last so we can sort `runes` in place without allocating
    // another buffer.
    final charPairs = needChar
        ? DanmakuSimilarityMatcher.buildSortedPairs(runes, charLength)
        : DanmakuPreparedText.emptyPairs;

    return DanmakuPreparedText(
      normalizedText: normalizedText,
      charLength: charLength,
      charPairs: charPairs,
      gramPairs: gramPairs,
      gramSelfDot: gramSelfDot,
      pinyinLength: pinyinLength,
      pinyinPairs: pinyinPairs,
      featureMask: featureMask,
    );
  }

  /// Merges [currentSegment] using [nextSegmentPrefix] for segment-boundary
  /// lookahead, returning the merged [DanmakuElem] list sorted by progress.
  List<DanmakuElem> mergeSegment({
    required int segmentIndex,
    required List<DanmakuElem> currentSegment,
    required List<DanmakuElem> nextSegmentPrefix,
  }) {
    if (!config.enabled || currentSegment.isEmpty) {
      return currentSegment;
    }

    final input = buildColumnarInput(currentSegment, nextSegmentPrefix);
    final result = mergeColumnar(input: input);

    final curLen = currentSegment.length;
    final outLen = result.repIndices.length;
    final output = List<DanmakuElem>.generate(outLen, (i) {
      final repIdx = result.repIndices[i];
      final source = repIdx < curLen
          ? currentSegment[repIdx]
          : nextSegmentPrefix[repIdx - curLen];
      final count = result.counts[i];
      if (count == 0) {
        return source;
      }
      final copy = source.deepCopy()..count = count;
      final overrideContent = result.overrideContents[i];
      if (overrideContent != null) {
        copy.content = overrideContent;
      }
      return copy;
    }, growable: false);

    return output;
  }

  static DanmakuColumnarInput buildColumnarInput(
    List<DanmakuElem> currentSegment,
    List<DanmakuElem> nextSegmentPrefix,
  ) {
    final curLen = currentSegment.length;
    final totalLen = curLen + nextSegmentPrefix.length;
    final progresses = Int32List(totalLen);
    final modes = Uint8List(totalLen);
    final flags = Uint8List(totalLen);
    final contents = List<String>.filled(totalLen, '', growable: false);

    for (var i = 0; i < curLen; i++) {
      final e = currentSegment[i];
      progresses[i] = e.progress;
      modes[i] = e.mode;
      var flag = 0;
      if (e.isSelf) flag |= DanmakuColumnarInput.flagIsSelf;
      if (e.pool == 1) flag |= DanmakuColumnarInput.flagIsSubtitle;
      flags[i] = flag;
      contents[i] = e.content;
    }

    for (var i = 0; i < nextSegmentPrefix.length; i++) {
      final dst = curLen + i;
      final e = nextSegmentPrefix[i];
      progresses[dst] = e.progress;
      modes[dst] = e.mode;
      var flag = 0;
      if (e.isSelf) flag |= DanmakuColumnarInput.flagIsSelf;
      if (e.pool == 1) flag |= DanmakuColumnarInput.flagIsSubtitle;
      flags[dst] = flag;
      contents[dst] = e.content;
    }

    return DanmakuColumnarInput(
      currentCount: curLen,
      progresses: progresses,
      modes: modes,
      flags: flags,
      contents: contents,
    );
  }

  /// Core columnar merge engine.
  ///
  /// When [cutoffProgress] is non-null, clusters whose root progress is
  /// `>= cutoffProgress` are withheld from the output and their source indices
  /// are returned in [DanmakuColumnarResult.tailIndices] so the caller can
  /// re-merge only the small boundary tail once the next segment arrives.
  DanmakuColumnarResult mergeColumnar({
    required DanmakuColumnarInput input,
    int? cutoffProgress,
  }) {
    final curLen = input.currentCount;
    final totalLen = input.totalCount;
    if (!config.enabled || curLen == 0) {
      final repIndices = Int32List(curLen);
      for (var i = 0; i < curLen; i++) {
        repIndices[i] = i;
      }
      return DanmakuColumnarResult(
        repIndices: repIndices,
        counts: Int32List(curLen),
        overrideContents: List<String?>.filled(curLen, null, growable: false),
        tailIndices: Int32List(0),
      );
    }

    final progresses = input.progresses;
    final modes = input.modes;
    final flags = input.flags;
    final contents = input.contents;

    final currentOrder = _sortedIndices(progresses, 0, curLen);
    final nextOrder = totalLen > curLen
        ? _sortedIndices(progresses, curLen, totalLen - curLen)
        : const <int>[];

    final featureMask = config.featureMask;
    final useInvertedIndex = config.maxCosine > 0;
    final needChar = (featureMask & DanmakuPreparedText.featureChar) != 0;
    final needPinyin = (featureMask & DanmakuPreparedText.featurePinyin) != 0;
    final needGram =
        useInvertedIndex &&
        (featureMask & DanmakuPreparedText.featureGram) != 0;
    final needFuzzy = needChar || needPinyin || config.maxCosine <= 100;

    // Local raw -> normalized cache within this segment call to skip repeated
    // normalization of identical raw strings before hitting exactMatchMap.
    final normCache = HashMap<String, String>();

    // Output buffers.
    final outRepIndices = <int>[];
    final outCounts = <int>[];
    final outOverrides = <String?>[];
    final outProgresses = <int>[];
    final tailIndices = <int>[];

    final _ModeBucket? flatBucket = config.crossMode ? _ModeBucket() : null;
    final HashMap<int, _ModeBucket>? bucketsByMode =
        config.crossMode ? null : HashMap<int, _ModeBucket>();

    // Slot table: monotonically increasing cluster IDs (0, 1, ...) serve as
    // both FIFO tie-breakers and O(1) liveness flags.
    final clusterBySlot = <_Cluster?>[];
    var nextSlot = 0;

    // Reusable flat arrays indexed by slot (avoids pointer chasing in hot loops;
    // clusterCharLen[slot] < 0 marks an expired slot).
    var accCapacity = curLen < 64 ? 64 : curLen;
    var clusterCharLen = Int32List(accCapacity);
    var clusterPinyinLen = needPinyin ? Int32List(accCapacity) : Int32List(0);
    var clusterGramSelfDot = needGram ? Int32List(accCapacity) : Int32List(0);
    var charStamp = needChar ? Int32List(accCapacity) : Int32List(0);
    var charAcc = needChar ? Int32List(accCapacity) : Int32List(0);
    var pinyinStamp = needPinyin ? Int32List(accCapacity) : Int32List(0);
    var pinyinAcc = needPinyin ? Int32List(accCapacity) : Int32List(0);
    var gramStamp = needGram ? Int32List(accCapacity) : Int32List(0);
    var gramAcc = needGram ? Int32List(accCapacity) : Int32List(0);
    var touchedSlots = needFuzzy ? Int32List(accCapacity) : Int32List(0);
    var epoch = 0;

    void ensureAccCapacity(int required) {
      if (required <= accCapacity) return;
      var nextCap = accCapacity << 1;
      while (nextCap < required) {
        nextCap <<= 1;
      }
      accCapacity = nextCap;
      clusterCharLen = _growInt32(clusterCharLen, nextCap);
      if (needChar) {
        charStamp = _growInt32(charStamp, nextCap);
        charAcc = _growInt32(charAcc, nextCap);
      }
      if (needPinyin) {
        clusterPinyinLen = _growInt32(clusterPinyinLen, nextCap);
        pinyinStamp = _growInt32(pinyinStamp, nextCap);
        pinyinAcc = _growInt32(pinyinAcc, nextCap);
      }
      if (needGram) {
        clusterGramSelfDot = _growInt32(clusterGramSelfDot, nextCap);
        gramStamp = _growInt32(gramStamp, nextCap);
        gramAcc = _growInt32(gramAcc, nextCap);
      }
      if (needFuzzy) {
        touchedSlots = Int32List(nextCap);
      }
    }

    int nextEpoch() {
      epoch++;
      if (epoch >= 0x70000000) {
        if (needChar) charStamp.fillRange(0, charStamp.length, 0);
        if (needPinyin) pinyinStamp.fillRange(0, pinyinStamp.length, 0);
        if (needGram) gramStamp.fillRange(0, gramStamp.length, 0);
        epoch = 1;
      }
      return epoch;
    }

    void emitOrDeferCluster(_ModeBucket bucket, _Cluster cluster) {
      final slot = cluster.slot;
      clusterBySlot[slot] = null;
      clusterCharLen[slot] = -1;
      for (final key in cluster.exactKeys) {
        if (identical(bucket.exactMatchMap[key], cluster)) {
          bucket.exactMatchMap.remove(key);
        }
      }

      if (cutoffProgress != null && cluster.rootProgress >= cutoffProgress) {
        tailIndices.addAll(cluster.peerIndices);
        return;
      }

      final peers = cluster.peerIndices;
      final peerCount = peers.length;
      final repPos = ((peerCount * config.representativePercent) / 100)
          .floor()
          .clamp(0, peerCount - 1);
      final repIdx = peers[repPos];
      final chosenText = _chooseText(cluster, contents);
      final rawRep = contents[repIdx];

      outRepIndices.add(repIdx);
      outCounts.add(peerCount);
      outOverrides.add(chosenText == rawRep ? null : chosenText);
      outProgresses.add(progresses[repIdx]);
    }

    void flushExpired(int currentProgress) {
      if (config.crossMode) {
        final queue = flatBucket!.activeQueue;
        while (queue.isNotEmpty &&
            currentProgress - queue.first.rootProgress > config.windowMs) {
          emitOrDeferCluster(flatBucket, queue.removeFirst());
        }
      } else {
        for (final bucket in bucketsByMode!.values) {
          final queue = bucket.activeQueue;
          while (queue.isNotEmpty &&
              currentProgress - queue.first.rootProgress > config.windowMs) {
            emitOrDeferCluster(bucket, queue.removeFirst());
          }
        }
      }
    }

    void indexCluster(_ModeBucket bucket, _Cluster cluster) {
      if (!useInvertedIndex) return;
      final slot = cluster.slot;
      final prepared = cluster.rootPrepared;
      if (needChar) {
        _indexPairs(bucket.charIndex, prepared.charPairs, slot);
      }
      if (needPinyin) {
        _indexPairs(bucket.pinyinIndex, prepared.pinyinPairs, slot);
      }
      if (needGram && prepared.gramSelfDot > 0) {
        _indexPairs(bucket.gramIndex, prepared.gramPairs, slot);
      }
    }

    _Cluster? findFuzzyMatch(
      _ModeBucket bucket,
      DanmakuPreparedText cand,
    ) {
      final queue = bucket.activeQueue;
      if (queue.isEmpty) {
        return null;
      }
      if (!needFuzzy) {
        return null;
      }
      if (!useInvertedIndex) {
        // Fallback when maxCosine <= 0 (zero-dot pairs can still match).
        for (final cluster in queue) {
          if (_matcher.matchPrepared(cand, cluster.rootPrepared) != null) {
            return cluster;
          }
        }
        return null;
      }

      var bestSlot = _noMatch;
      final earliestSlot = queue.first.slot;
      var charEpoch = -1;
      final maxDist = config.maxDistance;
      final candCharLen = cand.charLength;

      if (needChar) {
        charEpoch = nextEpoch();
        final touchedCount = _accumulateOverlap(
          bucket.charIndex,
          cand.charPairs,
          clusterCharLen,
          charStamp,
          charAcc,
          touchedSlots,
          charEpoch,
        );
        for (var i = 0; i < touchedCount; i++) {
          final slot = touchedSlots[i];
          if (slot >= bestSlot) continue;
          final targetLen = clusterCharLen[slot];
          final diff = candCharLen - targetLen;
          if (diff > maxDist || diff < -maxDist) continue;
          final lenSum = candCharLen + targetLen;
          final dist = lenSum - (charAcc[slot] << 1);
          if (_matcher.withinDistance(dist, lenSum)) {
            bestSlot = slot;
          }
        }
        if (bestSlot == earliestSlot) {
          return clusterBySlot[bestSlot];
        }
      }

      if (needPinyin) {
        final pEpoch = nextEpoch();
        final candPLen = cand.pinyinLength;
        final touchedCount = _accumulateOverlap(
          bucket.pinyinIndex,
          cand.pinyinPairs,
          clusterCharLen,
          pinyinStamp,
          pinyinAcc,
          touchedSlots,
          pEpoch,
        );
        for (var i = 0; i < touchedCount; i++) {
          final slot = touchedSlots[i];
          if (slot >= bestSlot) continue;
          final targetLen = clusterPinyinLen[slot];
          final diff = candPLen - targetLen;
          if (diff > maxDist || diff < -maxDist) continue;
          final lenSum = candPLen + targetLen;
          final dist = lenSum - (pinyinAcc[slot] << 1);
          if (_matcher.withinDistance(dist, lenSum)) {
            bestSlot = slot;
          }
        }
        if (bestSlot == earliestSlot) {
          return clusterBySlot[bestSlot];
        }
      }

      if (needGram && cand.gramSelfDot > 0) {
        final gEpoch = nextEpoch();
        final touchedCount = _accumulateDot(
          bucket.gramIndex,
          cand.gramPairs,
          clusterCharLen,
          gramStamp,
          gramAcc,
          touchedSlots,
          gEpoch,
        );
        final y = cand.gramSelfDot;
        final maxCosine = config.maxCosine;
        for (var i = 0; i < touchedCount; i++) {
          final slot = touchedSlots[i];
          if (slot >= bestSlot) continue;
          // Exact equivalent of pakku's noCommonChar guard: when charDistance
          // was in length-range and had zero shared characters, skip cosine.
          if (needChar) {
            final diff = candCharLen - clusterCharLen[slot];
            if (diff <= maxDist &&
                diff >= -maxDist &&
                charStamp[slot] != charEpoch) {
              continue;
            }
          }
          final z = clusterGramSelfDot[slot];
          if (z == 0) continue;
          final x = gramAcc[slot];
          if (((100 * x * x) / (y * z)).floor() >= maxCosine) {
            bestSlot = slot;
          }
        }
      }

      return bestSlot == _noMatch ? null : clusterBySlot[bestSlot];
    }

    // Pass 1: process currentSegment items in progress order.
    for (var ord = 0; ord < currentOrder.length; ord++) {
      final idx = currentOrder[ord];
      final progress = progresses[idx];
      flushExpired(progress);

      final mode = modes[idx];
      final flag = flags[idx];
      if (!_isMergeableFlag(mode, flag)) {
        outRepIndices.add(idx);
        outCounts.add(0);
        outOverrides.add(null);
        outProgresses.add(progress);
        continue;
      }

      final raw = contents[idx];
      final normalized =
          normCache[raw] ?? (normCache[raw] = DanmakuNormalizer.normalize(raw));

      final bucket = config.crossMode
          ? flatBucket!
          : bucketsByMode!.putIfAbsent(mode, _ModeBucket.new);

      final exactCluster = bucket.exactMatchMap[normalized];
      if (exactCluster != null) {
        exactCluster.addPeer(idx, normalized);
        continue;
      }

      final prepared = _prepareNormalized(normalized, featureMask);
      final matchedCluster = findFuzzyMatch(bucket, prepared);
      if (matchedCluster != null) {
        matchedCluster.addPeer(idx, normalized);
        if (!bucket.exactMatchMap.containsKey(normalized)) {
          bucket.exactMatchMap[normalized] = matchedCluster;
          matchedCluster.exactKeys.add(normalized);
        }
      } else {
        final slot = nextSlot++;
        ensureAccCapacity(nextSlot);
        clusterCharLen[slot] = prepared.charLength;
        if (needPinyin) clusterPinyinLen[slot] = prepared.pinyinLength;
        if (needGram) clusterGramSelfDot[slot] = prepared.gramSelfDot;
        final newCluster = _Cluster(
          slot: slot,
          rootIndex: idx,
          rootProgress: progress,
          rootNormalized: normalized,
          rootPrepared: prepared,
        );
        clusterBySlot.add(newCluster);
        bucket.exactMatchMap[normalized] = newCluster;
        bucket.activeQueue.add(newCluster);
        indexCluster(bucket, newCluster);
      }
    }

    // Pass 2: match nextSegmentPrefix into active clusters from currentSegment.
    for (var ord = 0; ord < nextOrder.length; ord++) {
      final idx = nextOrder[ord];
      final progress = progresses[idx];
      flushExpired(progress);

      final mode = modes[idx];
      final flag = flags[idx];
      if (!_isMergeableFlag(mode, flag)) {
        continue;
      }

      final bucket = config.crossMode ? flatBucket! : bucketsByMode![mode];
      if (bucket == null || bucket.activeQueue.isEmpty) {
        continue;
      }

      final raw = contents[idx];
      final normalized =
          normCache[raw] ?? (normCache[raw] = DanmakuNormalizer.normalize(raw));

      final exactCluster = bucket.exactMatchMap[normalized];
      if (exactCluster != null) {
        exactCluster.addPeer(idx, normalized);
        continue;
      }

      final prepared = _prepareNormalized(normalized, featureMask);
      final matchedCluster = findFuzzyMatch(bucket, prepared);
      if (matchedCluster != null) {
        matchedCluster.addPeer(idx, normalized);
        if (!bucket.exactMatchMap.containsKey(normalized)) {
          bucket.exactMatchMap[normalized] = matchedCluster;
          matchedCluster.exactKeys.add(normalized);
        }
      }
    }

    // Flush all remaining active clusters.
    if (config.crossMode) {
      final queue = flatBucket!.activeQueue;
      while (queue.isNotEmpty) {
        emitOrDeferCluster(flatBucket, queue.removeFirst());
      }
    } else {
      for (final bucket in bucketsByMode!.values) {
        final queue = bucket.activeQueue;
        while (queue.isNotEmpty) {
          emitOrDeferCluster(bucket, queue.removeFirst());
        }
      }
    }

    // Sort output by representative progress.
    final outLen = outRepIndices.length;
    final outOrder = _sortedListIndices(outProgresses);
    final sortedReps = Int32List(outLen);
    final sortedCounts = Int32List(outLen);
    final sortedOverrides = List<String?>.filled(outLen, null, growable: false);
    for (var i = 0; i < outLen; i++) {
      final src = outOrder[i];
      sortedReps[i] = outRepIndices[src];
      sortedCounts[i] = outCounts[src];
      sortedOverrides[i] = outOverrides[src];
    }

    return DanmakuColumnarResult(
      repIndices: sortedReps,
      counts: sortedCounts,
      overrideContents: sortedOverrides,
      tailIndices: tailIndices.isEmpty
          ? Int32List(0)
          : Int32List.fromList(tailIndices),
    );
  }

  bool _isMergeableFlag(int mode, int flag) {
    if ((flag & DanmakuColumnarInput.flagIsSelf) != 0) {
      return false;
    }
    if (mode == 8 || mode == 9) {
      return false;
    }
    if (config.skipSubtitle &&
        (flag & DanmakuColumnarInput.flagIsSubtitle) != 0) {
      return false;
    }
    if (config.skipAdvanced && mode == 7) {
      return false;
    }
    if (config.skipBottom && mode == 4) {
      return false;
    }
    return true;
  }

  static String _chooseText(_Cluster cluster, List<String> contents) {
    final peers = cluster.peerIndices;
    if (peers.length == 1) {
      return contents[peers[0]];
    }
    if (cluster.allSameNormalized) {
      // Matches the exact behavior when every peer shares one normalizedText:
      // count strictly increments on each peer, leaving the last peer's raw text.
      return contents[peers[peers.length - 1]];
    }

    final textCounts = HashMap<String, int>();
    final peerNorms = cluster.peerNormalized;
    var bestCount = 0;
    final bestTexts = <String>[];
    for (var i = 0; i < peers.length; i++) {
      final norm = peerNorms[i];
      final count = (textCounts[norm] ?? 0) + 1;
      textCounts[norm] = count;
      if (count > bestCount) {
        bestCount = count;
        bestTexts
          ..clear()
          ..add(contents[peers[i]]);
      } else if (count == bestCount) {
        bestTexts.add(contents[peers[i]]);
      }
    }

    if (bestTexts.length > 1) {
      bestTexts.sort((a, b) => a.length.compareTo(b.length));
    }
    return bestTexts[bestTexts.length >> 1];
  }

  static void _indexPairs(
    HashMap<int, List<int>> index,
    Int32List pairs,
    int slot,
  ) {
    for (var i = 0; i < pairs.length; i += 2) {
      final token = pairs[i];
      final count = pairs[i + 1];
      var list = index[token];
      if (list == null) {
        list = <int>[slot, count];
        index[token] = list;
      } else {
        list
          ..add(slot)
          ..add(count);
      }
    }
  }

  static int _accumulateOverlap(
    HashMap<int, List<int>> index,
    Int32List pairs,
    Int32List livenessCharLen,
    Int32List stamp,
    Int32List acc,
    Int32List touched,
    int epoch,
  ) {
    var touchedCount = 0;
    for (var i = 0; i < pairs.length; i += 2) {
      final list = index[pairs[i]];
      if (list == null) continue;
      final qCnt = pairs[i + 1];
      var k = 0;
      var listLen = list.length;
      while (k < listLen) {
        final slot = list[k];
        if (livenessCharLen[slot] < 0) {
          // O(1) lazy swap-remove for expired clusters.
          listLen -= 2;
          if (k != listLen) {
            list[k] = list[listLen];
            list[k + 1] = list[listLen + 1];
          }
          list.length = listLen;
          continue;
        }
        final cCnt = list[k + 1];
        final inc = qCnt < cCnt ? qCnt : cCnt;
        if (stamp[slot] != epoch) {
          stamp[slot] = epoch;
          acc[slot] = inc;
          touched[touchedCount++] = slot;
        } else {
          acc[slot] += inc;
        }
        k += 2;
      }
    }
    return touchedCount;
  }

  static int _accumulateDot(
    HashMap<int, List<int>> index,
    Int32List pairs,
    Int32List livenessCharLen,
    Int32List stamp,
    Int32List acc,
    Int32List touched,
    int epoch,
  ) {
    var touchedCount = 0;
    for (var i = 0; i < pairs.length; i += 2) {
      final list = index[pairs[i]];
      if (list == null) continue;
      final qCnt = pairs[i + 1];
      var k = 0;
      var listLen = list.length;
      while (k < listLen) {
        final slot = list[k];
        if (livenessCharLen[slot] < 0) {
          listLen -= 2;
          if (k != listLen) {
            list[k] = list[listLen];
            list[k + 1] = list[listLen + 1];
          }
          list.length = listLen;
          continue;
        }
        final inc = qCnt * list[k + 1];
        if (stamp[slot] != epoch) {
          stamp[slot] = epoch;
          acc[slot] = inc;
          touched[touchedCount++] = slot;
        } else {
          acc[slot] += inc;
        }
        k += 2;
      }
    }
    return touchedCount;
  }

  static List<int> _sortedIndices(Int32List keys, int start, int length) {
    return List<int>.generate(
      length,
      (i) => start + i,
      growable: false,
    )..sort((a, b) {
      final cmp = keys[a].compareTo(keys[b]);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  }

  static List<int> _sortedListIndices(List<int> keys) {
    return List<int>.generate(keys.length, (i) => i, growable: false)
      ..sort((a, b) {
        final cmp = keys[a].compareTo(keys[b]);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
  }

  static Int32List _growInt32(Int32List old, int newLength) {
    return Int32List(newLength)..setRange(0, old.length, old);
  }
}

class _ModeBucket {
  final ListQueue<_Cluster> activeQueue = ListQueue<_Cluster>();
  final HashMap<String, _Cluster> exactMatchMap = HashMap<String, _Cluster>();
  final HashMap<int, List<int>> charIndex = HashMap<int, List<int>>();
  final HashMap<int, List<int>> pinyinIndex = HashMap<int, List<int>>();
  final HashMap<int, List<int>> gramIndex = HashMap<int, List<int>>();
}

class _Cluster {
  _Cluster({
    required this.slot,
    required int rootIndex,
    required this.rootProgress,
    required this.rootNormalized,
    required this.rootPrepared,
  }) : peerIndices = <int>[rootIndex],
       peerNormalized = <String>[rootNormalized],
       exactKeys = <String>[rootNormalized];

  final int slot;
  final int rootProgress;
  final String rootNormalized;
  final DanmakuPreparedText rootPrepared;
  final List<int> peerIndices;
  final List<String> peerNormalized;
  final List<String> exactKeys;
  bool allSameNormalized = true;

  void addPeer(int index, String normalized) {
    peerIndices.add(index);
    peerNormalized.add(normalized);
    if (allSameNormalized && normalized != rootNormalized) {
      allSameNormalized = false;
    }
  }
}
