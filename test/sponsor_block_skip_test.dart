import 'dart:async';

import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

class _FakePlayer extends Fake implements Player {
  _FakePlayer({
    Duration duration = const Duration(milliseconds: 204586),
    double rate = 1.0,
  }) : state = PlayerState(duration: duration, rate: rate);

  @override
  final PlayerState state;

  final positions = StreamController<Duration>.broadcast(sync: true);

  @override
  late final stream = PlayerStream(
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    positions.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
  );

  void emit(int milliseconds) {
    final pos = Duration(milliseconds: milliseconds);
    state.position = pos;
    positions.add(pos);
  }

  Future<void> close() => positions.close();
}

class _FakeBlockConfig extends Fake implements BlockConfigMixin {
  _FakeBlockConfig({this.skipWhenSeekInto = false});

  bool skipWhenSeekInto;

  @override
  bool get blockSkipWhenSeekIntoSegment => skipWhenSeekInto;

  @override
  bool get enableBlock => true;
}

class _TestBlockController extends GetxController with BlockMixin {
  _TestBlockController(this.player, this.blockConfig);

  @override
  final _FakePlayer player;

  @override
  final _FakeBlockConfig blockConfig;

  final seeks = <Duration>[];
  final manualPrompts = <SegmentModel>[];
  Completer<void>? seekGate;

  @override
  bool get autoPlay => false;

  @override
  int? get timeLength => player.state.duration.inMilliseconds;

  @override
  bool get preInitPlayer => true;

  @override
  int get currPosInMilliseconds => player.state.position.inMilliseconds;

  @override
  bool get isUgc => true;

  @override
  void onAddItem(Object item) {
    if (item is SegmentModel) {
      manualPrompts.add(item);
    }
  }

  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) async {
    seeks.add(duration);
    await seekGate?.future;
  }
}

void main() {
  test('triggers millisecond-accurate skip within the same whole second', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig();
    final block = _TestBlockController(player, config);
    block.segmentList.add(
      SegmentModel(
        uuid: 'seg-1',
        segmentType: SegmentType.sponsor,
        segment: (75345, 86777),
        skipType: SkipType.alwaysSkip,
      ),
    );
    block.initSkip();

    player.emit(75010);
    expect(block.seeks, isEmpty);

    // 同一整秒（75s）内跨过 75.345s 应立即触发，不再等到 76s
    player.emit(75355);
    expect(block.seeks, [const Duration(milliseconds: 86777)]);

    block.cancelBlockListener();
    await player.close();
  });

  test('prevents duplicate skips while async seek is in-flight and allows re-trigger after exit', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig();
    final block = _TestBlockController(player, config)
      ..seekGate = Completer<void>();

    final alwaysSeg = SegmentModel(
      uuid: 'always',
      segmentType: SegmentType.sponsor,
      segment: (75345, 86777),
      skipType: SkipType.alwaysSkip,
    );
    final onceSeg = SegmentModel(
      uuid: 'once',
      segmentType: SegmentType.intro,
      segment: (10000, 20000),
      skipType: SkipType.skipOnce,
    );
    block.segmentList.addAll([onceSeg, alwaysSeg]);
    block.initSkip();

    player
      ..emit(75300)
      ..emit(75355)
      // seek 尚未生效前的残留时间推送不应重复触发
      ..emit(75385)
      ..emit(75420);
    expect(block.seeks, [const Duration(milliseconds: 86777)]);

    block.seekGate!.complete();
    block.seekGate = null;
    await Future<void>.delayed(Duration.zero);

    // seek 落地后离开区间，再回拖并重新进入 alwaysSkip 应可再次跳过
    player
      ..emit(86777)
      ..emit(75000)
      ..emit(75360);
    expect(block.seeks, [
      const Duration(milliseconds: 86777),
      const Duration(milliseconds: 86777),
    ]);

    // skipOnce 仅触发一次，回拖重进不再跳
    player
      ..emit(9950)
      ..emit(10020)
      ..emit(20000)
      ..emit(9950)
      ..emit(10020);
    expect(block.seeks, [
      const Duration(milliseconds: 86777),
      const Duration(milliseconds: 86777),
      const Duration(milliseconds: 20000),
    ]);
    expect(onceSeg.hasSkipped, isTrue);

    block.cancelBlockListener();
    await player.close();
  });

  test('respects blockSkipWhenSeekIntoSegment and handles fast playback speed crossings', () async {
    final player = _FakePlayer(rate: 2.0);
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config);
    block.segmentList.add(
      SegmentModel(
        uuid: 'seg',
        segmentType: SegmentType.sponsor,
        segment: (75000, 90000),
        skipType: SkipType.alwaysSkip,
      ),
    );
    block.initSkip();

    // 从片段前直接拖进片段中段 -> 不跳过
    player
      ..emit(10000)
      ..emit(80000);
    expect(block.seeks, isEmpty);

    // 从片段后往回拖进片段中段 -> 不跳过
    player
      ..emit(95000)
      ..emit(80000);
    expect(block.seeks, isEmpty);

    // 2x 倍速下正常播放跨过起点（即使帧步长 > 1000ms）-> 应正常跳过
    player
      ..emit(74500)
      ..emit(76100);
    expect(block.seeks, [const Duration(milliseconds: 90000)]);

    // 开启 blockSkipWhenSeekIntoSegment 后，拖进中段应立即跳过且只跳一次
    config.skipWhenSeekInto = true;
    player
      ..emit(90000)
      ..emit(10000)
      ..emit(80000)
      ..emit(80050);
    expect(block.seeks, [
      const Duration(milliseconds: 90000),
      const Duration(milliseconds: 90000),
    ]);

    block.cancelBlockListener();
    await player.close();
  });

  test('merges overlapping/adjacent auto-skip segments and handles post-skip overshoot', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config);

    final segA = SegmentModel(
      uuid: 'a',
      segmentType: SegmentType.sponsor,
      segment: (10000, 20000),
      skipType: SkipType.alwaysSkip,
    );
    final segB = SegmentModel(
      uuid: 'b',
      segmentType: SegmentType.selfpromo,
      segment: (18000, 30000),
      skipType: SkipType.skipOnce,
    );
    final segC = SegmentModel(
      uuid: 'c',
      segmentType: SegmentType.interaction,
      segment: (30000, 35000),
      skipType: SkipType.alwaysSkip,
    );
    final segD = SegmentModel(
      uuid: 'd',
      segmentType: SegmentType.sponsor,
      segment: (35050, 42000),
      skipType: SkipType.alwaysSkip,
    );
    // 故意乱序添加，验证不依赖预排序
    block.segmentList.addAll([segC, segD, segA, segB]);
    block.initSkip();

    player
      ..emit(9950)
      ..emit(10020);
    // A + B + C 合并为一次跳到 35000ms
    expect(block.seeks, [const Duration(milliseconds: 35000)]);
    expect(segB.hasSkipped, isTrue);

    // 假设 mpv seek 轻微过冲落到 35120ms（越过 D 的起点 35050ms），仍应衔接跳过 D
    player.emit(35120);
    expect(block.seeks, [
      const Duration(milliseconds: 35000),
      const Duration(milliseconds: 42000),
    ]);

    block.cancelBlockListener();
    await player.close();
  });

  test('clamps outro skip target to actual player duration without looping near EOF', () async {
    // 模拟网页提交 205s 片尾，而 mpv 实际媒体时长为 204.586s
    final player = _FakePlayer(duration: const Duration(milliseconds: 204586));
    final config = _FakeBlockConfig(skipWhenSeekInto: true);
    final block = _TestBlockController(player, config);
    final outro = SegmentModel(
      uuid: 'outro',
      segmentType: SegmentType.outro,
      segment: (190000, 205000),
      skipType: SkipType.alwaysSkip,
    );
    block.segmentList.add(outro);
    block.initSkip();

    player
      ..emit(189950)
      ..emit(190020);
    expect(block.seeks, [const Duration(milliseconds: 204586)]);

    // mpv 若停在最后可解码帧 204550ms，不应反复重触发 seek
    player
      ..emit(204550)
      ..emit(204570);
    expect(block.seeks, [const Duration(milliseconds: 204586)]);

    // 手动调用 onSkip 也应将目标收敛到实际总时长
    await block.onSkip(outro);
    expect(block.seeks, [
      const Duration(milliseconds: 204586),
      const Duration(milliseconds: 204586),
    ]);

    block.cancelBlockListener();
    await player.close();
  });

  test('skipManually prompts once per visit and resets only after leaving segment', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config);
    final manual = SegmentModel(
      uuid: 'manual',
      segmentType: SegmentType.sponsor,
      segment: (40000, 50000),
      skipType: SkipType.skipManually,
    );
    block.segmentList.add(manual);
    block.initSkip();

    player
      ..emit(39950)
      ..emit(40030)
      ..emit(41500)
      ..emit(45000);
    expect(block.manualPrompts, hasLength(1));
    expect(manual.hasSkipped, isTrue);

    // 离开后重置，再次进入才重新提示
    player.emit(50000);
    expect(manual.hasSkipped, isFalse);

    player
      ..emit(39950)
      ..emit(40050);
    expect(block.manualPrompts, hasLength(2));

    block.cancelBlockListener();
    await player.close();
  });

  test('does not re-trigger merged segment while async seek is still in-flight', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config)
      ..seekGate = Completer<void>();

    block.segmentList.addAll([
      SegmentModel(
        uuid: 'a',
        segmentType: SegmentType.sponsor,
        segment: (10000, 10200),
        skipType: SkipType.alwaysSkip,
      ),
      SegmentModel(
        uuid: 'b',
        segmentType: SegmentType.selfpromo,
        segment: (10150, 20000),
        skipType: SkipType.alwaysSkip,
      ),
    ]);
    block.initSkip();

    player
      ..emit(9980)
      ..emit(10010)
      // seek 尚未落地，残留时间在 B 之前然后进入 B，不应重复触发第二次 seek
      ..emit(10050)
      ..emit(10160);
    expect(block.seeks, [const Duration(milliseconds: 20000)]);

    block.seekGate!.complete();
    block.seekGate = null;
    await Future<void>.delayed(Duration.zero);

    // 落地后清除 pending 状态，回拖再播进 B 可正常触发
    player
      ..emit(20000)
      ..emit(10100)
      ..emit(10160);
    expect(block.seeks, [
      const Duration(milliseconds: 20000),
      const Duration(milliseconds: 20000),
    ]);

    block.cancelBlockListener();
    await player.close();
  });

  test('picks earliest crossed trigger so earlier-starting overlapping segment is not missed', () async {
    final player = _FakePlayer();
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config);

    // A 在列表前、起点更晚；B 在列表后、起点更早且终点更远
    block.segmentList.addAll([
      SegmentModel(
        uuid: 'a',
        segmentType: SegmentType.sponsor,
        segment: (10000, 20000),
        skipType: SkipType.alwaysSkip,
      ),
      SegmentModel(
        uuid: 'b',
        segmentType: SegmentType.selfpromo,
        segment: (9950, 30000),
        skipType: SkipType.alwaysSkip,
      ),
    ]);
    block.initSkip();

    player
      ..emit(9900)
      ..emit(10010);
    expect(block.seeks, [const Duration(milliseconds: 30000)]);

    block.cancelBlockListener();
    await player.close();
  });

  test('ignores 1x manual seek crossing start by more than 1000ms when skip-on-seek is off', () async {
    final player = _FakePlayer(rate: 1.0);
    final config = _FakeBlockConfig(skipWhenSeekInto: false);
    final block = _TestBlockController(player, config);

    block.segmentList.add(
      SegmentModel(
        uuid: 'seg',
        segmentType: SegmentType.sponsor,
        segment: (75000, 90000),
        skipType: SkipType.alwaysSkip,
      ),
    );
    block.initSkip();

    player
      ..emit(74800)
      ..emit(76100);
    expect(block.seeks, isEmpty);

    block.cancelBlockListener();
    await player.close();
  });
}
