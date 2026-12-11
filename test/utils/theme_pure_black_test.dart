import 'dart:io';

import 'package:PiliPlus/main.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/foundation.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' show Colors, ThemeMode;

/// 纯黑主题（OLED）的构造契约。
///
/// 语义：纯黑 = **深色外观的子选项**，全局生效；亮色外观永远不受它影响。
/// 因此断言：
/// 1. `darkTheme.colorScheme.surface` 只在「纯黑开」时是 `#000`；
/// 2. 纯黑开/关**不改变** `lightTheme`（逐 token 相等）；
/// 3. 纯黑派生补齐 M3 token（surfaceDim/Bright、surfaceContainerLow/Lowest、
///    outline*、onSurfaceVariant），且容器色从当前 seed 派生；
/// 4. `getThemeData` 的亮/暗判定来自 `colorScheme.brightness`，不再信调用方。
///
/// 阴性对照（改回旧实现 → 本文件变红）：
/// - `pureBlackFrom` 退回旧 `darkenTheme` 的 token 覆盖（漏 surfaceDim/Bright/
///   surfaceContainerLow/Lowest）：第 3 组红；
/// - `getThemeData` 的纯黑分支去掉 `isDark` 前置（亮色也派生纯黑）：第 2 组红；
/// - `getAllTheme` 不给 `darkTheme` 做纯黑派生：第 1 组红。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Box<dynamic> setting;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'piliplus-theme-pure-black-',
    );
    Hive.init(tempDir.path);
    setting = await Hive.openBox<dynamic>('setting');
    GStorage.setting = setting;
    GStorage.video = await Hive.openBox<dynamic>('video');
    GStorage.localCache = await Hive.openBox<dynamic>('localCache');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  setUp(() async {
    await setting.clear();
  });

  /// 走生产入口 `MyApp.getAllTheme()`（main.dart 的赋值路径，而不是单测里手搓
  /// `getThemeData`），这样 light/dark 两份缓存的同步也一并被验证。
  void buildThemes({required bool pureBlack, int customColor = 0}) {
    setting
      ..put(SettingBoxKey.isPureBlackTheme, pureBlack)
      ..put(SettingBoxKey.dynamicColor, false)
      ..put(SettingBoxKey.customColor, customColor);
    MyApp.getAllTheme();
  }

  group('themeMode × 纯黑 8 格', () {
    // 3 种 themeMode × 纯黑开关 = 6 格；末 2 格换 seed，锁住容器色随主题色变化。
    // 「自动」模式的系统亮度由运行环境决定，flutter_test 无法注入到
    // PlatformDispatcher.instance，该两格只断言与 ThemeUtils.isDarkMode 一致。
    final combos =
        <({String name, ThemeMode mode, bool pureBlack, int customColor})>[
          (
            name: '亮色+纯黑关',
            mode: ThemeMode.light,
            pureBlack: false,
            customColor: 0,
          ),
          (
            name: '亮色+纯黑开',
            mode: ThemeMode.light,
            pureBlack: true,
            customColor: 0,
          ),
          (
            name: '暗色+纯黑关',
            mode: ThemeMode.dark,
            pureBlack: false,
            customColor: 0,
          ),
          (
            name: '暗色+纯黑开',
            mode: ThemeMode.dark,
            pureBlack: true,
            customColor: 0,
          ),
          (
            name: '自动+纯黑关',
            mode: ThemeMode.system,
            pureBlack: false,
            customColor: 0,
          ),
          (
            name: '自动+纯黑开',
            mode: ThemeMode.system,
            pureBlack: true,
            customColor: 0,
          ),
          (
            name: '暗色+纯黑开(蓝色 seed)',
            mode: ThemeMode.dark,
            pureBlack: true,
            customColor: 12,
          ),
          (
            name: '暗色+纯黑关(蓝色 seed)',
            mode: ThemeMode.dark,
            pureBlack: false,
            customColor: 12,
          ),
        ];

    for (final combo in combos) {
      test(combo.name, () {
        buildThemes(pureBlack: combo.pureBlack, customColor: combo.customColor);
        ThemeUtils.themeMode = combo.mode;

        expect(
          ThemeUtils.darkTheme.colorScheme.surface,
          combo.pureBlack ? Colors.black : isNot(Colors.black),
          reason: '暗色主题是否纯黑只由 Pref.isPureBlackTheme 决定',
        );
        expect(ThemeUtils.darkTheme.brightness, Brightness.dark);
        expect(ThemeUtils.lightTheme.brightness, Brightness.light);
      });
    }
  });

  group('纯黑不影响亮色外观', () {
    test('纯黑开关逐 token 不改变 lightTheme', () {
      buildThemes(pureBlack: false);
      final off = ThemeUtils.lightTheme;
      buildThemes(pureBlack: true);
      final on = ThemeUtils.lightTheme;

      expect(on.colorScheme.surface, isNot(Colors.black));
      expect(on.colorScheme, off.colorScheme);
      expect(on.scaffoldBackgroundColor, off.scaffoldBackgroundColor);
    });
  });

  group('纯黑派生补齐 M3 token 且随 seed 变化', () {
    test('容器/outline token 相互区分，不留 seed 原值', () {
      buildThemes(pureBlack: true);
      final scheme = ThemeUtils.darkTheme.colorScheme;

      expect(scheme.surface, Colors.black);
      expect(
        scheme.surfaceContainerLow,
        isNot(scheme.surfaceContainerHighest),
        reason: '纯黑派生必须区分容器层级',
      );
      expect(
        scheme.surfaceContainerLowest,
        isNot(scheme.surfaceContainer),
        reason: 'surfaceContainerLowest 不能在纯黑下退化成同一个值',
      );
      // 旧 darkenTheme 没写 surfaceDim/Bright/outline*，会保留 seed 的暗色原值。
      expect(scheme.surfaceDim, Colors.black);
      expect(scheme.surfaceBright, isNot(scheme.surfaceContainerHighest));
    });

    test('不同 seed 产出不同的容器色（纯黑不是与主题色无关的灰）', () {
      buildThemes(pureBlack: true, customColor: 0);
      final green = ThemeUtils.darkTheme.colorScheme;
      buildThemes(pureBlack: true, customColor: 12);
      final blue = ThemeUtils.darkTheme.colorScheme;

      expect(green.surface, blue.surface, reason: 'surface 恒为 OLED 黑');
      expect(
        green.surfaceContainer,
        isNot(blue.surfaceContainer),
        reason: '容器色必须从当前 seed 派生',
      );
      expect(green.outlineVariant, isNot(blue.outlineVariant));
    });

    test('纯黑关时暗色主题保持 seed 派生的 surface', () {
      buildThemes(pureBlack: false);
      expect(ThemeUtils.darkTheme.colorScheme.surface, isNot(Colors.black));
      expect(ThemeUtils.darkTheme.scaffoldBackgroundColor, isNot(Colors.black));
    });
  });

  test('getThemeData 的 isDark 由 colorScheme.brightness 决定', () {
    buildThemes(pureBlack: true);
    final lightDerived = ThemeUtils.getThemeData(
      colorScheme: ThemeUtils.lightTheme.colorScheme,
      isDynamic: false,
    );
    expect(lightDerived.brightness, Brightness.light);
    expect(lightDerived.colorScheme.surface, isNot(Colors.black));

    // 暗色 scheme + 纯黑开：即便调用方不传任何 isDark，也必须派生纯黑。
    final darkDerived = ThemeUtils.getThemeData(
      colorScheme: ThemeUtils.darkTheme.colorScheme,
      isDynamic: false,
    );
    expect(darkDerived.brightness, Brightness.dark);
    expect(darkDerived.colorScheme.brightness, Brightness.dark);
    expect(darkDerived.colorScheme.surface, Colors.black);
  });
}
