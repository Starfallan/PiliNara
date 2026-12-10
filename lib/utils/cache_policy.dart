// 图片解码与缓存预算策略（纯函数，便于单测）。
// 阈值依据：全屏看图按原图解码会 OOM、
// Flutter 默认 100MiB 图片内存上限对低端机偏高、磁盘缓存需要硬上限。

/// GPU 安全纹理宽度上限，超出会被截断或直接 OOM。
const int kMaxDecodeWidth = 4096;

const int _mib = 1024 * 1024;

/// 全屏图片的目标解码宽度。
///
/// 普通图允许 2 倍屏宽（缩放时仍有细节），长图按屏宽限制（高度已经过大）；
/// 统一封顶 [kMaxDecodeWidth] 避免超纹理上限。
int decodeWidthFor(
  double layoutWidth,
  double devicePixelRatio, {
  bool isLongPic = false,
}) {
  final target = layoutWidth * devicePixelRatio * (isLongPic ? 1 : 2);
  return target.round().clamp(1, kMaxDecodeWidth);
}

/// 按设备物理内存分级给出 `imageCache.maximumSizeBytes`。
int imageCacheBudgetBytes(int deviceMemoryMb) {
  if (deviceMemoryMb < 2048) return 32 * _mib;
  if (deviceMemoryMb < 4096) return 48 * _mib;
  if (deviceMemoryMb < 8192) return 64 * _mib;
  return 96 * _mib;
}

/// 磁盘缓存是否超过上限（[limitBytes] <= 0 表示禁用缓存，等价于包里
/// `maxNrOfCacheLength <= 0` 时直接清空）。
bool shouldTrim(int totalBytes, int limitBytes) =>
    limitBytes > 0 ? totalBytes > limitBytes : totalBytes > 0;
