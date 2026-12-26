import 'dart:math' as math;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:material_ui/material_ui.dart';

const double kDesktopTitleBarHeight = 36.0;

/// Windows / Linux 关闭系统标题栏时的全局融合窗框。
///
/// 全屏或桌面小窗下自动收起标题栏；显示标题栏时同步缩减下方内容的
/// [MediaQueryData.size.height]，确保下游页面与浮层视口高度精确。
class DesktopWindowFrame extends StatelessWidget {
  const DesktopWindowFrame({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = WindowController.instance;
    if (!controller.useCustomTitleBar) {
      return child;
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.isFullScreenNotifier,
        controller.isDesktopPipNotifier,
      ]),
      builder: (context, child) {
        final hideTitleBar =
            controller.isFullScreenNotifier.value ||
            controller.isDesktopPipNotifier.value;
        if (hideTitleBar) {
          return child!;
        }

        final mediaQuery = MediaQuery.of(context);
        final contentHeight = math.max(
          0.0,
          mediaQuery.size.height - kDesktopTitleBarHeight,
        );

        return Column(
          children: [
            const DesktopTitleBar(),
            Expanded(
              child: MediaQuery(
                data: mediaQuery.copyWith(
                  size: Size(mediaQuery.size.width, contentHeight),
                ),
                child: child!,
              ),
            ),
          ],
        );
      },
      child: child,
    );
  }
}

class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({super.key});

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar>
    with WidgetsBindingObserver {
  final GlobalKey _maximizeBtnKey = GlobalKey();
  bool _boundsSyncScheduled = false;
  double? _lastLayoutWidth;

  WindowController get _controller => WindowController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.windowAttachedNotifier.addListener(_scheduleBoundsSync);
    _scheduleBoundsSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleBoundsSync();
  }

  @override
  void didChangeMetrics() {
    _scheduleBoundsSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.windowAttachedNotifier.removeListener(_scheduleBoundsSync);
    _controller.updateMaximizeButtonBounds(null);
    super.dispose();
  }

  void _scheduleBoundsSync() {
    if (_boundsSyncScheduled || !mounted) return;
    _boundsSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _boundsSyncScheduled = false;
      _syncMaximizeButtonBounds();
    });
  }

  void _syncMaximizeButtonBounds() {
    if (!mounted) return;
    final box =
        _maximizeBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final topLeft = box.localToGlobal(Offset.zero);
    _controller.updateMaximizeButtonBounds(topLeft & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final iconCacheSize = (18 * dpr).round().clamp(18, 128);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (_lastLayoutWidth != constraints.maxWidth) {
          _lastLayoutWidth = constraints.maxWidth;
          _scheduleBoundsSync();
        }
        return Material(
          color: colorScheme.surface,
          child: SizedBox(
            height: kDesktopTitleBarHeight,
            width: double.infinity,
            child: ValueListenableBuilder<bool>(
              valueListenable: _controller.isFocusedNotifier,
              builder: (context, isFocused, child) => AnimatedOpacity(
                opacity: isFocused ? 1.0 : 0.58,
                duration: const Duration(milliseconds: 150),
                child: child,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanStart: (_) => _controller.startDragging(),
                      onDoubleTap: _controller.performTitleBarDoubleClick,
                      onSecondaryTapDown: (details) =>
                          _controller.showSystemMenu(details.globalPosition),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          children: [
                            Image.asset(
                              Assets.logoLarge,
                              width: 18,
                              height: 18,
                              cacheWidth: iconCacheSize,
                              cacheHeight: iconCacheSize,
                              filterQuality: FilterQuality.medium,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                Constants.appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: colorScheme.onSurfaceVariant,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 3,
                      children: [
                        _WindowCaptionButton(
                          label: '最小化',
                          kind: _CaptionIconKind.minimize,
                          colorScheme: colorScheme,
                          onTap: _controller.minimize,
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _controller.isMaximizedNotifier,
                          builder: (context, isMaximized, _) =>
                              _WindowCaptionButton(
                                key: _maximizeBtnKey,
                                label: isMaximized ? '向下还原' : '最大化',
                                kind: isMaximized
                                    ? _CaptionIconKind.restore
                                    : _CaptionIconKind.maximize,
                                colorScheme: colorScheme,
                                onTap: _controller.toggleMaximize,
                              ),
                        ),
                        _WindowCaptionButton(
                          label: '关闭',
                          kind: _CaptionIconKind.close,
                          colorScheme: colorScheme,
                          isClose: true,
                          onTap: _controller.requestClose,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _CaptionIconKind { minimize, maximize, restore, close }

class _WindowCaptionButton extends StatefulWidget {
  const _WindowCaptionButton({
    super.key,
    required this.label,
    required this.kind,
    required this.colorScheme,
    required this.onTap,
    this.isClose = false,
  });

  final String label;
  final _CaptionIconKind kind;
  final ColorScheme colorScheme;
  final VoidCallback onTap;
  final bool isClose;

  @override
  State<_WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<_WindowCaptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    final Color bgColor;
    final Color iconColor;

    if (widget.isClose) {
      if (_pressed) {
        bgColor = cs.error.withValues(alpha: 0.85);
        iconColor = cs.onError;
      } else if (_hovered) {
        bgColor = cs.error;
        iconColor = cs.onError;
      } else {
        bgColor = Colors.transparent;
        iconColor = cs.onSurfaceVariant;
      }
    } else {
      if (_pressed) {
        bgColor = cs.onSurface.withValues(alpha: 0.14);
        iconColor = cs.onSurface;
      } else if (_hovered) {
        bgColor = cs.onSurface.withValues(alpha: 0.08);
        iconColor = cs.onSurface;
      } else {
        bgColor = Colors.transparent;
        iconColor = cs.onSurfaceVariant;
      }
    }

    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 34,
            height: 28,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: const BorderRadius.all(Radius.circular(8)),
            ),
            alignment: Alignment.center,
            child: CustomPaint(
              size: const Size.square(12),
              painter: _CaptionIconPainter(
                kind: widget.kind,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionIconPainter extends CustomPainter {
  const _CaptionIconPainter({
    required this.kind,
    required this.color,
  });

  final _CaptionIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (kind) {
      case _CaptionIconKind.minimize:
        final y = size.height * 0.5;
        canvas.drawLine(Offset(1.5, y), Offset(size.width - 1.5, y), paint);
      case _CaptionIconKind.maximize:
        canvas.drawRRect(
          RRect.fromLTRBR(
            1.5,
            1.5,
            size.width - 1.5,
            size.height - 1.5,
            const Radius.circular(1.8),
          ),
          paint,
        );
      case _CaptionIconKind.restore:
        final front = RRect.fromLTRBR(
          1.5,
          3.5,
          size.width - 3.5,
          size.height - 1.5,
          const Radius.circular(1.4),
        );
        canvas.drawRRect(front, paint);
        final backPath = Path()
          ..moveTo(3.5, 3.5)
          ..lineTo(3.5, 2.5)
          ..quadraticBezierTo(3.5, 1.5, 4.5, 1.5)
          ..lineTo(size.width - 2.5, 1.5)
          ..quadraticBezierTo(size.width - 1.5, 1.5, size.width - 1.5, 2.5)
          ..lineTo(size.width - 1.5, size.height - 4.5)
          ..quadraticBezierTo(
            size.width - 1.5,
            size.height - 3.5,
            size.width - 2.5,
            size.height - 3.5,
          )
          ..lineTo(size.width - 3.5, size.height - 3.5);
        canvas.drawPath(backPath, paint);
      case _CaptionIconKind.close:
        canvas
          ..drawLine(
            const Offset(2.0, 2.0),
            Offset(size.width - 2.0, size.height - 2.0),
            paint,
          )
          ..drawLine(
            Offset(size.width - 2.0, 2.0),
            Offset(2.0, size.height - 2.0),
            paint,
          );
    }
  }

  @override
  bool shouldRepaint(_CaptionIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
