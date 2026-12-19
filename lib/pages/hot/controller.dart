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
  /// 开启过滤时，单轮无人工干预的最大请求页数（1 次初始请求 + 最多 2 次自动续拉）。
  static const int maxFilteredRequestsPerRound = 3;

  /// 开启过滤时，后续自动续拉及防连点的最小请求间隔（对齐搜索页 1200ms 策略）。
  static const Duration minFilterRequestInterval = Duration(milliseconds: 1200);

  HotController({
    Duration? requestInterval,
    int? maxRequestsPerRound,
    Future<void> Function(Duration)? delay,
    DateTime Function()? now,
    this.isFilterActive,
  }) : _requestInterval = requestInterval ?? minFilterRequestInterval,
       _maxRequestsPerRound =
           maxRequestsPerRound ?? maxFilteredRequestsPerRound,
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
  int _roundFetchCount = 0;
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
  Future<void> queryData([bool isRefresh = true]) async {
    if (isClosed) return;
    if (!isRefresh && (isLoading || isEnd || hitAutoLoadCap)) return;
    if (isRefresh) {
      _requestGeneration++;
      page = 1;
      isEnd = false;
      hasFilteredOut = false;
      hitAutoLoadCap = false;
      _roundFetchCount = 0;
    }

    final generation = _requestGeneration;
    try {
      isLoading = true;
      if (!isRefresh) {
        isLoadingMore.value = true;
      }
      while (true) {
        final filterActive = hasActiveFilter;
        if (filterActive) {
          if (_roundFetchCount >= _maxRequestsPerRound) {
            hitAutoLoadCap = true;
            if (!isRefresh) {
              loadingState.refresh();
            }
            break;
          }
          // 节奏：刷新起手第 1 页与本轮第 2 页（含首次 onLoadMore / 首次空页补拉）立即发出；
          // 本轮第 3 页起，以及非刷新起手（防连点）需满足最小请求间隔。
          final shouldPace =
              _roundFetchCount >= 2 || (_roundFetchCount == 0 && !isRefresh);
          if (shouldPace && !await _waitRequestCooldown(generation)) {
            return;
          }
        }

        final res = await customGetData();
        _lastRequestFinishedAt = _now();
        if (isClosed || generation != _requestGeneration) return;

        if (res case Success(:final response)) {
          final dataList = response.list;
          if (response.rawCount > dataList.length) {
            hasFilteredOut = true;
          }
          isEnd = response.noMore;
          page++;
          if (filterActive) {
            _roundFetchCount++;
          }

          if (dataList.isEmpty) {
            if (!isEnd &&
                filterActive &&
                _roundFetchCount < _maxRequestsPerRound) {
              continue;
            }
            if (!isEnd &&
                filterActive &&
                _roundFetchCount >= _maxRequestsPerRound) {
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
              filterActive &&
              _roundFetchCount >= _maxRequestsPerRound;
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
          } else if (!isRefresh && filterActive) {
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
  Future<void> onRefresh() => queryData(true);

  Future<void> onManualLoadMore() {
    if (isLoading || isEnd) return Future.value();
    _roundFetchCount = 0;
    hitAutoLoadCap = false;
    return queryData(false);
  }

  bool onUserScroll({bool nearBottom = false}) {
    if (!hasActiveFilter || isLoading) return false;
    if (_roundFetchCount > 0 || hitAutoLoadCap) {
      _roundFetchCount = 0;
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
