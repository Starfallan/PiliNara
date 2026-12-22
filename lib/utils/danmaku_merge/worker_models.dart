// Inspired by the existing danmaku merge pipeline.
// This file defines isolate-safe compact columnar request/response payloads.

import 'dart:isolate';
import 'dart:typed_data';

import 'package:PiliPlus/utils/danmaku_merge/models.dart';

class DanmakuMergeTaskPayload {
  const DanmakuMergeTaskPayload({
    required this.taskId,
    required this.ownerId,
    required this.segmentIndex,
    required this.config,
    required this.input,
    this.cutoffProgress,
  });

  final int taskId;
  final int ownerId;
  final int segmentIndex;
  final DanmakuMergeConfig config;
  final DanmakuColumnarInput input;
  final int? cutoffProgress;

  Map<String, Object?> toMessage() {
    return <String, Object?>{
      'type': 'task',
      'taskId': taskId,
      'ownerId': ownerId,
      'segmentIndex': segmentIndex,
      'config': _configToMessage(config),
      'cutoffProgress': cutoffProgress,
      'currentCount': input.currentCount,
      'totalCount': input.totalCount,
      'progresses': input.totalCount > 0
          ? TransferableTypedData.fromList(<TypedData>[input.progresses])
          : null,
      'modes': input.totalCount > 0
          ? TransferableTypedData.fromList(<TypedData>[input.modes])
          : null,
      'flags': input.totalCount > 0
          ? TransferableTypedData.fromList(<TypedData>[input.flags])
          : null,
      'contents': input.contents,
    };
  }

  static DanmakuMergeTaskPayload fromMessage(Map<Object?, Object?> message) {
    final totalCount = message['totalCount']! as int;
    final progressesData = message['progresses'] as TransferableTypedData?;
    final modesData = message['modes'] as TransferableTypedData?;
    final flagsData = message['flags'] as TransferableTypedData?;

    return DanmakuMergeTaskPayload(
      taskId: message['taskId']! as int,
      ownerId: message['ownerId']! as int,
      segmentIndex: message['segmentIndex']! as int,
      config: _configFromMessage(message['config']! as Map<Object?, Object?>),
      cutoffProgress: message['cutoffProgress'] as int?,
      input: DanmakuColumnarInput(
        currentCount: message['currentCount']! as int,
        progresses: progressesData != null
            ? progressesData.materialize().asInt32List(0, totalCount)
            : Int32List(0),
        modes: modesData != null
            ? modesData.materialize().asUint8List(0, totalCount)
            : Uint8List(0),
        flags: flagsData != null
            ? flagsData.materialize().asUint8List(0, totalCount)
            : Uint8List(0),
        contents: (message['contents']! as List<Object?>).cast<String>(),
      ),
    );
  }

  static Map<String, Object?> _configToMessage(DanmakuMergeConfig config) {
    return <String, Object?>{
      'enabled': config.enabled,
      'windowMs': config.windowMs,
      'maxDistance': config.maxDistance,
      'maxCosine': config.maxCosine,
      'representativePercent': config.representativePercent,
      'usePinyin': config.usePinyin,
      'crossMode': config.crossMode,
      'skipSubtitle': config.skipSubtitle,
      'skipAdvanced': config.skipAdvanced,
      'skipBottom': config.skipBottom,
    };
  }

  static DanmakuMergeConfig _configFromMessage(Map<Object?, Object?> message) {
    return DanmakuMergeConfig(
      enabled: message['enabled']! as bool,
      windowMs: message['windowMs']! as int,
      maxDistance: message['maxDistance']! as int,
      maxCosine: message['maxCosine']! as int,
      representativePercent: message['representativePercent']! as int,
      usePinyin: message['usePinyin']! as bool,
      crossMode: message['crossMode']! as bool,
      skipSubtitle: message['skipSubtitle']! as bool,
      skipAdvanced: message['skipAdvanced']! as bool,
      skipBottom: message['skipBottom']! as bool,
    );
  }
}

class DanmakuMergeResultPayload {
  const DanmakuMergeResultPayload({
    required this.taskId,
    required this.segmentIndex,
    required this.result,
  });

  final int taskId;
  final int segmentIndex;
  final DanmakuColumnarResult result;

  Map<String, Object?> toMessage() {
    final outLen = result.repIndices.length;
    final tailLen = result.tailIndices.length;
    return <String, Object?>{
      'type': 'result',
      'taskId': taskId,
      'segmentIndex': segmentIndex,
      'outLen': outLen,
      'tailLen': tailLen,
      'repIndices': outLen > 0
          ? TransferableTypedData.fromList(<TypedData>[result.repIndices])
          : null,
      'counts': outLen > 0
          ? TransferableTypedData.fromList(<TypedData>[result.counts])
          : null,
      'overrideContents': result.overrideContents,
      'tailIndices': tailLen > 0
          ? TransferableTypedData.fromList(<TypedData>[result.tailIndices])
          : null,
    };
  }

  static DanmakuMergeResultPayload fromMessage(Map<Object?, Object?> message) {
    final outLen = message['outLen']! as int;
    final tailLen = message['tailLen']! as int;
    final repData = message['repIndices'] as TransferableTypedData?;
    final countsData = message['counts'] as TransferableTypedData?;
    final tailData = message['tailIndices'] as TransferableTypedData?;

    return DanmakuMergeResultPayload(
      taskId: message['taskId']! as int,
      segmentIndex: message['segmentIndex']! as int,
      result: DanmakuColumnarResult(
        repIndices: repData != null
            ? repData.materialize().asInt32List(0, outLen)
            : Int32List(0),
        counts: countsData != null
            ? countsData.materialize().asInt32List(0, outLen)
            : Int32List(0),
        overrideContents: (message['overrideContents']! as List<Object?>)
            .cast<String?>(),
        tailIndices: tailData != null
            ? tailData.materialize().asInt32List(0, tailLen)
            : Int32List(0),
      ),
    );
  }
}

class DanmakuMergeErrorPayload {
  const DanmakuMergeErrorPayload({
    required this.taskId,
    required this.message,
    required this.stackTrace,
  });

  final int taskId;
  final String message;
  final String stackTrace;

  Map<String, Object?> toMessage() {
    return <String, Object?>{
      'type': 'error',
      'taskId': taskId,
      'message': message,
      'stackTrace': stackTrace,
    };
  }
}
