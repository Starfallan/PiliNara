import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/video/models/black_bar_geometry.dart';
import 'package:PiliPlus/pages/video/models/pane_geometry.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

class VideoPaneResizer extends StatefulWidget {
  const VideoPaneResizer({
    super.key,
    required this.enabled,
    required this.automaticWidth,
    this.minRightWidth = VideoPaneGeometry.defaultMinRightWidth,
    required this.hasIntro,
    required this.readRatio,
    required this.saveRatio,
    required this.readShowDragHandle,
    required this.saveShowDragHandle,
    required this.onSaveError,
    required this.builder,
    this.fitRatio,
    this.overrideRatio,
    this.onOverrideRatioChanged,
  });

  final bool enabled;
  final double automaticWidth;
  final double minRightWidth;
  final bool hasIntro;
  final double? Function() readRatio;
  final Future<void> Function(double?) saveRatio;
  final bool Function() readShowDragHandle;
  final Future<void> Function(bool) saveShowDragHandle;
  final VoidCallback onSaveError;
  final Widget Function(double width, Size size, bool highlightRightPane) builder;
  final double? fitRatio;
  final double? overrideRatio;
  final ValueChanged<double?>? onOverrideRatioChanged;

  @override
  State<VideoPaneResizer> createState() => VideoPaneResizerState();
}

class VideoPaneResizerState extends State<VideoPaneResizer> {
  static const _mobileHitWidth = 28.0;
  static const _mobileHitHeight = 72.0;

  late double? _savedRatio = widget.readRatio();
  late bool _savedShowDragHandle = widget.readShowDragHandle();
  double? _draftRatio;
  bool? _draftShowDragHandle;
  bool _editing = false;
  bool _dragging = false;
  bool _hovered = false;
  Timer? _hoverTimer;
  bool _pressed = false;
  bool _saving = false;
  double _dragOrigin = 0;
  double _dragWidth = 0;
  final Set<int> _pointers = {};
  bool _interrupted = false;
  VideoPaneGeometry? _geometry;
  DialogRoute<void>? _dialog;
  double? _fitPreviewWidth;
  bool _fitRestoreAutoDraft = false;

  bool get canAdjust => mounted && widget.enabled &&
      (_geometry?.canResize ?? false);
  double? get _ratio => _editing ? _draftRatio : _savedRatio;
  bool get _isFitMode => widget.fitRatio != null;

  LandscapeFitLayout _computeFitLayout(
    VideoPaneGeometry geometry, {
    double? previewLeftWidth,
  }) {
    return VideoBlackBarGeometry.resolveLandscapeFit(
      totalWidth: geometry.width,
      totalHeight: geometry.height,
      automaticWidth: geometry.automaticWidth,
      savedRatio: _savedRatio,
      overrideRatio: previewLeftWidth != null
          ? previewLeftWidth / geometry.width
          : widget.overrideRatio,
      fitRatio: widget.fitRatio,
      hasIntro: geometry.minIntroHeight > 0,
      minRightWidth: widget.minRightWidth,
    );
  }

  double _autoFitLeftWidth(VideoPaneGeometry geometry) =>
      _computeFitLayout(geometry).leftColumnWidth;

  LandscapeFitLayout _fitTargetLayout(VideoPaneGeometry geometry) {
    final preview = _fitPreviewWidth;
    if (_editing && preview != null) {
      return _computeFitLayout(geometry, previewLeftWidth: preview);
    }
    return _computeFitLayout(geometry);
  }

  bool get _showDragHandle => _editing && _draftShowDragHandle != null
      ? _draftShowDragHandle!
      : _savedShowDragHandle;

  bool _isMobile(BuildContext context) => switch (Theme.of(context).platform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  void _startHover() {
    _hoverTimer?.cancel();
    _hoverTimer = Timer(const Duration(milliseconds: 150), () {
      _hoverTimer = null;
      setState(() => _hovered = true);
    });
  }

  void _clearHover() {
    _hoverTimer?.cancel();
    _hoverTimer = null;
    _hovered = false;
  }

  @override
  void didUpdateWidget(VideoPaneResizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _cancelEditing();
    if (!_editing && !_saving) {
      _savedRatio = widget.readRatio();
      _savedShowDragHandle = widget.readShowDragHandle();
    }
  }

  void cancelEditing() {
    if (mounted) setState(_cancelEditing);
  }

  void _cancelEditing() {
    _editing = false;
    _dragging = false;
    _pressed = false;
    _draftRatio = null;
    _draftShowDragHandle = null;
    _interrupted = true;
    _fitPreviewWidth = null;
    _fitRestoreAutoDraft = false;
    final dialog = _dialog;
    _dialog = null;
    if (dialog != null) {
      // 可在布局或 dispose 中触发；只移除自己的 route，不关闭后来打开的页面。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = dialog.navigator;
        if (navigator != null && dialog.isActive) navigator.removeRoute(dialog);
      });
    }
  }

  @override
  void dispose() {
    _clearHover();
    _cancelEditing();
    super.dispose();
  }

  Future<void> _save(double? ratio, {bool? showDragHandle}) async {
    _saving = true;
    try {
      await widget.saveRatio(ratio);
      if (mounted) setState(() => _savedRatio = ratio);
      if (showDragHandle != null && showDragHandle != _savedShowDragHandle) {
        await widget.saveShowDragHandle(showDragHandle);
        if (mounted) setState(() => _savedShowDragHandle = showDragHandle);
      }
    } finally {
      _saving = false;
    }
  }

  Future<void> _finishDrag() async {
    if (!_dragging) return;
    final ratio = _draftRatio;
    _fitPreviewWidth = null;
    _fitRestoreAutoDraft = false;
    setState(() {
      _dragging = false;
      _pressed = false;
      if (_isFitMode) {
        _editing = false;
        _draftRatio = null;
      }
    });
    if (_isFitMode) {
      widget.onOverrideRatioChanged?.call(ratio);
      return;
    }
    try {
      await _save(ratio);
    } catch (_) {
      if (mounted) widget.onSaveError();
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> showRatioDialog() async {
    if (!canAdjust || _dialog != null || _saving || _dragging) return;
    final geometry = _geometry!;
    final isMobile = _isMobile(context);
    _fitPreviewWidth = null;
    _fitRestoreAutoDraft = false;
    final initialRatio = _isFitMode
        ? geometry.ratioForWidth(_fitTargetLayout(geometry).leftColumnWidth)
        : _savedRatio;
    setState(() {
      _savedRatio = widget.readRatio();
      _savedShowDragHandle = widget.readShowDragHandle();
      _draftRatio = initialRatio;
      _draftShowDragHandle = _savedShowDragHandle;
      _editing = true;
    });
    late final DialogRoute<void> dialog;
    final navigator = Navigator.of(context, rootNavigator: true);
    dialog = DialogRoute<void>(
      context: context,
      requestFocus: true,
      barrierColor: Colors.black12,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (context) => _PaneRatioDialog(
        geometry: geometry,
        initialRatio: initialRatio,
        autoFitRatio: _isFitMode
            ? geometry.ratioForWidth(_autoFitLeftWidth(geometry))
            : null,
        isMobile: isMobile,
        initialShowDragHandle: _savedShowDragHandle,
        onPreview: (ratio) {
          if (mounted && identical(_dialog, dialog)) {
            setState(() {
              if (_isFitMode) {
                if (ratio == null) {
                  _fitRestoreAutoDraft = true;
                  _fitPreviewWidth = _autoFitLeftWidth(geometry);
                  _draftRatio = geometry.ratioForWidth(_fitPreviewWidth!);
                } else {
                  _fitRestoreAutoDraft = false;
                  _fitPreviewWidth = geometry.leftWidth(ratio);
                  _draftRatio = ratio;
                }
              } else {
                _draftRatio = ratio;
              }
            });
          }
        },
        onPreviewShowDragHandle: (show) {
          if (mounted && identical(_dialog, dialog)) {
            setState(() => _draftShowDragHandle = show);
          }
        },
        onSave: (ratio, showDragHandle) async {
          if (!canAdjust || !identical(_dialog, dialog)) return;
          if (_isFitMode) {
            final nextOverride = _fitRestoreAutoDraft
                ? null
                : (_draftRatio ?? ratio);
            _fitPreviewWidth = null;
            _fitRestoreAutoDraft = false;
            setState(() {
              _editing = false;
              _draftRatio = null;
            });
            widget.onOverrideRatioChanged?.call(nextOverride);
            if (dialog.isCurrent) dialog.navigator?.pop();
            return;
          }
          await _save(
            ratio,
            showDragHandle: isMobile ? showDragHandle : null,
          );
          if (dialog.isCurrent) dialog.navigator?.pop();
        },
      ),
    );
    _dialog = dialog;
    try {
      await navigator.push(dialog);
    } finally {
      if (mounted && identical(_dialog, dialog)) {
        _fitPreviewWidth = null;
        _fitRestoreAutoDraft = false;
        setState(() {
          _dialog = null;
          _editing = false;
          _draftShowDragHandle = null;
        });
      }
    }
  }

  Widget _buildDragInteractive({
    required VideoPaneGeometry geometry,
    required double width,
    required Widget child,
  }) => Semantics(
    label: '页面比例',
    value: '左侧 ${(width / geometry.width * 100).round()}%',
    onTap: showRatioDialog,
    child: Listener(
      onPointerDown: (event) {
        if (_pointers.isEmpty) _interrupted = false;
        _pointers.add(event.pointer);
        if (_pointers.length > 1) cancelEditing();
      },
      onPointerUp: (event) => _pointers.remove(event.pointer),
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        cancelEditing();
      },
      child: GestureDetector(
        key: const ValueKey('video-pane-divider'),
        behavior: HitTestBehavior.opaque,
        supportedDevices: const {
          PointerDeviceKind.mouse, PointerDeviceKind.touch,
          PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus,
        },
        onHorizontalDragDown: (_) {
          if (!_saving) setState(() => _pressed = true);
        },
        onHorizontalDragStart: (details) {
          if (_saving || _dialog != null || _interrupted) return;
          setState(() {
            _editing = _dragging = true;
            _draftRatio = geometry.ratioForWidth(width);
            _dragOrigin = details.globalPosition.dx;
            _dragWidth = width;
            if (_isFitMode) {
              _fitPreviewWidth = width;
              _fitRestoreAutoDraft = false;
            }
          });
        },
        onHorizontalDragUpdate: (details) {
          if (!_dragging) return;
          final nextWidth =
              _dragWidth + details.globalPosition.dx - _dragOrigin;
          setState(() {
            _draftRatio = geometry.ratioForWidth(nextWidth);
            if (_isFitMode) {
              _fitPreviewWidth = nextWidth
                  .clamp(0.0, geometry.width)
                  .toDouble();
              _fitRestoreAutoDraft = false;
            }
          });
        },
        onHorizontalDragEnd: (_) => _finishDrag(),
        onHorizontalDragCancel: () {
          if (!_saving) setState(_cancelEditing);
        },
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final geometry = VideoPaneGeometry(
        width: constraints.maxWidth,
        height: constraints.maxHeight,
        automaticWidth: widget.automaticWidth,
        minRightWidth: widget.minRightWidth,
        minIntroHeight: widget.hasIntro
            ? VideoPaneGeometry.defaultMinIntroHeight
            : 0,
        videoAspectRatio: widget.fitRatio ?? VideoPaneGeometry.aspectRatio,
      );
      if (_geometry case final previous?) {
        if (!geometry.sameBounds(previous)) _cancelEditing();
      }
      _geometry = geometry;
      final active = canAdjust;
      final isMobile = _isMobile(context);
      if (!active || isMobile) _clearHover();
      if (!_isFitMode) {
        final width = active
            ? geometry.leftWidth(_ratio)
            : widget.automaticWidth;
        return _buildBody(
          width: width,
          geometry: geometry,
          active: active,
          isMobile: isMobile,
          constraints: constraints,
        );
      }
      if (!active) {
        return _buildBody(
          width: widget.automaticWidth,
          geometry: geometry,
          active: active,
          isMobile: isMobile,
          constraints: constraints,
        );
      }
      final targetLayout = _fitTargetLayout(geometry);
      final targetWidth = targetLayout.leftColumnWidth;
      if (_editing) {
        return _buildBody(
          width: targetWidth,
          geometry: geometry,
          active: active,
          isMobile: isMobile,
          constraints: constraints,
        );
      }
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: targetWidth),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) {
          return _buildBody(
            width: value,
            geometry: geometry,
            active: active,
            isMobile: isMobile,
            constraints: constraints,
          );
        },
      );
    },
  );

  Widget _buildBody({
    required double width,
    required VideoPaneGeometry geometry,
    required bool active,
    required bool isMobile,
    required BoxConstraints constraints,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final mobileHandleVisible = active && isMobile && _showDragHandle;
    final mobileHandleActive = mobileHandleVisible && (_pressed || _dragging);
    Widget? overlay;
    if (active && !isMobile) {
      final highlighted = _hovered || _pressed || _dragging;
      overlay = Positioned(
        left: width,
        top: 0,
        bottom: 0,
        width: 10,
        child: SizedBox(
          height: constraints.maxHeight,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            onEnter: (_) => _startHover(),
            onExit: (_) => setState(_clearHover),
            child: _buildDragInteractive(
              geometry: geometry,
              width: width,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: AnimatedContainer(
                      key: const ValueKey('video-pane-line'),
                      duration: _pressed || _dragging
                          ? Duration.zero
                          : const Duration(milliseconds: 100),
                      curve: Curves.easeOut,
                      width: highlighted ? 2 : 1,
                      color: highlighted
                          ? colorScheme.primary
                          : colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } else if (mobileHandleVisible) {
      final hitLeft = (width - 8.0)
          .clamp(0.0, math.max(0.0, constraints.maxWidth - _mobileHitWidth))
          .toDouble();
      final hitTop = math.max(
        0.0,
        (constraints.maxHeight - _mobileHitHeight) / 2,
      );
      final pillCenterX = (width + 4.0 - hitLeft)
          .clamp(4.0, _mobileHitWidth - 4.0)
          .toDouble();
      overlay = Positioned(
        left: hitLeft,
        top: hitTop,
        width: _mobileHitWidth,
        height: _mobileHitHeight,
        child: _buildDragInteractive(
          geometry: geometry,
          width: width,
          child: Stack(
            children: [
              Positioned(
                left: pillCenterX - 4,
                top: 0,
                bottom: 0,
                width: 8,
                child: Center(
                  child: AnimatedContainer(
                    key: const ValueKey('video-pane-handle'),
                    duration: const Duration(milliseconds: 220),
                    curve: mobileHandleActive
                        ? Curves.easeOutBack
                        : Curves.easeOutCubic,
                    width: mobileHandleActive ? 5 : 3,
                    height: mobileHandleActive ? 44 : 28,
                    decoration: BoxDecoration(
                      color: mobileHandleActive
                          ? colorScheme.primary
                          : colorScheme.outline.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.builder(width, constraints.biggest, mobileHandleActive),
        ?overlay,
      ],
    );
  }
}

class _PaneRatioDialog extends StatefulWidget {
  const _PaneRatioDialog({
    required this.geometry,
    required this.initialRatio,
    required this.autoFitRatio,
    required this.isMobile,
    required this.initialShowDragHandle,
    required this.onPreview,
    required this.onPreviewShowDragHandle,
    required this.onSave,
  });

  final VideoPaneGeometry geometry;
  final double? initialRatio;
  final double? autoFitRatio;
  final bool isMobile;
  final bool initialShowDragHandle;
  final ValueChanged<double?> onPreview;
  final ValueChanged<bool> onPreviewShowDragHandle;
  final Future<void> Function(double?, bool) onSave;

  @override
  State<_PaneRatioDialog> createState() => _PaneRatioDialogState();
}

class _PaneRatioDialogState extends State<_PaneRatioDialog> {
  late double? _ratio = widget.initialRatio;
  late bool _showDragHandle = widget.initialShowDragHandle;
  bool _restoredAuto = false;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    setState(() { _saving = true; _failed = false; });
    try {
      await widget.onSave(_ratio, _showDragHandle);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final geometry = widget.geometry;
    final value = (geometry.leftWidth(_ratio) / geometry.width)
        .clamp(geometry.minRatio, geometry.maxRatio)
        .toDouble();
    final percent = (value * 100).round();
    final isDefault = widget.autoFitRatio != null
        ? _restoredAuto
        : _ratio == null;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        alignment: Alignment.bottomRight,
        scrollable: true,
        title: const Text('页面比例'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${isDefault ? '默认 · ' : ''}左侧 $percent% · 右侧 ${100 - percent}%'),
              Slider(
                autofocus: true,
                min: geometry.minRatio,
                max: geometry.maxRatio,
                value: value,
                label: '$percent%',
                semanticFormatterCallback: (value) => '左侧 ${(value * 100).round()}%',
                onChanged: _saving ? null : (value) {
                  setState(() {
                    _ratio = value;
                    _restoredAuto = false;
                  });
                  widget.onPreview(value);
                },
              ),
              const Text('调节范围受窗口大小限制，保留简介和右侧内容的显示空间。'),
              if (widget.isMobile) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const ValueKey('video-pane-handle-switch'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('显示侧栏拖动指示条'),
                  value: _showDragHandle,
                  onChanged: _saving
                      ? null
                      : (value) {
                          setState(() => _showDragHandle = value);
                          widget.onPreviewShowDragHandle(value);
                        },
                ),
              ],
              if (_failed) Text('保存失败，请重试',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving
                ? null
                : () {
                    final autoRatio = widget.autoFitRatio;
                    if (autoRatio != null) {
                      setState(() {
                        _ratio = autoRatio;
                        _restoredAuto = true;
                      });
                      widget.onPreview(null);
                    } else {
                      setState(() {
                        _ratio = null;
                        _restoredAuto = true;
                      });
                      widget.onPreview(null);
                    }
                  },
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '保存中' : '完成'),
          ),
        ],
      ),
    );
  }
}
