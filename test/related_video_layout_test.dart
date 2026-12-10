import 'dart:io';

import 'package:PiliPlus/common/skeleton/video_card_h.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/video/related/view.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

HotVideoItemModel _makeVideoItem({
  String title = '【测试】这是一段足够长的两行标题用来验证大字号下封面与文字底边对齐情况',
  String ownerName = '测试UP主名称',
  int view = 21000,
  int danmaku = 15,
}) {
  return HotVideoItemModel.fromJson({
    'aid': 1001,
    'cid': 2002,
    'bvid': 'BV1test00001',
    'pic': '',
    'title': title,
    'pubdate': DateTime.now()
            .subtract(const Duration(hours: 3))
            .millisecondsSinceEpoch ~/
        1000,
    'duration': 357,
    'owner': {
      'mid': 42,
      'name': ownerName,
      'face': '',
    },
    'stat': {
      'view': view,
      'danmaku': danmaku,
    },
  });
}

void main() {
  setUpAll(() async {
    final hiveDir = await Directory('.dart_tool')
        .createTemp('related-video-layout-test-');
    try {
      Hive.init(hiveDir.path);
      GStorage.setting = await Hive.openBox('setting');
      GStorage.video = await Hive.openBox('video');
      GStorage.localCache = await Hive.openBox('localCache');
      // 提前初始化依赖 Pref 的静态/单例字段，避免测试结束阶段跨绑定关闭 Hive 卡住。
      NetworkImgLayer.reduceLuxColor = null;
      GlobalData();
      await Hive.close();
    } finally {
      if (hiveDir.existsSync()) {
        await hiveDir.delete(recursive: true);
      }
    }
  });

  test('calcRelatedVideoColumns preserves thresholds and protects tall covers', () {
    // 默认字号：600dp 进入双栏
    expect(
      calcRelatedVideoColumns(
        width: 0,
        smallCardWidth: 240,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      1,
    );
    expect(
      calcRelatedVideoColumns(
        width: 599,
        smallCardWidth: 240,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      1,
    );
    expect(
      calcRelatedVideoColumns(
        width: 600,
        smallCardWidth: 240,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      2,
    );
    expect(
      calcRelatedVideoColumns(
        width: 601,
        smallCardWidth: 240,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      2,
    );

    // 1.5x 正常字体：维持 900dp 双栏门槛
    expect(
      calcRelatedVideoColumns(
        width: 899,
        smallCardWidth: 240,
        textScale: 1.5,
        mainAxisExtent: 123,
      ),
      1,
    );
    expect(
      calcRelatedVideoColumns(
        width: 900,
        smallCardWidth: 240,
        textScale: 1.5,
        mainAxisExtent: 123,
      ),
      2,
    );

    // 三列门槛与自定义列宽偏好
    expect(
      calcRelatedVideoColumns(
        width: 961,
        smallCardWidth: 240,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      3,
    );
    expect(
      calcRelatedVideoColumns(
        width: 750,
        smallCardWidth: 400,
        textScale: 1.0,
        mainAxisExtent: 110,
      ),
      1,
    );

    // 异常高字体把封面拉大时，同步抬高单卡最小宽度以防封面挤干文字区
    // coverWidth = (190 - 10) * 1.6 = 288, minCardWidth = 288 + 34 + 106 * 1.5 = 481 -> 双栏需 >= 962
    expect(
      calcRelatedVideoColumns(
        width: 960,
        smallCardWidth: 240,
        textScale: 1.5,
        mainAxisExtent: 190,
      ),
      1,
    );
    expect(
      calcRelatedVideoColumns(
        width: 962,
        smallCardWidth: 240,
        textScale: 1.5,
        mainAxisExtent: 190,
      ),
      2,
    );
  });

  testWidgets('adaptive VideoCardH aligns cover and metadata across text scales', (
    tester,
  ) async {
    final item = _makeVideoItem();
    final measuredExtents = <double, double>{};

    for (final scale in [0.85, 1.0, 1.2, 1.4, 1.6, 2.0]) {
      final widths = scale <= 1.6 ? [280.0, 420.0, 600.0] : [360.0, 420.0, 600.0];
      for (final cardWidth in widths) {
        late double extent;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  extent = measureRelatedVideoMainAxisExtent(context);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: cardWidth,
                      height: extent,
                      child: VideoCardH(
                        videoItem: item,
                        adaptive: true,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        expect(
          tester.takeException(),
          isNull,
          reason: 'scale=$scale width=$cardWidth should not overflow',
        );

        measuredExtents[scale] = extent;

        final coverFinder = find.byType(AspectRatio);
        expect(coverFinder, findsOneWidget);
        final coverRect = tester.getRect(coverFinder);
        expect(
          coverRect.height,
          closeTo(extent - 10, 0.5),
          reason: 'cover height should fill card content height (scale=$scale)',
        );
        expect(
          coverRect.width / coverRect.height,
          closeTo(Style.aspectRatio, 0.01),
          reason: 'cover must maintain 16:10 aspect ratio (scale=$scale)',
        );

        final titleFinder = find.text(item.title);
        expect(titleFinder, findsOneWidget);
        final titleRect = tester.getRect(titleFinder);
        expect(
          titleRect.top,
          greaterThanOrEqualTo(coverRect.top - 0.5),
          reason: 'title top must align with cover top (scale=$scale)',
        );
        final titleParagraph = tester.renderObject<RenderParagraph>(
          titleFinder,
        );
        final titleBoxes = titleParagraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: item.title.length),
        );
        final lineTops = titleBoxes.map((b) => b.top.round()).toSet();
        expect(
          lineTops.length,
          2,
          reason: 'long title must render 2 lines without clipping (scale=$scale width=$cardWidth)',
        );
        expect(
          titleBoxes.last.bottom,
          lessThanOrEqualTo(titleParagraph.size.height + 0.5),
          reason: 'second title line must fit inside expanded box (scale=$scale width=$cardWidth)',
        );

        final ownerFinder = find.textContaining(item.owner.name!);
        expect(ownerFinder, findsOneWidget);
        final ownerRect = tester.getRect(ownerFinder);
        expect(
          ownerRect.bottom,
          lessThanOrEqualTo(coverRect.bottom + 0.5),
          reason: 'UP name must not drop below cover bottom (scale=$scale)',
        );

        final menuRect = tester.getRect(find.byType(VideoPopupMenu));
        expect(
          ownerRect.right,
          lessThanOrEqualTo(menuRect.left + 0.5),
          reason: 'UP name must not overlap popup menu (scale=$scale width=$cardWidth)',
        );

        final playFinder = find.text('2.1万');
        if (playFinder.evaluate().isNotEmpty) {
          final playRect = tester.getRect(playFinder);
          expect(
            playRect.bottom,
            lessThanOrEqualTo(coverRect.bottom + 0.5),
            reason: 'play count must not drop below cover bottom (scale=$scale)',
          );
          expect(
            playRect.right,
            lessThanOrEqualTo(menuRect.left + 0.5),
            reason: 'play count must not overlap popup menu (scale=$scale width=$cardWidth)',
          );
        }
      }
    }

    // 默认字号及更小字号保持原 110dp 行高，不额外增高
    expect(measuredExtents[0.85], 110.0);
    expect(measuredExtents[1.0], 110.0);
    // 1.6x 必须按需增高但显著小于旧版 110 * 1.6 = 176dp 的过度放大
    expect(measuredExtents[1.6]!, greaterThan(110.0));
    expect(measuredExtents[1.6]!, lessThan(160.0));
    expect(measuredExtents[2.0]!, greaterThanOrEqualTo(measuredExtents[1.6]!));
  });

  testWidgets('lineHeightScaleFactorOverride keeps 2-line title unclipped and aligned', (
    tester,
  ) async {
    final item = _makeVideoItem();
    late double baseExtent;
    late double overriddenExtent;

    Future<void> pumpCard({
      required double width,
      double? lineHeightOverride,
      required void Function(double) onExtent,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6))
                .applyTextStyleOverrides(
                  lineHeightScaleFactorOverride: lineHeightOverride,
                  letterSpacingOverride: null,
                  wordSpacingOverride: null,
                  paragraphSpacingOverride: null,
                ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final extent = measureRelatedVideoMainAxisExtent(context);
                onExtent(extent);
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    height: extent,
                    child: VideoCardH(
                      videoItem: item,
                      adaptive: true,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    await pumpCard(width: 420, onExtent: (v) => baseExtent = v);
    expect(tester.takeException(), isNull);

    for (final width in [420.0, 600.0]) {
      await pumpCard(
        width: width,
        lineHeightOverride: 1.8,
        onExtent: (v) => overriddenExtent = v,
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'lineHeightOverride=1.8 width=$width should not overflow',
      );
      expect(overriddenExtent, greaterThan(baseExtent));

      final coverRect = tester.getRect(find.byType(AspectRatio));
      expect(coverRect.height, closeTo(overriddenExtent - 10, 0.5));

      final titleFinder = find.text(item.title);
      final titleParagraph = tester.renderObject<RenderParagraph>(titleFinder);
      final titleBoxes = titleParagraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: item.title.length),
      );
      expect(
        titleBoxes.map((b) => b.top.round()).toSet().length,
        2,
        reason: 'title must still render 2 lines under lineHeightOverride=1.8',
      );
      expect(
        titleBoxes.last.bottom,
        lessThanOrEqualTo(titleParagraph.size.height + 0.5),
      );

      final ownerRect = tester.getRect(find.textContaining(item.owner.name!));
      expect(ownerRect.bottom, lessThanOrEqualTo(coverRect.bottom + 0.5));
      final playRect = tester.getRect(find.text('2.1万'));
      expect(playRect.bottom, lessThanOrEqualTo(coverRect.bottom + 0.5));
    }
  });

  testWidgets('VideoCardHSkeleton matches cover height without overflow in narrow widths', (
    tester,
  ) async {
    for (final width in [280.0, 300.0, 420.0]) {
      late double extent;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.6),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                extent = measureRelatedVideoMainAxisExtent(context);
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    height: extent,
                    child: const VideoCardHSkeleton(skeleton: false),
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(
        tester.takeException(),
        isNull,
        reason: 'skeleton width=$width at 1.6x should not overflow',
      );
      final coverRect = tester.getRect(find.byType(AspectRatio));
      expect(coverRect.height, closeTo(extent - 10, 0.5));
    }
  });
}
