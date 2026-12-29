import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/hot/controller.dart';
import 'package:PiliPlus/pages/home/home_preview_scope.dart';
import 'package:PiliPlus/pages/rank/view.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HotPage extends StatefulWidget {
  const HotPage({super.key});

  @override
  State<HotPage> createState() => _HotPageState();
}

class _HotPageState extends State<HotPage>
    with AutomaticKeepAliveClientMixin, GridMixin {
  final HotController controller = Get.put(HotController());
  bool _loadMoreScheduled = false;
  bool _hasConsumedScrollReset = false;

  @override
  bool get wantKeepAlive => true;

  void _scheduleLoadMore() {
    if (_loadMoreScheduled ||
        controller.isLoading ||
        controller.isEnd ||
        controller.hitAutoLoadCap) {
      return;
    }
    _loadMoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMoreScheduled = false;
      if (!mounted ||
          controller.isClosed ||
          controller.isLoading ||
          controller.isEnd ||
          controller.hitAutoLoadCap) {
        return;
      }
      controller.onLoadMore();
    });
  }

  Widget _buildEntranceItem({
    required String iconUrl,
    required String title,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          NetworkImgLayer(
            width: 35,
            height: 35,
            type: .emote,
            src: iconUrl,
          ),
          Text(
            title,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return refreshIndicator(
      key: HomePreviewScope.of(context) ? null : controller.refreshKey,
      onRefresh: controller.onRefresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification ||
              notification is ScrollEndNotification) {
            _hasConsumedScrollReset = false;
          } else if (notification is ScrollUpdateNotification &&
              (notification.scrollDelta ?? 0) > 0 &&
              notification.metrics.maxScrollExtent > 0 &&
              notification.metrics.pixels > 0) {
            final nearBottom = notification.metrics.extentAfter <= 200;
            if (!_hasConsumedScrollReset) {
              if (controller.onUserScroll(nearBottom: nearBottom)) {
                _hasConsumedScrollReset = true;
              } else if (notification.dragDetails == null) {
                // 惯性滑行期间遇到加载中则直接消费本次会话，避免惯性尾段在加载结束后自动续跑新一轮
                _hasConsumedScrollReset = true;
              }
            } else if (nearBottom &&
                !controller.isLoading &&
                !controller.isEnd &&
                !controller.hitAutoLoadCap) {
              controller.onLoadMore();
            }
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          controller: controller.scrollController,
          slivers: [
            if (Pref.showHotRcmd)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const .only(left: 12, top: 12, right: 12),
                  child: Row(
                    mainAxisAlignment: .spaceEvenly,
                    children: [
                      _buildEntranceItem(
                        iconUrl: 'https://i0.hdslb.com/bfs/archive/a3f11218aaf4521b4967db2ae164ecd3052586b9.png',
                        title: '排行榜',
                        onTap: () {
                          try {
                            final homeController = Get.find<HomeController>();
                            final index = homeController.tabs.indexOf(
                              HomeTabType.rank,
                            );
                            if (index != -1) {
                              homeController.tabController.animateTo(index);
                            } else {
                              Get.to(
                                SimpleScaffold(
                                  appBar: AppBar(title: const Text('排行榜')),
                                  body: const ViewSafeArea.horizontal(
                                    child: RankPage(),
                                  ),
                                ),
                              );
                            }
                          } catch (_) {}
                        },
                      ),
                      _buildEntranceItem(
                        iconUrl: 'https://i0.hdslb.com/bfs/archive/552ebe8c4794aeef30ebd1568b59ad35f15e21ad.png',
                        title: '每周必看',
                        onTap: () => Get.toNamed('/popularSeries'),
                      ),
                      _buildEntranceItem(
                        iconUrl: 'https://i0.hdslb.com/bfs/archive/3693ec9335b78ca57353ac0734f36a46f3d179a9.png',
                        title: '入站必刷',
                        onTap: () => Get.toNamed('/popularPrecious'),
                      ),
                    ],
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.only(top: 7, bottom: 100),
              sliver: Obx(
                () => _buildBody(context, controller.loadingState.value),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    LoadingState<List<HotVideoItemModel>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? _buildGridWithFooter(context, response)
            : controller.hasFilteredOut
            ? _buildFilteredOut(context)
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget _buildGridWithFooter(
    BuildContext context,
    List<HotVideoItemModel> response,
  ) {
    final grid = SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemBuilder: (context, index) {
        if (index == response.length - 1 && !controller.hitAutoLoadCap) {
          _scheduleLoadMore();
        }
        final item = response[index];
        return VideoCardH(
          videoItem: item,
          onRemove: () => controller.removeItem(item),
        );
      },
      itemCount: response.length,
    );
    final showFooter =
        !controller.isEnd &&
        (controller.hitAutoLoadCap ||
            (controller.hasActiveFilter &&
                response.length <= HotController.sparsePageItemThreshold));
    if (!showFooter) return grid;
    return SliverMainAxisGroup(
      slivers: [
        grid,
        _buildInlineFooter(context),
      ],
    );
  }

  Widget _buildFilteredOut(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Obx(() {
            final loadingMore = controller.isLoadingMore.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.filter_list_off,
                  size: 48,
                  color: colorScheme.outline,
                ),
                const SizedBox(height: 12),
                Text(
                  '当前已加载的热门视频已被过滤',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  controller.isEnd
                      ? '没有更多热门视频，请调整过滤规则后重试'
                      : '已跳过多页被过滤内容，可继续加载下一页',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 16),
                if (!controller.isEnd) ...[
                  FilledButton.tonalIcon(
                    onPressed: loadingMore ? null : controller.onManualLoadMore,
                    icon: loadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.keyboard_double_arrow_down,
                            size: 18,
                          ),
                    label: Text(loadingMore ? '加载中...' : '继续加载'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '为避免触发频率限制，单次自动翻页已暂停，可手动继续加载',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.outline,
                    ),
                  ),
                ] else
                  FilledButton.tonalIcon(
                    onPressed: controller.onReload,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重新加载'),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildInlineFooter(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Obx(() {
            final loadingMore = controller.isLoadingMore.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonalIcon(
                  onPressed: loadingMore ? null : controller.onManualLoadMore,
                  icon: loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.keyboard_double_arrow_down,
                          size: 18,
                        ),
                  label: Text(loadingMore ? '加载中...' : '继续加载'),
                ),
                if (controller.hitAutoLoadCap && !loadingMore) ...[
                  const SizedBox(height: 6),
                  Text(
                    '为避免触发频率限制，点击可继续加载',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.outline,
                    ),
                  ),
                ],
              ],
            );
          }),
        ),
      ),
    );
  }
}
