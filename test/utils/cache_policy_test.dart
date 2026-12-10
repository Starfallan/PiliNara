import 'package:PiliPlus/utils/cache_policy.dart';
import 'package:flutter_test/flutter_test.dart';

const int mib = 1024 * 1024;

void main() {
  group('imageCacheBudgetBytes', () {
    test('内存不足 2G 给 32MiB', () {
      expect(imageCacheBudgetBytes(512), 32 * mib);
      expect(imageCacheBudgetBytes(2047), 32 * mib);
    });

    test('2G~4G 给 48MiB', () {
      expect(imageCacheBudgetBytes(2048), 48 * mib);
      expect(imageCacheBudgetBytes(4095), 48 * mib);
    });

    test('4G~8G 给 64MiB', () {
      expect(imageCacheBudgetBytes(4096), 64 * mib);
      expect(imageCacheBudgetBytes(8191), 64 * mib);
    });

    test('8G 及以上给 96MiB', () {
      expect(imageCacheBudgetBytes(8192), 96 * mib);
      expect(imageCacheBudgetBytes(16384), 96 * mib);
    });
  });

  group('shouldTrim', () {
    test('总量低于上限不清理', () {
      expect(shouldTrim(100 * mib, 512 * mib), isFalse);
    });

    test('总量等于上限不清理', () {
      expect(shouldTrim(512 * mib, 512 * mib), isFalse);
    });

    test('总量超过上限需清理', () {
      expect(shouldTrim(512 * mib + 1, 512 * mib), isTrue);
    });

    test('上限为 0 表示禁用缓存，有内容即清理', () {
      expect(shouldTrim(0, 0), isFalse);
      expect(shouldTrim(1, 0), isTrue);
    });
  });
}
