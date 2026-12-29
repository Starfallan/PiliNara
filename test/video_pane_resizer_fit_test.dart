import 'dart:async';

import 'package:PiliPlus/pages/video/widgets/pane_resizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('VideoPaneResizer landscape fit mode', () {
    late GlobalKey<VideoPaneResizerState> fitKey;
    late StateSetter updateHost;
    late double? currentFitRatio;
    late double? overrideRatio;
    late List<double?> overrides;
    late List<double?> saves;

    Future<void> mountFit(WidgetTester tester, {double? fitRatio = 2.2}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fitKey = GlobalKey<VideoPaneResizerState>();
      overrideRatio = null;
      currentFitRatio = fitRatio;
      overrides = [];
      saves = [];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                updateHost = setState;
                return VideoPaneResizer(
                  key: fitKey,
                  enabled: true,
                  automaticWidth: 950,
                  hasIntro: true,
                  readRatio: () => null,
                  saveRatio: (ratio) async {
                    saves.add(ratio);
                  },
                  readShowDragHandle: () => false,
                  saveShowDragHandle: (_) async {},
                  onSaveError: () {},
                  fitRatio: currentFitRatio,
                  overrideRatio: overrideRatio,
                  onOverrideRatioChanged: (value) {
                    overrides.add(value);
                    setState(() => overrideRatio = value);
                  },
                  builder: (width, size, highlightRightPane) =>
                      SizedBox(width: width, height: size.height),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('wider ratio keeps base width and narrower ratio narrows left column', (
      tester,
    ) async {
      await mountFit(tester);
      expect(overrides, isEmpty);
      expect(saves, isEmpty);
      final wideLeft = tester.getRect(
        find.byKey(const ValueKey('video-pane-divider')),
      ).left;
      expect(wideLeft, closeTo(950, 0.5));

      updateHost(() => currentFitRatio = 4 / 3);
      await tester.pumpAndSettle();
      final narrowLeft = tester.getRect(
        find.byKey(const ValueKey('video-pane-divider')),
      ).left;
      expect(narrowLeft, closeTo(712.5, 0.5));
      expect(saves, isEmpty);
    });

    testWidgets('manual drag in fit mode reports override without saving', (
      tester,
    ) async {
      await mountFit(tester);
      final divider = find.byKey(const ValueKey('video-pane-divider'));
      await tester.drag(divider, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(saves, isEmpty);
      expect(overrides, hasLength(1));
      expect(overrides.single, isNotNull);
      expect(overrides.single!, greaterThan(950 / 1400));
    });

    testWidgets('dialog restore default clears override without saving to prefs', (
      tester,
    ) async {
      await mountFit(tester);
      overrideRatio = 0.8;
      updateHost(() {});
      await tester.pumpAndSettle();
      final overrideLeft = tester.getRect(
        find.byKey(const ValueKey('video-pane-divider')),
      ).left;
      expect(overrideLeft, closeTo(1400 * 0.8, 0.5));

      unawaited(fitKey.currentState!.showRatioDialog());
      await tester.pumpAndSettle();
      expect(find.text('恢复默认'), findsOneWidget);
      await tester.tap(find.text('恢复默认'));
      await tester.pump();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(saves, isEmpty);
      expect(overrides, [null]);
      expect(overrideRatio, isNull);
      final restoredLeft = tester.getRect(
        find.byKey(const ValueKey('video-pane-divider')),
      ).left;
      expect(restoredLeft, closeTo(950, 1.0));
    });
  });
}
