import 'dart:io';

import 'package:PiliPlus/main.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/foundation.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' show Colors, ThemeMode;

/// 强制深色页面（视频页 `darkVideoPage` / 直播间 / 定时关闭弹窗）的主题契约。
///
/// 语义：纯黑是深色外观的子选项，全局生效。这些页面食用**同一份**
/// `ThemeUtils.darkTheme` ⇒ 纯黑开时它们也纯黑，这是符合语义的；不引入
/// `plainDarkTheme`/`forcedDarkTheme` 特例。因此断言：
/// 1. 视频页/直播间的主题覆盖仍取自 `ThemeUtils.darkTheme`，全库不存在
///    `forcedDarkTheme` / `plainDarkTheme`（防止特例残留）；
/// 2. 视频页的 `darkVideoPage` 覆盖都被开关门控（`Pref.darkVideoPage` 是唯一
///    来源，亮色 App 里只有显式开启该开关才会出现深色/纯黑播放页）；
/// 3. 纯黑开时这些页面拿到的 `darkTheme` 就是纯黑（语义预期，不是 bug）。
///
/// 阴性对照（改回旧实现 → 本文件变红）：
/// - 重新引入 `ThemeUtils.forcedDarkTheme`/`plainDarkTheme`：第 1 组红；
/// - 视频页把 `darkVideoPage ?` 门控摘掉（无条件套 darkTheme）：第 2 组红。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Box<dynamic> setting;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-forced-dark-');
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

  void buildThemes({required bool pureBlack}) {
    setting
      ..put(SettingBoxKey.isPureBlackTheme, pureBlack)
      ..put(SettingBoxKey.darkVideoPage, true)
      ..put(SettingBoxKey.dynamicColor, false);
    MyApp.getAllTheme();
  }

  /// 视频页的 4 个主题入口（页面/弹层/回复/统一 mixin）。
  const videoThemeFiles = <String>[
    'lib/pages/video/view.dart',
    'lib/pages/video/controller.dart',
    'lib/pages/video/reply_new/view.dart',
    'lib/pages/video/widgets/header_mixin.dart',
  ];

  /// 直播域默认深色 + 定时关闭弹窗（直播态）。
  const liveThemeFiles = <String>[
    'lib/pages/live_room/view.dart',
    'lib/pages/live_room/widgets/bottom_control.dart',
    'lib/services/shutdown_timer_service.dart',
  ];

  group('强制深色页面食用同一份 darkTheme（无特例 API）', () {
    for (final path in [...videoThemeFiles, ...liveThemeFiles]) {
      test('$path 引用 ThemeUtils.darkTheme', () {
        final source = File(path).readAsStringSync();
        expect(
          source.contains('ThemeUtils.darkTheme'),
          isTrue,
          reason: '$path 应继续使用全局 darkTheme（纯黑开时随之纯黑）',
        );
      });
    }

    test('全库不存在 plainDarkTheme / forcedDarkTheme 特例', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = entity.readAsStringSync();
        if (source.contains('plainDarkTheme') ||
            source.contains('forcedDarkTheme')) {
          offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty, reason: '不引入这两套特例');
    });
  });

  group('darkVideoPage 仅在开关开启时生效', () {
    test('开关是 darkVideoPage 的唯一来源', () {
      final controller = File(
        'lib/plugin/pl_player/controller.dart',
      ).readAsStringSync();
      expect(
        controller.contains('Pref.darkVideoPage'),
        isTrue,
        reason: '播放器控制器应从 Pref.darkVideoPage 快照开关',
      );
    });

    for (final path in videoThemeFiles) {
      test('$path 每次取 darkTheme 都被 darkVideoPage 门控', () {
        final source = File(path).readAsStringSync();
        const needle = 'ThemeUtils.darkTheme';
        var index = source.indexOf(needle);
        var found = 0;
        while (index >= 0) {
          found++;
          final context = source.substring(
            index - 160 < 0 ? 0 : index - 160,
            index,
          );
          expect(
            context.contains('darkVideoPage'),
            isTrue,
            reason:
                '$path:${source.substring(0, index).split('\n').length} '
                '的 ThemeUtils.darkTheme 不在 darkVideoPage 分支内',
          );
          index = source.indexOf(needle, index + needle.length);
        }
        expect(found, greaterThan(0), reason: '$path 应至少一处覆盖主题');
      });
    }
  });

  test('纯黑开时视频页/直播间拿到的 darkTheme 就是纯黑（语义预期）', () {
    buildThemes(pureBlack: true);
    ThemeUtils.themeMode = ThemeMode.dark;
    expect(ThemeUtils.darkTheme.colorScheme.surface, Colors.black);
    expect(ThemeUtils.darkTheme.brightness, Brightness.dark);

    buildThemes(pureBlack: false);
    expect(ThemeUtils.darkTheme.colorScheme.surface, isNot(Colors.black));
  });
}
