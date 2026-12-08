import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/live/live_fans_medal/item.dart';
import 'package:PiliPlus/pages/fans_medal/controller.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/member/widget/medal_widget.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FansMedalPanel extends StatefulWidget {
  final LiveRoomController liveRoomController;
  final VoidCallback? onOpenSetting;
  final VoidCallback? onOpenManage;

  const FansMedalPanel({
    super.key,
    required this.liveRoomController,
    this.onOpenSetting,
    this.onOpenManage,
  });

  @override
  State<FansMedalPanel> createState() => _FansMedalPanelState();
}

class _FansMedalPanelState extends State<FansMedalPanel> {
  LiveRoomController get _liveController => widget.liveRoomController;
  FansMedalController get _medalController => _liveController.medalController;

  @override
  void initState() {
    super.initState();
    _medalController
      ..roomId = _liveController.roomId
      ..targetId = _liveController.ruid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _liveController.getUserMedal();
      _medalController.onRefresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        _TitleBar(
          medalController: _medalController,
          onOpenSetting: widget.onOpenSetting,
          onOpenManage: widget.onOpenManage,
        ),
        Expanded(
          child: Obx(() {
            return switch (_medalController.loadingState.value) {
              Loading() => const SizedBox(height: 160, child: m3eLoading),
              Error(:final errMsg) => _ErrorView(
                error: errMsg ?? '加载失败',
                onRetry: _medalController.onRefresh,
              ),
              Success(:final response) => () {
                final items = response ?? const <FansMedalItem>[];
                if (items.isEmpty) {
                  return Center(
                    child: Text(
                      '还没有粉丝勋章',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return _FansMedalList(
                  items: items,
                  liveRoomController: _liveController,
                  medalController: _medalController,
                );
              }(),
            };
          }),
        ),
      ],
    );
  }
}

class _TitleBar extends StatelessWidget {
  final FansMedalController medalController;
  final VoidCallback? onOpenSetting;
  final VoidCallback? onOpenManage;

  const _TitleBar({
    required this.medalController,
    this.onOpenSetting,
    this.onOpenManage,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 8),
        child: Row(
          children: [
            Text(
              '粉丝勋章',
              style: theme.textTheme.titleMedium,
            ),
            const Spacer(),
            Obx(() {
              final total = medalController.count.value;
              if (total != null) {
                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    '共 $total 枚',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            }),
            if (onOpenSetting != null)
              IconButton(
                icon: const Icon(Icons.tune_outlined, size: 20),
                onPressed: onOpenSetting,
                tooltip: '展示设置',
              ),
            if (onOpenManage != null)
              IconButton(
                icon: const Icon(Icons.open_in_new_outlined, size: 20),
                onPressed: onOpenManage,
                tooltip: '勋章管理',
              ),
            IconButton(
              icon: const Icon(Icons.refresh, size: 20),
              onPressed: medalController.onRefresh,
              tooltip: '刷新',
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;

  const _ErrorView({
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onRetry,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

class _FansMedalList extends StatefulWidget {
  final List<FansMedalItem> items;
  final LiveRoomController liveRoomController;
  final FansMedalController medalController;

  const _FansMedalList({
    required this.items,
    required this.liveRoomController,
    required this.medalController,
  });

  @override
  State<_FansMedalList> createState() => _FansMedalListState();
}

class _FansMedalListState extends State<_FansMedalList> {
  bool _acting = false;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.medalController.isEnd &&
          _scrollController.hasClients &&
          _scrollController.position.maxScrollExtent == 0) {
        widget.medalController.onLoadMore();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMore = !widget.medalController.isEnd;
    final itemCount = widget.items.length + (hasMore ? 1 : 0);
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (!widget.medalController.isEnd &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 200) {
          widget.medalController.onLoadMore();
        }
        return false;
      },
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 2),
        itemBuilder: (context, index) {
          if (hasMore && index == widget.items.length) {
            return const SizedBox(
              height: 48,
              child: m3eLoading,
            );
          }
          final item = widget.items[index];
          return _FansMedalTile(
            item: item,
            acting: _acting,
            onTap: () => _handleTap(item),
          );
        },
      ),
    );
  }

  Future<void> _handleTap(FansMedalItem item) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final isWearing = item.medal.wearingStatus == 1;
      final ok = isWearing
          ? await widget.medalController.onTakeOff(item)
          : await widget.medalController.onWear(item);
      if (!ok || !mounted) return;
      final res = await widget.liveRoomController.getUserMedal();
      if (!mounted) return;
      if (isWearing) {
        SmartDialog.showToast('已取消佩戴');
      } else {
        final medal = widget.liveRoomController.medal.rawValue;
        if (res && medal != null && medal.id != item.uinfoMedal.id) {
          SmartDialog.showToast('该直播间不支持展示其他粉丝牌');
        } else {
          SmartDialog.showToast('已佩戴 ${item.uinfoMedal.name ?? ''}');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _acting = false);
      }
    }
  }
}

class _FansMedalTile extends StatelessWidget {
  final FansMedalItem item;
  final bool acting;
  final VoidCallback onTap;

  const _FansMedalTile({
    required this.item,
    required this.acting,
    required this.onTap,
  });

  bool get _isWearing => item.medal.wearingStatus == 1;

  /// 亲密度与今日上限合并为一行，让进度条独占整行、各项等长
  String? get _supportingText {
    final medal = item.medal;
    final parts = [
      if (medal.nextIntimacy > 0)
        '${medal.intimacy}/${medal.nextIntimacy} 亲密度',
      if (medal.dayLimit > 0)
        '今日上限 ${NumUtils.numFormat(medal.todayFeed)}/${NumUtils.numFormat(medal.dayLimit)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isWearing = _isWearing;

    final containerColor = isWearing
        ? colorScheme.secondaryContainer
        : colorScheme.surfaceContainerLow;
    final borderRadius = isWearing ? 16.0 : 12.0;
    final foregroundColor = isWearing
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurface;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: acting ? null : onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: Stack(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 88),
              decoration: BoxDecoration(
                color: containerColor,
                borderRadius: BorderRadius.circular(borderRadius),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: NetworkImgLayer(
                      src: item.anchorInfo.avatar ?? '',
                      width: 40,
                      height: 40,
                      type: ImageType.avatar,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.superscript != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              item.superscript!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: isWearing
                                    ? colorScheme.onSecondaryContainer
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            _buildMedalChip(context),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                item.anchorInfo.nickName,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: foregroundColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (item.medal.nextIntimacy > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: LinearProgressIndicator(
                              value: (item.medal.intimacy /
                                      item.medal.nextIntimacy)
                                  .clamp(0.0, 1.0),
                              minHeight: 4,
                              // 默认轨道色就是 secondaryContainer，与佩戴中的容器色同色会整段隐形
                              backgroundColor: isWearing
                                  ? colorScheme.onSecondaryContainer.withValues(
                                      alpha: 0.24,
                                    )
                                  : null,
                            ),
                          ),
                        if (_supportingText case final supportingText?)
                          Text(
                            supportingText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: isWearing
                                  ? colorScheme.onSecondaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // 选中标悬浮于右上角，不占布局宽度，避免选中项内容区被挤窄
            if (isWearing)
              Positioned(
                top: 10,
                right: 16,
                child: Icon(
                  Icons.check_circle,
                  size: 20,
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMedalChip(BuildContext context) {
    final uinfoMedal = item.uinfoMedal;
    if (uinfoMedal.name != null &&
        uinfoMedal.level != null &&
        uinfoMedal.v2MedalColorStart != null &&
        uinfoMedal.v2MedalColorStart!.isNotEmpty &&
        uinfoMedal.v2MedalColorText != null &&
        uinfoMedal.v2MedalColorText!.isNotEmpty) {
      return MedalWidget.fromMedalInfo(
        medal: uinfoMedal,
        padding: MedalWidget.mediumPadding,
      );
    }
    return MedalWidget(
      medalName: uinfoMedal.name ?? '',
      level: uinfoMedal.level ?? 0,
      backgroundColor: const Color(0xCC919298),
      nameColor: Colors.white,
      padding: MedalWidget.mediumPadding,
    );
  }
}
