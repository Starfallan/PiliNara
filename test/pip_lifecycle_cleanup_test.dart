import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_playback.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat_detail.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/services/live_pip_overlay_service.dart';
import 'package:PiliPlus/services/pip_overlay_service.dart';
import 'package:PiliPlus/services/pip_transition_coordinator.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _FakePlayer extends Fake implements NativePlayer {
  @override
  final state = PlayerState();

  int pauseCount = 0;
  int disposeCount = 0;

  @override
  Future<void> pause({bool synchronized = true}) async {
    pauseCount++;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
  }

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    state.duration = const Duration(minutes: 10);
  }

  @override
  void setProperty(String property, String value) {}

  @override
  Future<void> seek(Duration position, {bool synchronized = true}) async {
    state.position = position;
  }

  @override
  late final stream = const PlayerStream(
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
    Stream.empty(),
  );
}

class _FakeDownloadLibraryService extends GetxService
    with Fake
    implements DownloadLibraryService {
  int? lastUpdatedCid;
  int? lastUpdatedProgressMs;
  int? clearedCid;

  @override
  Future<void> updateLastLocalPlayed({
    required BiliDownloadEntryInfo entry,
    required int progressMs,
    required DownloadVideoPlayContext playContext,
  }) async {
    lastUpdatedCid = entry.cid;
    lastUpdatedProgressMs = progressMs;
  }

  @override
  Future<void> clearLastLocalPlayedIfCid(int cid) async {
    clearedCid = cid;
  }
}

class _FastCancelRestoreRoute extends StatefulWidget {
  final Object sharedOwner;
  final VoidCallback onDisposed;

  const _FastCancelRestoreRoute({
    required this.sharedOwner,
    required this.onDisposed,
  });

  @override
  State<_FastCancelRestoreRoute> createState() =>
      _FastCancelRestoreRouteState();
}

class _FastCancelRestoreRouteState extends State<_FastCancelRestoreRoute> {
  late final PlPlayerController _pagePlayer;
  bool _pipRestoreInFlight = true;

  @override
  void initState() {
    super.initState();
    // 模拟 Push 小窗点击展开：原视频页仍在栈内，恢复页通过 getInstance() 补记 +1 计数
    _pagePlayer = PlPlayerController.getInstance();
  }

  @override
  void dispose() {
    if (_pipRestoreInFlight) {
      _pipRestoreInFlight = false;
      if (PipOverlayService.isCurrentOwner(widget.sharedOwner)) {
        PipOverlayService.stopPip(
          callOnClose: false,
          immediate: true,
          resetState: true,
        );
      }
    }
    _pagePlayer.dispose();
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _TestIntroController extends CommonIntroController {
  int onlineQueryCount = 0;
  int disposedCount = 0;

  @override
  bool get isShowOnlineTotal => true;

  @override
  (Object, int) get getFavRidType => (1, 2);

  @override
  int get copyright => 1;

  @override
  bool get hasEpisodes => false;

  @override
  StatDetail? getStat() => null;

  @override
  void queryVideoIntro() {}

  @override
  void actionLikeVideo() {}

  @override
  void actionShareVideo(BuildContext context) {}

  @override
  void actionTriple() {}

  @override
  void onChangeEpisode(BaseEpisodeItem episode) {}

  @override
  bool nextPlay({bool manual = false}) => false;

  @override
  bool prevPlay({bool manual = false}) => false;

  @override
  Future<void> queryOnlineTotal() async {
    if (isClosed) return;
    onlineQueryCount++;
  }

  @override
  void disposeIntroResources() {
    disposedCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PlPlayerController player;

  setUpAll(() async {
    tempDir = await Directory('.dart_tool').createTemp('pip-lifecycle-test-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await GStorage.setting.put(SettingBoxKey.enableOnlineTotal, true);
    await GStorage.setting.put(SettingBoxKey.showSeekPreview, false);
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: const {'code': 0, 'data': <String, Object>{}},
            ),
          ),
        ),
      );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (_) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    player = PlPlayerController.forTesting(_FakePlayer());
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          null,
        );
    Request.dio.close(force: true);
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  tearDown(() {
    if (PipOverlayService.isInPipMode) {
      PipOverlayService.stopPip(callOnClose: false, immediate: true);
    }
    PipOverlayService.transition.reset();
    if (LivePipOverlayService.isInPipMode) {
      LivePipOverlayService.stopLivePip(callOnClose: false, immediate: true);
    }
    LivePipOverlayService.transition.reset();
    if (Get.isRegistered<DownloadLibraryService>()) {
      Get.delete<DownloadLibraryService>(force: true);
    }
    while (PlPlayerController.instanceExists()) {
      PlPlayerController.instance!.dispose();
    }
  });

  Future<BuildContext> mountHost(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    return captured;
  }

  testWidgets(
    'Pop Shrink PiP closed via X cancels onlineTotal timer synchronously and disposes retired intro controller once',
    (tester) async {
      final context = await mountHost(tester);
      final intro = _TestIntroController()..startTimer();
      expect(intro.timer?.isActive, isTrue);
      expect(intro.onlineQueryCount, 1);

      // 模拟 Pop 收起进入应用内小窗：先停定时器并标保活，随后 GetX 注销原路由置 isClosed=true
      intro
        ..cancelTimer()
        ..isEnteringPip = true;
      expect(intro.timer, isNull);

      final ownerToken = Object();
      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: ownerToken,
        additionalControllers: {'intro': intro},
        fromPop: true,
      );
      await tester.pump();

      expect(PipOverlayService.isFromPop, isTrue);
      expect(PipOverlayService.isCurrentOwner(ownerToken), isTrue);
      expect(PipOverlayService.isCurrentOwner(Object()), isFalse);

      // 模拟 GetX 路由注销：isClosed 变为 true，但 onClose 因 isEnteringPip 跳过资源释放
      intro.onDelete();
      expect(intro.isClosed, isTrue);
      expect(intro.disposedCount, 0);

      // 点击小窗 X 关闭
      PipOverlayService.stopPip(callOnClose: true, immediate: true);
      expect(intro.isEnteringPip, isFalse);
      expect(intro.timer, isNull);
      expect(PipOverlayService.isFromPop, isFalse);
      expect(PipOverlayService.isCurrentOwner(ownerToken), isFalse);

      // 下一帧执行退休控制器清理，且重复调用保持幂等
      await tester.pump();
      expect(intro.disposedCount, 1);
      intro.disposeAfterPip();
      expect(intro.disposedCount, 1);

      // 已关闭后再次尝试启动定时器不会重新拉起轮询
      intro.startTimer();
      expect(intro.timer, isNull);
      expect(intro.onlineQueryCount, 1);
    },
  );

  testWidgets(
    'stopPip synchronously cancels stray onlineTotal timer on Pop Shrink preemption',
    (tester) async {
      final context = await mountHost(tester);
      final intro = _TestIntroController()
        ..startTimer()
        ..isEnteringPip = true;

      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        additionalControllers: {'intro': intro},
        fromPop: true,
      );
      await tester.pump();

      intro.onDelete();
      expect(intro.isClosed, isTrue);
      expect(intro.timer?.isActive, isTrue);

      // 打开新视频抢占小窗（shouldResetState == true）
      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        targetContextKey: 'different-video',
      );
      // 必须同步停止定时器，不等待 post-frame
      expect(intro.timer, isNull);
      expect(intro.isEnteringPip, isFalse);

      await tester.pump();
      expect(intro.disposedCount, 1);
    },
  );

  testWidgets(
    'Push Shrink PiP closed via X stops timer without disposing mounted controller resources',
    (tester) async {
      final context = await mountHost(tester);
      final intro = _TestIntroController()
        ..startTimer()
        ..isEnteringPip = true;

      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        additionalControllers: {'intro': intro},
        fromPop: false,
      );
      await tester.pump();

      expect(PipOverlayService.isFromPop, isFalse);
      expect(intro.isClosed, isFalse);

      PipOverlayService.stopPip(callOnClose: true, immediate: true);
      expect(intro.timer, isNull);
      expect(intro.isEnteringPip, isFalse);

      // 原页面仍在路由栈内（isClosed == false），不得释放其控制器资源
      await tester.pump();
      expect(intro.disposedCount, 0);

      // 最终原页面正常退出时，onClose 完整释放资源
      intro.onDelete();
      expect(intro.isClosed, isTrue);
      expect(intro.disposedCount, 1);
    },
  );

  testWidgets(
    'Pop Shrink restore reopens intro lifecycle, restarts timer, and disposes cleanly on later close',
    (tester) async {
      final context = await mountHost(tester);
      final intro = _TestIntroController()..startTimer();
      expect(intro.onlineQueryCount, 1);

      intro
        ..cancelTimer()
        ..isEnteringPip = true;

      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        additionalControllers: {'intro': intro},
        fromPop: true,
      );
      await tester.pump();

      // 路由 pop 注销
      intro.onDelete();
      expect(intro.isClosed, isTrue);
      expect(intro.disposedCount, 0);

      // 模拟点击展开恢复：消费 fromPop、重新激活生命周期、重启定时器
      expect(PipOverlayService.consumeFromPop(), isTrue);
      expect(PipOverlayService.consumeFromPop(), isFalse);

      intro
        ..isEnteringPip = false
        ..$reopenLifeCycle();
      expect(intro.isClosed, isFalse);

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        resetState: false,
      );
      intro.startTimer();
      expect(intro.timer?.isActive, isTrue);
      expect(intro.onlineQueryCount, 2);

      await tester.pump();
      expect(intro.disposedCount, 0);

      // 恢复后的页面正常退出，GetX 调 onDelete 能正常跑完 onClose
      intro.onDelete();
      expect(intro.isClosed, isTrue);
      expect(intro.timer, isNull);
      expect(intro.disposedCount, 1);
    },
  );

  testWidgets(
    'fast-canceling Push Shrink expand releases restore page refcount cleanly and adoptDetachedOwnerRef hands ref to PiP',
    (tester) async {
      final context = await mountHost(tester);
      // 模拟原视频页（Page 1）持有单例播放器第 1 份引用
      final page1Player = PlPlayerController.getInstance();
      expect(PlPlayerController.instanceExists(), isTrue);

      final sharedOwner = Object();
      PipOverlayService.startPip(
        context: context,
        plPlayerController: page1Player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: sharedOwner,
        fromPop: false,
      );
      await tester.pump();
      expect(PipOverlayService.isFromPop, isFalse);

      // 模拟点击小窗展开，进入归位相位（尚未完成 300ms 握手）
      expect(PipOverlayService.transition.beginRestore(), isTrue);
      expect(PipOverlayService.transition.phase, PipPhase.restoring);

      bool routeDisposed = false;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _FastCancelRestoreRoute(
            sharedOwner: sharedOwner,
            onDisposed: () => routeDisposed = true,
          ),
        ),
      );
      // 入场早期（远早于 300ms 握手完成）
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(PipOverlayService.isInPipMode, isTrue);

      // 立即返回取消展开：恢复页在握手完成前卸载
      Navigator.of(context).pop();
      await tester.pumpAndSettle();

      expect(routeDisposed, isTrue);
      expect(PipOverlayService.isInPipMode, isFalse);
      expect(PipOverlayService.transition.phase, PipPhase.hidden);
      // Page 2 已归还自己的 +1（2 -> 1），Page 1 仍健康持有单例
      expect(PlPlayerController.instanceExists(), isTrue);

      // Page 1 最终退出（1 -> 0）：单例必须彻底归零销毁，无计数泄漏
      page1Player.dispose();
      expect(PlPlayerController.instanceExists(), isFalse);

      // 验证 Push 小窗原页强行离栈（如 Get.offAll）时 adoptDetachedOwnerRef 将计数转交小窗
      final detachedPlayer = PlPlayerController.getInstance();
      final detachedOwner = Object();
      PipOverlayService.startPip(
        context: context,
        plPlayerController: detachedPlayer,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: detachedOwner,
        fromPop: false,
      );
      await tester.pump();
      expect(PipOverlayService.isFromPop, isFalse);
      PipOverlayService.adoptDetachedOwnerRef(detachedOwner);
      expect(PipOverlayService.isFromPop, isTrue);
      expect(PipOverlayService.consumeFromPop(), isTrue);
      PipOverlayService.stopPip(callOnClose: false, immediate: true);
      detachedPlayer.dispose();
      expect(PlPlayerController.instanceExists(), isFalse);
      await tester.pump();
    },
  );

  testWidgets(
    'preempting offline Pop Shrink PiP captures latest player position and persists local progress',
    (tester) async {
      final context = await mountHost(tester);
      final fakeLibrary = _FakeDownloadLibraryService();
      Get.put<DownloadLibraryService>(fakeLibrary);

      final fakeNative = _FakePlayer();
      final offlinePlayer = PlPlayerController.forTesting(fakeNative);
      final entry = BiliDownloadEntryInfo(
        isCompleted: true,
        totalBytes: 1000,
        downloadedBytes: 1000,
        title: 'Offline Test',
        typeTag: '80',
        cover: '',
        preferedVideoQuality: 80,
        guessedTotalBytes: 1000,
        totalTimeMilli: 600000,
        danmakuCount: 0,
        avid: 100,
        bvid: 'BV1offline',
        pageData: PageInfo(
          cid: 1001,
          page: 1,
          part: 'P1',
          hasAlias: false,
          tid: 0,
        ),
      );

      final videoCtr = VideoDetailController()
        ..args = <String, dynamic>{}
        ..bvid = 'BV1offline'
        ..aid = 100
        ..cid = 1001.obs
        ..heroTag = 'offline-pip-test'
        ..videoType = VideoType.ugc
        ..isFileSource = true
        ..entry = entry
        ..isVertical = false.obs
        ..playedTime = const Duration(seconds: 10)
        ..plPlayerController = offlinePlayer
        ..tabCtr = TabController(length: 1, vsync: const TestVSync());

      await offlinePlayer.setDataSource(
        FileSource(
          dir: tempDir.path,
          typeTag: '80',
          isMp4: true,
          hasDashAudio: false,
        ),
        bvid: 'BV1offline',
        cid: 1001,
        autoplay: false,
      );
      // 模拟在小窗中继续播放到了 75 秒（原页面 positionListener 已移除，playedTime 仍停在 10 秒）
      fakeNative.state.position = const Duration(seconds: 75);

      videoCtr.isEnteringPip = true;
      PipOverlayService.startPip(
        context: context,
        plPlayerController: offlinePlayer,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: videoCtr,
        fromPop: true,
      );
      await tester.pump();

      videoCtr.onDelete();
      expect(videoCtr.isClosed, isTrue);

      // 被新视频/直播/听视频抢占（callOnClose: false, releaseSavedOwner: true）
      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        targetContextKey: 'other-video',
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );

      expect(videoCtr.playedTime, const Duration(seconds: 75));
      expect(GStorage.watchProgress.get('1001'), 75000);
      expect(fakeLibrary.lastUpdatedCid, 1001);
      expect(fakeLibrary.lastUpdatedProgressMs, 75000);

      await tester.pump();
    },
  );

  testWidgets(
    'delayed video PiP release does not pause a newly started live stream while immediate release pauses same source',
    (tester) async {
      final context = await mountHost(tester);
      final fakeNative = _FakePlayer();
      final sharedPlayer = PlPlayerController.forTesting(fakeNative);

      final videoCtr = VideoDetailController()
        ..args = <String, dynamic>{}
        ..bvid = 'BV1race'
        ..aid = 200
        ..cid = 2002.obs
        ..heroTag = 'race-pip-test'
        ..videoType = VideoType.ugc
        ..isFileSource = false
        ..isVertical = false.obs
        ..plPlayerController = sharedPlayer
        ..tabCtr = TabController(length: 2, vsync: const TestVSync());

      await sharedPlayer.setDataSource(
        NetworkSource(videoSource: 'test://video', audioSource: null),
        bvid: 'BV1race',
        cid: 2002,
        autoplay: false,
      );

      // 场景 1：若走延迟清理（immediate: false），300ms 内直播已接管同一单例，不得误暂停直播
      PipOverlayService.startPip(
        context: context,
        plPlayerController: sharedPlayer,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: videoCtr,
        fromPop: false,
      );
      await tester.pump();

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: false,
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );
      // 模拟直播页在延迟清理触发前已接管单例
      sharedPlayer.isLive = true;

      await tester.pump(const Duration(milliseconds: 350));
      expect(fakeNative.pauseCount, 0);

      // 场景 2：immediate: true 在同源仍归旧视频时同步暂停旧视频
      sharedPlayer.isLive = false;
      PipOverlayService.startPip(
        context: context,
        plPlayerController: sharedPlayer,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        controller: videoCtr,
        fromPop: false,
      );
      await tester.pump();

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );
      expect(fakeNative.pauseCount, 1);

      videoCtr.onDelete();
    },
  );

  test(
    'onNeedsPlayerInit survives Pop Shrink, rebinds cleanly, and never lets a non-owner onClose clobber the active owner',
    () {
      final sharedPlayer = PlPlayerController.forTesting(_FakePlayer());

      VideoDetailController makeController(String tag, int cid) =>
          VideoDetailController()
            ..args = <String, dynamic>{}
            ..bvid = 'BV1$tag'
            ..aid = cid
            ..cid = cid.obs
            ..heroTag = tag
            ..videoType = VideoType.ugc
            ..isFileSource = false
            ..isVertical = false.obs
            ..plPlayerController = sharedPlayer
            ..tabCtr = TabController(length: 2, vsync: const TestVSync());

      final ctrlA = makeController('video-a', 3001)..bindNeedsPlayerInit();
      final callbackA = sharedPlayer.onNeedsPlayerInit;
      expect(callbackA, isNotNull);

      // 1. Pop 收起注销：isEnteringPip == true 时不得清掉 onNeedsPlayerInit
      ctrlA
        ..isEnteringPip = true
        ..onDelete();
      expect(ctrlA.isClosed, isTrue);
      expect(sharedPlayer.onNeedsPlayerInit, same(callbackA));

      // 2. 从小窗展开恢复：reopen 并重绑
      ctrlA
        ..isEnteringPip = false
        ..$reopenLifeCycle()
        ..bindNeedsPlayerInit();
      expect(sharedPlayer.onNeedsPlayerInit, same(callbackA));

      // 3. 压入新视频 B 覆盖回调，随后返回视频 A（didPopNext 重绑 A），最后 B 的延迟 onClose 不得清掉 A
      final ctrlB = makeController('video-b', 3002)..bindNeedsPlayerInit();
      expect(sharedPlayer.onNeedsPlayerInit, isNot(same(callbackA)));

      ctrlA.bindNeedsPlayerInit();
      expect(sharedPlayer.onNeedsPlayerInit, same(callbackA));

      ctrlB.onDelete();
      expect(sharedPlayer.onNeedsPlayerInit, same(callbackA));

      // 4. 非当前 owner 的 disposeAfterPip 也不得清掉当前 owner
      makeController('video-c', 3003)
        ..isEnteringPip = true
        ..onDelete()
        ..disposeAfterPip();
      expect(sharedPlayer.onNeedsPlayerInit, same(callbackA));

      // 5. 当前 owner 正常关闭时清理回调，避免单例强引用已销毁 controller
      ctrlA.onDelete();
      expect(sharedPlayer.onNeedsPlayerInit, isNull);
    },
  );

  testWidgets(
    'PipTransitionCoordinator.reset invokes pending onCompleted when restore is interrupted before animation finishes',
    (tester) async {
      final coordinator = PipTransitionCoordinator();
      int completedCount = 0;

      coordinator
        ..beginEnter(sourceRect: const Rect.fromLTWH(0, 0, 300, 170))
        ..markEnterDone();
      expect(coordinator.beginRestore(), isTrue);

      coordinator.attachRestorePage(
        targetRect: const Rect.fromLTWH(0, 0, 300, 170),
        onCompleted: () => completedCount++,
      );
      // 动画尚未完成，此时被外部抢占调用 reset()
      expect(completedCount, 0);
      coordinator.reset();

      expect(coordinator.phase, PipPhase.hidden);
      expect(completedCount, 1);

      // 再次 reset 不得重复回调
      coordinator.reset();
      expect(completedCount, 1);
    },
  );

  testWidgets(
    'delayed dispose of old PipWidget does not clear callbacks of a newly started PiP session',
    (tester) async {
      final context = await mountHost(tester);
      int newTapCount = 0;
      int newCloseCount = 0;

      // 启动旧小窗并以 immediate: false 停止（overlay 300ms 后才移除并 dispose）
      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      await tester.pump();

      PipOverlayService.stopPip(callOnClose: false, immediate: false);

      // 在旧小窗 300ms 延迟移除前，新小窗立刻启动
      PipOverlayService.startPip(
        context: context,
        plPlayerController: player,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        onClose: () => newCloseCount++,
        onTapToReturn: () => newTapCount++,
      );
      await tester.pump();

      // 等待旧小窗的 300ms 延迟移除并触发旧 _PipWidgetState.dispose()
      await tester.pump(const Duration(milliseconds: 350));

      // 新小窗的 onTapToReturn 回调仍完好，未被旧小窗 dispose 清空
      expect(PipOverlayService.isInPipMode, isTrue);
      PipOverlayService.onTapToReturn();
      expect(newTapCount, 1);
      expect(newCloseCount, 0);

      PipOverlayService.stopPip(callOnClose: false, immediate: true);
      await tester.pump();
    },
  );

  test(
    'expectStaleRouteDelete absorbs delayed old-route delete on fast Pop Shrink restore while preserving final close',
    () {
      final sharedPlayer = PlPlayerController.forTesting(_FakePlayer());
      const tag = 'fast-restore-tag';
      final prevArgs = Get.routing.args;
      Get.routing.args = <String, dynamic>{
        'videoType': VideoType.ugc,
        'bvid': 'BV1fast',
        'aid': 400,
        'cid': 4001,
        'heroTag': tag,
        'cover': '',
        'isVertical': false,
      };
      addTearDown(() => Get.routing.args = prevArgs);

      final videoCtr = VideoDetailController()
        ..plPlayerController = sharedPlayer;
      final introCtr = _TestIntroController();

      Get
        ..put<VideoDetailController>(videoCtr, tag: tag)
        ..put<_TestIntroController>(introCtr, tag: tag);

      // 1. Pop 收起后 300ms 内闪电展开：旧注册项尚未被 Route1 删除，
      // 通过 markAsDirty + expectStaleRouteDelete + Get.put 绑定新路由
      videoCtr
        ..isEnteringPip = false
        ..expectStaleRouteDelete();
      GetInstance().markAsDirty<VideoDetailController>(tag: tag);
      videoCtr.$reopenLifeCycle();
      Get.put<VideoDetailController>(videoCtr, tag: tag);

      introCtr
        ..isEnteringPip = false
        ..expectStaleRouteDelete();
      GetInstance().markAsDirty<_TestIntroController>(tag: tag);
      introCtr.$reopenLifeCycle();
      Get.put<_TestIntroController>(introCtr, tag: tag);

      // 2. 模拟 Route1 退场动画结束触发延迟 delete：必须被精准吸收，
      // 不关闭活跃 controller，且仍保留在 Get 注册表中
      GetInstance().delete<VideoDetailController>(tag: tag);
      GetInstance().delete<_TestIntroController>(tag: tag);

      expect(videoCtr.isClosed, isFalse);
      expect(introCtr.isClosed, isFalse);
      expect(introCtr.disposedCount, 0);
      expect(Get.isRegistered<VideoDetailController>(tag: tag), isTrue);
      expect(Get.isRegistered<_TestIntroController>(tag: tag), isTrue);

      // 3. 模拟 Route2 最终正常退出触发 delete：彻底关闭并释放资源
      GetInstance().delete<VideoDetailController>(tag: tag);
      GetInstance().delete<_TestIntroController>(tag: tag);

      expect(videoCtr.isClosed, isTrue);
      expect(introCtr.isClosed, isTrue);
      expect(introCtr.disposedCount, 1);
      expect(Get.isRegistered<VideoDetailController>(tag: tag), isFalse);
      expect(Get.isRegistered<_TestIntroController>(tag: tag), isFalse);
    },
  );

  testWidgets(
    'preempting Pop Shrink PiP pauses audio even when _playerCount > 1 causes dispose to only decrement refcount',
    (tester) async {
      final context = await mountHost(tester);
      final fakeMultiRef = _FakePlayer();
      // 模拟另一驻栈播放页仍持有 +1 引用（_playerCount == 2，如 Push->展开->Pop 或历史泄漏场景）
      final multiRefPlayer = PlPlayerController.forTesting(
        fakeMultiRef,
        playerCount: 2,
      );
      await multiRefPlayer.setDataSource(
        NetworkSource(
          videoSource: 'https://test.invalid/a.mp4',
          audioSource: null,
        ),
        bvid: 'BV1multi',
        cid: 5001,
        autoplay: false,
      );

      final controller = VideoDetailController()
        ..args = <String, dynamic>{}
        ..bvid = 'BV1multi'
        ..aid = 500
        ..cid = 5001.obs
        ..heroTag = 'multi-ref-video'
        ..videoType = VideoType.ugc
        ..isFileSource = false
        ..isVertical = false.obs
        ..plPlayerController = multiRefPlayer
        ..tabCtr = TabController(length: 2, vsync: const TestVSync());

      // 1. Pop 收起 + _playerCount == 2 时被非自动播放视频 B 抢占：
      // dispose() 仅将计数从 2 扣到 1 不销毁底层播放器，必须显式 pause() 避免后台继续发声
      PipOverlayService.startPip(
        context: context,
        plPlayerController: multiRefPlayer,
        controller: controller,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        fromPop: true,
      );
      await tester.pump();

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        targetContextKey: 'other-video-b',
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );
      await tester.pump();

      expect(fakeMultiRef.disposeCount, 0);
      expect(fakeMultiRef.pauseCount, 1);

      // 2. Push 收起但播放器处于 loading 状态（dataStatus != loaded）：
      // 同步抢占（immediate: true, disposeSavedOwnerPlayer: false）仍必须暂停旧视频
      multiRefPlayer.dataStatus.value = DataStatus.loading;
      PipOverlayService.startPip(
        context: context,
        plPlayerController: multiRefPlayer,
        controller: controller,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        fromPop: false,
      );
      await tester.pump();

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        targetContextKey: 'other-video-c',
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );
      await tester.pump();

      expect(fakeMultiRef.pauseCount, 2);
      expect(fakeMultiRef.disposeCount, 0);

      // 3. 计数已回落至 1 后再次 Pop 收起并被抢占：销毁底层播放器且不在已销毁实例上多调 pause
      multiRefPlayer.dataStatus.value = DataStatus.loaded;
      PipOverlayService.startPip(
        context: context,
        plPlayerController: multiRefPlayer,
        controller: controller,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        fromPop: true,
      );
      await tester.pump();

      PipOverlayService.stopPip(
        callOnClose: false,
        immediate: true,
        targetContextKey: 'other-video-d',
        releaseSavedOwner: true,
        disposeSavedOwnerPlayer: PipOverlayService.isFromPop,
      );
      await tester.pump();

      expect(fakeMultiRef.disposeCount, 1);
      expect(fakeMultiRef.pauseCount, 2);
      controller.disposeAfterPip();
    },
  );

  testWidgets(
    'LivePipOverlayService tracks fromPop and releases refcount cleanly on preemption',
    (tester) async {
      final context = await mountHost(tester);
      final livePlayer = PlPlayerController.getInstance(isLive: true);
      final ownerToken = Object();

      LivePipOverlayService.startLivePip(
        context: context,
        heroTag: 'live-pop-tag',
        roomId: 12345,
        plPlayerController: livePlayer,
        controller: ownerToken,
        fromPop: true,
      );
      await tester.pump();

      expect(LivePipOverlayService.isInPipMode, isTrue);
      expect(LivePipOverlayService.isFromPop, isTrue);
      expect(LivePipOverlayService.isCurrentOwner(ownerToken), isTrue);

      // 模拟 VideoDetailPageV 抢占 Pop 收起直播小窗：消费 fromPop 并释放 +1 引用计数
      final liveFromPop = LivePipOverlayService.consumeFromPop();
      expect(liveFromPop, isTrue);
      expect(LivePipOverlayService.isFromPop, isFalse);

      LivePipOverlayService.stopLivePip(callOnClose: false, immediate: true);
      livePlayer.dispose();
      await tester.pump();

      // 单例引用计数归零，不会残留泄漏污染后续视频小窗
      expect(PlPlayerController.instanceExists(), isFalse);
      expect(LivePipOverlayService.isInPipMode, isFalse);
    },
  );

  testWidgets(
    'onCloseAll resets fullscreen, stops active video PiP, pops to root, and keeps danmakuMaskPath safe during unmount',
    (tester) async {
      final context = await mountHost(tester);
      final fakePlayer = _FakePlayer();
      final closePlayer = PlPlayerController.forTesting(fakePlayer);
      closePlayer.isFullScreen.value = true;

      var danmakuListenerRemoved = false;
      void onMaskChanged() {}
      closePlayer.danmakuMaskPath.addListener(onMaskChanged);
      closePlayer.danmakuMaskPath.value = Path()
        ..addRect(const Rect.fromLTWH(0, 0, 10, 10));

      final ownerToken = Object();
      PipOverlayService.startPip(
        context: context,
        plPlayerController: closePlayer,
        controller: ownerToken,
        videoPlayerBuilder: (_, _, _) => const SizedBox.shrink(),
        fromPop: true,
      );
      await tester.pump();
      expect(PipOverlayService.isInPipMode, isTrue);

      Get.to<void>(
        () => _DanmakuMaskCleanupRoute(
          player: closePlayer,
          listener: onMaskChanged,
          onDisposed: () => danmakuListenerRemoved = true,
        ),
      );
      await tester.pumpAndSettle();

      closePlayer.onCloseAll();
      await tester.pumpAndSettle();

      expect(closePlayer.isCloseAll, isTrue);
      expect(closePlayer.isFullScreen.value, isFalse);
      expect(closePlayer.danmakuMaskPath.value, isNull);
      expect(PipOverlayService.isInPipMode, isFalse);
      expect(PlPlayerController.instanceExists(), isFalse);
      expect(fakePlayer.disposeCount, 1);
      expect(danmakuListenerRemoved, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'onCloseAll stops active LivePipOverlayService overlay and disposes singleton',
    (tester) async {
      final context = await mountHost(tester);
      final livePlayer = PlPlayerController.getInstance(isLive: true);
      final ownerToken = Object();

      LivePipOverlayService.startLivePip(
        context: context,
        heroTag: 'live-close-all-tag',
        roomId: 67890,
        plPlayerController: livePlayer,
        controller: ownerToken,
        fromPop: true,
      );
      await tester.pump();
      expect(LivePipOverlayService.isInPipMode, isTrue);

      livePlayer.onCloseAll();
      await tester.pump();

      expect(livePlayer.isCloseAll, isTrue);
      expect(LivePipOverlayService.isInPipMode, isFalse);
      expect(PlPlayerController.instanceExists(), isFalse);
    },
  );
}

class _DanmakuMaskCleanupRoute extends StatefulWidget {
  final PlPlayerController player;
  final VoidCallback listener;
  final VoidCallback onDisposed;

  const _DanmakuMaskCleanupRoute({
    required this.player,
    required this.listener,
    required this.onDisposed,
  });

  @override
  State<_DanmakuMaskCleanupRoute> createState() =>
      _DanmakuMaskCleanupRouteState();
}

class _DanmakuMaskCleanupRouteState extends State<_DanmakuMaskCleanupRoute> {
  @override
  void dispose() {
    widget.player.danmakuMaskPath.removeListener(widget.listener);
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}
