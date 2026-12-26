import 'dart:io' show Platform;

import 'package:PiliPlus/models/common/theme/app_icon_type.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';

abstract final class AppIconUtils {
  static const _channel = MethodChannel('com.example.pilinara/app_icon');

  static Future<AppIconType> getAppIcon() async {
    if (!PlatformUtils.isMobile) {
      return AppIconType.defaultIcon;
    }
    try {
      final id = await _channel.invokeMethod<String>('getAppIcon');
      final type = AppIconType.fromId(id);
      if (Pref.appIcon != type.id) {
        await GStorage.setting.put(SettingBoxKey.appIcon, type.id);
      }
      return type;
    } catch (_) {
      return AppIconType.fromId(Pref.appIcon);
    }
  }

  static Future<bool> setAppIcon(AppIconType type) async {
    if (!PlatformUtils.isMobile) return false;
    try {
      final ok =
          await _channel.invokeMethod<bool>('setAppIcon', {'icon': type.id}) ??
          false;
      if (ok) {
        await GStorage.setting.put(SettingBoxKey.appIcon, type.id);
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isPinShortcutSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isPinShortcutSupported') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> createCustomShortcut({
    required String label,
    required String iconPath,
    bool adaptive = false,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'createCustomShortcut',
            {
              'label': label,
              'iconPath': iconPath,
              'adaptive': adaptive,
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
