import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:get/get.dart';

class HotController
    extends CommonListController<HotVideoListData, HotVideoItemModel>
    with RefreshImplMixin {
  /// 单轮连续遇到因过滤导致的低产页（0~5 条）的上限（1 次初始 + 最多 2 次自动续拉）。
  static const int maxConsecutiveFilteredLowPages = 3;

  /// 过滤后单页剩余条数不超过该阈值时视为稀疏/低产页（与底部兜底按钮阈值一致）。
  static const int sparsePageItemThreshold = 5;

  /// 连续低产页第 3 页起及手动点「继续加载」防连点的最小请求间隔（对齐搜索页 1200ms 策略）。
  static const Duration minFilterRequestInterval = Duration(milliseconds: 1200);

  HotController({
    Duration? requestInterval,
    int? maxRequestsPerRound,
    Future<void> Function(Duration)? delay,
    DateTime Function()? now,
    this.isFilterActive,
  }) : _requestInterval = requestInterval ?? minFilterRequestInterval,
       _maxRequestsPerRound =
           maxRequestsPerRound ?? maxConsecutiveFilteredLowPages,
       _delay = delay ?? Future.delayed,
       _now = now ?? DateTime.now;

  final Duration _requestInterval;
  final int _maxRequestsPerRound;
  final Future<void> Function(Duration) _delay;
  final DateTime Function() _now;
  final bool Function()? isFilterActive;

  final RxBool isLoadingMore = false.obs;
  bool hasFilteredOut = false;
  bool hitAutoLoadCap = false;

  int _requestGeneration = 0;
  int _consecutiveLowPages = 0;
  DateTime? _lastRequestFinishedAt;

  bool get hasActiveFilter =>
      isFilterActive?.call() ??
      (VideoHttp.enableFilter || RecommendFilter.applyFilterToHotVideos);

  @override
  bool get endIfNullOrEmpty => false;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<HotVideoItemModel>? getDataList(HotVideoListData response) =>
      response.list;

  @override
  Future<LoadingState<HotVideoListData>> customGetData() =>
      VideoHttp.hotVideoList(
        pn: page,
        ps: 20,
      );

  Future<bool> _waitRequestCooldown(int generation) async {
    final lastFinished = _lastRequestFinishedAt;
    if (lastFinished == null) return true;
    final elapsed = _now().difference(lastFinished);
    if (elapsed < _requestInterval) {
      await _delay(_requestInterval - elapsed);
    }
    return !isClosed && generation == _requestGeneration;
  }

  @override
  Future<void> queryData([bool isRefresh = true]) =>
      _queryData(isRefresh: isRefresh);

  Future<void> _queryData({
    required bool isRefresh,
    bool fromManual = false,
  }) async {
    if (isClosed) return;
    if (!isRefresh && (isLoading || isEnd || hitAutoLoadCap)) return;
    if (isRefresh) {
      _requestGeneration++;
      page = 1;
      isEnd = false;
      hasFilteredOut = false;
      hitAutoLoadCap = false;
      _consecutiveLowPages = 0;
    }

    final generation = _requestGeneration;
    try {
      isLoading = true;
      if (!isRefresh) {
        isLoadingMore.value = true;
      }
      var isFirstAttempt = true;
      while (true) {
        final filterActive = hasActiveFilter;
        if (filterActive) {
          if (_consecutiveLowPages >= _maxRequestsPerRound) {
            hitAutoLoadCap = true;
            if (!isRefresh) {
              loadingState.refresh();
            }
            break;
          }
          // 节奏：正常翻页（计数 0）与首次低产续拉（计数 1）立即发出，0 延迟；
          // 连续第 3 页低产续拉（计数 >= 2），以及手动点「继续加载」起手（防狂点）遵循 1200ms 间隔。
          final shouldPace =
              _consecutiveLowPages >= 2 || (fromManual && isFirstAttempt);
          if (shouldPace && !await _waitRequestCooldown(generation)) {
            return;
          }
        }
        isFirstAttempt = false;

        final res = await customGetData();
        _lastRequestFinishedAt = _now();
        if (isClosed || generation != _requestGeneration) return;

        if (res case Success(:final response)) {
          final dataList = response.list;
          final filteredThisPage = response.rawCount > dataList.length;
          if (filteredThisPage) {
            hasFilteredOut = true;
          }
          isEnd = response.noMore;
          page++;

          final isFilteredLowPage =
              filterActive &&
              filteredThisPage &&
              dataList.length <= sparsePageItemThreshold;
          if (isFilteredLowPage) {
            _consecutiveLowPages++;
          } else {
            _consecutiveLowPages = 0;
          }

          if (dataList.isEmpty) {
            if (!isEnd &&
                isFilteredLowPage &&
                _consecutiveLowPages < _maxRequestsPerRound) {
              continue;
            }
            if (!isEnd &&
                isFilteredLowPage &&
                _consecutiveLowPages >= _maxRequestsPerRound) {
              hitAutoLoadCap = true;
            }
            if (isRefresh) {
              loadingState.value = Success(List<HotVideoItemModel>.of(dataList));
            } else {
              loadingState.refresh();
            }
            break;
          }

          hitAutoLoadCap =
              !isEnd &&
              isFilteredLowPage &&
              _consecutiveLowPages >= _maxRequestsPerRound;
          handleListResponse(dataList);
          if (isRefresh) {
            loadingState.value = Success(List<HotVideoItemModel>.of(dataList));
          } else if (loadingState.value case Success(:final response)
              when response != null && response.isNotEmpty) {
            response.addAll(dataList);
            loadingState.refresh();
          } else {
            loadingState.value = Success(List<HotVideoItemModel>.of(dataList));
          }
          break;
        } else {
          if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
            loadingState.value = res as Error;
          } else if (!isRefresh && filterActive && _consecutiveLowPages > 0) {
            hitAutoLoadCap = true;
            loadingState.refresh();
          }
          break;
        }
      }
    } finally {
      if (generation == _requestGeneration) {
        isLoading = false;
        isLoadingMore.value = false;
      }
    }
  }

  @override
  Future<void> onRefresh() => _queryData(isRefresh: true);

  Future<void> onManualLoadMore() {
    if (isLoading || isEnd) return Future.value();
    _consecutiveLowPages = 0;
    hitAutoLoadCap = false;
    return _queryData(isRefresh: false, fromManual: true);
  }

  bool onUserScroll({bool nearBottom = false}) {
    if (!hasActiveFilter || isLoading) return false;
    if (_consecutiveLowPages > 0 || hitAutoLoadCap) {
      _consecutiveLowPages = 0;
      hitAutoLoadCap = false;
    }
    if (nearBottom && !isEnd) {
      onLoadMore();
    }
    return true;
  }

  void removeItem(HotVideoItemModel item) {
    if (loadingState.value case Success(:final response)
        when response != null) {
      if (response.remove(item)) {
        hasFilteredOut = true;
        loadingState.refresh();
      }
    }
  }
}
