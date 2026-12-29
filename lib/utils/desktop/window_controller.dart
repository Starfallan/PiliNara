import 'dart:async' show Timer;
import 'dart:io' show Platform;
import 'dart:ui' show Offset, Rect;

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:nativeapi/nativeapi.dart';

class WindowController {
  WindowController._();
  static WindowController get instance => _instance;
  static final WindowController _instance = WindowController._();

  int? _windowId;
  Window? _window;
  Window? get window => _window;

  /// Windows / Linux 关闭系统标题栏时启用内置融合标题栏（macOS 走原生
  /// contentUnderTitleBar）。由于开关需重启生效，启动期冻结避免半切换态。
  late final bool useCustomTitleBar =
      (Platform.isWindows || Platform.isLinux) && !Pref.showWindowTitleBar;

  final ValueNotifier<bool> isMaximizedNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isFocusedNotifier = ValueNotifier(true);
  final ValueNotifier<bool> isFullScreenNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isDesktopPipNotifier = ValueNotifier(false);
  final ValueNotifier<int> windowAttachedNotifier = ValueNotifier(0);

  double? _opacity;
  Rectangle? _lastMaximizeButtonBounds;

  final _setting = GStorage.setting;
  bool _isMaximized = false;
  set windowMaximizedPref(bool value) {
    _setting.put(SettingBoxKey.isWindowMaximized, value);
  }

  Timer? _moveTimer;
  Timer? _resizeTimer;
  static const _kDuration = Duration(milliseconds: 200);

  late bool minimizeOnExit = Pref.minimizeOnExit;
  late bool pauseOnMinimize = Pref.pauseOnMinimize;
  late bool isPlaying = false;

  void init() {
    assert(_window == null);

    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    _window = window;
    _windowId = window.addListener(_windowListener);
    _isMaximized = window.isMaximized;
    isMaximizedNotifier.value = _isMaximized;
    isFocusedNotifier.value = window.isFocused;
    isFullScreenNotifier.value = window.isFullScreen;
    windowAttachedNotifier.value++;
  }

  void _windowListener(WindowEvent event) {
    switch (event) {
      case WindowFocusedEvent():
        isFocusedNotifier.value = true;
        // https://github.com/leanflutter/window_manager/issues/571
        _setOpacityOnWindows(1.0);
        break;
      case WindowBlurredEvent():
        isFocusedNotifier.value = false;
        break;
      case WindowMinimizedEvent():
        break;
      case WindowMaximizedEvent():
        windowMaximizedPref = _isMaximized = true;
        isMaximizedNotifier.value = true;
        break;
      case WindowRestoredEvent():
        if (_isMaximized) {
          windowMaximizedPref = _isMaximized = false;
        }
        isMaximizedNotifier.value = false;
        break;
      case WindowMovedEvent():
        _moveTimer?.cancel();
        _moveTimer = Timer(_kDuration, onWindowMoved);
        break;
      case WindowResizedEvent():
        if (_window case final window?) {
          final maximized = window.isMaximized;
          if (isMaximizedNotifier.value != maximized) {
            isMaximizedNotifier.value = maximized;
          }
        }
        _resizeTimer?.cancel();
        _resizeTimer = Timer(_kDuration, onWindowResized);
        break;
      case WindowCreatedEvent():
        break;
      case WindowClosedEvent():
        break;
      case WindowEnteredFullScreenEvent():
        isFullScreenNotifier.value = true;
        break;
      case WindowExitedFullScreenEvent():
        isFullScreenNotifier.value = false;
        break;
      case WindowCloseRequestedEvent():
        event.request.cancel();
        requestClose();
        break;
      case WindowPropertyChangedEvent():
        break;
      case WindowOcclusionChangedEvent():
        break;
      case WindowDockedEvent():
        break;
      case WindowUndockedEvent():
        break;
      case WindowScaleFactorChangedEvent():
        break;
      case WindowDismissRequestedEvent():
        break;
      case WindowModifiersChangedEvent():
        break;
    }
  }

  void setFullScreenState(bool value) {
    isFullScreenNotifier.value = value;
  }

  void setDesktopPipState(bool value) {
    isDesktopPipNotifier.value = value;
  }

  void startDragging() {
    _window?.startDragging();
  }

  void minimize() {
    _window?.minimize();
  }

  void toggleMaximize() {
    final window = _window;
    if (window == null) return;
    if (window.isMaximized) {
      window.unmaximize();
    } else {
      window.maximize();
    }
  }

  void performTitleBarDoubleClick() {
    final window = _window;
    if (window == null) return;
    if (!window.performTitleBarDoubleClick()) {
      toggleMaximize();
    }
  }

  void showSystemMenu(Offset flutterLogicalPosition) {
    final window = _window;
    if (window == null || !Window.isSystemMenuSupported()) return;
    final scale = Pref.uiScale;
    window.showSystemMenu(
      Point(
        x: flutterLogicalPosition.dx * scale,
        y: flutterLogicalPosition.dy * scale,
      ),
    );
  }

  void updateMaximizeButtonBounds(Rect? flutterLogicalRect) {
    final window = _window;
    if (window == null ||
        !Platform.isWindows ||
        !Window.isMaximizeButtonBoundsSupported()) {
      return;
    }
    final Rectangle next;
    if (flutterLogicalRect == null || flutterLogicalRect.isEmpty) {
      next = const Rectangle(x: 0, y: 0, width: 0, height: 0);
    } else {
      final scale = Pref.uiScale;
      next = Rectangle(
        x: flutterLogicalRect.left * scale,
        y: flutterLogicalRect.top * scale,
        width: flutterLogicalRect.width * scale,
        height: flutterLogicalRect.height * scale,
      );
    }
    final prev = _lastMaximizeButtonBounds;
    if (prev != null &&
        prev.x == next.x &&
        prev.y == next.y &&
        prev.width == next.width &&
        prev.height == next.height) {
      return;
    }
    _lastMaximizeButtonBounds = next;
    window.setMaximizeButtonBounds(next);
  }

  void requestClose() {
    if (TrayController.instance.showTrayIcon && minimizeOnExit) {
      _hide();
    } else {
      onClose();
    }
  }

  void onWindowMoved() {
    final window = _window;
    if (window == null) return;
    // 全屏/最大化时窗口几何由合成器决定，写进配置会在下次启动被当成
    // 普通窗口尺寸恢复（phosh 等面板会因此被压住）。
    if (window.isFullScreen || window.isMaximized) return;
    if (PlPlayerController.instance?.updatePipBounds(window) ?? false) {
      return;
    }
    final position = window.position;
    _setting.put(SettingBoxKey.windowPosition, [position.x, position.y]);
  }

  void onWindowResized() {
    final window = _window;
    if (window == null) return;
    // 同上：全屏/最大化的尺寸不是用户设定的窗口尺寸。
    if (window.isFullScreen || window.isMaximized) return;
    if (PlPlayerController.instance?.updatePipBounds(window) ?? false) {
      return;
    }
    final bounds = window.bounds;
    _setting.putAll({
      SettingBoxKey.windowSize: [bounds.width, bounds.height],
      SettingBoxKey.windowPosition: [bounds.x, bounds.y],
    });
  }

  void _playIfNeeded() {
    if (pauseOnMinimize && isPlaying) {
      PlPlayerController.instance?.play();
    }
  }

  void _pauseIfNeeded() {
    if (pauseOnMinimize) {
      if (PlPlayerController.instance case final player?) {
        if (isPlaying = player.playerStatus.isPlaying) {
          player.pause();
        }
      } else {
        isPlaying = false;
      }
    }
  }

  Future<void> onClose() async {
    await GStorage.compact();
    await GStorage.close();
    TrayController.instance.dispose();
    DeviceUtils.exitApp();
  }

  void _setOpacityOnWindows(double opacity) {
    if (Platform.isWindows && _opacity != opacity) {
      _opacity = opacity;
      _window?.opacity = opacity;
    }
  }

  void _hide() {
    _pauseIfNeeded();
    // https://github.com/leanflutter/window_manager/issues/571
    _setOpacityOnWindows(0.0);
    _window?.hide();
  }

  void show() {
    _window
      ?..show()
      ..focus();
    _playIfNeeded();
  }

  void toggleVisibility() {
    final window = _window;
    if (window == null) return;
    window.isVisible ? _hide() : show();
  }

  void dispose() {
    _moveTimer?.cancel();
    _resizeTimer?.cancel();
    updateMaximizeButtonBounds(null);
    _lastMaximizeButtonBounds = null;
    if (_windowId case final id?) {
      _window?.removeListener(id);
      _windowId = null;
    }
    _window = null;
  }
}
