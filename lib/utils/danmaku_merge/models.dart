// Inspired by pakku.js (https://github.com/xmcp/pakku.js)
// This file defines internal merge models used by the danmaku merge pipeline.

import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';

enum DanmakuMergeReason {
  exact,
  charDistance,
  pinyinDistance,
  cosineDistance,
}

class DanmakuMergeConfig {
  const DanmakuMergeConfig({
    required this.enabled,
    required this.windowMs,
    required this.maxDistance,
    required this.maxCosine,
    required this.representativePercent,
    required this.usePinyin,
    required this.crossMode,
    required this.skipSubtitle,
    required this.skipAdvanced,
    required this.skipBottom,
  });

  final bool enabled;
  final int windowMs;
  final int maxDistance;
  final int maxCosine;
  final int representativePercent;
  final bool usePinyin;
  final bool crossMode;
  final bool skipSubtitle;
  final bool skipAdvanced;
  final bool skipBottom;

  int get featureMask {
    var mask = 0;
    if (maxDistance > 0) {
      mask |= DanmakuPreparedText.featureChar;
      if (usePinyin) {
        mask |= DanmakuPreparedText.featurePinyin;
      }
    }
    if (maxCosine <= 100) {
      mask |= DanmakuPreparedText.featureGram;
    }
    return mask;
  }
}

class DanmakuPreparedText {
  const DanmakuPreparedText({
    required this.normalizedText,
    required this.charLength,
    required this.charPairs,
    required this.gramPairs,
    required this.gramSelfDot,
    required this.pinyinLength,
    required this.pinyinPairs,
    this.featureMask = featureAll,
  });

  static const int featureChar = 1;
  static const int featureGram = 2;
  static const int featurePinyin = 4;
  static const int featureAll = featureChar | featureGram | featurePinyin;

  static final Int32List emptyPairs = Int32List(0);

  final String normalizedText;

  // Token-count bags are stored as sorted flat interleaved Int32Lists:
  // [token0, count0, token1, count1, ...]. This avoids HashMap / MapEntry
  // allocations and enables fast two-pointer intersection and inverted index
  // traversal.
  final int charLength;
  final Int32List charPairs;
  final Int32List gramPairs;
  final int gramSelfDot;
  final int pinyinLength;
  final Int32List pinyinPairs;
  final int featureMask;

  bool hasFeatures(int requiredMask) =>
      (featureMask & requiredMask) == requiredMask;
}

class DanmakuMergeCandidate {
  const DanmakuMergeCandidate({
    required this.element,
    required this.segmentIndex,
    required this.prepared,
  });

  final DanmakuElem element;
  final int segmentIndex;
  final DanmakuPreparedText prepared;

  String get normalizedText => prepared.normalizedText;
  int get mode => element.mode;
  int get progress => element.progress;
}

class DanmakuSimilarityMatchResult {
  const DanmakuSimilarityMatchResult({
    required this.reason,
    required this.distance,
  });

  final DanmakuMergeReason reason;
  final int distance;
}

/// Compact columnar view of [currentSegment] followed by [nextSegmentPrefix],
/// avoiding full Protobuf serialization across Isolate boundaries.
class DanmakuColumnarInput {
  const DanmakuColumnarInput({
    required this.currentCount,
    required this.progresses,
    required this.modes,
    required this.flags,
    required this.contents,
  });

  static const int flagIsSelf = 1;
  static const int flagIsSubtitle = 2;

  final int currentCount;
  final Int32List progresses;
  final Uint8List modes;
  final Uint8List flags;
  final List<String> contents;

  int get totalCount => progresses.length;
}

/// Compact index-based merge output referencing indices into the corresponding
/// [DanmakuColumnarInput] arrays.
class DanmakuColumnarResult {
  const DanmakuColumnarResult({
    required this.repIndices,
    required this.counts,
    required this.overrideContents,
    required this.tailIndices,
  });

  /// Representative source indices in [0, totalCount), sorted by progress.
  final Int32List repIndices;

  /// Merged peer count for each output item (0 for pass-through unmergeable
  /// items so callers can keep their original count untouched).
  final Int32List counts;

  /// Replacement content when chosen representative text differs from the
  /// source item's raw content; null means keep source content.
  final List<String?> overrideContents;

  /// Source indices in [0, currentCount) belonging to clusters whose root
  /// progress >= cutoffProgress and therefore deferred until the next segment
  /// arrives. Empty when cutoffProgress is null or no tail clusters remain.
  final Int32List tailIndices;
}
