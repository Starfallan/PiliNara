import 'package:PiliPlus/utils/cache_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decodeWidthFor', () {
    test('普通图按 2x 屏宽解码', () {
      expect(decodeWidthFor(1080, 3), 4096); // 6480 → 封顶
      expect(decodeWidthFor(360, 2), 1440);
    });

    test('长图按 1x 屏宽解码', () {
      expect(decodeWidthFor(360, 2, isLongPic: true), 720);
      expect(decodeWidthFor(1080, 3, isLongPic: true), 3240);
    });

    test('非整数布局宽度四舍五入', () {
      expect(decodeWidthFor(100.4, 2), 402);
    });

    test('上限封顶 4096', () {
      expect(decodeWidthFor(2000, 3), 4096);
      expect(decodeWidthFor(5000, 1, isLongPic: true), 4096);
    });

    test('宽度过小或为零时下限 1', () {
      expect(decodeWidthFor(0, 3), 1);
      expect(decodeWidthFor(0.1, 1), 1);
    });
  });
}
