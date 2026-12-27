import 'dart:math' as math;

class VideoPaneGeometry {
  const VideoPaneGeometry({
    required this.width,
    required this.height,
    required this.automaticWidth,
    this.minRightWidth = defaultMinRightWidth,
    this.minIntroHeight = defaultMinIntroHeight,
    this.videoAspectRatio = aspectRatio,
  });

  static const minLeftWidth = 400.0;
  static const defaultMinRightWidth = 280.0;
  static const defaultMinIntroHeight = 60.0;
  static const aspectRatio = 16 / 9;

  final double width;
  final double height;
  final double automaticWidth;
  final double minRightWidth;
  final double minIntroHeight;
  final double videoAspectRatio;

  double get effectiveAspectRatio =>
      videoAspectRatio.isFinite && videoAspectRatio > 0
          ? videoAspectRatio
          : aspectRatio;

  double get maxLeftWidth => math.min(
    width - minRightWidth,
    (height - minIntroHeight) * effectiveAspectRatio,
  );
  bool get canResize => width.isFinite && height.isFinite &&
      maxLeftWidth > minLeftWidth + 1;
  double get minRatio => minLeftWidth / width;
  double get maxRatio => maxLeftWidth / width;
  double leftWidth(double? ratio) =>
      (ratio == null ? automaticWidth : width * ratio)
          .clamp(minLeftWidth, maxLeftWidth);
  double ratioForWidth(double leftWidth) =>
      (leftWidth / width).clamp(minRatio, maxRatio);

  bool sameBounds(VideoPaneGeometry other) =>
      width == other.width && height == other.height &&
      minRightWidth == other.minRightWidth &&
      minIntroHeight == other.minIntroHeight &&
      videoAspectRatio == other.videoAspectRatio;
}
