import 'package:PiliPlus/utils/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> asset(String name) => {
    'name': name,
    'browser_download_url': name,
  };

  test('arm64 主机优先取 arm64 包，不按资产顺序取到 amd64', () {
    final assets = [
      asset('PiliPlus_linux_2.2.1+123_amd64.deb'),
      asset('PiliPlus_linux_2.2.1+123_arm64.deb'),
    ];
    expect(
      Update.findAssetUrl(
        assets,
        osKeyword: 'linux',
        archKeywords: const ['arm64', 'aarch64'],
        ext: 'deb',
      ),
      'PiliPlus_linux_2.2.1+123_arm64.deb',
    );
  });

  test('x64 主机同理优先取 amd64', () {
    final assets = [
      asset('PiliPlus_linux_2.2.1+123_arm64.deb'),
      asset('PiliPlus_linux_2.2.1+123_amd64.deb'),
    ];
    expect(
      Update.findAssetUrl(
        assets,
        osKeyword: 'linux',
        archKeywords: const ['x64', 'amd64', 'x86_64'],
        ext: 'deb',
      ),
      'PiliPlus_linux_2.2.1+123_amd64.deb',
    );
  });

  test('资产名不带架构时回退到只按 OS 匹配（保持旧行为）', () {
    final assets = [asset('PiliPlus_linux_2.2.1+123.deb')];
    expect(
      Update.findAssetUrl(
        assets,
        osKeyword: 'linux',
        archKeywords: const ['arm64'],
        ext: 'deb',
      ),
      'PiliPlus_linux_2.2.1+123.deb',
    );
  });

  test('扩展名与 OS 都不符时返回 null，由调用方兜底 releases 页', () {
    final assets = [
      asset('PiliPlus_linux_2.2.1+123_arm64.rpm'),
      asset('PiliPlus_windows_2.2.1+123_x64.zip'),
    ];
    expect(
      Update.findAssetUrl(
        assets,
        osKeyword: 'linux',
        archKeywords: const ['arm64'],
        ext: 'deb',
      ),
      isNull,
    );
  });
}
