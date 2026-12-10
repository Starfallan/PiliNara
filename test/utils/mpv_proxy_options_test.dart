import 'dart:io';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// mpv 侧代理：只有「设置代理」开着且 host/port 合法时才下发 --http-proxy，
// 否则保持直连（不能把没配代理的用户连坐）。
void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-mpv-proxy-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
  });

  setUp(() => GStorage.setting.clear());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> configure({
    required bool enabled,
    String host = '',
    String port = '',
  }) async {
    await GStorage.setting.putAll({
      SettingBoxKey.enableSystemProxy: enabled,
      SettingBoxKey.systemProxyHost: host,
      SettingBoxKey.systemProxyPort: port,
    });
  }

  test('未开启代理 ⇒ 不下发 http-proxy', () async {
    await configure(enabled: false, host: '10.0.0.2', port: '7890');
    expect(VideoUtils.mpvProxyOptions(), isEmpty);
  });

  test('开启且 host:port 合法 ⇒ 下发 http://host:port', () async {
    await configure(enabled: true, host: ' 10.0.0.2 ', port: '7890');
    expect(VideoUtils.mpvProxyOptions(), {
      'http-proxy': 'http://10.0.0.2:7890',
    });
  });

  test('host 为空 / 端口非法 / 端口越界 ⇒ 不下发（保持直连）', () async {
    for (final (host, port) in [
      ('', '7890'),
      ('   ', '7890'),
      ('10.0.0.2', ''),
      ('10.0.0.2', 'abc'),
      ('10.0.0.2', '0'),
      ('10.0.0.2', '-1'),
      ('10.0.0.2', '65536'),
    ]) {
      await configure(enabled: true, host: host, port: port);
      expect(
        VideoUtils.mpvProxyOptions(),
        isEmpty,
        reason: 'host="$host" port="$port" 不应下发代理',
      );
    }
  });
}
