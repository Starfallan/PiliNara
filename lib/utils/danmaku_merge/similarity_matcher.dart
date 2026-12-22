// Inspired by pakku.js (https://github.com/xmcp/pakku.js)
// Reference: pakkujs/similarity/repo-cpp/src/main.cpp

import 'dart:math' show max;
import 'dart:typed_data';

import 'package:PiliPlus/utils/danmaku_merge/models.dart';

class DanmakuSimilarityMatcher {
  static const int hashMod = 1007;

  DanmakuSimilarityMatcher({required this.config});

  final DanmakuMergeConfig config;

  DanmakuSimilarityMatchResult? match(
    DanmakuMergeCandidate source,
    DanmakuMergeCandidate target,
  ) {
    if (!config.crossMode && source.mode != target.mode) {
      return null;
    }

    return matchPrepared(source.prepared, target.prepared);
  }

  DanmakuSimilarityMatchResult? matchPrepared(
    DanmakuPreparedText sourceText,
    DanmakuPreparedText targetText,
  ) {
    if (sourceText.normalizedText == targetText.normalizedText) {
      return const DanmakuSimilarityMatchResult(
        reason: DanmakuMergeReason.exact,
        distance: 0,
      );
    }

    final lenSum = sourceText.charLength + targetText.charLength;
    int? charDist;
    if (config.maxDistance > 0 &&
        (sourceText.charLength - targetText.charLength).abs() <=
            config.maxDistance) {
      final overlap = pairOverlap(sourceText.charPairs, targetText.charPairs);
      charDist = lenSum - (overlap << 1);
      if (withinDistance(charDist, lenSum)) {
        return DanmakuSimilarityMatchResult(
          reason: DanmakuMergeReason.charDistance,
          distance: charDist,
        );
      }
    }

    if (config.maxDistance > 0 &&
        config.usePinyin &&
        (sourceText.pinyinLength - targetText.pinyinLength).abs() <=
            config.maxDistance) {
      final pLenSum = sourceText.pinyinLength + targetText.pinyinLength;
      final pOverlap = pairOverlap(
        sourceText.pinyinPairs,
        targetText.pinyinPairs,
      );
      final pinyinDist = pLenSum - (pOverlap << 1);
      if (withinDistance(pinyinDist, pLenSum)) {
        return DanmakuSimilarityMatchResult(
          reason: DanmakuMergeReason.pinyinDistance,
          distance: pinyinDist,
        );
      }
    }

    if (config.maxCosine <= 100) {
      // pakku's no-common-char guard, reusing the char distance computed
      // above instead of recomputing it.
      final noCommonChar = charDist != null && charDist >= lenSum;
      if (!noCommonChar) {
        final cosine = cosineSimilarity(sourceText, targetText);
        if (cosine >= config.maxCosine) {
          return DanmakuSimilarityMatchResult(
            reason: DanmakuMergeReason.cosineDistance,
            distance: cosine,
          );
        }
      }
    }

    return null;
  }

  /// Builds sorted interleaved `[token, count, ...]` pairs from [tokens] in
  /// `tokens[0..length-1]`. Mutates [tokens] in place by sorting it.
  static Int32List buildSortedPairs(Int32List tokens, int length) {
    if (length <= 0) {
      return DanmakuPreparedText.emptyPairs;
    }
    if (length == 1) {
      final out = Int32List(2);
      out[0] = tokens[0];
      out[1] = 1;
      return out;
    }

    _sortInt32Prefix(tokens, length);

    // Count unique keys first to allocate exact-sized Int32List.
    var uniqueCount = 1;
    var prev = tokens[0];
    for (var i = 1; i < length; i++) {
      final cur = tokens[i];
      if (cur != prev) {
        uniqueCount++;
        prev = cur;
      }
    }

    final pairs = Int32List(uniqueCount << 1);
    var write = 0;
    var runToken = tokens[0];
    var runCount = 1;
    for (var i = 1; i < length; i++) {
      final cur = tokens[i];
      if (cur == runToken) {
        runCount++;
      } else {
        pairs[write++] = runToken;
        pairs[write++] = runCount;
        runToken = cur;
        runCount = 1;
      }
    }
    pairs[write++] = runToken;
    pairs[write] = runCount;
    return pairs;
  }

  /// Computes `sum_t min(countA[t], countB[t])` on sorted interleaved pairs.
  static int pairOverlap(Int32List a, Int32List b) {
    final lenA = a.length;
    final lenB = b.length;
    var i = 0;
    var j = 0;
    var overlap = 0;
    while (i < lenA && j < lenB) {
      final ka = a[i];
      final kb = b[j];
      if (ka == kb) {
        final ca = a[i + 1];
        final cb = b[j + 1];
        overlap += ca < cb ? ca : cb;
        i += 2;
        j += 2;
      } else if (ka < kb) {
        i += 2;
      } else {
        j += 2;
      }
    }
    return overlap;
  }

  /// Computes dot product `sum_t countA[t] * countB[t]` on sorted interleaved pairs.
  static int pairDot(Int32List a, Int32List b) {
    final lenA = a.length;
    final lenB = b.length;
    var i = 0;
    var j = 0;
    var dot = 0;
    while (i < lenA && j < lenB) {
      final ka = a[i];
      final kb = b[j];
      if (ka == kb) {
        dot += a[i + 1] * b[j + 1];
        i += 2;
        j += 2;
      } else if (ka < kb) {
        i += 2;
      } else {
        j += 2;
      }
    }
    return dot;
  }

  int charDistance(DanmakuPreparedText source, DanmakuPreparedText target) =>
      source.charLength +
      target.charLength -
      (pairOverlap(source.charPairs, target.charPairs) << 1);

  int pinyinDistance(DanmakuPreparedText source, DanmakuPreparedText target) =>
      source.pinyinLength +
      target.pinyinLength -
      (pairOverlap(source.pinyinPairs, target.pinyinPairs) << 1);

  int cosineSimilarity(
    DanmakuPreparedText source,
    DanmakuPreparedText target,
  ) {
    final y = source.gramSelfDot;
    final z = target.gramSelfDot;
    if (y == 0 || z == 0) {
      return 0;
    }

    final x = pairDot(source.gramPairs, target.gramPairs);
    if (x == 0) {
      return 0;
    }

    return ((100 * x * x) / (y * z)).floor();
  }

  // Adapted from pakku's O(n) bag-distance approximation instead of using a
  // textbook edit distance, to keep matching fast in danmaku-heavy segments.
  bool withinDistance(int distance, int lenSum) {
    final minDanmakuSize = max(1, config.maxDistance * 2);
    return lenSum < minDanmakuSize
        ? distance < config.maxDistance * lenSum / minDanmakuSize
        : distance <= config.maxDistance;
  }

  static void _sortInt32Prefix(Int32List data, int length) {
    if (length <= 32) {
      for (var i = 1; i < length; i++) {
        final key = data[i];
        var j = i - 1;
        while (j >= 0 && data[j] > key) {
          data[j + 1] = data[j];
          j--;
        }
        data[j + 1] = key;
      }
      return;
    }
    _quickSort(data, 0, length - 1);
  }

  static void _quickSort(Int32List data, int low, int high) {
    while (high - low > 16) {
      final mid = (low + high) >> 1;
      final pivot = data[mid];
      var i = low;
      var j = high;
      while (i <= j) {
        while (data[i] < pivot) {
          i++;
        }
        while (data[j] > pivot) {
          j--;
        }
        if (i <= j) {
          final tmp = data[i];
          data[i] = data[j];
          data[j] = tmp;
          i++;
          j--;
        }
      }
      if (j - low < high - i) {
        if (low < j) _quickSort(data, low, j);
        low = i;
      } else {
        if (i < high) _quickSort(data, i, high);
        high = j;
      }
    }
    for (var i = low + 1; i <= high; i++) {
      final key = data[i];
      var j = i - 1;
      while (j >= low && data[j] > key) {
        data[j + 1] = data[j];
        j--;
      }
      data[j + 1] = key;
    }
  }
}
