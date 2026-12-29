import 'dart:math' as math;

import 'package:PiliPlus/pages/video/models/black_bar_geometry.dart';
import 'package:PiliPlus/pages/video/models/pane_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveDisplayAspectRatio', () {
    test('prefers decoder rect over dimension and stream size', () {
      expect(
        VideoBlackBarGeometry.resolveDisplayAspectRatio(
          rectWidth: 2200,
          rectHeight: 1000,
          dimensionWidth: 1920,
          dimensionHeight: 1080,
          streamWidth: 1280,
          streamHeight: 720,
        ),
        closeTo(2.2, 1e-9),
      );
    });

    test('skips placeholder and invalid rect dimensions', () {
      expect(
        VideoBlackBarGeometry.resolveDisplayAspectRatio(
          rectWidth: 1,
          rectHeight: 1,
          dimensionWidth: 1440,
          dimensionHeight: 1080,
          streamWidth: 1920,
          streamHeight: 1080,
        ),
        closeTo(4 / 3, 1e-9),
      );
      expect(
        VideoBlackBarGeometry.resolveDisplayAspectRatio(
          rectWidth: double.nan,
          rectHeight: 1080,
          dimensionWidth: 1920,
          dimensionHeight: 1080,
        ),
        closeTo(16 / 9, 1e-9),
      );
      expect(
        VideoBlackBarGeometry.resolveDisplayAspectRatio(
          rectWidth: 0,
          rectHeight: 1080,
          dimensionWidth: null,
          dimensionHeight: 1080,
          streamWidth: 1920,
          streamHeight: 1080,
        ),
        closeTo(16 / 9, 1e-9),
      );
    });

    test('returns null when every candidate is unusable', () {
      expect(
        VideoBlackBarGeometry.resolveDisplayAspectRatio(
          rectWidth: 1,
          rectHeight: 1,
          dimensionWidth: 1,
          dimensionHeight: 1,
          streamWidth: null,
          streamHeight: null,
        ),
        isNull,
      );
    });
  });

  group('shouldFitLandscapeRatio', () {
    test('ignores portrait, square and near-16:9 videos', () {
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(null), isFalse);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(9 / 16), isFalse);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(1), isFalse);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(1.003), isFalse);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(0.998), isFalse);
      expect(
        VideoBlackBarGeometry.shouldFitLandscapeRatio(16 / 9),
        isFalse,
      );
      expect(
        VideoBlackBarGeometry.shouldFitLandscapeRatio((16 / 9) * 1.004),
        isFalse,
      );
      expect(
        VideoBlackBarGeometry.shouldFitLandscapeRatio((16 / 9) * 0.996),
        isFalse,
      );
    });

    test('accepts wider than 16:9 and narrower non-square ratios', () {
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(2.2), isTrue);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(20 / 9), isTrue);
      expect(VideoBlackBarGeometry.shouldFitLandscapeRatio(4 / 3), isTrue);
      expect(
        VideoBlackBarGeometry.shouldFitLandscapeRatio((16 / 9) * 1.006),
        isTrue,
      );
      expect(
        VideoBlackBarGeometry.shouldFitLandscapeRatio((16 / 9) * 0.994),
        isTrue,
      );
    });
  });

  group('isBlackBarFitActive', () {
    bool active({
      bool enabled = true,
      bool isContainFit = true,
      bool isFullScreen = false,
      bool isPip = false,
      int rotationDegrees = 0,
      double? ratio = 2.2,
    }) =>
        VideoBlackBarGeometry.isBlackBarFitActive(
          enabled: enabled,
          isContainFit: isContainFit,
          isFullScreen: isFullScreen,
          isPip: isPip,
          rotationDegrees: rotationDegrees,
          ratio: ratio,
        );

    test('requires enabled contain non-fullscreen non-pip state', () {
      expect(active(), isTrue);
      expect(active(enabled: false), isFalse);
      expect(active(isContainFit: false), isFalse);
      expect(active(isFullScreen: true), isFalse);
      expect(active(isPip: true), isFalse);
    });

    test('pauses on 90/270 degree manual rotation but allows 0/180', () {
      expect(active(rotationDegrees: 0), isTrue);
      expect(active(rotationDegrees: 180), isTrue);
      expect(active(rotationDegrees: 270), isFalse);
      expect(active(rotationDegrees: 90), isFalse);
      expect(active(rotationDegrees: -90), isFalse);
    });
  });

  group('computeLandscapeFit', () {
    test('wider video keeps base width and grows intro height', () {
      const totalWidth = 1440.0;
      const totalHeight = 830.0;
      const baseLeft = 972.0;
      const ratio = 2.2;
      const baseHeight = baseLeft / (16 / 9);
      const baseIntroHeight = totalHeight - baseHeight;

      final layout = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeft,
        ratio: ratio,
      );

      expect(layout.leftColumnWidth, closeTo(baseLeft, 1e-6));
      expect(layout.videoWidth, closeTo(baseLeft, 1e-6));
      expect(layout.videoHeight, closeTo(baseLeft / ratio, 1e-6));
      expect(layout.videoWidth / layout.videoHeight, closeTo(ratio, 1e-9));
      expect(layout.introWidth, closeTo(baseLeft, 1e-6));
      expect(layout.introHeight, greaterThan(baseIntroHeight));
      expect(
        layout.introHeight - baseIntroHeight,
        closeTo(baseHeight - layout.videoHeight, 1e-6),
      );
      expect(layout.rightWidth, closeTo(totalWidth - baseLeft, 1e-6));
    });

    test('narrower video keeps base height and widens right pane', () {
      const totalWidth = 1440.0;
      const totalHeight = 830.0;
      const baseLeft = 972.0;
      const ratio = 4 / 3;
      const baseHeight = baseLeft / (16 / 9);
      const baseIntroHeight = totalHeight - baseHeight;

      final layout = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeft,
        ratio: ratio,
      );

      expect(layout.videoHeight, closeTo(baseHeight, 1e-6));
      expect(layout.videoWidth, closeTo(baseHeight * ratio, 1e-6));
      expect(layout.leftColumnWidth, closeTo(baseHeight * ratio, 1e-6));
      expect(layout.introWidth, closeTo(layout.leftColumnWidth, 1e-6));
      expect(layout.introHeight, closeTo(baseIntroHeight, 1e-6));
      expect(layout.rightWidth, greaterThan(totalWidth - baseLeft));
      expect(
        layout.leftColumnWidth + layout.rightWidth,
        closeTo(totalWidth, 1e-6),
      );
    });

    test('uses custom saved pane ratio as base width', () {
      const totalWidth = 1440.0;
      const totalHeight = 830.0;
      const savedRatio = 0.75;
      const geometry = VideoPaneGeometry(
        width: totalWidth,
        height: totalHeight,
        automaticWidth: 972,
      );
      final baseLeft = geometry.leftWidth(savedRatio);

      final wide = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeft,
        ratio: 2.2,
      );
      final narrow = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeft,
        ratio: 4 / 3,
      );

      expect(wide.videoWidth, closeTo(totalWidth * savedRatio, 1e-6));
      expect(narrow.videoHeight, closeTo(totalWidth * savedRatio / (16 / 9), 1e-6));
    });

    test('clamps left column to minLeftWidth and fills column with video', () {
      const totalWidth = 1000.0;
      const totalHeight = 800.0;
      const baseLeft = 675.0;
      const ratio = 1.02;
      const baseHeight = baseLeft / (16 / 9);
      final layout = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeft,
        ratio: ratio,
      );

      expect(baseHeight * ratio, lessThan(400));
      expect(layout.leftColumnWidth, closeTo(400, 1e-6));
      expect(layout.videoWidth, closeTo(400, 1e-6));
      expect(layout.videoHeight, closeTo(400 / ratio, 1e-6));
      expect(layout.videoWidth / layout.videoHeight, closeTo(ratio, 1e-9));
      expect(layout.introWidth, closeTo(400, 1e-6));
    });

    test('custom left column width keeps video aspect ratio without bars', () {
      for (final baseLeft in [520.0, 675.0, 1100.0]) {
        final layout = VideoBlackBarGeometry.computeLandscapeFit(
          totalWidth: 1440,
          totalHeight: 830,
          baseLeftWidth: baseLeft,
          ratio: 2.2,
        );
        expect(layout.leftColumnWidth, closeTo(baseLeft, 1e-6));
        expect(layout.videoWidth, closeTo(baseLeft, 1e-6));
        expect(layout.videoHeight, closeTo(baseLeft / 2.2, 1e-6));
        expect(layout.introWidth, closeTo(baseLeft, 1e-6));
        expect(layout.videoHeight + layout.introHeight, closeTo(830, 1e-6));
      }
    });

    test('respects right pane and intro minimum constraints on narrow windows', () {
      final layout = VideoBlackBarGeometry.computeLandscapeFit(
        totalWidth: 700,
        totalHeight: 520,
        baseLeftWidth: 380,
        ratio: 4 / 3,
      );
      expect(layout.leftColumnWidth, lessThanOrEqualTo(700 - 280));
      expect(layout.rightWidth, greaterThanOrEqualTo(280 - 1e-6));
      expect(layout.introHeight, greaterThanOrEqualTo(60 - 1e-6));
    });
  });

  group('computePortraitVideoHeight', () {
    test('computes width divided by ratio for common landscape ratios', () {
      final wide = VideoBlackBarGeometry.computePortraitVideoHeight(
        width: 393,
        ratio: 2.2,
        maxVideoHeight: 800,
      );
      final narrow = VideoBlackBarGeometry.computePortraitVideoHeight(
        width: 393,
        ratio: 4 / 3,
        maxVideoHeight: 800,
      );
      expect(wide, closeTo(393 / 2.2, 1e-6));
      expect(narrow, closeTo(393 / (4 / 3), 1e-6));
      expect(narrow, greaterThan(wide));
    });

    test('clamps extreme ultrawide height to mobile minimum', () {
      final height = VideoBlackBarGeometry.computePortraitVideoHeight(
        width: 393,
        ratio: 4,
        maxVideoHeight: 800,
      );
      expect(height, closeTo(160, 1e-6));
    });

    test('respects maxVideoHeight ceiling', () {
      final height = VideoBlackBarGeometry.computePortraitVideoHeight(
        width: 900,
        ratio: 1.1,
        maxVideoHeight: 600,
      );
      expect(height, closeTo(600, 1e-6));
    });
  });

  group('VideoPaneGeometry videoAspectRatio', () {
    test('defaults to 16:9 and keeps existing bounds behavior', () {
      const geometry = VideoPaneGeometry(
        width: 1440,
        height: 830,
        automaticWidth: 972,
      );
      expect(
        geometry.maxLeftWidth,
        closeTo(math.min(1440 - 280, (830 - 60) * (16 / 9)), 1e-6),
      );
      expect(geometry.maxLeftWidth, closeTo(1440 - 280, 1e-6));
      expect(
        geometry.maxLeftWidth,
        closeTo(
          const VideoPaneGeometry(
            width: 1440,
            height: 830,
            automaticWidth: 972,
          ).maxLeftWidth,
          1e-6,
        ),
      );
    });

    test('adapts maxLeftWidth and sameBounds to custom aspect ratio', () {
      const narrow = VideoPaneGeometry(
        width: 1440,
        height: 600,
        automaticWidth: 1000,
        videoAspectRatio: 4 / 3,
      );
      expect(narrow.maxLeftWidth, closeTo((600 - 60) * (4 / 3), 1e-6));
      expect(narrow.leftWidth(0.99), closeTo((600 - 60) * (4 / 3), 1e-6));
      expect(
        600 - narrow.leftWidth(0.99) / (4 / 3),
        greaterThanOrEqualTo(60 - 1e-6),
      );
      expect(
        narrow.sameBounds(
          const VideoPaneGeometry(
            width: 1440,
            height: 600,
            automaticWidth: 1000,
          ),
        ),
        isFalse,
      );
    });
  });
}
