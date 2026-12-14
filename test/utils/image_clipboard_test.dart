import 'dart:convert' show base64Decode;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/utils/image_utils.dart';
import 'package:flutter_test/flutter_test.dart';

// 1x1 透明 PNG
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

// 1x1 透明 GIF89a
final _gifBytes = base64Decode(
  'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
);

// 1x1 透明 WebP
final _webpBytes = base64Decode(
  'UklGRh4AAABXRUJQVlA4TBEAAAAvAAAAAAfQ//73v/+BiOh/AAA=',
);

const _biliCommentImgUrl =
    'http://i0.hdslb.com/bfs/new_dyn/862bb9174499d0cc9abe14626bbff661475645208.jpg';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ImageUtils.isPngBytes', () {
    test('recognizes PNG signature and rejects others', () {
      expect(ImageUtils.isPngBytes(_pngBytes), isTrue);
      expect(ImageUtils.isPngBytes(_gifBytes), isFalse);
      expect(ImageUtils.isPngBytes(_webpBytes), isFalse);
      expect(ImageUtils.isPngBytes(Uint8List(4)), isFalse);
      expect(ImageUtils.isPngBytes(Uint8List(0)), isFalse);
    });
  });

  group('ImageUtils.resolveClipboardUrl', () {
    test('rewrites Bilibili CDN .avif URLs to PNG', () {
      expect(
        ImageUtils.resolveClipboardUrl('http://i0.hdslb.com/bfs/new_dyn/a.avif'),
        'https://i0.hdslb.com/bfs/new_dyn/a.avif@.png',
      );
      expect(
        ImageUtils.resolveClipboardUrl(
          'https://i0.hdslb.com/bfs/article/a.jpg@100q.avif',
        ),
        'https://i0.hdslb.com/bfs/article/a.jpg@100q.png',
      );
      expect(
        ImageUtils.resolveClipboardUrl(
          'https://message.biliimg.com/bfs/im/a.jpg@.AVIF?x=1',
        ),
        'https://message.biliimg.com/bfs/im/a.jpg@.png?x=1',
      );
    });

    test('keeps non-AVIF and third-party URLs unchanged (except http->https)', () {
      expect(
        ImageUtils.resolveClipboardUrl(_biliCommentImgUrl),
        'https://i0.hdslb.com/bfs/new_dyn/862bb9174499d0cc9abe14626bbff661475645208.jpg',
      );
      expect(
        ImageUtils.resolveClipboardUrl('https://example.com/demo.avif'),
        'https://example.com/demo.avif',
      );
    });
  });

  group('ImageUtils.transcodeToPng', () {
    test('throws on empty bytes', () {
      expect(
        () => ImageUtils.transcodeToPng(Uint8List(0)),
        throwsA(isA<StateError>()),
      );
    });

    test('passes PNG bytes through without re-encoding', () async {
      final result = await ImageUtils.transcodeToPng(_pngBytes);
      expect(identical(result, _pngBytes), isTrue);
    });

    test('transcodes GIF bytes to PNG', () async {
      final result = await ImageUtils.transcodeToPng(_gifBytes);
      expect(ImageUtils.isPngBytes(result), isTrue);
      expect(result, isNot(equals(_gifBytes)));
    });

    test('transcodes WebP bytes to PNG', () async {
      final result = await ImageUtils.transcodeToPng(_webpBytes);
      expect(ImageUtils.isPngBytes(result), isTrue);
      expect(result, isNot(equals(_webpBytes)));
    });

    test('throws when codec cannot decode unrecognized bytes', () {
      final unsupported = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(
        () => ImageUtils.transcodeToPng(unsupported),
        throwsA(anything),
      );
    });
  });
}
