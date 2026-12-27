import 'dart:math' as math;

import 'package:PiliPlus/pages/video/models/pane_geometry.dart';

class LandscapeFitLayout {
  const LandscapeFitLayout({
    required this.leftColumnWidth,
    required this.videoWidth,
    required this.videoHeight,
    required this.introWidth,
    required this.introHeight,
    required this.rightWidth,
  });

  final double leftColumnWidth;
  final double videoWidth;
  final double videoHeight;
  final double introWidth;
  final double introHeight;
  final double rightWidth;
}

abstract final class VideoBlackBarGeometry {
  static const double referenceAspectRatio = 16 / 9;
  static const double ratioTolerance = 0.005;
  static const double mobileMinHeight = 160.0;

  static bool _isValidDimension(double? value) =>
      value != null && value.isFinite && value > 1;

  static double? resolveDisplayAspectRatio({
    double? rectWidth,
    double? rectHeight,
    double? dimensionWidth,
    double? dimensionHeight,
    double? streamWidth,
    double? streamHeight,
  }) {
    if (_isValidDimension(rectWidth) && _isValidDimension(rectHeight)) {
      return rectWidth! / rectHeight!;
    }
    if (_isValidDimension(dimensionWidth) &&
        _isValidDimension(dimensionHeight)) {
      return dimensionWidth! / dimensionHeight!;
    }
    if (_isValidDimension(streamWidth) && _isValidDimension(streamHeight)) {
      return streamWidth! / streamHeight!;
    }
    return null;
  }

  static bool isNearAspectRatio(double ratio, double target) =>
      ((ratio - target) / target).abs() < ratioTolerance;

  static bool shouldFitLandscapeRatio(double? ratio) {
    if (ratio == null || !ratio.isFinite || ratio <= 1) {
      return false;
    }
    if ((ratio - 1).abs() < ratioTolerance) {
      return false;
    }
    if (isNearAspectRatio(ratio, referenceAspectRatio)) {
      return false;
    }
    return true;
  }

  static bool isBlackBarFitActive({
    required bool enabled,
    required bool isContainFit,
    required bool isFullScreen,
    required bool isPip,
    required int rotationDegrees,
    required double? ratio,
  }) =>
      enabled &&
      isContainFit &&
      !isFullScreen &&
      !isPip &&
      rotationDegrees % 180 == 0 &&
      shouldFitLandscapeRatio(ratio);

  static LandscapeFitLayout computeLandscapeFit({
    required double totalWidth,
    required double totalHeight,
    required double baseLeftWidth,
    required double ratio,
    double? overrideLeftWidth,
    double minLeftWidth = 400.0,
    double minRightWidth = 280.0,
    double minIntroHeight = 60.0,
  }) {
    final safeTotalWidth = math.max(0.0, totalWidth);
    final safeTotalHeight = math.max(0.0, totalHeight);
    final baseWidth = baseLeftWidth.clamp(0.0, safeTotalWidth).toDouble();
    final baseHeight = baseWidth / referenceAspectRatio;

    final double leftColumnWidth;
    if (overrideLeftWidth != null && overrideLeftWidth.isFinite) {
      final maxLeftWidth = math.max(
        0.0,
        math.min(
          safeTotalWidth - minRightWidth,
          (safeTotalHeight - minIntroHeight) * ratio,
        ),
      );
      final lowerBound = math.min(minLeftWidth, maxLeftWidth);
      leftColumnWidth = overrideLeftWidth
          .clamp(lowerBound, math.max(lowerBound, maxLeftWidth))
          .toDouble();
    } else if (ratio >= referenceAspectRatio) {
      leftColumnWidth = baseWidth;
    } else {
      final maxLeftWidth = math.max(
        0.0,
        math.min(
          safeTotalWidth - minRightWidth,
          (safeTotalHeight - minIntroHeight) * ratio,
        ),
      );
      final lowerBound = math.min(
        minLeftWidth,
        maxLeftWidth,
      );
      leftColumnWidth = (baseHeight * ratio)
          .clamp(lowerBound, math.max(lowerBound, maxLeftWidth))
          .toDouble();
    }
    final videoWidth = leftColumnWidth;
    final videoHeight = ratio > 0
        ? math.min(safeTotalHeight, leftColumnWidth / ratio)
        : safeTotalHeight;

    final rightWidth = math.max(0.0, safeTotalWidth - leftColumnWidth);
    final introHeight = math.max(0.0, safeTotalHeight - videoHeight);
    return LandscapeFitLayout(
      leftColumnWidth: leftColumnWidth,
      videoWidth: videoWidth,
      videoHeight: videoHeight,
      introWidth: leftColumnWidth,
      introHeight: introHeight,
      rightWidth: rightWidth,
    );
  }

  static double computePortraitVideoHeight({
    required double width,
    required double ratio,
    required double maxVideoHeight,
    double minHeight = mobileMinHeight,
  }) {
    if (width <= 0 || ratio <= 0 || !ratio.isFinite) {
      return maxVideoHeight;
    }
    final lowerBound = math.min(minHeight, maxVideoHeight);
    return (width / ratio).clamp(lowerBound, maxVideoHeight).toDouble();
  }

  static LandscapeFitLayout resolveLandscapeFit({
    required double totalWidth,
    required double totalHeight,
    required double automaticWidth,
    required double? savedRatio,
    required double? overrideRatio,
    required double? fitRatio,
    required bool hasIntro,
    double minRightWidth = VideoPaneGeometry.defaultMinRightWidth,
  }) {
    final minIntroHeight = hasIntro
        ? VideoPaneGeometry.defaultMinIntroHeight
        : 0.0;
    final baseGeometry = VideoPaneGeometry(
      width: totalWidth,
      height: totalHeight,
      automaticWidth: automaticWidth,
      minRightWidth: minRightWidth,
      minIntroHeight: minIntroHeight,
    );
    final targetRatio = fitRatio ?? referenceAspectRatio;
    if (overrideRatio != null) {
      final unclampedOverride = totalWidth * overrideRatio;
      final ratioMaxLeftWidth = math.max(
        0.0,
        math.min(
          math.max(0.0, totalWidth) - minRightWidth,
          (math.max(0.0, totalHeight) - minIntroHeight) * targetRatio,
        ),
      );
      final lowerBound = math.min(VideoPaneGeometry.minLeftWidth, ratioMaxLeftWidth);
      final upperBound = math.max(lowerBound, ratioMaxLeftWidth);
      final clampedOverride = unclampedOverride
          .clamp(lowerBound, upperBound)
          .toDouble();
      final baseLeftWidth = baseGeometry.leftWidth(savedRatio);
      return computeLandscapeFit(
        totalWidth: totalWidth,
        totalHeight: totalHeight,
        baseLeftWidth: baseLeftWidth,
        ratio: targetRatio,
        overrideLeftWidth: clampedOverride,
        minRightWidth: minRightWidth,
        minIntroHeight: minIntroHeight,
      );
    }
    return computeLandscapeFit(
      totalWidth: totalWidth,
      totalHeight: totalHeight,
      baseLeftWidth: baseGeometry.leftWidth(savedRatio),
      ratio: targetRatio,
      minRightWidth: minRightWidth,
      minIntroHeight: minIntroHeight,
    );
  }
}
