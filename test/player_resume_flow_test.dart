import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _VideoAccount extends Fake implements LoginAccount {
  @override
  int get mid => 1;
  @override
  bool get isLogin => true;
}

class _Player extends Fake implements NativePlayer {
  @override
  final state = PlayerState();
  @override
  final current = <Media>[];
  final positions = StreamController<Duration>.broadcast(sync: true);
  final opened = Completer<void>();
  Completer<void>? openGate;
  Duration? nativePosition;
  final seeks = <Duration>[];

  @override
  late final stream = PlayerStream(
    const Stream.empty(), const Stream.empty(), const Stream.empty(),
    positions.stream, const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(),
  );

  @override
  Future<void> open(Playable playable, {bool play = true, bool synchronized = true}) async {
    current
      ..clear()
      ..add(playable as Media);
    nativePosition = null;
    state.position = Duration.zero;
    state.duration = const Duration(hours: 2);
    if (!opened.isCompleted) opened.complete();
    await openGate?.future;
  }

  @override
  String getProperty(String property) => property == 'time-pos'
      ? nativePosition == null ? '' : '${nativePosition!.inMilliseconds / 1000}'
      : '';

  @override
  void setProperty(String property, String value) {}

  @override
  Future<void> seek(Duration position, {bool synchronized = true}) async {
    // 与依赖一致：seek 完成不代表原生位置已更新。
    seeks.add(position);
  }

  void emit(Duration position) {
    nativePosition = state.position = position;
    positions.add(position);
  }
}

class _BlockController extends GetxController with BlockMixin {
  _BlockController(this.controller, this.resume, this.player);
  final PlPlayerController controller;
  final PlaybackResume resume;
  @override
  final _Player player;
  @override
  BlockConfigMixin get blockConfig => controller;
  @override
  bool get canAutoSkip => !controller.processing && !resume.hasUserTarget;
  @override
  bool get autoPlay => false;
  @override
  bool get preInitPlayer => true;
  @override
  bool get isUgc => true;
  @override
  int get timeLength => 7200000;
  @override
  int get currPosInMilliseconds => player.state.position.inMilliseconds;
  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) =>
      controller.seekTo(duration, userInitiated: userInitiated);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const history = Duration(seconds: 3347);
  late Directory directory;
  final reportedProgress = <int>[];
  final requestedPaths = <String>[];
  Completer<Map<String, Object>>? playInfoResponse;
  Completer<void>? playInfoRequested;
  const playUrlData = {
    'quality': 64,
    'timelength': 7200000,
    'last_play_time': 900000,
    'last_play_cid': 1,
    'accept_quality': [64],
    'support_formats': [
      {'quality': 64, 'codecs': ['avc1']},
    ],
    'dash': {
      'video': [
        {'id': 64, 'baseUrl': 'https://test.invalid/video', 'codecs': 'avc1',
         'width': 1280, 'height': 720},
      ],
    },
  };

  setUpAll(() async {
    directory = await Directory('.dart_tool').createTemp('resume-flow-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    await GStorage.setting.put(SettingBoxKey.showSeekPreview, false);
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (options, handler) async {
        requestedPaths.add(options.path);
        if (options.path == Api.heartBeat) {
          reportedProgress.add((options.data as Map)['played_time'] as int);
        }
        Object data = const {'b_3': 'test', 'b_4': 'test'};
        if (options.path == Api.playInfo) {
          if (playInfoRequested?.isCompleted == false) playInfoRequested!.complete();
          data = await playInfoResponse!.future;
        } else if (VideoType.values.any((type) => type.api == options.path)) {
          data = options.path == VideoType.ugc.api ? playUrlData : const {
            'video_info': playUrlData,
            'watch_progress': {'current_watch_progress': 900000},
          };
        }
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: {'code': 0, 'data': data},
        ));
      }));
  });
  setUp(() {
    reportedProgress.clear();
    requestedPaths.clear();
    playInfoResponse = Completer<Map<String, Object>>();
    playInfoRequested = Completer<void>();
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(GetMaterialApp(
    builder: FlutterSmartDialog.init(),
    home: const Scaffold(body: SizedBox()),
  ));

  Future<void> open(PlPlayerController controller, PlaybackResume resume) =>
      controller.setDataSource(
        NetworkSource(videoSource: 'test://video', audioSource: null),
        playbackResume: resume,
        seekTo: resume.pendingTarget,
        autoplay: false,
        bvid: 'BV1test',
        cid: 1,
      );

  VideoDetailController videoPage(VideoType type, {int? progress}) {
    Accounts.accountMode[AccountType.video.index] = _VideoAccount();
    final page = VideoDetailController()
      ..args = {'progress': ?progress}
      ..bvid = 'BV1test'
      ..aid = 1
      ..cid = 1.obs
      ..heroTag = 'history-test'
      ..videoType = type
      ..isFileSource = false
      ..isVertical = false.obs
      ..minVideoHeight = 360
      ..maxVideoHeight = 720;
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: page.heroTag, type: null));
    return page;
  }

  for (final type in VideoType.values) {
    for (final entry in {53: 53000, 0: 0, -1: 0}.entries) {
      test('history $type progress ${entry.key} has priority over both accounts', () async {
        final progress = HistoryItemModel(
          history: History(cid: 1), progress: entry.key,
        ).playbackProgress;
        expect(progress, entry.value);
        final page = videoPage(type, progress: progress);
        await page.queryVideoUrl(reinitializePlayer: false);
        // 历史入口不等待额外进度查询，显式 0 也不能被当作缺省值。
        expect(playInfoResponse!.isCompleted, isFalse);
        expect(page.defaultST, Duration(milliseconds: entry.value));
        playInfoResponse!.complete({'last_play_time': 3347000, 'last_play_cid': 1});
        await page.queryVideoUrl(fromReset: true, reinitializePlayer: false);
        expect(page.defaultST, Duration(milliseconds: entry.value));
        expect(requestedPaths.where((path) => path == Api.playInfo), hasLength(1));
      });
    }
  }

  test('ordinary entry requests both APIs in parallel and uses the recording progress', () async {
    final page = videoPage(VideoType.ugc);
    final query = page.queryVideoUrl(reinitializePlayer: false);
    await playInfoRequested!.future;
    // HTTP 拦截器在 playInfo 尚未返回时已收到播放地址请求。
    await Future<void>.delayed(Duration.zero);
    expect(requestedPaths, contains(VideoType.ugc.api));
    playInfoResponse!.complete({'last_play_time': 3347000, 'last_play_cid': 1});
    await query;
    expect(page.defaultST, history);
  });

  testWidgets('last user choice waits for native loading and wins over Media.start', (tester) async {
    await mount(tester);
    final player = _Player();
    final controller = PlPlayerController.forTesting(player);
    final resume = PlaybackResume(history);
    await open(controller, resume);
    expect(controller.dataStatus.value, DataStatus.loaded);
    expect(player.current.single.start, history);
    await controller.seekTo(const Duration(seconds: 20));
    await controller.seekTo(Duration.zero);
    expect(player.seeks, isEmpty);
    expect(resume.pendingTarget, Duration.zero);
    controller.enableHeart = true;
    expect(controller.makeHeartBeat(
      6, type: HeartBeatType.completed, isManual: true,
      playbackResume: resume, bvid: 'BV1test', cid: 1,
    ), isNull);
    player.emit(history);
    expect(player.seeks, [Duration.zero]);
    expect(resume.pendingTarget, Duration.zero);
    player
      ..emit(Duration.zero)
      ..emit(const Duration(seconds: 2));
    expect(resume.pendingTarget, isNull);
    await tester.runAsync(() async {
      await controller.makeHeartBeat(
        2, type: HeartBeatType.completed, isManual: true,
        playbackResume: resume, bvid: 'BV1test', cid: 1,
      );
    });
    expect(reportedProgress, [2]);
    expect(find.text('已跳转至上次观看位置'), findsNothing);
    await player.positions.close();
  });

  testWidgets('initialization keeps the manual target and reapplies it after open', (tester) async {
    await mount(tester);
    final player = _Player()..openGate = Completer<void>();
    final controller = PlPlayerController.forTesting(player);
    final resume = PlaybackResume(history);
    final opening = open(controller, resume);
    await player.opened.future;
    await controller.seekTo(Duration.zero);
    player.emit(history);
    expect(player.seeks, isEmpty);
    player.openGate!.complete();
    await opening;
    expect(player.seeks, [Duration.zero]);
    player.emit(Duration.zero);
    expect(resume.pendingTarget, isNull);
    await player.positions.close();
  });

  testWidgets('restarting after recovery at 53 seconds can report two seconds on exit', (tester) async {
    await mount(tester);
    const target = Duration(seconds: 53);
    final player = _Player();
    final controller = PlPlayerController.forTesting(player);
    final resume = PlaybackResume(target);
    await open(controller, resume);
    player.emit(target);
    expect(resume.pendingTarget, isNull);
    await controller.seekTo(Duration.zero);
    expect(player.seeks, [Duration.zero]);
    player
      ..emit(Duration.zero)
      ..emit(const Duration(seconds: 2));
    controller.enableHeart = true;
    await tester.runAsync(() async {
      await controller.makeHeartBeat(
        2, type: HeartBeatType.completed, isManual: true,
        playbackResume: resume, bvid: 'BV1test', cid: 1,
      );
    });
    expect(reportedProgress, [2]);
    await player.positions.close();
    unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
    await tester.pumpAndSettle();
  });

  testWidgets('position reached during initialization is confirmed before automatic skip', (tester) async {
    await mount(tester);
    final player = _Player()..openGate = Completer<void>();
    final controller = PlPlayerController.forTesting(player);
    final resume = PlaybackResume(history);
    final block = _BlockController(controller, resume, player);
    block.segmentList.add(SegmentModel(
      uuid: 'test', segmentType: SegmentType.sponsor,
      segment: (3347000, 3360000), skipType: SkipType.alwaysSkip,
    ));
    block.initSkip();
    final opening = open(controller, resume);
    await player.opened.future;
    player.emit(history);
    expect(resume.pendingTarget, history);
    expect(player.seeks, isEmpty);
    player.openGate!.complete();
    await opening;
    expect(resume.pendingTarget, isNull);
    player.emit(history);
    expect(player.seeks, [const Duration(seconds: 3360)]);
    block.cancelBlockListener();
    await player.positions.close();
    unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
    await tester.pumpAndSettle();
  });

  testWidgets('SponsorBlock detail button replaces the pending history with user target', (tester) async {
    await mount(tester);
    final player = _Player();
    final controller = PlPlayerController.forTesting(player);
    final resume = PlaybackResume(history);
    final block = _BlockController(controller, resume, player);
    await open(controller, resume);
    block.segmentList.add(SegmentModel(
      uuid: 'test', segmentType: SegmentType.sponsor,
      segment: (10000, 20000), skipType: SkipType.skipManually,
    ));
    block.showSBDetail();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('跳过此片段'));
    await tester.pumpAndSettle();
    expect(resume.pendingTarget, const Duration(seconds: 20));
    expect(resume.hasUserTarget, isTrue);
    player.emit(history);
    expect(player.seeks, [const Duration(seconds: 20)]);
    player.emit(const Duration(seconds: 20));
    expect(resume.pendingTarget, isNull);
    await player.positions.close();
  });
}
