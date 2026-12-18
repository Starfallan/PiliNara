import 'dart:async' show StreamSubscription, Timer;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

mixin BlockConfigMixin {
  late final pgcSkipType = Pref.pgcSkipType;
  late final enablePgcSkip = pgcSkipType != SkipType.disable;
  late final enableSponsorBlock = Pref.enableSponsorBlock;
  late final enableBlock = enableSponsorBlock || enablePgcSkip;
  late final blockColor = Pref.blockColor;
  late final blockLimit = Pref.blockLimit * 1000;
  late final blockSettings = Pref.blockSettings;
  late final blockSkipWhenSeekIntoSegment = Pref.blockSkipWhenSeekIntoSegment;
  late final enableList = blockSettings
      .where((item) => item.second != SkipType.disable)
      .map((item) => item.first.name)
      .toSet();

  Color _getColor(SegmentType segment) => blockColor[segment.index];
}

mixin BlockMixin on GetxController {
  static const int _baseCrossWindowMs = 1000;

  int? _lastPosMs;
  int? _pendingSkipRangeStartMs;
  int? _pendingSkipTargetMs;
  final Set<SegmentModel> _handledWhileInside = Set<SegmentModel>.identity();
  final Set<SegmentModel> _pendingSkipSegments = Set<SegmentModel>.identity();
  BlockConfigMixin get blockConfig;
  StreamSubscription<Duration>? _blockListener;
  StreamSubscription<Duration>? get blockListener => _blockListener;
  late final List<SegmentModel> _segmentList = <SegmentModel>[];
  List<SegmentModel> get segmentList => _segmentList;
  late final RxList<Segment> segmentProgressList = <Segment>[].obs;
  bool _segmentSourceIsBlock = false;

  Timer? _skipTimer;
  late final listKey = GlobalKey<AnimatedListState>();
  late final List<Object> listData = [];

  RxString? get videoLabel => null;
  Player? get player;
  bool get autoPlay;
  int? get timeLength;
  bool get preInitPlayer;
  int get currPosInMilliseconds;
  bool get isFullScreen => false;
  bool get canAutoSkip => true;

  bool get isUgc;
  bool get isFileSource => false;
  late final isBlock = isUgc || !blockConfig.enablePgcSkip;

  Future<void> querySponsorBlock({
    required String bvid,
    required int cid,
  }) async {
    resetBlock();

    final result = await SponsorBlock.getSkipSegments(bvid: bvid, cid: cid);
    switch (result) {
      case Success<List<SegmentItemModel>>(:final response):
        handleSBData(response);
      case Error(:final code) when code != 404:
        if (kDebugMode) {
          result.toast();
        }
      default:
    }
  }

  void initSkip() {
    if (isClosed) return;
    final currentPlayer = player;
    if (_segmentList.isEmpty || currentPlayer == null) return;
    cancelBlockListener();
    // buffer 是无重放广播流，离线或已缓冲的视频可能不再发出 buffer 事件。
    _blockListener = currentPlayer.stream.position.listen((position) {
      if (!isClosed && identical(player, currentPlayer) &&
          currentPlayer.state.duration > Duration.zero) {
        _onPosChanged(position);
      }
    });
  }

  void _onPosChanged(Duration position) {
    if (!canAutoSkip) return;
    final msPos = position.inMilliseconds;
    if (msPos == _lastPosMs) return;

    int? prevPosMs = _lastPosMs;
    if (_pendingSkipTargetMs case final pendingTarget?) {
      final pendingStart = _pendingSkipRangeStartMs ?? 0;
      if (msPos >= pendingTarget) {
        // 自动跳过落地后，将 prevPosMs 对齐到目标点，避免 seek 轻微过冲时漏掉紧邻下一段
        prevPosMs = pendingTarget;
        _clearPendingSkip();
      } else if (msPos < pendingStart) {
        _clearPendingSkip();
      }
    }
    _lastPosMs = msPos;

    final durationMs = player?.state.duration.inMilliseconds ?? 0;
    final rate = math.max(1.0, player?.state.rate ?? 1.0);
    final maxStepMs = (_baseCrossWindowMs * rate).round();

    SegmentModel? trigger;
    List<SegmentModel>? manualTriggers;
    for (final item in _segmentList) {
      final start = item.segment.$1;
      final rawEnd = item.segment.$2;
      if (start == rawEnd) continue;
      final effectiveEnd =
          durationMs > 0 ? math.min(rawEnd, durationMs) : rawEnd;
      if (start >= effectiveEnd) continue;

      final isInside = msPos >= start && msPos < effectiveEnd;
      if (!isInside) {
        _handledWhileInside.remove(item);
        if (item.skipType == SkipType.skipManually) {
          item.hasSkipped = false;
        }
        continue;
      }

      if (_handledWhileInside.contains(item) ||
          _pendingSkipSegments.contains(item)) {
        continue;
      }

      if (!_shouldTriggerOnPosition(item, prevPosMs, msPos, maxStepMs)) {
        continue;
      }

      switch (item.skipType) {
        case SkipType.alwaysSkip:
          if (trigger == null || start < trigger.segment.$1) {
            trigger = item;
          }
        case SkipType.skipOnce:
          if (!item.hasSkipped &&
              (trigger == null || start < trigger.segment.$1)) {
            trigger = item;
          }
        case SkipType.skipManually:
          if (!item.hasSkipped) {
            (manualTriggers ??= []).add(item);
          }
        default:
          break;
      }
    }

    if (trigger != null) {
      final (:targetMs, :merged) = _mergeAutoSkipSegments(trigger, durationMs);
      for (final seg in merged) {
        _handledWhileInside.add(seg);
        _pendingSkipSegments.add(seg);
        if (seg.skipType == SkipType.skipOnce) {
          seg.hasSkipped = true;
        }
      }
      _pendingSkipRangeStartMs = trigger.segment.$1;
      _pendingSkipTargetMs = targetMs;
      onSkip(
        trigger,
        userInitiated: false,
        targetMs: targetMs,
        mergedItems: merged,
      );
    } else if (manualTriggers != null) {
      for (final item in manualTriggers) {
        item.hasSkipped = true;
        _handledWhileInside.add(item);
        onAddItem(item);
      }
    }
  }

  bool _shouldTriggerOnPosition(
    SegmentModel item,
    int? prevPosMs,
    int msPos,
    int maxStepMs,
  ) {
    if (blockConfig.blockSkipWhenSeekIntoSegment) return true;
    final start = item.segment.$1;
    if (prevPosMs == null) {
      return msPos - start < 1000;
    }
    return prevPosMs < start && msPos - prevPosMs <= maxStepMs;
  }

  int _clampTargetMs(int targetMs, {int? durationMs}) {
    final effectiveDuration =
        durationMs ?? (player?.state.duration.inMilliseconds ?? 0);
    if (effectiveDuration > 0 && targetMs > effectiveDuration) {
      return effectiveDuration;
    }
    return targetMs < 0 ? 0 : targetMs;
  }

  ({int targetMs, List<SegmentModel> merged}) _mergeAutoSkipSegments(
    SegmentModel trigger,
    int durationMs,
  ) {
    final merged = <SegmentModel>[trigger];
    final seen = Set<SegmentModel>.identity()..add(trigger);
    int targetMs = trigger.segment.$2;
    bool expanded = true;
    while (expanded) {
      expanded = false;
      for (final seg in _segmentList) {
        if (seen.contains(seg) || seg.segment.isEq) continue;
        final canAuto = switch (seg.skipType) {
          SkipType.alwaysSkip => true,
          SkipType.skipOnce => !seg.hasSkipped,
          _ => false,
        };
        if (!canAuto) continue;
        if (seg.segment.$1 >= trigger.segment.$1 &&
            seg.segment.$1 <= targetMs) {
          seen.add(seg);
          merged.add(seg);
          if (seg.segment.$2 > targetMs) {
            targetMs = seg.segment.$2;
            expanded = true;
          }
        }
      }
    }
    return (
      targetMs: _clampTargetMs(targetMs, durationMs: durationMs),
      merged: merged,
    );
  }

  Future<void> handleSBData(
    List<SegmentItemModel> list, {
    bool? useBlockConfig,
    bool? isBlockSource,
  }) async {
    if (isClosed) return;
    if (list.isNotEmpty) {
      try {
        final effectiveIsBlock = isBlockSource ?? isBlock;
        final effectiveUseBlockConfig = useBlockConfig ?? effectiveIsBlock;
        final duration = list.first.videoDuration ?? timeLength!;
        _segmentSourceIsBlock = effectiveIsBlock;
        // segmentList
        _segmentList.addAll(
          list
              .where(
                (item) {
                  if (item.segment[1] < item.segment[0]) {
                    return false;
                  }
                  final resolved = SegmentType.resolveCategory(item.category);
                  if (resolved == null) {
                    return false;
                  }
                  return !effectiveUseBlockConfig ||
                      blockConfig.enableList.contains(resolved.type.name);
                },
              )
              .map(
                (item) => SegmentModel.fromItemModel(
                  item,
                  effectiveUseBlockConfig ? blockConfig : null,
                ),
              ),
        );

        if (videoLabel case final videoLabel?) {
          // 非组内整片标签优先于组内标签（如 AIGC）展示，与插件展示优先级一致
          final fullSegments = _segmentList
              .where((e) => e.segment == const (0, 0))
              .toList()
            ..sort(
              (a, b) => (a.segmentType.isGroup ? 1 : 0).compareTo(
                b.segmentType.isGroup ? 1 : 0,
              ),
            );
          final labels = <String>{
            for (final seg in fullSegments) seg.displayTitle,
          };
          videoLabel.value = labels.join('/');
        }

        // _segmentProgressList
        segmentProgressList.addAll(
          _segmentList.map((e) {
            double start = (e.segment.$1 / duration).clamp(0.0, 1.0);
            double end = (e.segment.$2 / duration).clamp(0.0, 1.0);
            return Segment(
              start: start,
              end: end,
              color: blockConfig._getColor(e.segmentType),
            );
          }),
        );

        if (_blockListener == null && (autoPlay || preInitPlayer)) {
          initSkip();
        }
      } catch (e) {
        if (kDebugMode) debugPrint('failed to parse sponsorblock: $e');
      }
    }
  }

  void onAddItem(Object item) {
    if (listData.contains(item)) return;
    listData.insert(0, item);
    listKey.currentState?.insertItem(0);
    _skipTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (listData.isNotEmpty) {
        onRemoveItem(listData.length - 1, listData.last);
      }
    });
  }

  void onRemoveItem(int index, Object item) {
    EasyThrottle.throttle(
      'onRemoveItem',
      const Duration(milliseconds: 500),
      () {
        try {
          listData.removeAt(index);
          if (listData.isEmpty) {
            _stopSkipTimer();
          }
          listKey.currentState?.removeItem(
            index,
            (context, animation) => buildItem(item, animation),
          );
        } catch (_) {}
      },
    );
  }

  Widget buildItem(Object item, Animation<double> animation) =>
      throw UnimplementedError();

  void _stopSkipTimer() {
    if (_skipTimer != null) {
      _skipTimer!.cancel();
      _skipTimer = null;
    }
  }

  Future<void>? seekTo(Duration duration, {bool userInitiated = true});

  void _skipToast(
    SegmentModel item, {
    List<SegmentModel>? extraTracked,
  }) {
    if (autoPlay && Pref.blockToast) {
      _showBlockToast('已跳过${item.shortTitle}片段');
    }
    if (_segmentSourceIsBlock && Pref.blockTrack) {
      if (extraTracked != null && extraTracked.isNotEmpty) {
        for (final seg in extraTracked) {
          if (seg.uuid.isNotEmpty) {
            SponsorBlock.viewedVideoSponsorTime(seg.uuid);
          }
        }
      } else if (item.uuid.isNotEmpty) {
        SponsorBlock.viewedVideoSponsorTime(item.uuid);
      }
    }
  }

  Future<void> onSkip(
    SegmentModel item, {
    bool isSkip = true,
    bool userInitiated = true,
    int? targetMs,
    List<SegmentModel>? mergedItems,
  }) async {
    try {
      final seekTargetMs = _clampTargetMs(targetMs ?? item.segment.$2);
      await seekTo(
        Duration(milliseconds: seekTargetMs),
        userInitiated: userInitiated,
      );
      if (isSkip) {
        _skipToast(item, extraTracked: mergedItems);
      } else {
        _showBlockToast('已跳至${item.shortTitle}');
      }
    } catch (e) {
      if (!userInitiated) {
        _clearPendingSkip();
      }
      if (kDebugMode) debugPrint('failed to skip: $e');
      if (isSkip) {
        _showBlockToast('${item.shortTitle}片段跳过失败');
      } else {
        _showBlockToast('跳转失败');
      }
    }
  }

  void _showBlockToast(String msg) {
    SmartDialog.showToast(
      msg,
      alignment: isFullScreen ? const Alignment(0, 0.7) : null,
    );
  }

  void _showVoteDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: [
          DialogOption(
            child: const Text('赞成票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 1);
            },
          ),
          DialogOption(
            child: const Text('反对票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 0);
            },
          ),
          DialogOption(
            child: const Text('更改类别', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _showCategoryDialog(segment);
            },
          ),
        ],
      ),
    );
  }

  void _doVote(String uuid, int type) => SponsorBlock.voteOnSponsorTime(
    uuid: uuid,
    type: type,
  ).then((i) => SmartDialog.showToast(i.isSuccess ? '投票成功' : '投票失败: $i'));

  void _showCategoryDialog(SegmentModel segment) {
    final choices = <(SegmentType type, String wireCategory, String title)>[
      for (final type in SegmentType.values)
        if (type.isGroup)
          for (final sub in type.subCategories) (type, sub.name, sub.title)
        else
          (type, type.name, type.title),
    ];
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: choices
            .map(
              (choice) => ListTile(
                dense: true,
                onTap: () {
                  Get.back();
                  SponsorBlock.voteOnSponsorTime(
                    uuid: segment.uuid,
                    category: choice.$2,
                  ).then((i) {
                    SmartDialog.showToast(
                      '类别更改${i.isSuccess ? '成功' : '失败: $i'}',
                    );
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(choice.$1),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${choice.$3}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void showSBDetail() {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: Clip.hardEdge,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        children: _segmentList
            .map(
              (item) => ListTile(
                onTap: () {
                  Get.back();
                  if (_segmentSourceIsBlock) {
                    _showVoteDialog(item);
                  }
                },
                dense: true,
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item.segmentType),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.displayTitle}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                subtitle: Text(
                  '${DurationUtils.formatDuration(item.segment.$1 / 1000)} 至 ${DurationUtils.formatDuration(item.segment.$2 / 1000)}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.skipType.label,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.segment.$2 != 0)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: item.skipType == SkipType.showOnly
                              ? '跳至此片段'
                              : '跳过此片段',
                          onPressed: () {
                            Get.back();
                            onSkip(
                              item,
                              isSkip: item.skipType != SkipType.showOnly,
                            );
                          },
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            item.skipType == SkipType.showOnly
                                ? Icons.my_location
                                : MdiIcons.debugStepOver,
                            size: 18,
                            color: ColorScheme.of(
                              context,
                            ).onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 10),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void _clearPendingSkip() {
    _pendingSkipRangeStartMs = null;
    _pendingSkipTargetMs = null;
    _pendingSkipSegments.clear();
  }

  void _resetSkipTracking() {
    _lastPosMs = null;
    _clearPendingSkip();
    _handledWhileInside.clear();
  }

  void cancelBlockListener() {
    if (_blockListener != null) {
      _blockListener!.cancel();
      _blockListener = null;
    }
    _resetSkipTracking();
  }

  void resetBlock() {
    cancelBlockListener();
    _segmentSourceIsBlock = false;
    videoLabel?.value = '';
    _segmentList.clear();
    segmentProgressList.clear();
  }

  Duration? getFirstSegment([int pos = 0]) {
    for (var i in _segmentList..sort()) {
      final (start, end) = i.segment;
      if (start == end) {
        continue;
      } else if (start - pos < 100) {
        if (switch (i.skipType) {
          .alwaysSkip => true,
          .skipOnce => !i.hasSkipped,
          _ => false,
        }) {
          _skipToast(i);
          i.hasSkipped = true;
          pos = math.max(pos, i.segment.$2);
        }
      } else {
        break;
      }
    }
    if (pos != 0) {
      return Duration(milliseconds: pos);
    }
    return null;
  }

  @override
  void onClose() {
    _stopSkipTimer();
    if (blockConfig.enableBlock) {
      resetBlock();
    }
    super.onClose();
  }
}
