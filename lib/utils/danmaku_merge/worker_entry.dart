// Inspired by the existing danmaku merge pipeline.
// This file hosts the background isolate entry for merge tasks.

import 'dart:isolate';

import 'package:PiliPlus/utils/danmaku_merge/clusterer.dart';
import 'package:PiliPlus/utils/danmaku_merge/models.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_encoder.dart';
import 'package:PiliPlus/utils/danmaku_merge/worker_models.dart';
import 'package:flutter/foundation.dart';

const int _maxPreparedTextCacheEntries = 8192;
const int _evictBatchSize = 2048;
const int _maxCancelledOwners = 128;

@pragma('vm:entry-point')
void danmakuMergeWorkerMain(List<Object?> args) {
  final sendPort = args[0]! as SendPort;
  final initialDictContent = args[1] as String?;
  final receivePort = ReceivePort();
  sendPort.send(receivePort.sendPort);

  var pinyinEncoder = initialDictContent != null
      ? DanmakuPinyinEncoder.withDictionaryContent(initialDictContent)
      : DanmakuPinyinEncoder.empty();
  var hasPinyinDict = initialDictContent != null;

  if (kDebugMode) {
    debugPrint(
      '[DanmakuMergeWorker:Isolate] started, dictLoaded=$hasPinyinDict',
    );
  }

  // Bounded cache keyed by normalized text so variants differing only in
  // punctuation / width / spaces share one prepared entry without unbounded
  // memory growth across long videos or shared-worker reuse.
  final preparedTextCache = <String, DanmakuPreparedText>{};
  final cancelledOwners = <int>{};

  DanmakuPreparedText getPrepared(String normalized, int requiredMask) {
    final cached = preparedTextCache[normalized];
    if (cached != null && cached.hasFeatures(requiredMask)) {
      return cached;
    }
    final mergedMask = cached != null
        ? (cached.featureMask | requiredMask)
        : requiredMask;
    final prepared = DanmakuClusterer.prepareNormalizedText(
      normalized,
      hasPinyinDict ? pinyinEncoder : null,
      featureMask: mergedMask,
    );
    if (cached == null &&
        preparedTextCache.length >= _maxPreparedTextCacheEntries) {
      // Evict the oldest 25% in one amortized pass.
      final keysToRemove = preparedTextCache.keys
          .take(_evictBatchSize)
          .toList(growable: false);
      for (final key in keysToRemove) {
        preparedTextCache.remove(key);
      }
    }
    preparedTextCache[normalized] = prepared;
    return prepared;
  }

  receivePort.listen((message) {
    if (message is! Map<Object?, Object?>) {
      return;
    }
    final type = message['type'];
    if (type == 'shutdown') {
      if (kDebugMode) {
        debugPrint('[DanmakuMergeWorker:Isolate] shutdown');
      }
      receivePort.close();
      Isolate.exit();
    }
    if (type == 'load_dict') {
      if (!hasPinyinDict) {
        final dictContent = message['dictContent']! as String;
        pinyinEncoder = DanmakuPinyinEncoder.withDictionaryContent(dictContent);
        hasPinyinDict = true;
        // Drop any entries that may have been computed without the dictionary.
        preparedTextCache.clear();
        if (kDebugMode) {
          debugPrint(
            '[DanmakuMergeWorker:Isolate] loaded pinyin dict '
            'len=${dictContent.length}',
          );
        }
      }
      return;
    }
    if (type == 'cancel_owner') {
      final ownerId = message['ownerId']! as int;
      cancelledOwners.add(ownerId);
      while (cancelledOwners.length > _maxCancelledOwners) {
        cancelledOwners.remove(cancelledOwners.first);
      }
      return;
    }
    if (type != 'task') {
      return;
    }

    final task = DanmakuMergeTaskPayload.fromMessage(message);
    if (cancelledOwners.contains(task.ownerId)) {
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker:Isolate] skip cancelled task=${task.taskId} '
          'owner=${task.ownerId}',
        );
      }
      return;
    }

    if (kDebugMode) {
      debugPrint(
        '[DanmakuMergeWorker:Isolate] run task=${task.taskId} '
        'segment=${task.segmentIndex} current=${task.input.currentCount} '
        'next=${task.input.totalCount - task.input.currentCount} '
        'cutoff=${task.cutoffProgress}',
      );
    }
    try {
      final clusterer = DanmakuClusterer(
        config: task.config,
        pinyinEncoder: pinyinEncoder,
        prepareNormalizedText: getPrepared,
      );
      final result = clusterer.mergeColumnar(
        input: task.input,
        cutoffProgress: task.cutoffProgress,
      );
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker:Isolate] done task=${task.taskId} '
          'segment=${task.segmentIndex} out=${result.repIndices.length} '
          'tail=${result.tailIndices.length} '
          'textCache=${preparedTextCache.length}',
        );
      }
      sendPort.send(
        DanmakuMergeResultPayload(
          taskId: task.taskId,
          segmentIndex: task.segmentIndex,
          result: result,
        ).toMessage(),
      );
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[DanmakuMergeWorker:Isolate] failed task=${task.taskId} $error',
        );
      }
      sendPort.send(
        DanmakuMergeErrorPayload(
          taskId: task.taskId,
          message: error.toString(),
          stackTrace: stackTrace.toString(),
        ).toMessage(),
      );
    }
  });
}
