import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/two_finger_double_tap_gesture_recognizer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildHarness({
    required VoidCallback onTwoFingerDoubleTap,
    required VoidCallback onTapUp,
    required VoidCallback onDoubleTapDown,
    required VoidCallback onScaleUpdate,
  }) {
    late ImmediateTapGestureRecognizer tap;
    late TwoFingerDoubleTapGestureRecognizer twoFinger;
    late DoubleTapGestureRecognizer doubleTap;
    late PlayerScaleGestureRecognizer scale;

    return _GestureHarness(
      onInit: () {
        twoFinger = TwoFingerDoubleTapGestureRecognizer(
          onTwoFingerDoubleTap: onTwoFingerDoubleTap,
        );
        tap = ImmediateTapGestureRecognizer(onTapUp: (_) => onTapUp());
        doubleTap = DoubleTapGestureRecognizer()
          ..onDoubleTapDown = ((_) => onDoubleTapDown())
          ..onDoubleTap = () {};
        scale = PlayerScaleGestureRecognizer()
          ..onStart = (_) {}
          ..onUpdate = ((_) => onScaleUpdate())
          ..onEnd = (_) {};
      },
      onPointerDown: (event) {
        twoFinger.addPointer(event);
        tap.addPointer(event);
        doubleTap.addPointer(event);
        scale.addPointer(event);
      },
      onDispose: () {
        twoFinger.dispose();
        tap.dispose();
        doubleTap.dispose();
        scale.dispose();
      },
    );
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
