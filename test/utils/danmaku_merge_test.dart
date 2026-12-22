import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/utils/danmaku_merge/clusterer.dart';
import 'package:PiliPlus/utils/danmaku_merge/models.dart';
import 'package:PiliPlus/utils/danmaku_merge/normalizer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_encoder.dart';
import 'package:PiliPlus/utils/danmaku_merge/similarity_matcher.dart';
import 'package:PiliPlus/utils/danmaku_merge/worker_client.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late String dictContent;
  late DanmakuPinyinEncoder encoder;

  setUpAll(() {
    dictContent = File(DanmakuPinyinEncoder.assetPath).readAsStringSync();
    encoder = DanmakuPinyinEncoder.withDictionaryContent(dictContent);
  });

  group('DanmakuNormalizer', () {
    test('matches legacy regex implementation across edge cases', () {
      const samples = <String>[
        '',
        '   \t\r\n  ',
        '!!!',
        '。。。',
        '哈哈哈',
        '哈哈哈!!!',
        '哈哈哈  ！  ',
        'ＡＢＣ１２３　ａｂｃ',
        '你好   世界',
        '你 好 世 界！',
        'hello   world',
        '你 a 好 b 啊',
        'a,b:c;d?e!f',
        'ａ，ｂ：ｃ；ｄ？ｅ！ｆ',
        '233',
        '23333333',
        '23333!!!',
        '23',
        '233a',
        '666',
        '6666666',
        '66',
        '哈哈\r\n\t哈哈',
        '前方高能\n预警\t！！！',
        'a　!',
        '🔥太强了🔥!!!',
        '【高能】（测试）＋－＝＿［］｛｝＇＂．／＜＞＼｜｀～',
      ];

      for (final s in samples) {
        expect(
          DanmakuNormalizer.normalize(s),
          equals(_legacyNormalize(s)),
          reason: 'mismatch for input: ${s.codeUnits}',
        );
      }
    });
  });

  group('DanmakuPinyinEncoder', () {
    test('hand-rolled parser matches regex reference on all 6763 entries', () {
      final lineRe = RegExp(r'^\{0x([0-9a-fA-F]+), \{(\d+), (\d+)\}\},?$');
      var checked = 0;
      for (final rawLine in dictContent.split('\n')) {
        final line = rawLine.trim();
        final m = lineRe.firstMatch(line);
        if (m == null) continue;
        final cp = int.parse(m.group(1)!, radix: 16);
        final p = int.parse(m.group(2)!);
        final s = int.parse(m.group(3)!);
        final expected = <int>[0xE000 + p, if (s != 0) 0xE000 + s];
        expect(
          encoder.encode(String.fromCharCode(cp)),
          equals(expected),
          reason: 'mismatch for U+${cp.toRadixString(16)}',
        );
        checked++;
      }
      expect(checked, equals(6763));
    });

    test('lowercases ASCII and passes through non-CJK runes', () {
      expect(
        encoder.encode('AbC123'),
        equals(<int>[0x61, 0x62, 0x63, 0x31, 0x32, 0x33]),
      );
    });
  });

  group('DanmakuSimilarityMatcher', () {
    test('maxDistance == 0 disables charDistance and pinyinDistance', () {
      const config = DanmakuMergeConfig(
        enabled: true,
        windowMs: 20000,
        maxDistance: 0,
        maxCosine: 101,
        representativePercent: 20,
        usePinyin: true,
        crossMode: false,
        skipSubtitle: true,
        skipAdvanced: true,
        skipBottom: false,
      );
      final matcher = DanmakuSimilarityMatcher(config: config);

      final a = _cand('真不错', encoder);
      final b = _cand('错不真', encoder);
      expect(matcher.match(a, b), isNull);

      final c = _cand('前方高能', encoder);
      final d = _cand('千芳高能', encoder);
      expect(matcher.match(c, d), isNull);

      // Exact match still works.
      final e = _cand('前方高能！', encoder);
      expect(matcher.match(c, e)?.reason, equals(DanmakuMergeReason.exact));
    });

    test('handles emoji surrogate pairs cleanly', () {
      const config = DanmakuMergeConfig(
        enabled: true,
        windowMs: 20000,
        maxDistance: 5,
        maxCosine: 45,
        representativePercent: 20,
        usePinyin: true,
        crossMode: false,
        skipSubtitle: true,
        skipAdvanced: true,
        skipBottom: false,
      );
      final matcher = DanmakuSimilarityMatcher(config: config);
      final a = _cand('🔥太强了🔥', encoder);
      final b = _cand('🔥太强啦🔥', encoder);
      expect(matcher.match(a, b), isNotNull);
    });
  });

  group('DanmakuClusterer golden equivalence', () {
    final configs = <({String label, DanmakuMergeConfig config})>[
      (
        label: 'default_20s',
        config: const DanmakuMergeConfig(
          enabled: true,
          windowMs: 20000,
          maxDistance: 5,
          maxCosine: 45,
          representativePercent: 20,
          usePinyin: true,
          crossMode: false,
          skipSubtitle: true,
          skipAdvanced: true,
          skipBottom: false,
        ),
      ),
      (
        label: 'crossMode_40s_noPinyin',
        config: const DanmakuMergeConfig(
          enabled: true,
          windowMs: 40000,
          maxDistance: 3,
          maxCosine: 60,
          representativePercent: 50,
          usePinyin: false,
          crossMode: true,
          skipSubtitle: false,
          skipAdvanced: true,
          skipBottom: true,
        ),
      ),
      (
        label: 'cosine_disabled_strong_dist',
        config: const DanmakuMergeConfig(
          enabled: true,
          windowMs: 20000,
          maxDistance: 8,
          maxCosine: 101,
          representativePercent: 80,
          usePinyin: true,
          crossMode: false,
          skipSubtitle: true,
          skipAdvanced: true,
          skipBottom: false,
        ),
      ),
      (
        label: 'exact_only',
        config: const DanmakuMergeConfig(
          enabled: true,
          windowMs: 20000,
          maxDistance: 0,
          maxCosine: 101,
          representativePercent: 0,
          usePinyin: false,
          crossMode: false,
          skipSubtitle: true,
          skipAdvanced: true,
          skipBottom: false,
        ),
      ),
      (
        label: 'cosine_only_zero_dist',
        config: const DanmakuMergeConfig(
          enabled: true,
          windowMs: 20000,
          maxDistance: 0,
          maxCosine: 45,
          representativePercent: 20,
          usePinyin: true,
          crossMode: false,
          skipSubtitle: true,
          skipAdvanced: true,
          skipBottom: false,
        ),
      ),
    ];

    for (final entry in configs) {
      test('matches naive reference implementation (${entry.label})', () {
        final current = _genMixedDataset(800, baseProgress: 0, spanMs: 360000, seed: 42);
        final nextPrefix = _genMixedDataset(
          120,
          baseProgress: 360000,
          spanMs: 20000,
          seed: 99,
          idOffset: 10000,
        );

        final expected = _naiveMergeSegment(
          config: entry.config,
          encoder: encoder,
          currentSegment: current,
          nextSegmentPrefix: nextPrefix,
        );

        final clusterer = DanmakuClusterer(
          config: entry.config,
          pinyinEncoder: encoder,
        );
        final actual = clusterer.mergeSegment(
          segmentIndex: 0,
          currentSegment: current,
          nextSegmentPrefix: nextPrefix,
        );

        expect(actual.length, equals(expected.length));
        for (var i = 0; i < expected.length; i++) {
          expect(actual[i].progress, equals(expected[i].progress), reason: 'idx=$i');
          expect(actual[i].content, equals(expected[i].content), reason: 'idx=$i');
          expect(actual[i].count, equals(expected[i].count), reason: 'idx=$i');
          expect(actual[i].mode, equals(expected[i].mode), reason: 'idx=$i');
          expect(actual[i].id, equals(expected[i].id), reason: 'idx=$i');
        }
      });
    }

    test('two-phase cutoffProgress split equals single-pass merge', () {
      const config = DanmakuMergeConfig(
        enabled: true,
        windowMs: 20000,
        maxDistance: 5,
        maxCosine: 45,
        representativePercent: 20,
        usePinyin: true,
        crossMode: false,
        skipSubtitle: true,
        skipAdvanced: true,
        skipBottom: false,
      );
      final current = _genMixedDataset(1200, baseProgress: 0, spanMs: 360000, seed: 7);
      final nextPrefix = _genMixedDataset(
        180,
        baseProgress: 360000,
        spanMs: 20000,
        seed: 8,
        idOffset: 20000,
      );

      final clusterer = DanmakuClusterer(
        config: config,
        pinyinEncoder: encoder,
      );
      final singlePass = clusterer.mergeSegment(
        segmentIndex: 0,
        currentSegment: current,
        nextSegmentPrefix: nextPrefix,
      );

      // Phase 1: merge current with cutoff = 360000 - 20000 = 340000.
      final p1Input = DanmakuClusterer.buildColumnarInput(current, const []);
      final p1Result = clusterer.mergeColumnar(
        input: p1Input,
        cutoffProgress: 340000,
      );
      final p1Elems = _materialize(current, const [], p1Result);
      final deferredTail = p1Result.tailIndices
          .map((idx) => current[idx])
          .toList(growable: false);

      expect(p1Elems.isNotEmpty, isTrue);
      expect(deferredTail.isNotEmpty, isTrue);

      // Phase 2: merge only deferredTail + nextPrefix.
      final p2Elems = clusterer.mergeSegment(
        segmentIndex: 0,
        currentSegment: deferredTail,
        nextSegmentPrefix: nextPrefix,
      );

      final combined = <DanmakuElem>[...p1Elems, ...p2Elems]
        ..sort((a, b) {
          final c = a.progress.compareTo(b.progress);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
      final sortedSingle = List<DanmakuElem>.from(singlePass)
        ..sort((a, b) {
          final c = a.progress.compareTo(b.progress);
          return c != 0 ? c : a.id.compareTo(b.id);
        });

      expect(combined.length, equals(sortedSingle.length));
      for (var i = 0; i < sortedSingle.length; i++) {
        expect(combined[i].progress, equals(sortedSingle[i].progress), reason: 'i=$i');
        expect(combined[i].content, equals(sortedSingle[i].content), reason: 'i=$i');
        expect(combined[i].count, equals(sortedSingle[i].count), reason: 'i=$i');
        expect(combined[i].id, equals(sortedSingle[i].id), reason: 'i=$i');
      }
    });
  });

  group('DanmakuMergeWorkerClient isolate IPC', () {
    test('columnar IPC, lazy pinyin loading, and owner cancellation', () async {
      var dictLoadCount = 0;
      final client = DanmakuMergeWorkerClient(
        dictionaryLoader: (path) async {
          dictLoadCount++;
          return dictContent;
        },
      );
      addTearDown(client.dispose);

      final elems = _genMixedDataset(400, baseProgress: 0, spanMs: 360000, seed: 11);

      // 1. Start without pinyin: dictionary should not be loaded yet.
      const noPinyinConfig = DanmakuMergeConfig(
        enabled: true,
        windowMs: 20000,
        maxDistance: 5,
        maxCosine: 45,
        representativePercent: 20,
        usePinyin: false,
        crossMode: false,
        skipSubtitle: true,
        skipAdvanced: true,
        skipBottom: false,
      );
      await client.warmUp(preloadPinyin: false);
      final outNoPinyin = await client.mergeSegment(
        segmentIndex: 0,
        config: noPinyinConfig,
        currentSegment: elems,
        nextSegmentPrefix: const [],
        ownerId: 1,
      );
      expect(dictLoadCount, equals(0));
      final syncNoPinyin = DanmakuClusterer(
        config: noPinyinConfig,
        pinyinEncoder: DanmakuPinyinEncoder.empty(),
      ).mergeSegment(
        segmentIndex: 0,
        currentSegment: elems,
        nextSegmentPrefix: const [],
      );
      expect(outNoPinyin.length, equals(syncNoPinyin.length));
      for (var i = 0; i < syncNoPinyin.length; i++) {
        expect(outNoPinyin[i].content, equals(syncNoPinyin[i].content));
        expect(outNoPinyin[i].progress, equals(syncNoPinyin[i].progress));
        final expectedCount = syncNoPinyin[i].count <= 1 ? 0 : syncNoPinyin[i].count;
        final actualCount = outNoPinyin[i].count <= 1 ? 0 : outNoPinyin[i].count;
        expect(actualCount, equals(expectedCount));
      }

      // 2. Enable pinyin: dictionary loads lazily once and merges homophones.
      const pinyinConfig = DanmakuMergeConfig(
        enabled: true,
        windowMs: 20000,
        maxDistance: 5,
        maxCosine: 45,
        representativePercent: 20,
        usePinyin: true,
        crossMode: false,
        skipSubtitle: true,
        skipAdvanced: true,
        skipBottom: false,
      );
      final homophones = <DanmakuElem>[
        _mkElem(1, 1000, '前方高能'),
        _mkElem(2, 2000, '千芳高能'),
      ];
      final outHomo = await client.mergeSegment(
        segmentIndex: 0,
        config: pinyinConfig,
        currentSegment: homophones,
        nextSegmentPrefix: const [],
        ownerId: 2,
      );
      expect(dictLoadCount, equals(1));
      expect(outHomo.length, equals(1));
      expect(outHomo.first.count, equals(2));

      // 3. Cancelling owner 3 does not break owner 4 on the same isolate.
      final cancelledFuture = client.mergeSegment(
        segmentIndex: 0,
        config: pinyinConfig,
        currentSegment: elems,
        nextSegmentPrefix: const [],
        ownerId: 3,
      );
      client.cancelOwner(3);
      await expectLater(cancelledFuture, throwsStateError);

      final outOwner4 = await client.mergeSegment(
        segmentIndex: 0,
        config: pinyinConfig,
        currentSegment: homophones,
        nextSegmentPrefix: const [],
        ownerId: 4,
      );
      expect(outOwner4.length, equals(1));
      expect(outOwner4.first.count, equals(2));
      expect(dictLoadCount, equals(1));
    });
  });
}

List<DanmakuElem> _materialize(
  List<DanmakuElem> current,
  List<DanmakuElem> nextPrefix,
  DanmakuColumnarResult result,
) {
  final curLen = current.length;
  return List<DanmakuElem>.generate(result.repIndices.length, (i) {
    final idx = result.repIndices[i];
    final src = idx < curLen ? current[idx] : nextPrefix[idx - curLen];
    final count = result.counts[i];
    if (count == 0) return src;
    final copy = src.deepCopy()..count = count;
    final override = result.overrideContents[i];
    if (override != null) copy.content = override;
    return copy;
  }, growable: false);
}

DanmakuMergeCandidate _cand(String text, DanmakuPinyinEncoder encoder) {
  return DanmakuMergeCandidate(
    element: _mkElem(0, 0, text),
    segmentIndex: 0,
    prepared: DanmakuClusterer.prepareText(text, encoder),
  );
}

DanmakuElem _mkElem(
  int id,
  int progress,
  String content, {
  int mode = 1,
  int pool = 0,
  bool isSelf = false,
}) {
  return DanmakuElem()
    ..id = Int64(id)
    ..progress = progress
    ..mode = mode
    ..pool = pool
    ..fontsize = 25
    ..color = 0xFFFFFF
    ..midHash = 'u$id'
    ..content = content
    ..isSelf = isSelf
    ..weight = 5;
}

List<DanmakuElem> _genMixedDataset(
  int count, {
  required int baseProgress,
  required int spanMs,
  required int seed,
  int idOffset = 0,
}) {
  final rng = Random(seed);
  const memes = [
    '哈哈哈哈哈哈',
    '哈哈哈哈哈！',
    '哈哈哈',
    '23333333',
    '6666666',
    '前方高能',
    '千芳高能',
    '前方高能预警',
    'awsl',
    'AWSL!!!',
    '好家伙',
    '这个镜头太强了',
    '这个镜头太强啦',
    '确实确实',
    '泪目了家人们',
  ];
  const words = ['真的', '太', '好笑', '震撼', '离谱', 'nb', '绝了', '可以', '不错', '厉害', '卧槽', '感觉'];
  return List.generate(count, (i) {
    final progress = baseProgress + rng.nextInt(spanMs);
    String content;
    if (rng.nextDouble() < 0.5) {
      content = memes[rng.nextInt(memes.length)];
      if (rng.nextDouble() < 0.3) content += '!' * (1 + rng.nextInt(2));
    } else {
      final len = 3 + rng.nextInt(4);
      content = List.generate(len, (_) => words[rng.nextInt(words.length)]).join();
    }
    final r = rng.nextDouble();
    final mode = r < 0.72
        ? 1
        : r < 0.84
        ? 5
        : r < 0.94
        ? 4
        : 7;
    final pool = rng.nextDouble() < 0.03 ? 1 : 0;
    final isSelf = rng.nextDouble() < 0.02;
    return _mkElem(
      idOffset + i,
      progress,
      content,
      mode: mode,
      pool: pool,
      isSelf: isSelf,
    );
  });
}

/// Legacy reference normalizer for exact regression verification.
String _legacyNormalize(String input) {
  const endingChars = {
    '.', '。', ',', '，', '/', '?', '？', '!', '！', '…', '~', '～',
    '@', '^', '、', '+', '=', '-', '_', '♂', '♀', ' ',
  };
  const widthTable = <String, String>{
    '　': ' ', '１': '1', '２': '2', '３': '3', '４': '4', '５': '5',
    '６': '6', '７': '7', '８': '8', '９': '9', '０': '0', '!': '！',
    '＠': '@', '＃': '#', '＄': r'$', '％': '%', '＾': '^', '＆': '&',
    '＊': '*', '（': '(', '）': ')', '－': '-', '＝': '=', '＿': '_',
    '＋': '+', '［': '[', '］': ']', '｛': '{', '｝': '}', ';': '；',
    '＇': "'", ':': '：', '＂': '"', ',': '，', '．': '.', '／': '/',
    '＜': '<', '＞': '>', '?': '？', '＼': r'\', '｜': '|', '｀': '`',
    '～': '~', 'ｑ': 'q', 'ｗ': 'w', 'ｅ': 'e', 'ｒ': 'r', 'ｔ': 't',
    'ｙ': 'y', 'ｕ': 'u', 'ｉ': 'i', 'ｏ': 'o', 'ｐ': 'p', 'ａ': 'a',
    'ｓ': 's', 'ｄ': 'd', 'ｆ': 'f', 'ｇ': 'g', 'ｈ': 'h', 'ｊ': 'j',
    'ｋ': 'k', 'ｌ': 'l', 'ｚ': 'z', 'ｘ': 'x', 'ｃ': 'c', 'ｖ': 'v',
    'ｂ': 'b', 'ｎ': 'n', 'ｍ': 'm', 'Ｑ': 'Q', 'Ｗ': 'W', 'Ｅ': 'E',
    'Ｒ': 'R', 'Ｔ': 'T', 'Ｙ': 'Y', 'Ｕ': 'U', 'Ｉ': 'I', 'Ｏ': 'O',
    'Ｐ': 'P', 'Ａ': 'A', 'Ｓ': 'S', 'Ｄ': 'D', 'Ｆ': 'F', 'Ｇ': 'G',
    'Ｈ': 'H', 'Ｊ': 'J', 'Ｋ': 'K', 'Ｌ': 'L', 'Ｚ': 'Z', 'Ｘ': 'X',
    'Ｃ': 'C', 'Ｖ': 'V', 'Ｂ': 'B', 'Ｎ': 'N', 'Ｍ': 'M',
  };
  final extraSpaceRe = RegExp(r'[ \u3000]+');
  final cjkSpaceRe = RegExp(
    r'([\u3000-\u9FFF\uFF00-\uFFEF]) (?=[\u3000-\u9FFF\uFF00-\uFFEF])',
  );
  final repeat233Re = RegExp(r'^23{2,}$', caseSensitive: false);
  final repeat666Re = RegExp(r'^6{3,}$', caseSensitive: false);

  var text = input.replaceAll(RegExp(r'[\r\n\t]'), '').trim();
  if (text.isEmpty) return text;
  var end = text.length;
  while (end > 0 && endingChars.contains(text[end - 1])) {
    end--;
  }
  if (end == 0) end = text.length;
  final buf = StringBuffer();
  for (var i = 0; i < end; i++) {
    final ch = text[i];
    buf.write(widthTable[ch] ?? ch);
  }
  text = buf.toString();
  text = text.replaceAll(extraSpaceRe, ' ');
  text = text.replaceAllMapped(cjkSpaceRe, (m) => m[1] ?? '');
  if (repeat233Re.hasMatch(text)) return '23333';
  if (repeat666Re.hasMatch(text)) return '66666';
  return text;
}

/// Naive O(N*K) reference clusterer using DanmakuSimilarityMatcher directly
/// (without inverted index) to prove 100% behavioral equivalence.
List<DanmakuElem> _naiveMergeSegment({
  required DanmakuMergeConfig config,
  required DanmakuPinyinEncoder encoder,
  required List<DanmakuElem> currentSegment,
  required List<DanmakuElem> nextSegmentPrefix,
}) {
  final matcher = DanmakuSimilarityMatcher(config: config);
  final indexedCurrent = List<int>.generate(currentSegment.length, (i) => i)
    ..sort((a, b) {
      final c = currentSegment[a].progress.compareTo(currentSegment[b].progress);
      return c != 0 ? c : a.compareTo(b);
    });
  final indexedNext = List<int>.generate(nextSegmentPrefix.length, (i) => i)
    ..sort((a, b) {
      final c = nextSegmentPrefix[a].progress.compareTo(
        nextSegmentPrefix[b].progress,
      );
      return c != 0 ? c : a.compareTo(b);
    });

  bool isMergeable(DanmakuElem e) {
    if (e.isSelf || e.mode == 8 || e.mode == 9) return false;
    if (config.skipSubtitle && e.pool == 1) return false;
    if (config.skipAdvanced && e.mode == 7) return false;
    if (config.skipBottom && e.mode == 4) return false;
    return true;
  }

  final output = <DanmakuElem>[];
  final activeFlat = config.crossMode ? ListQueue<List<DanmakuMergeCandidate>>() : null;
  final activeByMode = config.crossMode ? null : <int, ListQueue<List<DanmakuMergeCandidate>>>{};
  final exactMap = <String, List<DanmakuMergeCandidate>>{};

  String exactKey(DanmakuMergeCandidate c) =>
      config.crossMode ? c.normalizedText : '${c.mode}:${c.normalizedText}';

  void emitCluster(List<DanmakuMergeCandidate> peers) {
    for (final p in peers) {
      if (identical(exactMap[exactKey(p)], peers)) {
        exactMap.remove(exactKey(p));
      }
    }
    final repIndex = ((peers.length * config.representativePercent) / 100)
        .floor()
        .clamp(0, peers.length - 1);
    String chosenText;
    if (peers.length == 1) {
      chosenText = peers.first.element.content;
    } else {
      final counts = <String, int>{};
      var best = 0;
      var bestTexts = <String>[];
      for (final p in peers) {
        final c = (counts[p.normalizedText] ?? 0) + 1;
        counts[p.normalizedText] = c;
        if (c > best) {
          best = c;
          bestTexts = <String>[p.element.content];
        } else if (c == best) {
          bestTexts.add(p.element.content);
        }
      }
      bestTexts.sort((a, b) => a.length.compareTo(b.length));
      chosenText = bestTexts[bestTexts.length ~/ 2];
    }
    output.add(
      peers[repIndex].element.deepCopy()
        ..content = chosenText
        ..count = peers.length,
    );
  }

  void flush(int progress) {
    if (config.crossMode) {
      while (activeFlat!.isNotEmpty &&
          progress - activeFlat.first.first.progress > config.windowMs) {
        emitCluster(activeFlat.removeFirst());
      }
    } else {
      for (final q in activeByMode!.values) {
        while (q.isNotEmpty &&
            progress - q.first.first.progress > config.windowMs) {
          emitCluster(q.removeFirst());
        }
      }
    }
  }

  for (final i in indexedCurrent) {
    final e = currentSegment[i];
    flush(e.progress);
    if (!isMergeable(e)) {
      output.add(e);
      continue;
    }
    final cand = DanmakuMergeCandidate(
      element: e,
      segmentIndex: 0,
      prepared: DanmakuClusterer.prepareText(e.content, encoder),
    );
    final k = exactKey(cand);
    final ex = exactMap[k];
    if (ex != null) {
      ex.add(cand);
      continue;
    }
    final space = config.crossMode
        ? activeFlat!
        : activeByMode!.putIfAbsent(cand.mode, ListQueue.new);
    var matched = false;
    for (final peers in space) {
      if (matcher.match(cand, peers.first) != null) {
        peers.add(cand);
        exactMap.putIfAbsent(k, () => peers);
        matched = true;
        break;
      }
    }
    if (!matched) {
      final peers = <DanmakuMergeCandidate>[cand];
      exactMap[k] = peers;
      space.add(peers);
    }
  }

  for (final i in indexedNext) {
    final e = nextSegmentPrefix[i];
    flush(e.progress);
    if (!isMergeable(e)) continue;
    final cand = DanmakuMergeCandidate(
      element: e,
      segmentIndex: 1,
      prepared: DanmakuClusterer.prepareText(e.content, encoder),
    );
    final k = exactKey(cand);
    final ex = exactMap[k];
    if (ex != null) {
      ex.add(cand);
      continue;
    }
    final Iterable<List<DanmakuMergeCandidate>> space = config.crossMode
        ? activeFlat!
        : (activeByMode![cand.mode] ?? const <List<DanmakuMergeCandidate>>[]);
    for (final peers in space) {
      if (matcher.match(cand, peers.first) != null) {
        peers.add(cand);
        exactMap.putIfAbsent(k, () => peers);
        break;
      }
    }
  }

  if (config.crossMode) {
    while (activeFlat!.isNotEmpty) {
      emitCluster(activeFlat.removeFirst());
    }
  } else {
    for (final q in activeByMode!.values) {
      while (q.isNotEmpty) {
        emitCluster(q.removeFirst());
      }
    }
  }

  final order = List<int>.generate(output.length, (i) => i)
    ..sort((a, b) {
      final c = output[a].progress.compareTo(output[b].progress);
      return c != 0 ? c : a.compareTo(b);
    });
  return order.map((i) => output[i]).toList(growable: false);
}
