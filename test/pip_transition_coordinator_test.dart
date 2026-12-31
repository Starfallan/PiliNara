import 'dart:ui' show Rect;

import 'package:PiliPlus/services/pip_transition_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PipTransitionCoordinator uses phase-specific MD3 curves and shadow fade',
    () {
      final coordinator = PipTransitionCoordinator();
      const source = Rect.fromLTWH(0, 0, 400, 225);
      const mini = Rect.fromLTWH(184, 588, 200, 112);

      expect(coordinator.resolveShadowFactor(progress: 0.5), 0.0);

      coordinator.beginEnter(sourceRect: source);
      expect(coordinator.phase, PipPhase.entering);
      expect(
        coordinator.transformProgress(0.25),
        closeTo(PipTransitionCoordinator.enterCurve.transform(0.25), 1e-6),
      );
      expect(coordinator.resolveShadowFactor(progress: 0.0), 0.0);
      expect(coordinator.resolveShadowFactor(progress: 0.4), closeTo(0.4, 1e-6));
      expect(coordinator.resolveShadowFactor(progress: 1.0), 1.0);

      coordinator.markEnterDone();
      expect(coordinator.phase, PipPhase.active);
      expect(coordinator.resolveShadowFactor(progress: 0.0), 1.0);

      expect(coordinator.beginRestore(), isTrue);
      expect(coordinator.phase, PipPhase.restoring);
      expect(
        coordinator.transformProgress(0.25),
        closeTo(PipTransitionCoordinator.restoreCurve.transform(0.25), 1e-6),
      );
      expect(coordinator.resolveShadowFactor(progress: 0.0), 1.0);
      expect(coordinator.resolveShadowFactor(progress: 0.7), closeTo(0.3, 1e-6));
      expect(coordinator.resolveShadowFactor(progress: 1.0), 0.0);

      // Verify endpoints match source/mini cleanly.
      expect(coordinator.resolveRect(miniRect: mini, progress: 0.0), mini);
      expect(coordinator.resolveRect(miniRect: mini, progress: 1.0), source);
    },
  );

  test(
    'mid-flight attachRestorePage retargets continuously without jumping',
    () {
      final coordinator = PipTransitionCoordinator();
      const initialSource = Rect.fromLTWH(0, 40, 400, 225);
      const mini = Rect.fromLTWH(184, 588, 200, 112);
      const rotatedTarget = Rect.fromLTWH(0, 20, 600, 338);

      coordinator
        ..beginEnter(sourceRect: initialSource)
        ..markEnterDone();
      expect(coordinator.beginRestore(), isTrue);

      // Advance partway to progress = 0.4 toward initialSource.
      final beforeRetarget = coordinator.resolveRect(
        miniRect: mini,
        progress: 0.4,
      );
      expect(
        beforeRetarget,
        Rect.lerp(mini, initialSource, 0.4),
      );

      // Page finishes layout with a different targetRect (e.g. orientation/size changed).
      bool completed = false;
      coordinator.attachRestorePage(
        targetRect: rotatedTarget,
        onCompleted: () => completed = true,
      );
      expect(completed, isFalse);

      // At the exact same progress (0.4), rect stays identical (C0 continuous, no jump).
      final rightAfterRetarget = coordinator.resolveRect(
        miniRect: mini,
        progress: 0.4,
      );
      expect(rightAfterRetarget.left, closeTo(beforeRetarget.left, 1e-6));
      expect(rightAfterRetarget.top, closeTo(beforeRetarget.top, 1e-6));
      expect(rightAfterRetarget.width, closeTo(beforeRetarget.width, 1e-6));
      expect(rightAfterRetarget.height, closeTo(beforeRetarget.height, 1e-6));

      // Halfway through the remaining progress (0.4 -> 1.0 => 0.7), it is halfway to rotatedTarget.
      final midRemaining = coordinator.resolveRect(
        miniRect: mini,
        progress: 0.7,
      );
      final expectedMid = Rect.lerp(beforeRetarget, rotatedTarget, 0.5)!;
      expect(midRemaining.left, closeTo(expectedMid.left, 1e-6));
      expect(midRemaining.top, closeTo(expectedMid.top, 1e-6));
      expect(midRemaining.width, closeTo(expectedMid.width, 1e-6));
      expect(midRemaining.height, closeTo(expectedMid.height, 1e-6));

      // At progress = 1.0, lands exactly on rotatedTarget.
      final landed = coordinator.resolveRect(miniRect: mini, progress: 1.0);
      expect(landed.left, closeTo(rotatedTarget.left, 1e-6));
      expect(landed.top, closeTo(rotatedTarget.top, 1e-6));
      expect(landed.width, closeTo(rotatedTarget.width, 1e-6));
      expect(landed.height, closeTo(rotatedTarget.height, 1e-6));

      coordinator.markRestoreAnimationDone();
      expect(completed, isTrue);
      expect(coordinator.phase, PipPhase.hidden);
    },
  );

  test(
    'beginEnter uses transformed sourceRect for shrink and restoreTargetHint for expand estimate',
    () {
      final coordinator = PipTransitionCoordinator();
      // Predictive back shrinks & shifts the outgoing page before release.
      const shiftedSource = Rect.fromLTWH(28, 36, 360, 202.5);
      const unscaledPageRect = Rect.fromLTWH(0, 24, 400, 225);
      const mini = Rect.fromLTWH(184, 588, 200, 112);

      coordinator.beginEnter(
        sourceRect: shiftedSource,
        restoreTargetHint: unscaledPageRect,
      );
      expect(
        coordinator.resolveRect(miniRect: mini, progress: 0.0),
        shiftedSource,
      );
      expect(
        coordinator.resolveRect(miniRect: mini, progress: 1.0),
        mini,
      );

      coordinator.markEnterDone();
      expect(coordinator.beginRestore(), isTrue);
      // Restore targets the unscaled page rect rather than the shifted back-gesture rect.
      expect(
        coordinator.resolveRect(miniRect: mini, progress: 1.0),
        unscaledPageRect,
      );
    },
  );
}
