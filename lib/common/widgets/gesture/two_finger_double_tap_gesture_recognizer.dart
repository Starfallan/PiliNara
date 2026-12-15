import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Recognizes a two-finger double-tap touch gesture without interfering with
/// single-finger taps, single-finger double-taps, or two-finger pinch/scale.
class TwoFingerDoubleTapGestureRecognizer extends GestureRecognizer {
  TwoFingerDoubleTapGestureRecognizer({
    super.debugOwner,
    super.supportedDevices = const <PointerDeviceKind>{PointerDeviceKind.touch},
    this.onTwoFingerDoubleTap,
    this.maxTapDuration = const Duration(milliseconds: 300),
    this.doubleTapTimeout = const Duration(milliseconds: 400),
    this.touchSlop = kTouchSlop,
  });

  VoidCallback? onTwoFingerDoubleTap;

  /// Maximum duration from the first finger down to the last finger up within
  /// a single two-finger tap.
  final Duration maxTapDuration;

  /// Maximum interval between the end of the first two-finger tap and the
  /// start of the second two-finger tap.
  final Duration doubleTapTimeout;

  /// Maximum movement allowed per finger before rejecting (so pinch/drag wins).
  final double touchSlop;

  final Map<int, Offset> _initialPositions = <int, Offset>{};
  final Set<int> _downPointers = <int>{};
  final Set<int> _trackedPointers = <int>{};
  final Map<int, GestureArenaEntry> _entries = <int, GestureArenaEntry>{};

  int _maxConcurrentPointers = 0;
  Duration? _tapStartTimestamp;
  bool _currentTapInvalid = false;

  bool _firstTapCompleted = false;
  Timer? _doubleTapTimer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    final pointer = event.pointer;
    if (_trackedPointers.contains(pointer)) return;

    // If a previous tap was invalidated and still has leftover down pointers,
    // reject any new pointer until all fingers lift.
    if (_currentTapInvalid) {
      return;
    }

    if (_downPointers.isEmpty) {
      _tapStartTimestamp = event.timeStamp;
      _maxConcurrentPointers = 0;
    }

    _downPointers.add(pointer);
    _trackedPointers.add(pointer);
    _initialPositions[pointer] = event.position;
    if (_downPointers.length > _maxConcurrentPointers) {
      _maxConcurrentPointers = _downPointers.length;
    }

    GestureBinding.instance.pointerRouter.addRoute(pointer, _handleEvent);
    _entries[pointer] = GestureBinding.instance.gestureArena.add(pointer, this);

    // Three or more simultaneous fingers: not a two-finger tap.
    if (_maxConcurrentPointers > 2) {
      _invalidateCurrentTap(resetDoubleTap: true);
    }
  }

  void _handleEvent(PointerEvent event) {
    final pointer = event.pointer;
    if (!_trackedPointers.contains(pointer)) return;

    if (event is PointerMoveEvent) {
      final initial = _initialPositions[pointer];
      if (initial != null &&
          (event.position - initial).distanceSquared > touchSlop * touchSlop) {
        _invalidateCurrentTap(resetDoubleTap: true);
      }
    } else if (event is PointerUpEvent) {
      _downPointers.remove(pointer);
      _stopTrackingPointer(pointer);

      if (_currentTapInvalid) {
        if (_downPointers.isEmpty) {
          _resetCurrentTapState();
        }
        return;
      }

      if (_downPointers.isEmpty) {
        final start = _tapStartTimestamp;
        final elapsed = start != null ? event.timeStamp - start : Duration.zero;
        final isValidTwoFingerTap =
            _maxConcurrentPointers == 2 && elapsed <= maxTapDuration;

        if (isValidTwoFingerTap) {
          _resolveAll(GestureDisposition.accepted);
          _onValidTwoFingerTap();
        } else {
          _resolveAll(GestureDisposition.rejected);
          _resetDoubleTapState();
        }
        _resetCurrentTapState();
      }
    } else if (event is PointerCancelEvent) {
      _downPointers.remove(pointer);
      _stopTrackingPointer(pointer);
      _invalidateCurrentTap(resetDoubleTap: true);
      if (_downPointers.isEmpty) {
        _resetCurrentTapState();
      }
    }
  }

  void _onValidTwoFingerTap() {
    if (_firstTapCompleted) {
      _resetDoubleTapState();
      if (onTwoFingerDoubleTap != null) {
        invokeCallback<void>('onTwoFingerDoubleTap', onTwoFingerDoubleTap!);
      }
    } else {
      _firstTapCompleted = true;
      _doubleTapTimer?.cancel();
      _doubleTapTimer = Timer(doubleTapTimeout, _resetDoubleTapState);
    }
  }

  void _invalidateCurrentTap({required bool resetDoubleTap}) {
    _currentTapInvalid = true;
    _resolveAll(GestureDisposition.rejected);
    _stopTrackingAll();
    if (resetDoubleTap) {
      _resetDoubleTapState();
    }
    if (_downPointers.isEmpty) {
      _resetCurrentTapState();
    }
  }

  void _resolveAll(GestureDisposition disposition) {
    if (_entries.isEmpty) return;
    final entries = List<GestureArenaEntry>.from(_entries.values);
    _entries.clear();
    for (final entry in entries) {
      entry.resolve(disposition);
    }
  }

  void _stopTrackingPointer(int pointer) {
    if (_trackedPointers.remove(pointer)) {
      GestureBinding.instance.pointerRouter.removeRoute(pointer, _handleEvent);
    }
    _initialPositions.remove(pointer);
  }

  void _stopTrackingAll() {
    for (final pointer in List<int>.from(_trackedPointers)) {
      GestureBinding.instance.pointerRouter.removeRoute(pointer, _handleEvent);
    }
    _trackedPointers.clear();
    _initialPositions.clear();
  }

  void _resetCurrentTapState() {
    _downPointers.clear();
    _stopTrackingAll();
    _entries.clear();
    _maxConcurrentPointers = 0;
    _tapStartTimestamp = null;
    _currentTapInvalid = false;
  }

  void _resetDoubleTapState() {
    _firstTapCompleted = false;
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;
  }

  @override
  void acceptGesture(int pointer) {
    _entries.remove(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _entries.remove(pointer);
    _downPointers.remove(pointer);
    _stopTrackingPointer(pointer);
    if (_downPointers.isEmpty) {
      _resetCurrentTapState();
    }
  }

  @override
  void dispose() {
    _resetDoubleTapState();
    _resolveAll(GestureDisposition.rejected);
    _resetCurrentTapState();
    super.dispose();
  }

  @override
  String get debugDescription => 'two finger double tap';
}
