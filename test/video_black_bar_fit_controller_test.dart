import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/common/widgets/sliver/video_header.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/models/black_bar_geometry.dart';
import 'package:PiliPlus/pages/video/widgets/pane_resizer.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart' hide VideoController;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory('.dart_tool').createTemp('video-black-bar-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: const {
                  'code': 0,
                  'data': {'b_3': 'test', 'b_4': 'test'},
                },
              ),
            );
          },
        ),
      );
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    PlPlayerController.adaptiveHorizontalBlackBar.value = false;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  late PlPlayerController plCtr;
  late List<VideoDetailController> createdControllers;
  late List<String> createdTags;
  var tagSeq = 0;

  setUp(() {
    Accounts.accountMode[AccountType.video.index] = _FakeVideoAccount();
    PlPlayerController.adaptiveHorizontalBlackBar.value = false;
    plCtr = PlPlayerController.forTesting(_FakeNativePlayer());
    plCtr.videoFit.value = VideoFitType.contain;
    plCtr.isFullScreen.value = false;
    plCtr.width = null;
    plCtr.height = null;
    createdControllers = [];
    createdTags = [];
  });

  tearDown(() {
    PlPlayerController.adaptiveHorizontalBlackBar.value = false;
    for (final ctr in createdControllers) {
      ctr.animController?.dispose();
    }
    Get.reset();
    createdTags.clear();
  });

  VideoDetailController createVideoController({
    required double firstW,
    required double firstH,
  }) {
    final tag = 'blackBarTest_${tagSeq++}';
    createdTags.add(tag);
    Get.put<UgcIntroController>(_TestUgcIntroController(), tag: tag);
    final ctr = VideoDetailController()
      ..plPlayerController = plCtr
      ..bvid = 'BV1blackbar'
      ..aid = 1
      ..cid = 1001.obs
      ..heroTag = tag
      ..videoType = VideoType.ugc
      ..isFileSource = false
      ..isPlayAll = false
      ..isVertical = false.obs
      ..firstVideo = VideoItem(
        id: 80,
        width: firstW.round(),
        height: firstH.round(),
        quality: VideoQuality.fromCode(80),
      );
    createdControllers.add(ctr);
    return ctr;
  }

  group('mobile fit height state and transitions', () {
    Future<void> mountMobileHeader(
      WidgetTester tester,
      VideoDetailController ctr,
      double width,
    ) async {
      final baseH = width / (16 / 9);
      ctr.updateViewportMetrics(
        containerWidth: width,
        minHeight: baseH,
        maxHeight: 548.6,
        isPortraitScreen: true,
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: ExtendedNestedScrollView(
              pinnedHeaderSliverHeightBuilder: (_) {
                final pinnedHeight = ctr.isExpanding || ctr.isCollapsing
                    ? ctr.animHeight
                    : plCtr.playerStatus.isPlaying
                    ? ctr.minVideoHeight
                    : kToolbarHeight;
                if (ctr.isExpanding &&
                    ctr.animationController.value == 1) {
                  ctr.isExpanding = false;
                } else if (ctr.isCollapsing &&
                    ctr.animationController.value == 1) {
                  ctr.isCollapsing = false;
                }
                return pinnedHeight;
              },
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                Obx(() {
                  final h = ctr.isExpanding || ctr.isCollapsing
                      ? ctr.animHeight
                      : ctr.videoHeight;
                  return VideoHeader(
                    minExtent: kToolbarHeight,
                    maxExtent: h,
                    minVideoHeight: ctr.minVideoHeight,
                    onScrollRatioChanged: (_) {},
                    child: SizedBox(
                      key: const ValueKey('testVideoHeader'),
                      width: width,
                      height: h,
                    ),
                  );
                }),
              ],
              body: ListView(
                controller: ctr.scrollCtr,
                children: const [SizedBox(height: 2000)],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    double measuredHeaderHeight(WidgetTester tester) =>
        tester.getSize(find.byKey(const ValueKey('testVideoHeader'))).height;

    testWidgets('switch on/off and videoFit changes update header height', (
      tester,
    ) async {
      const width = 390.0;
      final baseH = width / (16 / 9);
      final fitH = width / 2.2;
      final ctr = createVideoController(firstW: 2200, firstH: 1000);

      await mountMobileHeader(tester, ctr, width);
      expect(measuredHeaderHeight(tester), closeTo(baseH, 0.01));

      PlPlayerController.adaptiveHorizontalBlackBar.value = true;
      ctr.syncVideoHeightAfterRatioChange();
      await tester.pumpAndSettle();
      expect(measuredHeaderHeight(tester), closeTo(fitH, 0.01));
      expect(ctr.minVideoHeight, closeTo(fitH, 0.01));

      plCtr.videoFit.value = VideoFitType.cover;
      ctr.syncVideoHeightAfterRatioChange();
      await tester.pump();
      expect(measuredHeaderHeight(tester), closeTo(baseH, 0.01));

      plCtr.videoFit.value = VideoFitType.contain;
      ctr.syncVideoHeightAfterRatioChange();
      await tester.pumpAndSettle();
      expect(measuredHeaderHeight(tester), closeTo(fitH, 0.01));

      PlPlayerController.adaptiveHorizontalBlackBar.value = false;
      ctr.syncVideoHeightAfterRatioChange();
      await tester.pump();
      expect(measuredHeaderHeight(tester), closeTo(baseH, 0.01));
      expect(ctr.minVideoHeight, closeTo(baseH, 0.01));
    });

    testWidgets(
      'ratio change between 2.2:1 and 4:3 animates smoothly without jumping to maxVideoHeight',
      (tester) async {
        const width = 390.0;
        final h22 = width / 2.2;
        final h43 = width / (4 / 3);
        final ctr = createVideoController(firstW: 2200, firstH: 1000);
        PlPlayerController.adaptiveHorizontalBlackBar.value = true;

        await mountMobileHeader(tester, ctr, width);
        expect(ctr.videoHeight, closeTo(h22, 0.01));

        ctr.firstVideo = VideoItem(
          id: 80,
          width: 1440,
          height: 1080,
          quality: VideoQuality.fromCode(80),
        );
        ctr.syncVideoHeightAfterRatioChange();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final midGrow = measuredHeaderHeight(tester);
        expect(midGrow, greaterThan(h22));
        expect(midGrow, lessThan(h43));
        await tester.pumpAndSettle();
        expect(measuredHeaderHeight(tester), closeTo(h43, 0.01));

        ctr.firstVideo = VideoItem(
          id: 80,
          width: 2200,
          height: 1000,
          quality: VideoQuality.fromCode(80),
        );
        ctr.syncVideoHeightAfterRatioChange();
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          final midShrink = measuredHeaderHeight(tester);
          expect(midShrink, lessThan(h43));
          expect(midShrink, greaterThan(h22 - 0.01));
          expect(midShrink, lessThan(ctr.maxVideoHeight));
        }
        await tester.pumpAndSettle();
        expect(measuredHeaderHeight(tester), closeTo(h22, 0.01));
      },
    );

    testWidgets(
      'baseline non-fit restores auto-expand when switching part while scrolled',
      (tester) async {
        const width = 390.0;
        final baseH = width / (16 / 9);
        final ctr = createVideoController(firstW: 1920, firstH: 1080);
        await mountMobileHeader(tester, ctr, width);
        expect(ctr.isVertical.value, isFalse);

        await tester.pump();
        ctr.scrollCtr.jumpTo(80);
        await tester.pump();
        expect(ctr.scrollCtr.offset, greaterThan(0));
        expect(ctr.isExpanding, isFalse);

        ctr.firstVideo = VideoItem(
          id: 80,
          width: 1920,
          height: 1080,
          quality: VideoQuality.fromCode(80),
        );
        ctr.syncVideoHeightAfterRatioChange();
        expect(ctr.isExpanding, isTrue);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 100));
        final midHeight = measuredHeaderHeight(tester);
        expect(midHeight, greaterThan(100));
        expect(midHeight, lessThanOrEqualTo(baseH));
        await tester.pump(const Duration(milliseconds: 300));
        expect(ctr.animationController.value, 1.0);
        expect(ctr.videoHeight, closeTo(baseH, 0.01));
        expect(measuredHeaderHeight(tester), closeTo(baseH, 0.01));
      },
    );

    testWidgets(
      'late UGC pages dimension updates cover fit height without player init',
      (tester) async {
        const width = 390.0;
        final baseH = width / (16 / 9);
        final ctr = createVideoController(firstW: 1, firstH: 1);
        PlPlayerController.adaptiveHorizontalBlackBar.value = true;
        ctr.autoPlay = false;

        await mountMobileHeader(tester, ctr, width);
        expect(ctr.videoAspectRatio.value, isNull);
        expect(measuredHeaderHeight(tester), closeTo(baseH, 0.01));

        ctr.ugcIntroCtr.videoDetail.value = VideoDetailData.fromJson({
          'bvid': 'BV1blackbar',
          'cid': 1001,
          'pages': [
            {
              'cid': 1001,
              'page': 1,
              'part': 'p1',
              'dimension': {'width': 1920, 'height': 1440, 'rotate': 0},
            },
          ],
        });
        await tester.pumpAndSettle();

        expect(ctr.videoAspectRatio.value, closeTo(4 / 3, 1e-6));
        expect(measuredHeaderHeight(tester), closeTo(width / (4 / 3), 0.01));
        expect(ctr.minVideoHeight, closeTo(width / (4 / 3), 0.01));
      },
    );

    testWidgets(
      'manual rotation keeps landscape source isVertical false and restores height',
      (tester) async {
        const width = 390.0;
        final baseH = width / (16 / 9);
        final ctr = createVideoController(firstW: 1920, firstH: 870);
        PlPlayerController.adaptiveHorizontalBlackBar.value = true;
        ctr.updateViewportMetrics(
          containerWidth: width,
          minHeight: baseH,
          maxHeight: 548.6,
          isPortraitScreen: true,
        );
        ctr.ugcIntroCtr.videoDetail.value = VideoDetailData.fromJson({
          'bvid': 'BV1blackbar',
          'cid': 1001,
          'pages': [
            {
              'cid': 1001,
              'page': 1,
              'part': 'p1',
              'dimension': {'width': 1920, 'height': 870, 'rotate': 0},
            },
          ],
        });
        await tester.pumpAndSettle();
        expect(ctr.isVertical.value, isFalse);

        for (final angle in [90, 270, 180, 0]) {
          ctr.rotateDegrees.value = angle;
          plCtr.width = angle % 180 == 0 ? 1920 : 870;
          plCtr.height = angle % 180 == 0 ? 870 : 1920;
          ctr.syncVideoHeightAfterRatioChange();
          await tester.pumpAndSettle();
          expect(
            ctr.isVertical.value,
            isFalse,
            reason: 'manual rotation $angle must not mark source vertical',
          );
          if (angle % 180 != 0) {
            expect(ctr.videoHeight, closeTo(baseH, 0.01));
          } else {
            expect(
              ctr.videoHeight,
              closeTo(width / (1920 / 870), 0.01),
            );
          }
        }
      },
    );
  });

  group('landscape pane fit layout integration', () {
    test('resolveLandscapeFit keeps W0 independent from fitRatio clamping', () {
      final savedRatio = 1000 / 1440;
      final base = VideoBlackBarGeometry.resolveLandscapeFit(
        totalWidth: 1440,
        totalHeight: 600,
        automaticWidth: 900,
        savedRatio: savedRatio,
        overrideRatio: null,
        fitRatio: null,
        hasIntro: true,
      );
      final narrow = VideoBlackBarGeometry.resolveLandscapeFit(
        totalWidth: 1440,
        totalHeight: 600,
        automaticWidth: 900,
        savedRatio: savedRatio,
        overrideRatio: null,
        fitRatio: 4 / 3,
        hasIntro: true,
      );

      expect(base.leftColumnWidth, closeTo(960, 1e-6));
      expect(base.videoHeight, closeTo(540, 1e-6));
      expect(narrow.videoHeight, closeTo(540, 1e-6));
      expect(narrow.leftColumnWidth, closeTo(720, 1e-6));
      expect(narrow.rightWidth, closeTo(720, 1e-6));
    });

    testWidgets(
      'VideoPaneResizer keeps base width and interpolates fit sizes smoothly',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late StateSetter setHostState;
        double? fitRatio;
        const savedRatio = 1000.0 / 1440.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: TargetPlatform.windows),
            home: Scaffold(
              body: SizedBox(
                width: 1440,
                height: 900,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return VideoPaneResizer(
                      enabled: true,
                      automaticWidth: 900,
                      hasIntro: true,
                      readRatio: () => savedRatio,
                      saveRatio: (_) async {},
                      readShowDragHandle: () => false,
                      saveShowDragHandle: (_) async {},
                      onSaveError: () {},
                      fitRatio: fitRatio,
                      builder: (paneWidth, size, _) {
                        final layout =
                            VideoBlackBarGeometry.resolveLandscapeFit(
                              totalWidth: size.width,
                              totalHeight: size.height,
                              automaticWidth: 900,
                              savedRatio: savedRatio,
                              overrideRatio: null,
                              fitRatio: fitRatio,
                              hasIntro: true,
                            );
                        return TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: layout.videoHeight),
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          builder: (context, h, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                key: const ValueKey('paneVideoBox'),
                                width: paneWidth,
                                height: h,
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        setHostState(() => fitRatio = 4 / 3);
        await tester.pumpAndSettle();
        var size = tester.getSize(
          find.byKey(const ValueKey('paneVideoBox')),
        );
        expect(size.width, closeTo(750, 0.5));
        expect(size.height, closeTo(562.5, 0.1));

        setHostState(() => fitRatio = 2.2);
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          size = tester.getSize(
            find.byKey(const ValueKey('paneVideoBox')),
          );
          expect(size.width, inExclusiveRange(749.0, 1001.0));
          expect(size.height, inExclusiveRange(1000 / 2.2 - 0.5, 562.6));
        }
        await tester.pumpAndSettle();
        size = tester.getSize(find.byKey(const ValueKey('paneVideoBox')));
        expect(size.width, closeTo(1000, 0.5));
        expect(size.height, closeTo(1000 / 2.2, 0.1));
      },
    );
  });
}

class _FakeVideoAccount extends Fake implements LoginAccount {
  @override
  int get mid => 1;
  @override
  bool get isLogin => true;
}

class _TestUgcIntroController extends UgcIntroController {
  @override
  void onInit() {}
}

class _FakeNativePlayer extends Fake implements NativePlayer {
  @override
  final state = PlayerState();
  @override
  late final stream = PlayerStream(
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
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
  );
}

