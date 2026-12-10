import 'package:PiliPlus/services/pip_overlay_service.dart';
import 'package:PiliPlus/services/pip_transition_coordinator.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    PipWindowMemory.scale = 1.0;
    PipWindowMemory.position = null;
    PipOverlayService.isVertical = false;
    PipOverlayService.isNativePip = false;
    PipOverlayService.transition.reset();
  });

  tearDown(() {
    PipWindowMemory.scale = 1.0;
    PipWindowMemory.position = null;
    PipOverlayService.isVertical = false;
    PipOverlayService.isNativePip = false;
    PipOverlayService.transition.reset();
  });

  test('resolveDisplayGeometry clamps display size without mutating memory', () {
    PipWindowMemory.scale = 1.5;

    final pipGeom = PipWindowMemory.resolveDisplayGeometry(
      1.5,
      const Size(200, 112),
      isVertical: false,
    );
    expect(pipGeom.scale, closeTo(0.7, 0.001));
    expect(pipGeom.width, closeTo(140.0, 0.01));
    expect(PipWindowMemory.scale, 1.5);

    final fullGeom = PipWindowMemory.resolveDisplayGeometry(
      1.5,
      const Size(412, 915),
      isVertical: false,
    );
    expect(fullGeom.scale, closeTo(1.5, 0.001));
    expect(fullGeom.width, closeTo(300.0, 0.01));
  });

  testWidgets(
    'closing system PiP with stale PiP MediaQuery size does not shrink in-app PiP on return',
    (tester) async {
      const fullScreen = Size(412, 915);
      const nativePipSize = Size(200, 112);

      PipWindowMemory.scale = 1.5;
      PipOverlayService.transition.beginEnter();

      Size currentSize = fullScreen;
      late StateSetter updateHost;
      Size? lastRenderedVideoSize;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            updateHost = setState;
            return MediaQuery(
              data: MediaQueryData(size: currentSize),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(
                  children: [
                    PipWidget(
                      videoPlayerBuilder: (isNative, width, height) {
                        lastRenderedVideoSize = Size(width, height);
                        return const SizedBox.expand();
                      },
                      onClose: () {},
                      onTapToReturn: () {},
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

      // 初始应用内小窗：1.5x → 300×168
      expect(lastRenderedVideoSize!.width, closeTo(300.0, 0.1));
      expect(lastRenderedVideoSize!.height, closeTo(168.0, 0.1));
      expect(PipWindowMemory.scale, 1.5);

      // 1. 进入系统 PiP：isNativePip = true，屏幕缩为系统 PiP 尺寸
      PipOverlayService.isNativePip = true;
      updateHost(() => currentSize = nativePipSize);
      await tester.pump();
      expect(lastRenderedVideoSize, nativePipSize);
      expect(PipWindowMemory.scale, 1.5);

      // 2. 系统 PiP 被关闭（后台退场）：onPipChanged(false) 先到，MediaQuery 仍停留在 PiP 尺寸
      PipOverlayService.isNativePip = false;
      await tester.pump();
      // 当帧虽按 PiP 尺寸临时显示最小宽，但会话记忆绝不被写坏
      expect(lastRenderedVideoSize!.width, closeTo(140.0, 0.1));
      expect(PipWindowMemory.scale, 1.5);

      // 3. 用户再次点击应用图标回到前台，MediaQuery 恢复整屏尺寸：
      //    不仅尺寸恢复到 1.5x（300×168），而且因为尺寸变化帧走 Duration.zero，
      //    单次 pump 当帧即到位，无 250ms 飞入动画残留。
      updateHost(() => currentSize = fullScreen);
      await tester.pump();
      expect(lastRenderedVideoSize!.width, closeTo(300.0, 0.1));
      expect(lastRenderedVideoSize!.height, closeTo(168.0, 0.1));
      expect(PipWindowMemory.scale, 1.5);

      // 清理 3 秒自动隐藏定时器，避免测试结束时残留 pending timer
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'clamped vertical PiP restores scale after rotation and gestures start from displayed scale',
    (tester) async {
      const portrait = Size(412, 915);
      // 横屏下竖屏小窗上限 = 300 * 0.95 / 200 = 1.425（低于意图值 2.0）
      const landscape = Size(800, 300);

      PipOverlayService.isVertical = true;
      PipWindowMemory.scale = 2.0;
      PipOverlayService.transition.beginEnter();

      Size currentSize = portrait;
      late StateSetter updateHost;
      Size? lastRenderedVideoSize;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            updateHost = setState;
            return MediaQuery(
              data: MediaQueryData(size: currentSize),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(
                  children: [
                    PipWidget(
                      videoPlayerBuilder: (isNative, width, height) {
                        lastRenderedVideoSize = Size(width, height);
                        return const SizedBox.expand();
                      },
                      onClose: () {},
                      onTapToReturn: () {},
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

      // 竖屏 2.0x：竖屏小窗高 = 400
      expect(lastRenderedVideoSize!.height, closeTo(400.0, 0.1));
      expect(PipWindowMemory.scale, 2.0);

      // 旋转到横屏：实际显示自动缩至上限（285），但不污染意图记忆 2.0
      updateHost(() => currentSize = landscape);
      await tester.pump();
      expect(lastRenderedVideoSize!.height, closeTo(285.0, 0.1));
      expect(PipWindowMemory.scale, 2.0);

      // 不做手势直接转回竖屏：自动恢复 2.0x（400）
      updateHost(() => currentSize = portrait);
      await tester.pump();
      expect(lastRenderedVideoSize!.height, closeTo(400.0, 0.1));
      expect(PipWindowMemory.scale, 2.0);

      // 再转到横屏（显示 1.425x），用滚轮向下缩小一格：应从 1.425 起步立刻缩小，
      // 而不是从意图值 2.0 向下滚却卡在 1.425 死区里不动
      updateHost(() => currentSize = landscape);
      await tester.pump();
      final listenerFinder = find.descendant(
        of: find.byType(PipWidget),
        matching: find.byType(Listener),
      );
      final center = tester.getCenter(listenerFinder.first);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pump();
      expect(PipWindowMemory.scale, closeTo(1.425 / 1.1, 0.01));
      expect(
        lastRenderedVideoSize!.height,
        closeTo(200 * (1.425 / 1.1), 0.5),
      );

      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'double tap from clamped display scale cycles cleanly instead of sticking',
    (tester) async {
      // 横屏下竖屏小窗上限 = 300 * 0.95 / 200 = 1.425，意图 2.0 被钳到 1.425
      const landscape = Size(800, 300);

      PipOverlayService.isVertical = true;
      PipWindowMemory.scale = 2.0;
      PipOverlayService.transition.beginEnter();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: landscape),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              children: [
                PipWidget(
                  videoPlayerBuilder: (isNative, width, height) =>
                      const SizedBox.expand(),
                  onClose: () {},
                  onTapToReturn: () {},
                ),
              ],
            ),
          ),
        ),
      );

      final gestureFinder = find.descendant(
        of: find.byType(PipWidget),
        matching: find.byType(GestureDetector),
      );
      final target = tester.getCenter(gestureFinder.first);
      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(target);
      await tester.pump();

      // current.scale = 1.425 → next 尝试 2.0 钳回 1.425 → 判重回落到 1.0
      expect(PipWindowMemory.scale, closeTo(1.0, 0.001));

      await tester.pump(const Duration(seconds: 4));
    },
  );
}
