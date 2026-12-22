// Inspired by the existing danmaku merge pipeline.
// This file provides a persistent background isolate for merge tasks with
// compact columnar IPC (zero Protobuf round-trips) and shared-worker reuse.

import 'dart:async';
import 'dart:isolate';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/utils/danmaku_merge/clusterer.dart';
import 'package:PiliPlus/utils/danmaku_merge/models.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_encoder.dart';
import 'package:PiliPlus/utils/danmaku_merge/worker_entry.dart';
import 'package:PiliPlus/utils/danmaku_merge/worker_models.dart';
import 'package:flutter/foundation.dart';

class DanmakuMergeSegmentOutput {
  const DanmakuMergeSegmentOutput({
    required this.merged,
    required this.deferredTail,
  });

  final List<DanmakuElem> merged;
  final List<DanmakuElem> deferredTail;
}

class _PendingMergeTask {
  _PendingMergeTask({
    required this.ownerId,
    required this.completer,
  });

  final int ownerId;
  final Completer<DanmakuColumnarResult> completer;
}

class DanmakuMergeWorkerClient {
  DanmakuMergeWorkerClient({
    required this.dictionaryLoader,
  });

  static DanmakuMergeWorkerClient? _sharedInstance;
  static int _nextOwnerId = 1;

  /// Returns an application-wide shared worker instance so switching videos,
  /// parts, or PiP windows reuses the warm Isolate, parsed pinyin table, and
  /// bounded text cache with zero cold-start latency.
  static DanmakuMergeWorkerClient shared(
    Future<String> Function(String path) dictionaryLoader,
  ) {
    return _sharedInstance ??= DanmakuMergeWorkerClient(
      dictionaryLoader: dictionaryLoader,
    );
  }

  static int nextOwnerId() => _nextOwnerId++;

  final Future<String> Function(String path) dictionaryLoader;

  Isolate? _isolate;
  SendPort? _sendPort;
  ReceivePort? _receivePort;
  StreamSubscription<Object?>? _subscription;
  Completer<void>? _startupCompleter;
  Future<void>? _dictLoadFuture;
  bool _dictLoadedInWorker = false;
  int _nextTaskId = 0;
  final Map<int, _PendingMergeTask> _pending = <int, _PendingMergeTask>{};
  final Set<int> _cancelledOwners = <int>{};
  static const int _maxCancelledOwners = 128;

  Future<List<DanmakuElem>> mergeSegment({
    required int segmentIndex,
    required DanmakuMergeConfig config,
    required List<DanmakuElem> currentSegment,
    required List<DanmakuElem> nextSegmentPrefix,
    int ownerId = 0,
  }) async {
    final output = await mergeSegmentWithCutoff(
      segmentIndex: segmentIndex,
      config: config,
      currentSegment: currentSegment,
      nextSegmentPrefix: nextSegmentPrefix,
      ownerId: ownerId,
    );
    return output.merged;
  }

  Future<DanmakuMergeSegmentOutput> mergeSegmentWithCutoff({
    required int segmentIndex,
    required DanmakuMergeConfig config,
    required List<DanmakuElem> currentSegment,
    required List<DanmakuElem> nextSegmentPrefix,
    int? cutoffProgress,
    int ownerId = 0,
  }) async {
    if (!config.enabled || currentSegment.isEmpty) {
      return DanmakuMergeSegmentOutput(
        merged: currentSegment,
        deferredTail: const <DanmakuElem>[],
      );
    }
    if (ownerId != 0 && _cancelledOwners.contains(ownerId)) {
      throw StateError('Danmaku merge task cancelled for owner=$ownerId');
    }

    final needPinyin = config.usePinyin && config.maxDistance > 0;
    await _ensureStarted(preloadPinyin: needPinyin);
    if (ownerId != 0 && _cancelledOwners.contains(ownerId)) {
      throw StateError('Danmaku merge task cancelled for owner=$ownerId');
    }
    if (needPinyin && !_dictLoadedInWorker) {
      await _ensureDictionaryLoaded();
      if (ownerId != 0 && _cancelledOwners.contains(ownerId)) {
        throw StateError('Danmaku merge task cancelled for owner=$ownerId');
      }
    }

    final sendPort = _sendPort;
    if (sendPort == null) {
      throw StateError('Danmaku merge worker disposed');
    }

    final input = DanmakuClusterer.buildColumnarInput(
      currentSegment,
      nextSegmentPrefix,
    );
    final taskId = _nextTaskId++;
    final completer = Completer<DanmakuColumnarResult>();
    _pending[taskId] = _PendingMergeTask(
      ownerId: ownerId,
      completer: completer,
    );

    if (kDebugMode) {
      debugPrint(
        '[DanmakuMergeWorker] submit task=$taskId owner=$ownerId '
        'segment=$segmentIndex current=${currentSegment.length} '
        'next=${nextSegmentPrefix.length} cutoff=$cutoffProgress',
      );
    }

    sendPort.send(
      DanmakuMergeTaskPayload(
        taskId: taskId,
        ownerId: ownerId,
        segmentIndex: segmentIndex,
        config: config,
        input: input,
        cutoffProgress: cutoffProgress,
      ).toMessage(),
    );

    final columnar = await completer.future;
    return _materializeOutput(
      currentSegment: currentSegment,
      nextSegmentPrefix: nextSegmentPrefix,
      result: columnar,
    );
  }

  /// Spawns the isolate ahead of time (e.g. in parallel with the first
  /// danmaku request) so the first merge doesn't pay the startup cost.
  Future<void> warmUp({bool preloadPinyin = true}) async {
    try {
      await _ensureStarted(preloadPinyin: preloadPinyin);
    } catch (_) {
      // Startup failures surface through the first real merge call, which
      // retries from a clean state.
    }
  }

  /// Cancels any pending tasks belonging to [ownerId] without tearing down
  /// the shared isolate.
  void cancelOwner(int ownerId) {
    if (ownerId == 0) return;
    _cancelledOwners.add(ownerId);
    while (_cancelledOwners.length > _maxCancelledOwners) {
      _cancelledOwners.remove(_cancelledOwners.first);
    }
    _sendPort?.send(<String, Object?>{
      'type': 'cancel_owner',
      'ownerId': ownerId,
    });
    final cancelledIds = <int>[];
    _pending.forEach((taskId, task) {
      if (task.ownerId == ownerId) {
        cancelledIds.add(taskId);
      }
    });
    for (final taskId in cancelledIds) {
      final task = _pending.remove(taskId);
      if (task != null && !task.completer.isCompleted) {
        task.completer.completeError(
          StateError('Danmaku merge task cancelled for owner=$ownerId'),
        );
      }
    }
  }

  Future<void> dispose() async {
    _sendPort?.send(const <String, Object?>{'type': 'shutdown'});
    final startup = _startupCompleter;
    if (startup != null && !startup.isCompleted) {
      startup.completeError(
        StateError('Danmaku merge worker disposed during startup'),
      );
    }
    for (final task in _pending.values) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(
          StateError('Danmaku merge worker disposed before task completion'),
        );
      }
    }
    _pending.clear();
    _cancelledOwners.clear();
    await _subscription?.cancel();
    _receivePort?.close();
    _isolate?.kill(priority: Isolate.immediate);
    _subscription = null;
    _receivePort = null;
    _sendPort = null;
    _isolate = null;
    _startupCompleter = null;
    _dictLoadFuture = null;
    _dictLoadedInWorker = false;
  }

  Future<void> _ensureStarted({required bool preloadPinyin}) async {
    if (_sendPort != null) {
      return;
    }
    if (_startupCompleter != null) {
      return _startupCompleter!.future;
    }

    final completer = Completer<void>();
    _startupCompleter = completer;
    try {
      _receivePort = ReceivePort();
      _subscription = _receivePort!.listen(_handleMessage);

      String? dictContent;
      if (preloadPinyin) {
        dictContent = await dictionaryLoader(DanmakuPinyinEncoder.assetPath);
        _dictLoadedInWorker = true;
      }
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker] spawning isolate, '
          'dictLength=${dictContent?.length ?? 0}',
        );
      }
      final isolate = await Isolate.spawn<List<Object?>>(
        danmakuMergeWorkerMain,
        <Object?>[_receivePort!.sendPort, dictContent],
      );
      if (completer.isCompleted) {
        // Disposed while starting up.
        isolate.kill(priority: Isolate.immediate);
      } else {
        _isolate = isolate;
      }
    } catch (e, s) {
      await _subscription?.cancel();
      _receivePort?.close();
      _subscription = null;
      _receivePort = null;
      _isolate = null;
      _dictLoadedInWorker = false;
      if (identical(_startupCompleter, completer)) {
        _startupCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.completeError(e, s);
      }
    }
    return completer.future;
  }

  Future<void> _ensureDictionaryLoaded() async {
    if (_dictLoadedInWorker) return;
    if (_dictLoadFuture != null) {
      return _dictLoadFuture;
    }
    final future = () async {
      final dictContent = await dictionaryLoader(DanmakuPinyinEncoder.assetPath);
      final sendPort = _sendPort;
      if (sendPort == null) {
        throw StateError('Danmaku merge worker disposed');
      }
      sendPort.send(<String, Object?>{
        'type': 'load_dict',
        'dictContent': dictContent,
      });
      _dictLoadedInWorker = true;
    }();
    _dictLoadFuture = future;
    try {
      await future;
    } finally {
      if (identical(_dictLoadFuture, future)) {
        _dictLoadFuture = null;
      }
    }
  }

  static DanmakuMergeSegmentOutput _materializeOutput({
    required List<DanmakuElem> currentSegment,
    required List<DanmakuElem> nextSegmentPrefix,
    required DanmakuColumnarResult result,
  }) {
    final curLen = currentSegment.length;
    final outLen = result.repIndices.length;
    final merged = List<DanmakuElem>.generate(outLen, (i) {
      final repIdx = result.repIndices[i];
      final source = repIdx < curLen
          ? currentSegment[repIdx]
          : nextSegmentPrefix[repIdx - curLen];
      final count = result.counts[i];
      final overrideContent = result.overrideContents[i];
      // Avoid deepCopy() for pass-through or unmerged singletons whose content
      // did not change: _storeDanmaku only mutates fontsize when count > 1.
      if (count <= 1 && overrideContent == null) {
        return source;
      }
      final copy = source.deepCopy()..count = count;
      if (overrideContent != null) {
        copy.content = overrideContent;
      }
      return copy;
    }, growable: false);

    final tailLen = result.tailIndices.length;
    final deferredTail = tailLen == 0
        ? const <DanmakuElem>[]
        : List<DanmakuElem>.generate(
            tailLen,
            (i) => currentSegment[result.tailIndices[i]],
            growable: false,
          );

    return DanmakuMergeSegmentOutput(
      merged: merged,
      deferredTail: deferredTail,
    );
  }

  void _handleMessage(Object? message) {
    if (message is SendPort) {
      _sendPort = message;
      if (kDebugMode) {
        debugPrint('[DanmakuMergeWorker] isolate ready');
      }
      _startupCompleter?.complete();
      _startupCompleter = null;
      return;
    }
    if (message is! Map<Object?, Object?>) {
      return;
    }

    final type = message['type'];
    if (type == 'result') {
      final payload = DanmakuMergeResultPayload.fromMessage(message);
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker] result task=${payload.taskId} '
          'segment=${payload.segmentIndex} '
          'out=${payload.result.repIndices.length} '
          'tail=${payload.result.tailIndices.length}',
        );
      }
      final pending = _pending.remove(payload.taskId);
      if (pending != null && !pending.completer.isCompleted) {
        pending.completer.complete(payload.result);
      }
      return;
    }

    if (type == 'error') {
      final taskId = message['taskId']! as int;
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker] error task=$taskId ${message['message']}',
        );
      }
      final pending = _pending.remove(taskId);
      if (pending != null && !pending.completer.isCompleted) {
        pending.completer.completeError(
          StateError(message['message']! as String),
          StackTrace.fromString(message['stackTrace']! as String),
        );
      }
    }
  }
}
