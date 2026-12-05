import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/progress_bar/video_progress_indicator.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/common/stat_type.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 水平布局
class VideoCardH extends StatelessWidget {
  static final RxSet<String> clickedBvids = <String>{}.obs;
  static const _menuSize = 29.0;

  const VideoCardH({
    super.key,
    required this.videoItem,
    this.onTap,
    this.onViewLater,
    this.onRemove,
    this.adaptive = false,
  });
  final HorizontalVideoModel videoItem;
  final VoidCallback? onTap;
  final ValueChanged<int>? onViewLater;
  final VoidCallback? onRemove;
  final bool adaptive;

  void onLongPress() => imageSaveDialog(
    bvid: videoItem.bvid,
    title: videoItem.title,
    cover: videoItem.cover,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      type: .transparency,
      child: Stack(
        clipBehavior: .none,
        children: [
          InkWell(
            onLongPress: onLongPress,
            onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
            onTap: onTap ?? () => pushVideoH(videoItem),
            child: Padding(
              padding: const .symmetric(
                horizontal: Style.safeSpace,
                vertical: 5,
              ),
              child: Row(
                crossAxisAlignment: .start,
                children: [
                  SizedBox(
                    height: adaptive ? 100 : null,
                    child: AspectRatio(
                      aspectRatio: Style.aspectRatio,
                      child: LayoutBuilder(
                        builder: (context, boxConstraints) {
                          final double maxWidth = boxConstraints.maxWidth;
                          final double maxHeight = boxConstraints.maxHeight;

                          final progress = videoItem.progress;

                          return Stack(
                            clipBehavior: .none,
                            children: [
                              NetworkImgLayer(
                                src: videoItem.cover,
                                width: maxWidth,
                                height: maxHeight,
                              ),
                              if (videoItem.badge case final badge?)
                                PBadge(
                                  text: badge,
                                  top: 6.0,
                                  right: 6.0,
                                  type: switch (badge) {
                                    '充电专属' => .error,
                                    _ => .primary,
                                  },
                                ),
                              if (progress != null && progress != 0) ...[
                                PBadge(
                                  text: progress == -1
                                      ? '已看完'
                                      : '${DurationUtils.formatDuration(progress)}/${DurationUtils.formatDuration(videoItem.duration)}',
                                  right: 6,
                                  bottom: 8,
                                  type: .gray,
                                ),
                                Positioned(
                                  left: 0,
                                  bottom: 0,
                                  right: 0,
                                  child: VideoProgressIndicator(
                                    color: theme.colorScheme.primary,
                                    backgroundColor:
                                        theme.colorScheme.secondaryContainer,
                                    progress: progress == -1
                                        ? 1
                                        : progress / videoItem.duration,
                                  ),
                                ),
                              ] else if (videoItem.duration > 0)
                                PBadge(
                                  text: DurationUtils.formatDuration(
                                    videoItem.duration,
                                  ),
                                  right: 6.0,
                                  bottom: 6.0,
                                  type: .gray,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  content(theme),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            right: 12,
            width: _menuSize,
            height: _menuSize,
            child: VideoPopupMenu(
              iconSize: 17,
              videoItem: videoItem,
              onRemove: onRemove,
            ),
          ),
        ],
      ),
    );
  }

  Widget content(ThemeData theme) {
    String pubdate = DateFormatUtils.dateFormat(videoItem.pubdate);
    if (pubdate != '') pubdate += '  ';
    return Expanded(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          if (videoItem.titleList?.isNotEmpty == true)
            Expanded(
              child: Obx(() {
                final key = videoItem.bvid ?? videoItem.aid?.toString();
                final isClicked =
                    key != null && VideoCardH.clickedBvids.contains(key);
                return Text.rich(
                  overflow: .ellipsis,
                  maxLines: 2,
                  TextSpan(
                    children: videoItem.titleList!
                        .map(
                          (e) => TextSpan(
                            text: e.text,
                            style: TextStyle(
                              fontSize: theme.textTheme.bodyMedium!.fontSize,
                              height: 1.42,
                              letterSpacing: 0.3,
                              color: isClicked
                                  ? theme.colorScheme.outline
                                  : e.isEm
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                );
              }),
            )
          else
            Expanded(
              child: Obx(() {
                final key = videoItem.bvid ?? videoItem.aid?.toString();
                final isClicked =
                    key != null && VideoCardH.clickedBvids.contains(key);
                return Text(
                  videoItem.title,
                  textAlign: .start,
                  style: TextStyle(
                    fontSize: theme.textTheme.bodyMedium!.fontSize,
                    height: 1.42,
                    letterSpacing: 0.3,
                    color: isClicked ? theme.colorScheme.outline : null,
                  ),
                  maxLines: 2,
                  overflow: .ellipsis,
                );
              }),
            ),
          if (adaptive)
            _adaptiveMetadata(theme, pubdate)
          else ...[
            Text(
              "$pubdate${remarkedName(
                videoItem.owner.mid,
                videoItem.owner.name ?? '',
              )}",
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                height: 1,
                color: theme.colorScheme.outline,
                overflow: .ellipsis,
              ),
            ),
            if (videoItem.isLive != true) ...[
              const SizedBox(height: 3),
              Row(
                spacing: 8,
                children: [
                  StatWidget(
                    type: .play,
                    value: videoItem.stat.view,
                  ),
                  StatWidget(
                    type: .danmaku,
                    value: videoItem.stat.danmu,
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _adaptiveMetadata(ThemeData theme, String pubdate) {
    final owner = remarkedName(videoItem.owner.mid, videoItem.owner.name ?? '');
    final play = NumUtils.numFormat(videoItem.stat.view);
    final danmaku = NumUtils.numFormat(videoItem.stat.danmu);
    return Padding(
      // 两行都避开右下角 29dp 菜单，并留 6dp 间隔。
      padding: const EdgeInsets.only(right: _menuSize + 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final style = DefaultTextStyle.of(context).style.copyWith(
            fontSize: 12,
            fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
            letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
            wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
            color: theme.colorScheme.outline,
          );
          double textWidth(String text) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.maybeLocaleOf(context),
              maxLines: 1,
            )..layout();
            final width = painter.didExceedMaxLines
                ? double.infinity
                : painter.width;
            painter.dispose();
            return width;
          }

          Widget stat(StatType type, String value) {
            final color = theme.colorScheme.outline.withValues(alpha: 0.8);
            return Row(
              mainAxisSize: .min,
              spacing: 2,
              children: [
                Icon(
                  type.iconData,
                  semanticLabel: type.label,
                  size: 13,
                  color: color,
                ),
                Flexible(
                  child: Text(
                    value,
                    style: style.copyWith(color: color),
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
              ],
            );
          }

          final fullOwner = '$pubdate$owner'.trimRight();
          final showDate = textWidth(fullOwner) <= constraints.maxWidth;
          // 每项含 13dp 图标、2dp 图文间隔，两项之间保持 8dp。
          final showDanmaku = 30 + 8 + textWidth(play) + textWidth(danmaku) <=
              constraints.maxWidth;
          return Column(
            crossAxisAlignment: .start,
            children: [
              Text(
                showDate ? fullOwner : owner,
                style: style.copyWith(height: 1),
                maxLines: 1,
                overflow: .ellipsis,
              ),
              if (videoItem.isLive != true && constraints.maxWidth >= 15) ...[
                const SizedBox(height: 3),
                Row(
                  spacing: 8,
                  children: [
                    Flexible(child: stat(.play, play)),
                    if (showDanmaku) stat(.danmaku, danmaku),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

Future<void> pushVideoH(HorizontalVideoModel videoItem) async {
  if (videoItem.isPugv ?? false) {
    PageUtils.viewPugv(seasonId: videoItem.seasonId);
    return;
  }

  if (videoItem.isLive ?? false) {
    if (videoItem.roomId case final roomId?) {
      PageUtils.toLiveRoom(roomId);
    }
    return;
  }

  if (videoItem.redirectUrl?.isNotEmpty == true &&
      PageUtils.viewPgcFromUri(videoItem.redirectUrl!)) {
    return;
  }

  int? cid = videoItem.cid;
  Dimension? dimension = videoItem.dimension;
  if (cid == null) {
    if (await SearchHttp.ab2cWithDimension(
          aid: videoItem.aid,
          bvid: videoItem.bvid,
        )
        case final res?) {
      cid = res.cid;
      dimension = res.dimension;
    }
  }
  if (cid != null) {
    PageUtils.toVideoPage(
      bvid: videoItem.bvid,
      cid: cid,
      cover: videoItem.cover,
      title: videoItem.title,
      dimension: dimension,
    );
    final String? key = videoItem.bvid ?? videoItem.aid?.toString();
    if (key != null && key.isNotEmpty) {
      VideoCardH.clickedBvids.add(key);
    }
  }
}
