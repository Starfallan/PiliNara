import 'dart:async' show StreamSubscription, unawaited;
import 'dart:collection';
import 'dart:io' show File;
import 'dart:math' show log;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/danmaku_merge/models.dart';
import 'package:PiliPlus/utils/danmaku_merge/worker_client.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as path;

List<DanmakuElem> _decodeDmSegMobileElems(Uint8List bytes) {
  return DmSegMobileReply.fromBuffer(bytes).elems;
}

class PlDanmakuController {
  PlDanmakuController(
    this._cid,
    this._plPlayerController,
    this._isFileSource,
  ) : _mergeDanmaku = _plPlayerController.mergeDanmaku {
    if (kDebugMode) {
      debugPrint(
        '[PlDanmakuController] create instance=${identityHashCode(this)} '
        'cid=$_cid fileSource=$_isFileSource merge=$_mergeDanmaku',
      );
    }
    if (_mergeDanmaku) {
      // Reuse the application-wide warm merge isolate; preload the pinyin
      // dictionary only when homophone matching is enabled.
      unawaited(
        _mergeWorker.warmUp(
          preloadPinyin:
              Pref.mergeDanmakuUsePinyin && Pref.mergeDanmakuMaxDistance > 0,
        ),
      );
      if (!_isFileSource) {
        _durationSubscription = _plPlayerController.duration.listen(
          _onDurationChanged,
        );
      }
    }
  }

  final bool _mergeDanmaku;
  final bool _isFileSource;
  late final _isLogin = Accounts.main.isLogin;
  final PlPlayerController _plPlayerController;

  late int _cid;
  final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();
  final Map<int, List<DanmakuElem>> _rawDmSegMap = HashMap();
  final Map<int, List<DanmakuElem>> _pendingTailSegMap = HashMap();
  final Map<int, int> _prefetchRetryAtMs = HashMap();
  final Map<int, int> _prefetchFailureCount = HashMap();
  final Set<int> _missingSeg = HashSet();
  final Set<int> _receivedSeg = HashSet();
  // 已请求的段落标记
  late final Set<int> _requestedSeg = HashSet();
  late final Set<int> _queuedSeg = HashSet();
  late final Set<int> _earlyMergedSeg = HashSet();
  late final Set<int> _mergedSeg = HashSet();
  final ListQueue<_QueuedDanmakuRequest> _downloadQueue = ListQueue();
  final Set<int> _mergingSeg = HashSet();
  StreamSubscription<int>? _durationSubscription;
  int _activeDownloads = 0;
  int? _fileMaxSegment;
  bool _disposed = false;

  static const int segmentLength = 60 * 6 * 1000;
  static const int _maxConcurrentDownloads = 2;
  static const int _prefetchRetryCooldownMs = 5000;
  static const int _prefetchLeadMs = 30000;
  static const int _maxPrefetchFailures = 5;

  // Default font size for standard danmaku (base before user scaling)
  // This matches the base size used in view.dart: 15 * scale
  static const int _defaultFontSize = 15;

  late final int _workerOwnerId = DanmakuMergeWorkerClient.nextOwnerId();
  late final DanmakuMergeWorkerClient _mergeWorker =
      DanmakuMergeWorkerClient.shared(rootBundle.loadString);

  int get _mergeWindowMs => Pref.mergeDanmakuWindowSeconds * 1000;

  DanmakuMergeConfig get _mergeConfig => DanmakuMergeConfig(
    enabled: _mergeDanmaku,
    windowMs: _mergeWindowMs,
    maxDistance: Pref.mergeDanmakuMaxDistance,
    maxCosine: Pref.mergeDanmakuMaxCosine,
    representativePercent: Pref.mergeDanmakuRepresentativePercent,
    usePinyin: Pref.mergeDanmakuUsePinyin,
    crossMode: Pref.mergeDanmakuCrossMode,
    skipSubtitle: Pref.mergeDanmakuSkipSubtitle,
    skipAdvanced: Pref.mergeDanmakuSkipAdvanced,
    skipBottom: Pref.mergeDanmakuSkipBottom,
  );

  void dispose() {
    if (kDebugMode) {
      debugPrint(
        '[PlDanmakuController] dispose instance=${identityHashCode(this)} '
        'cid=$_cid requested=${_requestedSeg.length} merged=${_mergedSeg.length}',
      );
    }
    _disposed = true;
    _durationSubscription?.cancel();
    _durationSubscription = null;
    if (_mergeDanmaku) {
      _mergeWorker.cancelOwner(_workerOwnerId);
    }
    _dmSegMap.clear();
    _rawDmSegMap.clear();
    _pendingTailSegMap.clear();
    _prefetchRetryAtMs.clear();
    _prefetchFailureCount.clear();
    _missingSeg.clear();
    _receivedSeg.clear();
    _requestedSeg.clear();
    _queuedSeg.clear();
    _earlyMergedSeg.clear();
    _mergedSeg.clear();
    _mergingSeg.clear();
    _downloadQueue.clear();
  }

  void reset(int cid) {
    _cid = cid;
    if (_mergeDanmaku) {
      _mergeWorker.cancelOwner(_workerOwnerId);
    }
    _dmSegMap.clear();
    _rawDmSegMap.clear();
    _pendingTailSegMap.clear();
    _prefetchRetryAtMs.clear();
    _prefetchFailureCount.clear();
    _missingSeg.clear();
    _receivedSeg.clear();
    _requestedSeg.clear();
    _queuedSeg.clear();
    _earlyMergedSeg.clear();
    _mergedSeg.clear();
    _mergingSeg.clear();
    _downloadQueue.clear();
    _fileMaxSegment = null;
  }

  static int calcSegment(int progress) {
    return progress ~/ segmentLength;
  }

  /// Schedules the initial segment via the unified download queue so it counts
  /// towards [_activeDownloads] consistently.
  void scheduleInitialSegment(int segmentIndex) {
    _scheduleSegment(segmentIndex);
  }

  void _onDurationChanged(int durationSeconds) {
    if (_disposed || !_mergeDanmaku || durationSeconds <= 0) {
      return;
    }
    // If the final segment arrived before the player resolved video duration,
    // flush any deferred tail (or unmerged segment) now that _isLastSegment is
    // known.
    final candidates = <int>{
      ..._pendingTailSegMap.keys,
      ..._rawDmSegMap.keys,
    };
    for (final seg in candidates) {
      if (!_mergedSeg.contains(seg) && _isLastSegment(seg)) {
        unawaited(_mergeSegment(seg));
      }
    }
  }

  Future<void> queryDanmaku(int segmentIndex, {bool isPrefetch = false}) async {
    if (_isFileSource || _disposed) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex)) {
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] skip duplicate instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex requested=${_requestedSeg.length}',
        );
      }
      return;
    }
    if (_missingSeg.contains(segmentIndex)) {
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] skip missing instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex',
        );
      }
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (isPrefetch) {
      final retryAtMs = _prefetchRetryAtMs[segmentIndex];
      if (retryAtMs != null && nowMs < retryAtMs) {
        if (kDebugMode) {
          debugPrint(
            '[PlDanmakuController] skip prefetch cooldown '
            'instance=${identityHashCode(this)} cid=$_cid segment=$segmentIndex '
            'retryAfter=${retryAtMs - nowMs}ms',
          );
        }
        return;
      }
    }
    if (kDebugMode) {
      debugPrint(
        '[PlDanmakuController] request instance=${identityHashCode(this)} '
        'cid=$_cid segment=$segmentIndex requestedBefore=${_requestedSeg.length} '
        'prefetch=$isPrefetch',
      );
    }
    _requestedSeg.add(segmentIndex);
    final res = await DmGrpc.dmSegMobile(
      cid: _cid,
      segmentIndex: segmentIndex + 1,
    );
    if (_disposed) {
      return;
    }

    if (res case Success(:final response)) {
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] response instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex elems=${response.elems.length} '
          'prefetch=$isPrefetch',
        );
      }
      _prefetchRetryAtMs.remove(segmentIndex);
      _prefetchFailureCount.remove(segmentIndex);
      if (response.state == 1) {
        _plPlayerController.dmState.add(_cid);
      }
      await handleDanmaku(segmentIndex, response.elems);
    } else {
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] request failed instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex prefetch=$isPrefetch',
        );
      }
      if (isPrefetch) {
        final failures = (_prefetchFailureCount[segmentIndex] ?? 0) + 1;
        _prefetchFailureCount[segmentIndex] = failures;
        _prefetchRetryAtMs[segmentIndex] = nowMs + _prefetchRetryCooldownMs;
        if (failures >= _maxPrefetchFailures) {
          _missingSeg.add(segmentIndex);
          if (kDebugMode) {
            debugPrint(
              '[PlDanmakuController] mark missing instance=${identityHashCode(this)} '
              'cid=$_cid segment=$segmentIndex failures=$failures',
            );
          }
        }
        if (segmentIndex > 0) {
          unawaited(_mergeSegment(segmentIndex - 1));
        }
      }
      _requestedSeg.remove(segmentIndex);
    }
  }

  Future<void> handleDanmaku(int segmentIndex, List<DanmakuElem> elems) async {
    if (_disposed) {
      return;
    }
    if (_isLogin) {
      final midHash = _plPlayerController.midHash;
      for (final element in elems) {
        element.isSelf = element.midHash == midHash;
      }
    }

    if (!_mergeDanmaku) {
      if (elems.isNotEmpty) {
        _storeDanmaku(elems);
      }
      return;
    }

    // 空段也必须入表并标记已到达：它是"后继段已就绪"的信号，否则前一段
    // 尾窗会永远等不到合并时机（如 6 分零几秒的视频，尾段存在但没有弹幕）。
    _receivedSeg.add(segmentIndex);
    _rawDmSegMap[segmentIndex] = elems;
    await _tryMergeReadySegments(segmentIndex);
  }

  Future<void> _tryMergeReadySegments(int segmentIndex) async {
    if (segmentIndex > 0) {
      await _mergeSegment(segmentIndex - 1);
    }
    await _mergeSegment(segmentIndex);
  }

  bool _canFinalizeSegment(int segmentIndex) {
    if (_isFileSource) {
      return true;
    }
    return _isLastSegment(segmentIndex) ||
        _receivedSeg.contains(segmentIndex + 1) ||
        _missingSeg.contains(segmentIndex + 1);
  }

  Future<void> _mergeSegment(int segmentIndex) async {
    if (_disposed ||
        _mergedSeg.contains(segmentIndex) ||
        _mergingSeg.contains(segmentIndex)) {
      return;
    }

    final earlyDone = _earlyMergedSeg.contains(segmentIndex);
    final canFinalize = _canFinalizeSegment(segmentIndex);

    if (earlyDone && !canFinalize) {
      // Phase 1 already displayed [0, segmentEnd - windowMs); wait for the
      // successor (or final-segment confirmation) to flush the small tail.
      return;
    }

    final List<DanmakuElem>? sourceElems = earlyDone
        ? _pendingTailSegMap[segmentIndex]
        : _rawDmSegMap[segmentIndex];
    if (sourceElems == null) {
      return;
    }
    if (sourceElems.isEmpty) {
      _pendingTailSegMap.remove(segmentIndex);
      _mergedSeg.add(segmentIndex);
      _cleanupRawSegmentsAround(segmentIndex);
      return;
    }

    final config = _mergeConfig;
    final windowMs = config.windowMs;
    final segmentEndMs = (segmentIndex + 1) * segmentLength;
    // When the successor hasn't arrived yet, run Phase 1 immediately with
    // cutoffProgress = segmentEndMs - windowMs so the first ~340s display with
    // zero wait on the next segment.
    final int? cutoffProgress = (!earlyDone && !canFinalize)
        ? (segmentEndMs - windowMs > 0 ? segmentEndMs - windowMs : null)
        : null;

    if (!canFinalize && cutoffProgress == null) {
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMerge] postpone segment=$segmentIndex waiting for next chunk',
        );
      }
      return;
    }

    List<DanmakuElem> nextSegmentPrefix = const <DanmakuElem>[];
    if (canFinalize) {
      final nextSegment = _rawDmSegMap[segmentIndex + 1];
      if (nextSegment != null && nextSegment.isNotEmpty) {
        var lastProgress = 0;
        for (final element in sourceElems) {
          if (element.progress > lastProgress) {
            lastProgress = element.progress;
          }
        }
        final limit = lastProgress + windowMs;
        nextSegmentPrefix = nextSegment
            .where((element) => element.progress < limit)
            .toList(growable: false);
      }
    }

    _mergingSeg.add(segmentIndex);
    var shouldFollowUpFinalize = false;
    try {
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMerge] start segment=$segmentIndex phase=${earlyDone ? 2 : (cutoffProgress != null ? 1 : 0)} '
          'current=${sourceElems.length} nextPrefix=${nextSegmentPrefix.length} '
          'cutoff=$cutoffProgress window=$windowMs '
          'maxDistance=${config.maxDistance} maxCosine=${config.maxCosine} '
          'usePinyin=${config.usePinyin}',
        );
      }
      final output = await _mergeWorker.mergeSegmentWithCutoff(
        segmentIndex: segmentIndex,
        config: config,
        currentSegment: sourceElems,
        nextSegmentPrefix: nextSegmentPrefix,
        cutoffProgress: cutoffProgress,
        ownerId: _workerOwnerId,
      );
      if (_disposed) {
        return;
      }
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMerge] merged segment=$segmentIndex '
          'input=${sourceElems.length} output=${output.merged.length} '
          'deferredTail=${output.deferredTail.length}',
        );
      }

      if (output.merged.isNotEmpty) {
        _storeDanmaku(output.merged);
      }

      if (cutoffProgress != null && output.deferredTail.isNotEmpty) {
        _earlyMergedSeg.add(segmentIndex);
        _pendingTailSegMap[segmentIndex] = output.deferredTail;
        _cleanupRawSegmentsAround(segmentIndex);
        // If the successor arrived or duration resolved while Phase 1 was
        // running, chain directly into Phase 2 after releasing _mergingSeg.
        shouldFollowUpFinalize = _canFinalizeSegment(segmentIndex);
      } else {
        _pendingTailSegMap.remove(segmentIndex);
        _mergedSeg.add(segmentIndex);
        _cleanupRawSegmentsAround(segmentIndex);
      }
    } catch (e, s) {
      if (_disposed) {
        return;
      }
      Utils.reportError(e, s);
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMerge] fallback segment=$segmentIndex error=$e',
        );
        debugPrintStack(stackTrace: s);
      }
      _pendingTailSegMap.remove(segmentIndex);
      _mergedSeg.add(segmentIndex);
      _storeDanmaku(sourceElems);
      _cleanupRawSegmentsAround(segmentIndex);
    } finally {
      _mergingSeg.remove(segmentIndex);
    }

    if (shouldFollowUpFinalize && !_disposed) {
      unawaited(_mergeSegment(segmentIndex));
    }
  }

  /// Releases raw segment arrays once neither the segment itself nor its
  /// predecessor (for boundary prefix lookahead) still needs them.
  void _cleanupRawSegmentsAround(int segmentIndex) {
    _tryReleaseRawSegment(segmentIndex);
    _tryReleaseRawSegment(segmentIndex + 1);
  }

  void _tryReleaseRawSegment(int index) {
    if (index < 0 || !_rawDmSegMap.containsKey(index)) {
      return;
    }
    final selfConsumed =
        _mergedSeg.contains(index) || _earlyMergedSeg.contains(index);
    final prevDone = index == 0 || _mergedSeg.contains(index - 1);
    if (selfConsumed && prevDone) {
      _rawDmSegMap.remove(index);
    }
  }

  void _storeDanmaku(List<DanmakuElem> elems) {
    // Keep candidates so changing filters can also restore already loaded data.
    final enlarge = Pref.danmakuEnlarge;
    final enlargeThreshold = Pref.danmakuEnlargeThreshold;
    final logBaseValue = log(Pref.danmakuEnlargeLogBase.toDouble());
    for (final element in elems) {
      if (element.count > 1) {
        // Enlarge rate adapted from Pakku.js: log(count) / log(base) once the
        // count passes the threshold; rate 1 keeps the 15px baseline that
        // matches the global danmaku size in view.dart (15 * scale).
        final rate = enlarge && element.count > enlargeThreshold
            ? log(element.count) / logBaseValue
            : 1.0;
        element.fontsize = (_defaultFontSize * rate).round();
      }

      final pos = element.progress ~/ 100;
      (_dmSegMap[pos] ??= []).add(element);
    }
  }

  List<DanmakuElem>? getCurrentDanmaku(int progress) {
    final int segmentIndex = calcSegment(progress);
    if (_isFileSource) {
      initFileDmIfNeeded();
      if (_mergeDanmaku && _fileMaxSegment != null) {
        if (!_mergedSeg.contains(segmentIndex) &&
            _rawDmSegMap.containsKey(segmentIndex)) {
          unawaited(_mergeSegment(segmentIndex));
        }
        final nextSeg = segmentIndex + 1;
        if (nextSeg <= _fileMaxSegment! &&
            !_mergedSeg.contains(nextSeg) &&
            _rawDmSegMap.containsKey(nextSeg) &&
            _shouldPrefetchNextSegment(progress, segmentIndex)) {
          unawaited(_mergeSegment(nextSeg));
        }
      }
    } else {
      if (_mergeDanmaku) {
        // Guard against final segment resolving after download completed.
        if (!_mergedSeg.contains(segmentIndex) &&
            (_rawDmSegMap.containsKey(segmentIndex) ||
                _pendingTailSegMap.containsKey(segmentIndex)) &&
            _canFinalizeSegment(segmentIndex)) {
          unawaited(_mergeSegment(segmentIndex));
        }
        if (_shouldPrefetchNextSegment(progress, segmentIndex)) {
          // Only prefetch the immediate next segment once approaching the
          // boundary window; Phase 1 already displays the bulk of each segment
          // without waiting for segment+1 or segment+2.
          _scheduleSegment(segmentIndex + 1, isPrefetch: true);
        }
      }
      if (!_requestedSeg.contains(segmentIndex)) {
        if (kDebugMode) {
          debugPrint(
            '[PlDanmakuController] current miss instance=${identityHashCode(this)} '
            'cid=$_cid progress=$progress segment=$segmentIndex',
          );
        }
        _scheduleSegment(segmentIndex);
        if (!_mergeDanmaku) {
          _scheduleSegment(segmentIndex + 1, isPrefetch: true);
        }
        return null;
      }
    }
    return _dmSegMap[progress ~/ 100];
  }

  bool _shouldPrefetchNextSegment(int progress, int segmentIndex) {
    if (!_mergeDanmaku) {
      return false;
    }
    final maxSegmentIndex = _maxSegmentIndex;
    if (maxSegmentIndex == null) {
      return false;
    }
    if (segmentIndex + 1 > maxSegmentIndex) {
      return false;
    }
    final currentSegmentEndMs = (segmentIndex + 1) * segmentLength;
    return currentSegmentEndMs - progress <= _prefetchLeadMs + _mergeWindowMs;
  }

  int? get _maxSegmentIndex {
    if (_isFileSource) {
      return _fileMaxSegment;
    }
    final totalDurationMs = _plPlayerController.duration.value * 1000;
    if (totalDurationMs <= 0) {
      return null;
    }
    return (totalDurationMs - 1) ~/ segmentLength;
  }

  bool _isLastSegment(int segmentIndex) {
    final maxSegmentIndex = _maxSegmentIndex;
    return maxSegmentIndex != null && segmentIndex >= maxSegmentIndex;
  }

  void _scheduleSegment(int segmentIndex, {bool isPrefetch = false}) {
    if (_isFileSource || _disposed || segmentIndex < 0) {
      return;
    }
    if (isPrefetch) {
      final maxSegmentIndex = _maxSegmentIndex;
      if (maxSegmentIndex == null || segmentIndex > maxSegmentIndex) {
        return;
      }
    }
    if (_missingSeg.contains(segmentIndex)) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex) ||
        _queuedSeg.contains(segmentIndex)) {
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (isPrefetch) {
      final retryAtMs = _prefetchRetryAtMs[segmentIndex];
      if (retryAtMs != null && nowMs < retryAtMs) {
        if (kDebugMode) {
          debugPrint(
            '[PlDanmakuController] skip prefetch cooldown '
            'instance=${identityHashCode(this)} cid=$_cid segment=$segmentIndex '
            'retryAfter=${retryAtMs - nowMs}ms',
          );
        }
        return;
      }
    }

    final request = _QueuedDanmakuRequest(
      segmentIndex: segmentIndex,
      isPrefetch: isPrefetch,
    );
    _queuedSeg.add(segmentIndex);
    if (isPrefetch) {
      _downloadQueue.addLast(request);
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] queue prefetch instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex queue=${_downloadQueue.length}',
        );
      }
    } else {
      _downloadQueue.addFirst(request);
      if (kDebugMode) {
        debugPrint(
          '[PlDanmakuController] queue current instance=${identityHashCode(this)} '
          'cid=$_cid segment=$segmentIndex queue=${_downloadQueue.length}',
        );
      }
    }
    unawaited(_pumpDownloadQueue());
  }

  Future<void> _pumpDownloadQueue() async {
    while (_downloadQueue.isNotEmpty &&
        !_disposed &&
        _activeDownloads < _maxConcurrentDownloads) {
      final request = _downloadQueue.removeFirst();
      _queuedSeg.remove(request.segmentIndex);
      _activeDownloads++;
      unawaited(
        queryDanmaku(request.segmentIndex, isPrefetch: request.isPrefetch)
            .catchError(Utils.reportError)
            .whenComplete(() {
              _activeDownloads--;
              if (!_disposed) {
                _pumpDownloadQueue();
              }
            }),
      );
    }
  }

  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_fileDmLoaded) return;
    _fileDmLoaded = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final file = File(
        path.join(
          (_plPlayerController.dataSource as FileSource).dir,
          PathUtils.danmakuName,
        ),
      );
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (_disposed || bytes.isEmpty) return;

      // Offload full-video protobuf decoding from the UI thread.
      final elems = bytes.length > 64 * 1024
          ? await compute(_decodeDmSegMobileElems, bytes)
          : _decodeDmSegMobileElems(bytes);
      if (_disposed || elems.isEmpty) return;

      if (_isLogin) {
        final midHash = _plPlayerController.midHash;
        for (final element in elems) {
          element.isSelf = element.midHash == midHash;
        }
      }

      if (!_mergeDanmaku) {
        _storeDanmaku(elems);
        return;
      }

      // Partition offline danmaku into 6-minute segments and merge the current
      // playback segment first instead of blocking on the whole video.
      var maxSeg = 0;
      for (final element in elems) {
        final seg = element.progress > 0 ? calcSegment(element.progress) : 0;
        if (seg > maxSeg) {
          maxSeg = seg;
        }
        (_rawDmSegMap[seg] ??= <DanmakuElem>[]).add(element);
      }
      for (var s = 0; s <= maxSeg; s++) {
        _rawDmSegMap.putIfAbsent(s, () => const <DanmakuElem>[]);
        _receivedSeg.add(s);
      }
      _fileMaxSegment = maxSeg;

      final currentSeg = calcSegment(
        _plPlayerController.positionInMilliseconds.clamp(0, 0x7FFFFFFF),
      ).clamp(0, maxSeg);
      await _mergeSegment(currentSeg);
    } catch (e, s) {
      if (!_disposed) {
        Utils.reportError(e, s);
      }
    }
  }
}

class _QueuedDanmakuRequest {
  const _QueuedDanmakuRequest({
    required this.segmentIndex,
    required this.isPrefetch,
  });

  final int segmentIndex;
  final bool isPrefetch;
}
