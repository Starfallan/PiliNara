import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/two_finger_double_tap_gesture_recognizer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildHarness({
    required VoidCallback onTwoFingerDoubleTap,
    VoidCallback? onTapUp,
    VoidCallback? onDoubleTapDown,
    VoidCallback? onScaleUpdate,
    bool includeDoubleTap = true,
    bool standalone = false,
  }) {
    late TwoFingerDoubleTapGestureRecognizer twoFinger;
    ImmediateTapGestureRecognizer? tap;
    DoubleTapGestureRecognizer? doubleTap;
    PlayerScaleGestureRecognizer? scale;

    return _GestureHarness(
      onInit: () {
        twoFinger = TwoFingerDoubleTapGestureRecognizer(
          onTwoFingerDoubleTap: onTwoFingerDoubleTap,
        );
        if (!standalone) {
          tap = ImmediateTapGestureRecognizer(
            onTapUp: (_) => onTapUp?.call(),
          );
          if (includeDoubleTap) {
            doubleTap = DoubleTapGestureRecognizer()
              ..onDoubleTapDown = ((_) => onDoubleTapDown?.call())
              ..onDoubleTap = () {};
          }
          scale = PlayerScaleGestureRecognizer()
            ..onStart = (_) {}
            ..onUpdate = ((_) => onScaleUpdate?.call())
            ..onEnd = (_) {};
        }
      },
      onPointerDown: (event) {
        twoFinger.addPointer(event);
        tap?.addPointer(event);
        doubleTap?.addPointer(event);
        scale?.addPointer(event);
      },
      onDispose: () {
        twoFinger.dispose();
        tap?.dispose();
        doubleTap?.dispose();
        scale?.dispose();
      },
    );
  }

  Future<void> performTwoFingerTap(
    WidgetTester tester, {
    Offset first = const Offset(200, 200),
    Offset second = const Offset(235, 200),
    Duration hold = const Duration(milliseconds: 40),
  }) async {
    final g1 = await tester.startGesture(first);
    await tester.pump(const Duration(milliseconds: 10));
    final g2 = await tester.startGesture(second);
    await tester.pump(hold);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 10));
    await g2.up();
  }

  testWidgets(
    'fires onTwoFingerDoubleTap without triggering tap, doubleTap, or scale',
    (tester) async {
      var twoFingerCount = 0;
      var tapCount = 0;
      var doubleTapCount = 0;
      var scaleCount = 0;

      await tester.pumpWidget(
        buildHarness(
          onTwoFingerDoubleTap: () => twoFingerCount++,
          onTapUp: () => tapCount++,
          onDoubleTapDown: () => doubleTapCount++,
          onScaleUpdate: () => scaleCount++,
        ),
      );

      // First two-finger tap (fingers only 30px apart, inside kDoubleTapSlop).
      final g1 = await tester.startGesture(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 20));
      final g2 = await tester.startGesture(const Offset(230, 200));
      await tester.pump(const Duration(milliseconds: 40));
      await g1.up();
      await tester.pump(const Duration(milliseconds: 15));
      await g2.up();
      await tester.pump(const Duration(milliseconds: 120));

      expect(twoFingerCount, 0);
      expect(tapCount, 0);
      expect(doubleTapCount, 0);
      expect(scaleCount, 0);

      // Second two-finger tap within doubleTapTimeout (400ms).
      final g3 = await tester.startGesture(const Offset(205, 205));
      await tester.pump(const Duration(milliseconds: 15));
      final g4 = await tester.startGesture(const Offset(235, 205));
      await tester.pump(const Duration(milliseconds: 40));
      await g3.up();
      await tester.pump(const Duration(milliseconds: 15));
      await g4.up();
      await tester.pump(const Duration(milliseconds: 500));

      expect(twoFingerCount, 1);
      expect(tapCount, 0);
      expect(doubleTapCount, 0);
      expect(scaleCount, 0);
    },
  );

  testWidgets('does not fire on single two-finger tap', (tester) async {
    var twoFingerCount = 0;
    var tapCount = 0;
    var doubleTapCount = 0;

    await tester.pumpWidget(
      buildHarness(
        onTwoFingerDoubleTap: () => twoFingerCount++,
        onTapUp: () => tapCount++,
        onDoubleTapDown: () => doubleTapCount++,
        onScaleUpdate: () {},
      ),
    );

    final g1 = await tester.startGesture(const Offset(200, 200));
    final g2 = await tester.startGesture(const Offset(240, 200));
    await tester.pump(const Duration(milliseconds: 40));
    await g1.up();
    await g2.up();
    await tester.pump(const Duration(milliseconds: 600));

    expect(twoFingerCount, 0);
    expect(tapCount, 0);
    expect(doubleTapCount, 0);
  });

  testWidgets('preserves single-finger tap and single-finger double-tap', (
    tester,
  ) async {
    var twoFingerCount = 0;
    var tapCount = 0;
    var doubleTapCount = 0;

    await tester.pumpWidget(
      buildHarness(
        onTwoFingerDoubleTap: () => twoFingerCount++,
        onTapUp: () => tapCount++,
        onDoubleTapDown: () => doubleTapCount++,
        onScaleUpdate: () {},
      ),
    );

    // Single tap.
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tapCount, 1);
    expect(doubleTapCount, 0);
    expect(twoFingerCount, 0);

    // Single-finger double-tap.
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 500));
    expect(doubleTapCount, 1);
    expect(twoFingerCount, 0);
  });

  testWidgets('rejects two-finger pinch so scale recognizer wins', (
    tester,
  ) async {
    var twoFingerCount = 0;
    var scaleCount = 0;

    await tester.pumpWidget(
      buildHarness(
        onTwoFingerDoubleTap: () => twoFingerCount++,
        onTapUp: () {},
        onDoubleTapDown: () {},
        onScaleUpdate: () => scaleCount++,
      ),
    );

    final g1 = await tester.startGesture(const Offset(200, 200));
    final g2 = await tester.startGesture(const Offset(260, 200));
    await tester.pump(const Duration(milliseconds: 20));
    await g1.moveBy(const Offset(-40, 0));
    await g2.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await g1.up();
    await g2.up();
    await tester.pump(const Duration(milliseconds: 500));

    expect(twoFingerCount, 0);
    expect(scaleCount, greaterThan(0));
  });

  testWidgets('does not fire when gap between two-finger taps exceeds timeout', (
    tester,
  ) async {
    var twoFingerCount = 0;

    await tester.pumpWidget(
      buildHarness(
        onTwoFingerDoubleTap: () => twoFingerCount++,
        onTapUp: () {},
        onDoubleTapDown: () {},
        onScaleUpdate: () {},
      ),
    );

    final g1 = await tester.startGesture(const Offset(200, 200));
    final g2 = await tester.startGesture(const Offset(240, 200));
    await tester.pump(const Duration(milliseconds: 40));
    await g1.up();
    await g2.up();

    // Exceed 400ms timeout.
    await tester.pump(const Duration(milliseconds: 500));

    final g3 = await tester.startGesture(const Offset(200, 200));
    final g4 = await tester.startGesture(const Offset(240, 200));
    await tester.pump(const Duration(milliseconds: 40));
    await g3.up();
    await g4.up();
    await tester.pump(const Duration(milliseconds: 500));

    expect(twoFingerCount, 0);
  });

  testWidgets(
    'fires when second tap starts within 400ms and ends across the 400ms boundary',
    (tester) async {
      var twoFingerCount = 0;

      await tester.pumpWidget(
        buildHarness(
          onTwoFingerDoubleTap: () => twoFingerCount++,
        ),
      );

      await performTwoFingerTap(tester);

      // Start second tap at 350ms (within 400ms doubleTapTimeout), hold for
      // 100ms (within 300ms maxTapDuration) so lift occurs at 450ms.
      await tester.pump(const Duration(milliseconds: 350));
      final g3 = await tester.startGesture(const Offset(200, 200));
      final g4 = await tester.startGesture(const Offset(240, 200));
      await tester.pump(const Duration(milliseconds: 100));
      await g3.up();
      await g4.up();
      await tester.pump(const Duration(milliseconds: 500));

      expect(twoFingerCount, 1);
    },
  );

  testWidgets(
    'works in live-room recognizer set (no DoubleTap) and does not preempt scale when one finger lifts early',
    (tester) async {
      var twoFingerCount = 0;
      var tapCount = 0;
      var scaleCount = 0;

      await tester.pumpWidget(
        buildHarness(
          includeDoubleTap: false,
          onTwoFingerDoubleTap: () => twoFingerCount++,
          onTapUp: () => tapCount++,
          onScaleUpdate: () => scaleCount++,
        ),
      );

      // 1. Two-finger double-tap works cleanly without DoubleTap recognizer.
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 1);
      expect(tapCount, 0);
      expect(scaleCount, 0);

      // 2. Two fingers down, first lifts, second drags past slop: scale wins.
      final g1 = await tester.startGesture(const Offset(200, 200));
      final g2 = await tester.startGesture(const Offset(240, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await g1.up();
      await tester.pump(const Duration(milliseconds: 20));
      await g2.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 20));
      await g2.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 1);
      expect(scaleCount, greaterThan(0));

      // 3. First lifts, second times out (>300ms): rejected and recovers cleanly.
      final g3 = await tester.startGesture(const Offset(200, 200));
      final g4 = await tester.startGesture(const Offset(240, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await g3.up();
      await tester.pump(const Duration(milliseconds: 350));
      await g4.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 1);

      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 2);
    },
  );

  testWidgets(
    'recovers cleanly after pinch, three-finger touch, and cancel',
    (tester) async {
      var twoFingerCount = 0;

      await tester.pumpWidget(
        buildHarness(
          onTwoFingerDoubleTap: () => twoFingerCount++,
        ),
      );

      // Pinch exceeding slop, then recover.
      final p1 = await tester.startGesture(const Offset(200, 200));
      final p2 = await tester.startGesture(const Offset(250, 200));
      await p1.moveBy(const Offset(-40, 0));
      await p2.moveBy(const Offset(40, 0));
      await p1.up();
      await p2.up();
      await tester.pump(const Duration(milliseconds: 100));

      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 1);

      // Three-finger press (with a 4th pointer arriving while invalidated).
      final t1 = await tester.startGesture(const Offset(180, 200));
      final t2 = await tester.startGesture(const Offset(220, 200));
      final t3 = await tester.startGesture(const Offset(260, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await t3.up();
      final t4 = await tester.startGesture(const Offset(280, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await t1.up();
      await t2.up();
      await t4.up();
      await tester.pump(const Duration(milliseconds: 100));

      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 2);

      // PointerCancelEvent, then recover.
      final c1 = await tester.startGesture(const Offset(200, 200));
      final c2 = await tester.startGesture(const Offset(240, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await c1.cancel();
      await c2.up();
      await tester.pump(const Duration(milliseconds: 500));

      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 3);
    },
  );

  testWidgets('recovers cleanly after slop when mounted standalone', (
    tester,
  ) async {
    var standaloneCount = 0;
    await tester.pumpWidget(
      buildHarness(
        standalone: true,
        onTwoFingerDoubleTap: () => standaloneCount++,
      ),
    );

    final s1 = await tester.startGesture(const Offset(200, 200));
    final s2 = await tester.startGesture(const Offset(240, 200));
    await s1.moveBy(const Offset(40, 0));
    await s1.up();
    await s2.up();
    await tester.pump(const Duration(milliseconds: 100));

    await performTwoFingerTap(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await performTwoFingerTap(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(standaloneCount, 1);
  });

  testWidgets(
    'resets pending double-tap if another recognizer wins in between',
    (tester) async {
      var twoFingerCount = 0;
      var scaleCount = 0;

      await tester.pumpWidget(
        buildHarness(
          onTwoFingerDoubleTap: () => twoFingerCount++,
          onScaleUpdate: () => scaleCount++,
        ),
      );

      // First valid two-finger tap.
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 50));

      // Single-finger drag won by Scale recognizer within the 400ms window.
      final drag = await tester.startGesture(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 10));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 10));
      await drag.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(scaleCount, greaterThan(0));

      // Single two-finger tap shortly after must NOT complete a double-tap.
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 0);
    },
  );

  testWidgets(
    'rejects alternating three fingers within maxTapDuration',
    (tester) async {
      var twoFingerCount = 0;

      await tester.pumpWidget(
        buildHarness(
          onTwoFingerDoubleTap: () => twoFingerCount++,
        ),
      );

      // p1 down -> p2 down -> p2 up -> p3 down -> p3 up -> p1 up (all <= 300ms).
      final p1 = await tester.startGesture(const Offset(180, 200));
      await tester.pump(const Duration(milliseconds: 20));
      final p2 = await tester.startGesture(const Offset(220, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await p2.up();
      await tester.pump(const Duration(milliseconds: 20));
      final p3 = await tester.startGesture(const Offset(260, 200));
      await tester.pump(const Duration(milliseconds: 20));
      await p3.up();
      await tester.pump(const Duration(milliseconds: 20));
      await p1.up();
      await tester.pump(const Duration(milliseconds: 100));

      // A single valid two-finger tap after must NOT trigger double-tap.
      await performTwoFingerTap(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(twoFingerCount, 0);
    },
  );
}

class _GestureHarness extends StatefulWidget {
  final VoidCallback onInit;
  final ValueChanged<PointerDownEvent> onPointerDown;
  final VoidCallback onDispose;

  const _GestureHarness({
    required this.onInit,
    required this.onPointerDown,
    required this.onDispose,
  });

  @override
  State<_GestureHarness> createState() => _GestureHarnessState();
}

class _GestureHarnessState extends State<_GestureHarness> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: widget.onPointerDown,
        child: const SizedBox.expand(),
      ),
    );
  }
}
