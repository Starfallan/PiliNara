import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/pages/video/models/pane_geometry.dart';
import 'package:PiliPlus/pages/video/widgets/pane_resizer.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('ratio and drag handle settings validate values independently', () async {
    final directory = await Directory('${Directory.current.path}/.dart_tool')
        .createTemp('video-pane-test-');
    Hive.init(directory.path);
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    GStorage.setting = await Hive.openBox('setting');
    expect(Pref.videoPaneRatio, isNull);
    expect(Pref.videoPaneShowDragHandle, isFalse);
    for (final value in [null, '0.6', -1, 0, 1, 2, double.nan, double.infinity]) {
      await GStorage.setting.put(SettingBoxKey.videoPaneRatio, value);
      expect(Pref.videoPaneRatio, isNull);
    }
    for (final value in [null, 'true', 1, false]) {
      await GStorage.setting.put(SettingBoxKey.videoPaneShowDragHandle, value);
      expect(Pref.videoPaneShowDragHandle, isFalse);
    }
    await Pref.saveVideoPaneRatio(0.6);
    expect(Pref.videoPaneRatio, 0.6);
    await Pref.saveVideoPaneShowDragHandle(true);
    expect(Pref.videoPaneShowDragHandle, isTrue);
    await Pref.saveVideoPaneShowDragHandle(false);
    expect(Pref.videoPaneShowDragHandle, isFalse);
    expect(Pref.videoPaneRatio, 0.6);
    await GStorage.setting.put(SettingBoxKey.dynamicDetailRatio, [60.0, 40.0]);
    await Pref.saveVideoPaneRatio(null);
    expect(Pref.videoPaneRatio, isNull);
    expect(GStorage.setting.containsKey(SettingBoxKey.videoPaneRatio), isFalse);
    expect(Pref.dynamicDetailRatio, [60.0, 40.0]);
  });

  test('both panels and introduction remain within fixed bounds', () {
    for (final width in [850.0, 1024.0, 1220.0, 1536.0, 1920.0]) {
      for (final height in [390.0, 600.0, 760.0, 780.0, 1080.0]) {
        final geometry = VideoPaneGeometry(
          width: width,
          height: height,
          automaticWidth: width - 350,
        );
        if (!geometry.canResize) continue;
        for (final ratio in [0.01, 0.3, 0.7, 0.99]) {
          final left = geometry.leftWidth(ratio);
          expect(left, greaterThanOrEqualTo(VideoPaneGeometry.minLeftWidth));
          expect(
            geometry.width - left,
            greaterThanOrEqualTo(VideoPaneGeometry.defaultMinRightWidth - 0.001),
          );
          expect(
            height - left / VideoPaneGeometry.aspectRatio,
            greaterThanOrEqualTo(
              VideoPaneGeometry.defaultMinIntroHeight - 0.001,
            ),
          );
        }
      }
    }
    const tablet = VideoPaneGeometry(
      width: 1220,
      height: 780,
      automaticWidth: 1220 * 0.7,
    );
    expect(tablet.canResize, isTrue);
    expect(tablet.leftWidth(null), closeTo(854, 0.01));
    expect(tablet.minRatio, closeTo(400 / 1220, 0.001));
    expect(tablet.maxRatio, closeTo(940 / 1220, 0.001));
    expect(tablet.maxRatio, greaterThan(0.7));

    const desktop = VideoPaneGeometry(
      width: 1536,
      height: 760,
      automaticWidth: 1536 - 425,
    );
    expect(desktop.canResize, isTrue);
    expect(desktop.leftWidth(null), closeTo(1111, 0.01));
    expect(desktop.maxRatio, greaterThan(0.8));

    expect(
      const VideoPaneGeometry(
        width: 1400,
        height: 280,
        automaticWidth: 975,
      ).canResize,
      isFalse,
    );
    expect(
      const VideoPaneGeometry(
        width: 680,
        height: 800,
        automaticWidth: 400,
      ).canResize,
      isFalse,
    );
  });

  late GlobalKey<VideoPaneResizerState> paneKey;
  late StateSetter updateHost;
  late double? stored;
  late bool storedShowHandle;
  late bool enabled;
  late int saves;
  late int handleSaves;
  late int errors;
  late int leftTaps;
  late int rightTaps;
  late double leftWidth;
  late bool rightHighlighted;
  late ScrollController scrollController;
  final contentKey = GlobalKey<_ContentProbeState>();
  late Future<void> Function(double?) save;
  late Future<void> Function(bool) saveHandle;

  Future<void> mount(WidgetTester tester, {
    double? ratio,
    bool showHandle = false,
    TargetPlatform platform = TargetPlatform.windows,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    paneKey = GlobalKey<VideoPaneResizerState>();
    stored = ratio;
    storedShowHandle = showHandle;
    enabled = true;
    saves = handleSaves = errors = 0;
    leftTaps = rightTaps = 0;
    rightHighlighted = false;
    scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    save = (ratio) async { saves++; stored = ratio; };
    saveHandle = (value) async { handleSaves++; storedShowHandle = value; };
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(body: StatefulBuilder(builder: (context, setState) {
        updateHost = setState;
        return VideoPaneResizer(
          key: paneKey,
          enabled: enabled,
          automaticWidth: 975,
          hasIntro: true,
          readRatio: () => stored,
          saveRatio: (ratio) => save(ratio),
          readShowDragHandle: () => storedShowHandle,
          saveShowDragHandle: (value) => saveHandle(value),
          onSaveError: () => errors++,
          builder: (width, size, highlightRightPane) {
            leftWidth = width;
            rightHighlighted = highlightRightPane;
            return Row(children: [
              SizedBox(width: width, height: size.height, child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => leftTaps++,
                child: _ContentProbe(key: contentKey),
              )),
              SizedBox(
                key: const ValueKey('video-pane-test-right'),
                width: size.width - width,
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: 100,
                  itemExtent: 50,
                  itemBuilder: (context, index) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => rightTaps++,
                    child: Text('评论 $index'),
                  ),
                ),
              ),
            ]);
          },
        );
      })),
    ));
    await tester.pumpAndSettle();
  }

  Finder getDivider() => find.byKey(const ValueKey('video-pane-divider'));
  Finder getLine() => find.byKey(const ValueKey('video-pane-line'));
  Finder getHandle() => find.byKey(const ValueKey('video-pane-handle'));
  Finder getHandleSwitch() => find.byKey(const ValueKey('video-pane-handle-switch'));
  Color lineColor(WidgetTester tester) => (tester.widget<Container>(
    find.descendant(of: getLine(), matching: find.byType(Container)).first,
  ).decoration as BoxDecoration).color!;
  Color handleColor(WidgetTester tester) => (tester.widget<Container>(
    find.descendant(of: getHandle(), matching: find.byType(Container)).first,
  ).decoration as BoxDecoration).color!;

  testWidgets('desktop divider shares the pane boundary and leaves content interactive', (tester) async {
    await mount(tester, ratio: 0.55);
    final left = tester.getRect(find.byKey(contentKey));
    final right = tester.getRect(find.byKey(const ValueKey('video-pane-test-right')));
    expect(left.width, 1400 * 0.55);
    expect(left.right, right.left);
    expect(right.right, 1400);
    expect(tester.getRect(getLine()).left, left.right);
    expect(tester.getRect(getDivider()).left, right.left);
    expect(rightHighlighted, isFalse);
    await tester.tapAt(Offset(left.right - 1, 25));
    await tester.tapAt(Offset(right.left + 20, 25));
    expect(leftTaps, 1);
    expect(rightTaps, 1);
    final before = leftWidth;
    await tester.dragFrom(Offset(right.left + 20, 300), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(scrollController.offset, greaterThan(0));
    expect(leftWidth, before);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  for (final platform in TargetPlatform.values) {
    final isMobile = platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    testWidgets('$platform default overlay and dialog switch visibility', (tester) async {
      await mount(tester, platform: platform);
      expect(find.byType(Tooltip), findsNothing);
      if (isMobile) {
        expect(getLine(), findsNothing);
        expect(getHandle(), findsNothing);
        expect(getDivider(), findsNothing);
      } else {
        expect(getLine(), findsOneWidget);
        expect(getHandle(), findsNothing);
        expect(getDivider(), findsOneWidget);
      }
      unawaited(paneKey.currentState!.showRatioDialog());
      await tester.pumpAndSettle();
      expect(find.text('恢复默认'), findsOneWidget);
      expect(find.text('恢复自动'), findsNothing);
      expect(getHandleSwitch(), isMobile ? findsOneWidget : findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('mobile handle switch previews, cancels, saves and preserves ratio when disabled', (tester) async {
    await mount(tester, ratio: 0.62, platform: TargetPlatform.android, showHandle: false);
    expect(getHandle(), findsNothing);
    expect(getDivider(), findsNothing);

    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(getHandleSwitch());
    await tester.pumpAndSettle();
    expect(getHandle(), findsOneWidget);
    expect(handleSaves, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(getHandle(), findsNothing);
    expect(storedShowHandle, isFalse);

    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(getHandleSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(storedShowHandle, isTrue);
    expect(handleSaves, 1);
    expect(getHandle(), findsOneWidget);
    expect(getLine(), findsNothing);

    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(getHandleSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(storedShowHandle, isFalse);
    expect(stored, 0.62);
    expect(leftWidth, closeTo(1400 * 0.62, 0.01));
    expect(getHandle(), findsNothing);
    expect(getDivider(), findsNothing);
  });

  testWidgets('mobile drag handle limits hit area and triggers MD3E feedback', (tester) async {
    await mount(tester, ratio: 0.6, platform: TargetPlatform.android, showHandle: true);
    expect(getLine(), findsNothing);
    expect(getHandle(), findsOneWidget);
    final left = tester.getRect(find.byKey(contentKey));
    final hitBounds = tester.getRect(getDivider());
    final restBounds = tester.getRect(getHandle());
    final restColor = handleColor(tester);
    expect(hitBounds.height, 72);
    expect(hitBounds.width, 28);
    expect(hitBounds.center.dy, closeTo(400, 0.5));
    expect(restBounds.width, 3);
    expect(restBounds.height, 28);
    expect(restBounds.left, greaterThanOrEqualTo(left.right));
    expect(rightHighlighted, isFalse);

    // Top and bottom boundary regions must not intercept drags.
    final before = leftWidth;
    await tester.dragFrom(Offset(left.right + 4, 120), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);
    await tester.dragFrom(Offset(left.right + 4, 680), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);

    // Dragging centered handle highlights right pane and expands pill.
    final gesture = await tester.startGesture(
      hitBounds.center,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    expect(rightHighlighted, isTrue);
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.getSize(getHandle()).width, closeTo(5, 0.5));
    expect(tester.getSize(getHandle()).height, closeTo(44, 2));
    expect(handleColor(tester), isNot(restColor));
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(leftWidth, lessThan(before - 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(rightHighlighted, isFalse);
    expect(tester.getSize(getHandle()).width, closeTo(3, 0.1));
    expect(tester.getSize(getHandle()).height, closeTo(28, 0.1));
    expect(handleColor(tester), restColor);
    expect(saves, 1);
    expect(stored, isNotNull);
  });

  testWidgets('hover waits 150ms, cancels on crossing and restores after exit', (tester) async {
    await mount(tester);
    final normalColor = lineColor(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    await mouse.moveTo(tester.getCenter(getDivider()));
    await tester.pump(const Duration(milliseconds: 149));
    expect(tester.getSize(getLine()).width, 1);
    expect(lineColor(tester), normalColor);
    await mouse.moveTo(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(getLine()).width, 1);
    expect(lineColor(tester), normalColor);
    await mouse.moveTo(tester.getCenter(getDivider()));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(getLine()).width, 2);
    expect(lineColor(tester), isNot(normalColor));
    await mouse.moveTo(const Offset(20, 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(getLine()).width, 1);
    expect(lineColor(tester), normalColor);
    await mouse.removePointer();
  });

  testWidgets('pointer press highlights immediately without hover delay on desktop', (tester) async {
    await mount(tester);
    final normalColor = lineColor(tester);
    final gesture = await tester.startGesture(tester.getCenter(getDivider()));
    await tester.pump();
    expect(tester.getSize(getLine()).width, 2);
    expect(lineColor(tester), isNot(normalColor));
    expect(rightHighlighted, isFalse);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getSize(getLine()).width, 1);
    expect(lineColor(tester), normalColor);
    expect(saves, 0);
  });

  testWidgets('disabling and disposing cancel pending hover feedback', (tester) async {
    await mount(tester);
    final normalColor = lineColor(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    await mouse.moveTo(tester.getCenter(getDivider()));
    await tester.pump(const Duration(milliseconds: 100));
    updateHost(() => enabled = false);
    await tester.pump();
    await mouse.moveTo(const Offset(20, 20));
    updateHost(() => enabled = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(getLine()).width, 1);
    expect(lineColor(tester), normalColor);
    await mouse.moveTo(tester.getCenter(getDivider()));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('$kind drag continues outside divider and preserves children', (tester) async {
      await mount(tester);
      final state = contentKey.currentState;
      scrollController.jumpTo(300);
      final before = leftWidth;
      final gesture = await tester.startGesture(tester.getCenter(getDivider()), kind: kind);
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-120, 0));
      await tester.pump();
      expect(leftWidth, lessThan(before - 100));
      expect(saves, 0);
      expect(contentKey.currentState, same(state));
      expect(scrollController.offset, 300);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(stored, isNotNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pointer cancellation restores preview without saving', (tester) async {
    await mount(tester, ratio: 0.65);
    final before = leftWidth;
    final gesture = await tester.startGesture(tester.getCenter(getDivider()));
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);
  });

  testWidgets('a second touch cancels the active edit', (tester) async {
    await mount(tester, ratio: 0.65);
    final before = leftWidth;
    final first = await tester.startGesture(tester.getCenter(getDivider()), pointer: 1);
    await first.moveBy(const Offset(-40, 0));
    await tester.pump();
    await first.moveBy(const Offset(-80, 0));
    await tester.pump();
    final second = await tester.startGesture(tester.getCenter(getDivider()), pointer: 2);
    await tester.pump();
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);
  });

  testWidgets('failed drag save restores the saved ratio and reports error', (tester) async {
    await mount(tester, ratio: 0.65);
    final before = leftWidth;
    save = (_) => Future.error(StateError('write failed'));
    await tester.drag(getDivider(), const Offset(-140, 0));
    await tester.pumpAndSettle();
    expect(errors, 1);
    expect(leftWidth, before);
    expect(stored, 0.65);
  });

  testWidgets('temporary window bounds do not overwrite preference', (tester) async {
    await mount(tester, ratio: 0.78);
    final before = leftWidth;
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpAndSettle();
    expect(leftWidth, lessThan(before));
    expect(stored, 0.78);
    tester.view.physicalSize = const Size(1400, 800);
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);
  });

  testWidgets('insufficient height hides adjustment and restores preference later', (tester) async {
    await mount(tester, ratio: 0.65);
    final before = leftWidth;
    tester.view.physicalSize = const Size(1400, 280);
    await tester.pumpAndSettle();
    expect(paneKey.currentState!.canAdjust, isFalse);
    expect(getDivider(), findsNothing);
    await paneKey.currentState!.showRatioDialog();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(stored, 0.65);
    tester.view.physicalSize = const Size(1400, 800);
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(getDivider(), findsOneWidget);
    expect(saves, 0);
  });

  testWidgets('resizing during drag cancels the gesture before release', (tester) async {
    await mount(tester, ratio: 0.65);
    final gesture = await tester.startGesture(tester.getCenter(getDivider()));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(stored, 0.65);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing before touch drag starts cancels until the next gesture', (tester) async {
    await mount(tester, ratio: 0.65);
    final gesture = await tester.startGesture(tester.getCenter(getDivider()));
    await tester.pump();
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pump();
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-80, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(stored, 0.65);
    expect(saves, 0);
    await tester.drag(getDivider(), const Offset(-140, 0));
    await tester.pumpAndSettle();
    expect(stored, isNot(0.65));
    expect(saves, 1);
    expect(tester.takeException(), isNull);
  });

  for (final disable in [true, false]) {
    testWidgets('${disable ? 'disabling' : 'shrinking'} clears hover before divider returns', (tester) async {
      await mount(tester);
      final normalColor = lineColor(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(20, 20));
      await mouse.moveTo(tester.getCenter(getDivider()));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(lineColor(tester), isNot(normalColor));
      if (disable) {
        updateHost(() => enabled = false);
      } else {
        tester.view.physicalSize = const Size(1400, 280);
      }
      await tester.pumpAndSettle();
      expect(getDivider(), findsNothing);
      await mouse.moveTo(const Offset(20, 20));
      if (disable) {
        updateHost(() => enabled = true);
      } else {
        tester.view.physicalSize = const Size(1400, 800);
      }
      await tester.pumpAndSettle();
      expect(lineColor(tester), normalColor);
      expect(saves, 0);
      await mouse.removePointer();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dialog previews, cancels and restores default ratio', (tester) async {
    await mount(tester, ratio: 0.55);
    final before = leftWidth;
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pump();
    expect(leftWidth, isNot(before));
    expect(saves, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(stored, isNull);
    expect(saves, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('dialog keyboard adjustment and system back cancel preview', (tester) async {
    await mount(tester, ratio: 0.55);
    final before = leftWidth;
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(leftWidth, greaterThan(before));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(leftWidth, before);
    expect(saves, 0);
  });

  testWidgets('failed dialog save remains open for retry', (tester) async {
    await mount(tester);
    save = (_) => Future.error(StateError('write failed'));
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    save = (ratio) async { saves++; stored = ratio; };
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('resize cancels dialog preview and preserves saved preference', (tester) async {
    await mount(tester, ratio: 0.55);
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(stored, 0.55);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dialog saves once while write is pending and protects back', (tester) async {
    await mount(tester, ratio: 0.55);
    final completion = Completer<void>();
    save = (ratio) async {
      saves++;
      await completion.future;
      stored = ratio;
    };
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.tap(find.text('保存中'));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(saves, 1);
    completion.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(stored, isNull);
  });

  testWidgets('disabling layout dismisses only its own dialog', (tester) async {
    await mount(tester);
    unawaited(paneKey.currentState!.showRatioDialog());
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('另一个页面')),
    )));
    await tester.pumpAndSettle();
    updateHost(() => enabled = false);
    await tester.pumpAndSettle();
    expect(find.text('另一个页面'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(getDivider(), findsNothing);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });
}

class _ContentProbe extends StatefulWidget {
  const _ContentProbe({super.key});
  @override
  State<_ContentProbe> createState() => _ContentProbeState();
}

class _ContentProbeState extends State<_ContentProbe> {
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}
