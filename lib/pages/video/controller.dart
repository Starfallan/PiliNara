import 'dart:async';
import 'dart:convert' show jsonDecode, utf8;
import 'dart:io';
import 'dart:math' show Random, min;
import 'dart:ui';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart'
    show DanmakuElem;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/list_order.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_playback.dart';
import 'package:PiliPlus/models_new/download/playback_meta.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_pbp/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/pages/ai_chat/controller.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/danmaku/mask/controller.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/pages/video/models/black_bar_geometry.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/pip_overlay_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/danmaku_density_trend.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show Options;
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart'
    show ValueListenable, kDebugMode, compute;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;
import 'package:media_kit_video/media_kit_video.dart' show VideoController;
import 'package:path/path.dart' as path;

typedef SubtitleData = ({bool isData, String id});

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late BiliDownloadEntryInfo entry;
  @override
  late bool isFileSource;
  late ListOrder _listOrder = ListOrder.asc;
  ListOrder get listOrder => _listOrder;
  static final _random = Random();
  List<int> _shuffledPages = [];
  int _shufflePageIdx = 0;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  // 是否正在进入应用内小窗
  bool isEnteringPip = false;

  // 三点菜单「应用内画中画」的触发入口，由视频页 State 绑定：
  // 小窗流程依赖页面的路由生命周期（pop 收起），controller 自身无法发起
  VoidCallback? onRequestInAppPip;

  // 当前挂着本 controller 一组 GlobalKey（videoPlayerKey/childKey/scrollKey/
  // listKey/headerCtrKey）的视频页 State。同一 controller 被两个驻栈页面共用时
  // （同视频复用、fromPip 展开），非 owner 页不挂这些 key，避免离屏旧页重建时
  // 把 element 抢回去。页面在 initState/didPopNext 认领，dispose 时若仍持有则释放
  Object? pageOwner;

  /// 视频页能否被 pop：页面 popScope 的 canPop 与三点菜单小窗入口共用。
  /// 横屏模式下竖屏才可 pop（横屏由播放器自己接管返回）
  bool canPopPage({required bool isPortrait}) =>
      !plPlayerController.isFullScreen.value &&
      !plPlayerController.isDesktopPip &&
      (horizontalScreen || isPortrait);

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  late PlayUrlModel data;
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;

  bool _autoPlayNetworkChecked = false;

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  PlPlayerController plPlayerController = PlPlayerController.getInstance()
    ..brightness.value = -1;
  bool get setSystemBrightness => plPlayerController.setSystemBrightness;
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  String? audioUrl;
  Duration? defaultST;
  PlaybackResume _playbackResume = PlaybackResume();
  Future<LoadingState<PlayInfoData>>? _playInfoFuture;
  int? _playInfoMid;
  bool _initialProgressSelected = false;
  int _sourceRevision = 0;
  Duration? playedTime;
  bool _acceptingAudioSync = false;
  Duration? _pendingAudioSyncPosition;

  void syncPositionFromAudio(Duration position) {
    if (!_acceptingAudioSync) return;
    playedTime = position;
    _pendingAudioSyncPosition = position;
    _playbackResume.cancel();
  }

  Duration? consumePendingAudioSyncPosition() {
    _acceptingAudioSync = false;
    final pos = _pendingAudioSyncPosition;
    _pendingAudioSyncPosition = null;
    return pos;
  }

  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  // 亮度
  double? brightness;

  int? _rotate = PlatformUtils.isDesktop ? 0 : null;
  final RxInt rotateDegrees = (PlatformUtils.isDesktop ? 0 : 0).obs;
  int calcRotate(int value) => (_rotate! + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final player = plPlayerController.videoPlayerController;
    if (player == null) return;
    _rotate = value;
    rotateDegrees.value = value;
    player.setProperty('video-rotate', _rotate.toString());
    syncVideoHeightAfterRatioChange();
  }

  late final headerCtrKey = GlobalKey<TimeBatteryMixin>();

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isFileSource
      ? false
      : isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo =>
      isFileSource ? false : plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late bool isExpanding = false;
  late bool isCollapsing = false;

  final RxDouble _minVideoHeight = 0.0.obs;
  double get minVideoHeight => _minVideoHeight.value;
  set minVideoHeight(double value) {
    if (_minVideoHeight.value != value) {
      _minVideoHeight.value = value;
    }
  }

  late double maxVideoHeight;

  final RxDouble _videoHeight = 0.0.obs;
  double get videoHeight => _videoHeight.value;
  set videoHeight(double value) {
    if (_videoHeight.value != value) {
      _videoHeight.value = value;
    }
  }

  final RxDouble _animHeight = 0.0.obs;
  double get animHeight => _animHeight.value;
  set animHeight(double value) {
    if (_animHeight.value != value) {
      _animHeight.value = value;
    }
  }

  final RxnDouble videoAspectRatio = RxnDouble(null);
  final RxnDouble paneOverrideRatio = RxnDouble(null);
  double? _baseMinVideoHeight;
  bool _hasVideoHeightMetrics = false;
  bool _portraitFitHeightActive = false;
  bool _fitHeightAnimating = false;
  double _fitAnimCurrentHeight = 0;
  double _fitAnimTargetHeight = 0;
  AnimationController? _fitHeightAnimController;
  ValueListenable<Rect?>? _videoRectListenable;
  VideoController? _videoRectController;
  StreamSubscription<VideoParams>? _videoParamsSubscription;
  Player? _videoParamsPlayer;
  bool _sourceVideoParamsReady = false;
  final List<Worker> _metadataWorkers = [];
  bool _metadataWorkersBound = false;

  AnimationController? animController;
  AnimationController get animationController =>
      animController ??= (AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_animListener));

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void _animListener() {
    if (animationController.isForwardOrCompleted) {
      _calcAnimHeight();
      refreshPage();
    }
  }

  void _calcAnimHeight() {
    if (isExpanding) {
      animHeight = clampDouble(
        videoHeight * animationController.value,
        kToolbarHeight,
        videoHeight,
      );
    } else if (isCollapsing) {
      animHeight = clampDouble(
        maxVideoHeight -
            (maxVideoHeight - minVideoHeight) * animationController.value,
        minVideoHeight,
        maxVideoHeight,
      );
    }
  }

  void animToTop() {
    scrollKey.currentState?.animToTop();
  }

  bool _needAnimOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  bool get shouldApplyLandscapeBlackBar =>
      PlPlayerController.adaptiveHorizontalBlackBar.value &&
      plPlayerController.videoFit.value == VideoFitType.contain &&
      !plPlayerController.isFullScreen.value &&
      !plPlayerController.isDesktopPip &&
      !plPlayerController.isPipMode &&
      !plPlayerController.isNativePip.value &&
      rotateDegrees.value % 180 == 0;

  void updateViewportMetrics({
    required double containerWidth,
    required double minHeight,
    required double maxHeight,
    required bool isPortraitScreen,
  }) {
    final previousContainerWidth = _containerWidth;
    _containerWidth = containerWidth;
    _baseMinVideoHeight = minHeight;
    maxVideoHeight = maxHeight;
    isPortrait = isPortraitScreen;
    if (!_hasVideoHeightMetrics ||
        (previousContainerWidth != containerWidth &&
            _scrollCtr?.hasClients != true)) {
      _hasVideoHeightMetrics = true;
      minVideoHeight = minHeight;
      final double initHeight = isVertical.value ? maxHeight : minHeight;
      videoHeight = initHeight;
      _fitHeightAnimController?.stop();
      _fitHeightAnimating = false;
    }
    refreshBlackBarFitRatio();
    syncVideoHeightAfterRatioChange();
  }

  double _containerWidth = 0;

  void ensureBlackBarSubscriptions() {
    _ensureMetadataWorkers();
    final videoController = plPlayerController.videoController;
    if (!identical(_videoRectController, videoController)) {
      _videoRectListenable?.removeListener(_onVideoRectChanged);
      _videoRectListenable = null;
      _videoRectController = videoController;
      if (videoController != null) {
        _videoRectListenable = videoController.rect;
        videoController.rect.addListener(_onVideoRectChanged);
      }
    }
    final player = plPlayerController.videoPlayerController;
    if (!identical(_videoParamsPlayer, player)) {
      _videoParamsSubscription?.cancel();
      _videoParamsSubscription = null;
      _videoParamsPlayer = player;
      _sourceVideoParamsReady = false;
      if (player != null) {
        _videoParamsSubscription = player.stream.videoParams.listen((params) {
          if (isClosed || _videoParamsPlayer != player) return;
          final width = params.dw ?? params.w;
          final height = params.dh ?? params.h;
          if (width != null && height != null && width > 1 && height > 1) {
            _sourceVideoParamsReady = true;
            _refreshBlackBarRatio();
          } else if (params.dw == null) {
            _sourceVideoParamsReady = false;
            _refreshBlackBarRatio(forceNotify: true);
          }
        });
      }
    }
  }

  void _onVideoRectChanged() {
    if (isClosed || !_sourceVideoParamsReady) return;
    _refreshBlackBarRatio();
  }

  void _unbindBlackBarSubscriptions() {
    _videoRectListenable?.removeListener(_onVideoRectChanged);
    _videoRectListenable = null;
    _videoRectController = null;
    _videoParamsSubscription?.cancel();
    _videoParamsSubscription = null;
    _videoParamsPlayer = null;
  }

  void _ensureMetadataWorkers() {
    if (_metadataWorkersBound || isClosed) return;
    if (isFileSource) {
      _metadataWorkersBound = true;
      return;
    }
    void onMetadataChanged(_) {
      if (isClosed) return;
      refreshBlackBarFitRatio();
      syncVideoHeightAfterRatioChange();
    }

    if (isUgc) {
      if (!Get.isRegistered<UgcIntroController>(tag: heroTag)) return;
      _metadataWorkers.add(
        ever(ugcIntroCtr.videoDetail, onMetadataChanged),
      );
    } else {
      if (!Get.isRegistered<PgcIntroController>(tag: heroTag)) return;
      _metadataWorkers.add(
        ever(pgcIntroCtr.videoDetail, onMetadataChanged),
      );
    }
    _metadataWorkers.add(ever<int>(cid, (_) => onMetadataChanged(null)));
    _metadataWorkersBound = true;
  }

  void _disposeMetadataWorkers() {
    for (final worker in _metadataWorkers) {
      worker.dispose();
    }
    _metadataWorkers.clear();
    _metadataWorkersBound = false;
  }

  (double, double)? _sourceDimensions() {
    if (!isFileSource) {
      try {
        if (isUgc) {
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid.value,
          );
          final dim = part?.dimension;
          if (dim?.width != null && dim?.height != null) {
            return (dim!.width!.toDouble(), dim.height!.toDouble());
          }
        } else {
          final pgcCtr = Get.isRegistered<PgcIntroController>(tag: heroTag)
              ? pgcIntroCtr
              : null;
          final item = pgcCtr?.pgcItem;
          final candidates = <dynamic>[
            ...?item?.episodes,
            for (final section in item?.sections ?? const [])
              ...?(section.episodes),
          ];
          for (final ep in candidates) {
            if (ep.cid != cid.value) continue;
            final dim = ep.dimension;
            if (dim?.width != null && dim?.height != null) {
              return (dim!.width!.toDouble(), dim.height!.toDouble());
            }
          }
        }
      } catch (_) {}
    }
    return null;
  }

  (double, double)? _fallbackStreamDimensions() {
    try {
      final playerW = plPlayerController.width;
      final playerH = plPlayerController.height;
      if (playerW != null && playerH != null && playerW > 1 && playerH > 1) {
        return (playerW.toDouble(), playerH.toDouble());
      }
      final w = _firstVideoWidth;
      final h = _firstVideoHeight;
      if (w != null && h != null) return (w, h);
    } catch (_) {}
    return null;
  }

  double? _resolveBlackBarRatio() {
    ensureBlackBarSubscriptions();
    final rect = _sourceVideoParamsReady
        ? _videoRectController?.rect.value
        : null;
    final meta = _sourceDimensions();
    final stream = _fallbackStreamDimensions();
    return VideoBlackBarGeometry.resolveDisplayAspectRatio(
      rectWidth: rect?.width,
      rectHeight: rect?.height,
      dimensionWidth: meta?.$1,
      dimensionHeight: meta?.$2,
      streamWidth: stream?.$1,
      streamHeight: stream?.$2,
    );
  }

  void _refreshBlackBarRatio({bool forceNotify = false}) {
    final candidate = _resolveBlackBarRatio();
    final previous = videoAspectRatio.value;
    if (previous != null &&
        candidate != null &&
        ((candidate - previous) / previous).abs() <
            VideoBlackBarGeometry.ratioTolerance) {
      if (forceNotify) {
        videoAspectRatio.refresh();
      }
      return;
    }
    videoAspectRatio.value = candidate;
    syncVideoHeightAfterRatioChange();
  }

  void refreshBlackBarFitRatio() => _refreshBlackBarRatio(forceNotify: true);

  void setPaneOverrideRatio(double? value) {
    paneOverrideRatio.value = value;
  }

  void _resetFitForNewSource() {
    paneOverrideRatio.value = null;
    _sourceVideoParamsReady = false;
    videoAspectRatio.value = _resolveBlackBarRatio();
    syncVideoHeightAfterRatioChange();
  }

  bool portraitBlackBarHeightActive(double? ratio) =>
      isPortrait &&
      shouldApplyLandscapeBlackBar &&
      _isIntrinsicLandscape &&
      VideoBlackBarGeometry.shouldFitLandscapeRatio(ratio);

  bool? _resolveIntrinsicIsVertical() {
    final dim = _sourceDimensions();
    if (dim != null && dim.$1 > 1 && dim.$2 > 1) {
      return dim.$2 > dim.$1;
    }
    final w = _firstVideoWidth;
    final h = _firstVideoHeight;
    if (w != null && h != null && w > 1 && h > 1) {
      return h > w;
    }
    return null;
  }

  bool get _isIntrinsicLandscape {
    final intrinsicVertical = _resolveIntrinsicIsVertical();
    if (intrinsicVertical != null) return !intrinsicVertical;
    return !isVertical.value;
  }

  void syncVideoHeightAfterRatioChange() {
    if (!_hasVideoHeightMetrics || minVideoHeight <= 0) return;
    _setVideoHeight();
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      final ratio = _resolveBlackBarRatio();
      videoAspectRatio.value = ratio;
      if (!portraitBlackBarHeightActive(ratio)) {
        minVideoHeight = _baseMinVideoHeight ?? minVideoHeight;
        if (_portraitFitHeightActive) {
          _portraitFitHeightActive = false;
          _fitHeightAnimController?.stop();
          _fitHeightAnimating = false;
          isExpanding = false;
          isCollapsing = false;
          videoHeight =
              isVertical.value ? maxVideoHeight : minVideoHeight;
        }
        isVertical.value = _resolveIntrinsicIsVertical() ?? isVertical.value;
        _setBaselineVideoHeight();
        return;
      }
      _portraitFitHeightActive = true;
      _setFitVideoHeight(ratio!, animate: _scrollCtr?.hasClients == true);
    } catch (_) {}
  }

  void _setBaselineVideoHeight() {
    try {
      var width = _firstVideoWidth;
      var height = _firstVideoHeight;
      if (width == null || height == null) {
        if (isUgc && !isFileSource) {
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid.value,
          );
          final dim = part?.dimension;
          width = dim?.width?.toDouble();
          height = dim?.height?.toDouble();
          if (width == null || height == null) return;
        } else {
          return;
        }
      }
      final isVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.isVertical.value != isVertical) {
          this.isVertical.value = isVertical;
          _needAnimOnDimensionChanged(isVertical);
        }
        return;
      }
      if (this.isVertical.value != isVertical) {
        this.isVertical.value = isVertical;
        final videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.videoHeight != videoHeight) {
          if (videoHeight > this.videoHeight) {
            if (_needAnimOnDimensionChanged(isVertical)) {
              isExpanding = true;
              animationController.forward(
                from: (minVideoHeight - scrollCtr.offset) / maxVideoHeight,
              );
            }
            this.videoHeight = maxVideoHeight;
          } else {
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            final minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              this.videoHeight = minVideoHeight;
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(from: 1);
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(
                  from: currentHeight / minVideoHeight,
                );
              }
              this.videoHeight = minVideoHeight;
            } else {
              if (_needAnimOnDimensionChanged(isVertical)) {
                isCollapsing = true;
                animationController.forward(
                  from: scrollCtr.offset /
                      (maxVideoHeight - minVideoHeight),
                );
              }
              this.videoHeight = minVideoHeight;
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0) {
          isExpanding = true;
          animationController.forward(from: 1 - scrollCtr.offset / videoHeight);
        }
      }
    } catch (_) {}
  }

  void _setFitVideoHeight(double ratio, {required bool animate}) {
    try {
      final double horizontalHeight =
          VideoBlackBarGeometry.computePortraitVideoHeight(
        width: _containerWidth,
        ratio: ratio,
        maxVideoHeight: maxVideoHeight,
      );
      final oldVideoHeight = videoHeight;
      isExpanding = false;
      isCollapsing = false;
      isVertical.value = false;
      if (!animate || (oldVideoHeight - horizontalHeight).abs() < 0.5) {
        _fitHeightAnimController?.stop();
        _fitHeightAnimating = false;
        minVideoHeight = horizontalHeight;
        videoHeight = horizontalHeight;
        return;
      }
      _fitAnimCurrentHeight = oldVideoHeight;
      _fitAnimTargetHeight = horizontalHeight;
      minVideoHeight = oldVideoHeight;
      _fitHeightAnimating = true;
      (_fitHeightAnimController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_onFitHeightAnimTick)).forward(from: 0);
    } catch (_) {}
  }

  void _onFitHeightAnimTick() {
    if (!_fitHeightAnimating || isClosed) return;
    final progress = (_fitHeightAnimController?.value ?? 1).clamp(0.0, 1.0);
    final t = Curves.easeOutCubic.transform(progress);
    final height =
        _fitAnimCurrentHeight +
        (_fitAnimTargetHeight - _fitAnimCurrentHeight) * t;
    _fitAnimCurrentHeight = height;
    videoHeight = height;
    minVideoHeight = progress >= 1 ? _fitAnimTargetHeight : height;
    if (progress >= 1) {
      _fitHeightAnimating = false;
      minVideoHeight = _fitAnimTargetHeight;
    }
  }

  double? get _firstVideoWidth {
    try {
      return firstVideo.width?.toDouble();
    } catch (_) {
      return null;
    }
  }

  double? get _firstVideoHeight {
    try {
      return firstVideo.height?.toDouble();
    } catch (_) {
      return null;
    }
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  late final watchProgress = GStorage.watchProgress;
  void cacheLocalProgress() {
    final libraryService = Get.find<DownloadLibraryService>();
    if (plPlayerController.playerStatus.isCompleted) {
      unawaited(watchProgress.put(cid.value.toString(), entry.totalTimeMilli));
      unawaited(libraryService.clearLastLocalPlayedIfCid(cid.value));
    } else if (playedTime case final playedTime?) {
      final progressMs = playedTime.inMilliseconds;
      unawaited(watchProgress.put(cid.value.toString(), progressMs));
      unawaited(
        libraryService.updateLastLocalPlayed(
          entry: entry,
          progressMs: progressMs,
          playContext:
              DownloadVideoPlayContext.fromArguments(args) ??
              const DownloadVideoPlayContext.all(),
        ),
      );
    }
  }

  void _initLocalSkipIfNeeded() {
    if (plPlayerController.enableBlock) {
      resetBlock();
      if (entry.segments case final list? when list.isNotEmpty) {
        final isPgc = entry.ep != null;
        if (isPgc ? plPlayerController.enablePgcSkip : plPlayerController.enableSponsorBlock) {
          handleSBData(list, useBlockConfig: !isPgc, isBlockSource: !isPgc);
        }
      }
    }
  }

  void initFileSource(BiliDownloadEntryInfo entry) {
    this.entry = entry;
    // block
    _initLocalSkipIfNeeded();
    // viewPoint
    if (plPlayerController.showViewPoints) {
      final viewPoints = entry.viewPoints;
      if (viewPoints != null && viewPoints.isNotEmpty) {
        try {
          final duration = (entry.totalTimeMilli / 1000);
          viewPointList.value = viewPoints
              .where((e) => e.type == 2 && e.to != null && duration > 0)
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      }
    }
    // volume
    volume = entry.volume;
    firstVideo = VideoItem(
      id: entry.preferedVideoQuality,
      quality: VideoQuality.fromCode(entry.preferedVideoQuality),
      width: entry.ep?.width ?? entry.pageData?.width ?? 1,
      height: entry.ep?.height ?? entry.pageData?.height ?? 1,
    );
    if (watchProgress.get(cid.value.toString()) case final int progress?) {
      if (progress <= 0 || progress >= entry.totalTimeMilli - 400) {
        defaultST = null;
      } else {
        defaultST = Duration(milliseconds: progress);
      }
    } else {
      defaultST = null;
    }
    data = PlayUrlModel(timeLength: entry.totalTimeMilli);
    _setVideoHeight();
  }

  /// 注册全屏画质切换回调。
  /// 必须在 onInit 和 didPopNext 中调用，因为 PlPlayerController 是单例，
  /// 新视频页面的 onInit 会覆盖回调为新 controller 的闭包，返回后需重新注册。
  void setupFullScreenQualitySwitch() {
    plPlayerController.onFullScreenChanged = (bool fs) async {
      if (!fs || plPlayerController.isLive) return;
      if (isQuerying) return;
      PlayUrlModel data;
      try {
        data = this.data;
      } catch (_) {
        return;
      }
      if (data.dash == null) return;
      final halfScreenQa = Pref.defaultVideoQaHalfScreen;
      if (halfScreenQa == null) return;
      final isWiFi = await ConnectivityUtils.isWiFi;
      final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
      final curHighestVideoQa = data.dash!.video!.first.quality.code;
      int targetQa = curHighestVideoQa;
      if (data.acceptQuality?.isNotEmpty == true &&
          fsQa <= curHighestVideoQa) {
        targetQa = data.acceptQuality!.findClosestTarget(
          (e) => e <= fsQa,
          (a, b) => a > b ? a : b,
        );
      }
      // 只升不降：目标 ≤ 当前则跳过切换，保留（可能是手动选择的）当前画质，
      // 避免进全屏降档重载闪屏。半屏/全屏预设回落到同一可用画质时也走此分支。
      final curQa = currentVideoQa.value?.code;
      if (curQa != null && targetQa <= curQa) {
        plPlayerController.cacheVideoQa = curQa;
        return;
      }
      plPlayerController.cacheVideoQa = targetQa;
      currentVideoQa.value = VideoQuality.fromCode(targetQa);
      updatePlayer();
    };
  }

  /// 播放器内手动切换画质的持久化路由：在哪个场景改就写哪个场景的设置
  /// （docs/adr/0002）。桌面端无半屏/蜂窝概念，固定写全屏默认画质；
  /// 半屏为「跟随」时与全屏同值，写当前网络的全屏画质。
  Future<void> persistVideoQa(int quality) async {
    if (plPlayerController.tempPlayerConf) {
      return;
    }
    final String key;
    if (!PlatformUtils.isMobile) {
      key = SettingBoxKey.defaultVideoQa;
    } else if (!plPlayerController.isFullScreen.value &&
        Pref.defaultVideoQaHalfScreen != null) {
      key = SettingBoxKey.defaultVideoQaHalfScreen;
    } else {
      key = await ConnectivityUtils.isWiFi
          ? SettingBoxKey.defaultVideoQa
          : SettingBoxKey.defaultVideoQaCellular;
    }
    GStorage.setting.put(key, quality);
  }

  late final PlayerInitCallback _needsPlayerInitCallback =
      _handleNeedsPlayerInit;

  Future<void> _handleNeedsPlayerInit() async {
    if (!_ownsPlayback) return;
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      playedTime = plPlayerController.videoPlayerController?.state.position;
    }
    await playerInit();
  }

  /// 绑定或恢复播放器单例的重初始化兜底回调（供自动只听第三层恢复使用）。
  /// PlPlayerController 为全局单例，需在 onInit、从小窗恢复及 didPopNext 时重绑。
  void bindNeedsPlayerInit() {
    plPlayerController.onNeedsPlayerInit = _needsPlayerInitCallback;
  }

  void _unbindNeedsPlayerInitIfOwned() {
    if (identical(
      plPlayerController.onNeedsPlayerInit,
      _needsPlayerInitCallback,
    )) {
      plPlayerController.onNeedsPlayerInit = null;
    }
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    bindNeedsPlayerInit();

    // 开启新视频时，如果存在前代播放器的应用内小窗，则按播放上下文决定是否重置旧状态
    // 避免不同视频/分P之间 SponsorBlock 片段状态污染，同时保留同上下文无缝恢复能力
    if (PipOverlayService.isInPipMode) {
      if (kDebugMode) {
        debugPrint(
          '[VideoDetailController] Active PiP detected, closing before new video initialization with context-aware reset',
        );
      }
      PipOverlayService.stopPip(
        immediate: true,
        targetContextKey: PipOverlayService.contextKeyFromArgs(args),
      );
      // 同步清理旧视频的 SponsorBlock 状态，避免污染新视频
      // 不能放在 stopPip 里异步执行，否则会与新视频初始化竞态
      resetBlock();
    }

    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);
    rotateDegrees.value = _rotate ?? 0;

    sourceType = args['sourceType'] ?? SourceType.normal;
    isFileSource = sourceType == SourceType.file;
    isPlayAll = sourceType != SourceType.normal && !isFileSource;
    if (isFileSource) {
      initFileSource(args['entry']);
    } else if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _listOrder = args['desc'] == true ? ListOrder.desc : ListOrder.asc;
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );

    // 进入全屏时切换到全屏默认画质
    if (PlatformUtils.isMobile) {
      setupFullScreenQualitySwitch();
    }
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
    int? pn,
  }) async {
    final count = args['count'];
    if (!isReverse && !isLoadPrevious) {
      if (_listOrder.isShuffle && pn == null) {
        // shuffle mode load-more: use next page from shuffled sequence
        pn = _nextShufflePage();
        if (pn == null) return;
      } else if (count != null && mediaList.length >= count) {
        return;
      }
    }
    final isShufflePn = pn != null;
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      pn: pn,
      oid: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _listOrder.isDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          if (_listOrder.isShuffle) {
            mediaList.shuffle();
          }
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else if (_listOrder.isShuffle) {
          _shuffleInsert(response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  void _shuffleInsert(List<MediaListItemModel> newItems) {
    if (newItems.isEmpty) return;
    final currentIdx = mediaList.indexWhere((e) => e.bvid == bvid);
    final insertStart = currentIdx < 0 ? 0 : currentIdx + 1;
    // Positions: insertStart..mediaList.length (inclusive, "append" is valid)
    final available = mediaList.length - insertStart + 1;
    final pickCount = newItems.length.clamp(0, available);
    final range = List.generate(available, (i) => insertStart + i);
    // Fisher-Yates partial shuffle for unique positions
    for (int i = 0; i < pickCount; i++) {
      final j = i + _random.nextInt(range.length - i);
      final temp = range[i];
      range[i] = range[j];
      range[j] = temp;
    }
    final positions = range.sublist(0, pickCount)..sort();
    // Insert back-to-front to preserve earlier indices
    for (int i = pickCount - 1; i >= 0; i--) {
      mediaList.insert(positions[i], newItems[i]);
    }
  }

  void _initShufflePages() {
    final count = args['count'];
    if (count == null || count <= 0) {
      _shuffledPages = [1];
      _shufflePageIdx = 0;
      return;
    }
    final totalPages = (count / 20).ceil();
    _shuffledPages = List.generate(totalPages, (i) => i + 1);
    _shuffledPages.shuffle(_random);
    // Ensure first page has enough items to trigger load-more
    final firstPageLastItem = count - (totalPages - 1) * 20;
    if (_shuffledPages[0] == totalPages && firstPageLastItem < 2) {
      for (int i = 1; i < _shuffledPages.length; i++) {
        if (_shuffledPages[i] != totalPages) {
          final temp = _shuffledPages[0];
          _shuffledPages[0] = _shuffledPages[i];
          _shuffledPages[i] = temp;
          break;
        }
      }
    }
    _shufflePageIdx = 0;
  }

  int? _nextShufflePage() {
    if (_shufflePageIdx >= _shuffledPages.length) return null;
    return _shuffledPages[_shufflePageIdx++];
  }

  // 稍后再看面板展开
  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode, {bool manual = false}) async {
          try {
            return await ugcIntroCtr.onChangeEpisode(episode, manual: manual);
          } catch (_) {}
          return false;
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        listOrder: _listOrder,
        onReverse: () {
          _listOrder = _listOrder.next;
          if (_listOrder.isShuffle) {
            _initShufflePages();
            final pn = _nextShufflePage();
            getMediaList(isReverse: true, pn: pn);
          } else {
            _shuffledPages = [];
            _shufflePageIdx = 0;
            getMediaList(isReverse: true);
          }
        },
        loadPrevious: args['isContinuePlaying'] == true
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete:
            sourceType == SourceType.watchLater ||
                (sourceType == SourceType.fav && args['isOwner'] == true)
            ? (item, index) async {
                if (sourceType == SourceType.watchLater) {
                  final res = await UserHttp.toViewDel(aids: item.aid!);
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                  }
                } else {
                  final res = await FavHttp.favVideo(
                    resources: '${item.aid}:${item.type}',
                    delIds: '${args['mediaId']}',
                  );
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                    SmartDialog.showToast('取消收藏');
                  } else {
                    res.toast();
                  }
                }
              }
            : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      (!horizontalScreen && !isPortrait) || plPlayerController.isDesktopPip;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  Player? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) =>
      plPlayerController.seekTo(duration, userInitiated: userInitiated);

  @override
  bool get canAutoSkip => !plPlayerController.processing &&
      !_playbackResume.hasUserTarget;

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(-1.0, 0.0),
            end: Offset.zero,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                onRemoveItem(listData.indexOf(item), item);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: item is SegmentModel
                  ? '跳过: ${item.shortTitle}'
                  : '上次看到第${(item as int) + 1}P，点击跳转',
              onTap: (_) {
                if (item is int) {
                  try {
                    final part = ugcIntroCtr.videoDetail.value.pages![item];
                    ugcIntroCtr.onChangeEpisode(part);
                    SmartDialog.showToast('已跳至第${item + 1}P');
                  } catch (e) {
                    if (kDebugMode) debugPrint('$e');
                    SmartDialog.showToast('跳转失败');
                  }
                  onRemoveItem(listData.indexOf(item), item);
                } else if (item is SegmentModel) {
                  onSkip(item);
                  onRemoveItem(listData.indexOf(item), item);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  ({int mode, int fontSize, Color color})? dmConfig;
  String? savedDanmaku;

  /// 发送弹幕
  Future<void> showShootDanmakuSheet() async {
    if (plPlayerController.dmState.contains(cid.value)) {
      SmartDialog.showToast('UP主已关闭弹幕');
      return;
    }
    final isPlaying =
        _autoPlay.value && plPlayerController.playerStatus.isPlaying;
    if (isPlaying) {
      await plPlayerController.pause();
    }
    await Get.key.currentState!.push(
      PublishRoute(
        pageBuilder: (buildContext, animation, secondaryAnimation) {
          final child = SendDanmakuPanel(
            cid: cid.value,
            bvid: bvid,
            progress: plPlayerController.positionInMilliseconds,
            initialValue: savedDanmaku,
            onSave: (danmaku) => savedDanmaku = danmaku,
            onSuccess: (danmakuModel) {
              savedDanmaku = null;
              plPlayerController.danmakuController?.addDanmaku(danmakuModel);
            },
            dmConfig: dmConfig,
            onSaveDmConfig: (dmConfig) => this.dmConfig = dmConfig,
          );
          if (plPlayerController.darkVideoPage) {
            return Theme(data: ThemeUtils.darkTheme, child: child);
          }
          return child;
        },
      ),
    );
    if (isPlaying) {
      plPlayerController.play();
    }
  }

  VideoItem findVideoByQa(int qa, {bool setCodecs = false}) {
    /// 根据currentVideoQa和currentDecodeFormats 重新设置videoUrl
    final allVideos = data.dash!.video!;
    final videoList = allVideos.where((i) => i.id == qa).toList();

    if (videoList.isEmpty) {
      final fallback = allVideos.first;
      currentVideoQa.value = VideoQuality.fromCode(fallback.id);
      return fallback;
    }

    final currentCodes = currentDecodeFormats.codes;
    VideoItem? bestVideo;
    int bestIndex = preferCodecs.length;
    for (final video in videoList) {
      final codecs = video.codecs!;
      if (currentCodes.any(codecs.startsWith)) {
        return video;
      }
      for (int i = 0; i < bestIndex; i++) {
        if (preferCodecs[i].codes.any(codecs.startsWith)) {
          bestIndex = i;
          bestVideo = video;
          break;
        }
      }
    }

    if (setCodecs) {
      if (bestIndex < preferCodecs.length) {
        currentDecodeFormats = preferCodecs[bestIndex];
      } else {
        currentDecodeFormats = VideoDecodeFormatType.fromString(
          videoList.first.codecs!,
        );
      }
    }

    return bestVideo ?? videoList.first;
  }

  /// 更新画质、音质
  void updatePlayer() {
    final currentVideoQa = this.currentVideoQa.value;
    if (currentVideoQa == null) return;
    if (!_ownsPlayback) return;
    _autoPlay.value = true;
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      playedTime = plPlayerController.videoPlayerController?.state.position;
    }
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;

    firstVideo = findVideoByQa(currentVideoQa.code, setCodecs: true);
    _setVideoHeight();
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

    /// 根据currentAudioQa 重新设置audioUrl
    if (currentAudioQa != null) {
      final firstAudio = data.dash!.audio!.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => data.dash!.audio!.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }

    playerInit();
  }

  Future<void>? initPlayerIfNeeded(bool autoFullScreenFlag) {
    if (_autoPlay.value ||
        (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
            (isFileSource
                ? true
                : videoPlayerKey.currentState?.mounted == true)) {
      return playerInit(
        autoFullScreenFlag: autoFullScreenFlag && _autoPlay.value,
      );
    }
    return null;
  }

  Future<void> playerInit({
    bool? autoplay,
    bool autoFullScreenFlag = false,
  }) async {
    if (!_ownsPlayback) return;
    if (!isFileSource && (videoUrl == null || audioUrl == null)) {
      if (autoplay != null) _autoPlay.value = autoplay;
      await queryVideoUrl(autoFullScreenFlag: autoFullScreenFlag);
      return;
    }
    final revision = _sourceRevision;

    // 如果播放器单例已被外部销毁（例如在二级页面关闭了小窗），重新获取一个新实例
    if (plPlayerController.videoPlayerController == null) {
      plPlayerController = PlPlayerController.ensureInstance();
    }
    if (isFileSource) {
      await _loadLocalPlaybackMeta();
    }
    if (!_ownsPlayback || revision != _sourceRevision) return;
    final seek = _playbackResume.pendingTarget ?? defaultST ??
        playedTime ?? getFirstSegment();
    defaultST = null;

    cancelBlockListener();
    await plPlayerController.setDataSource(
      isFileSource
          ? FileSource(
              dir: args['dirPath'],
              typeTag: entry.typeTag!,
              isMp4: entry.mediaType == 1,
              hasDashAudio: entry.hasDashAudio,
            )
          : NetworkSource(
              videoSource: videoUrl!,
              audioSource: audioUrl,
            ),
      seekTo: seek,
      playbackResume: _playbackResume,
      duration: data.timeLength == null
          ? null
          : Duration(milliseconds: data.timeLength!),
      isVertical: isVertical.value,
      aid: aid,
      bvid: bvid,
      cid: cid.value,
      autoplay: autoplay ?? _autoPlay.value,
      epid: isUgc ? null : epId,
      seasonId: isUgc ? null : seasonId,
      pgcType: isUgc ? null : pgcType,
      videoType: videoType,
      onInit: () {
        videoState.value = true;
        rotateDegrees.value = (_rotate ?? 0) % 360;
        refreshBlackBarFitRatio();
        setSubtitle(vttSubtitlesIndex.value);
      },
      width: firstVideo.width,
      height: firstVideo.height,
      volume: volume,
      autoFullScreenFlag: autoFullScreenFlag,
      rotate: _rotate,
    );

    // 检查 controller 是否已关闭，如果已关闭则跳过后续的资源加载操作
    // （播放信息、弹幕趋势、SponsorBlock 等），避免已销毁的 controller
    // 触发不必要的异步操作和 UI 更新
    if (!_ownsPlayback || revision != _sourceRevision) {
      if (kDebugMode) {
        debugPrint('[VideoDetail] playerInit: controller is closed, skipping resource loading');
      }
      return;
    }

    if (plPlayerController.enableBlock) {
      initSkip();
    }
    if (plPlayerController.showDmChart &&
        (dmTrend.value == null || (isFileSource && dmTrend.value is Error))) {
      unawaited(_getDmTrend());
    }
    if (!isFileSource) {
      if (vttSubtitlesIndex.value == -1) {
        _queryPlayInfo();
      }

      if ((Pref.enableDmCount ||
          (plPlayerController.usesFullscreenLayout &&
              plPlayerController.fullscreenLayout.value.shows(PlayerLayoutControl.dmCount))) &&
          dmCount.value == null) {
        _getDmCount();
      }

    } else {
      if (vttSubtitlesIndex.value == -1) {
        unawaited(_loadFileSubtitles());
      }
    }
  }

  bool isQuerying = false;

  bool get _ownsPlayback =>
      (!isClosed || isEnteringPip) &&
      PlPlayerController.playOwner?.tag == heroTag;

  String? _lastQueryBvid;
  int? _lastQueryCid;

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  void setLanguage(String language) {
    if (currLang.value == language) return;
    if (!isLoginVideo) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    currLang.value = language;
    queryVideoUrl(fromReset: true);
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(int quality) {
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: currLang.value,
      voiceBalance: plPlayerController.enableAudioNormalization,
    );
  }

  Future<void> _supplementVideoQualities(PlayUrlModel data) async {
    final quality = data.missingVideoQualityBelowHighest;
    if (quality == -1) return;
    final result = await _getVideoUrl(quality);
    if (result case Success(:final response)) {
      data.dash!.video!.merge(response.dash?.video);
    }
  }

  Volume? volume;

  // 视频链接
  /// TODO: merge [DownloadHttp.getVideoUrl].
  Future<void> queryVideoUrl({
    bool fromReset = false,
    bool reinitializePlayer = true,
    bool autoFullScreenFlag = false,
  }) async {
    if (isFileSource) {
      return initPlayerIfNeeded(autoFullScreenFlag);
    }
    if (isQuerying) {
      return;
    }
    isQuerying = true;
    final revision = _sourceRevision;
    try {
    if (_lastQueryBvid != bvid || _lastQueryCid != cid.value) {
      // 跨视频/分P时重置画质缓存，确保根据半屏/全屏设置重新选择默认画质。
      // resetTempSettings 在 setDataSource 中执行（HTTP 请求之后），
      // 此处提前重置使得 cacheVideoQa == null 分支能正确初始化。
      if (PlatformUtils.isMobile || Platform.isLinux) {
        plPlayerController.cacheVideoQa = null;
      }
      _lastQueryBvid = bvid;
      _lastQueryCid = cid.value;
    }
    await _queryVideoUrl(fromReset, autoFullScreenFlag, reinitializePlayer);
    } finally {
      if (revision == _sourceRevision) isQuerying = false;
    }
  }

  @pragma('vm:prefer-inline')
  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    bool reinitializePlayer,
  ) async {
    final revision = _sourceRevision;
    final requestedBvid = bvid;
    final requestedCid = cid.value;
    final recordingMid = Accounts.get(AccountType.heartbeat).mid;
    final videoMid = Accounts.get(AccountType.video).mid;
    bool isCurrent() => _ownsPlayback && revision == _sourceRevision &&
        requestedBvid == bvid && requestedCid == cid.value &&
        recordingMid == Accounts.get(AccountType.heartbeat).mid &&
        videoMid == Accounts.get(AccountType.video).mid;
    bool? netIsWiFi;
    if (!_autoPlayNetworkChecked) {
      _autoPlayNetworkChecked = true;
      if (PlatformUtils.isMobile &&
          _autoPlay.value &&
          Pref.autoPlayWifiOnly) {
        netIsWiFi = await ConnectivityUtils.isWiFi;
        if (!netIsWiFi) {
          _autoPlay.value = false;
        }
      }
    }
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    if (PlatformUtils.isMobile ||
        Platform.isLinux ||
        plPlayerController.cacheVideoQa == null) {
      final isWiFi = netIsWiFi ?? await ConnectivityUtils.isWiFi;
      if (plPlayerController.cacheVideoQa == null) {
        final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
        final halfScreenQa = Pref.defaultVideoQaHalfScreen;
        plPlayerController
          // 半屏与蜂窝是两个正交的画质上限，同时命中取较低者（docs/adr/0002）
          ..cacheVideoQa = !plPlayerController.isFullScreen.value &&
                  halfScreenQa != null
              ? min(halfScreenQa, fsQa)
              : fsQa
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    if (!isCurrent()) return;
    final playInfoFuture = _getPlayInfo();
    final result = await _getVideoUrl(VideoQuality.hdrVivid.code);
    if (!isCurrent()) return;

    PlayInfoData? resumeInfo;
    if (result is Success && !_initialProgressSelected &&
        recordingMid != videoMid && defaultST == null &&
        args['progress'] == null && playedTime == null) {
      resumeInfo = (await playInfoFuture).dataOrNull;
      if (!isCurrent()) return;
    }

    if (result case Success(:final response)) {
      data = response;
      if (data.dash != null) await _supplementVideoQualities(response);
      if (!isCurrent()) return;

      languages.value = data.language?.items;
      currLang.value = data.curLanguage;

      volume = data.volume;

      if (!_initialProgressSelected) {
        final progress = args.remove('progress');
        if (progress != null) {
          defaultST = Duration(milliseconds: progress);
        } else if (defaultST == null && playedTime == null) {
          if (recordingMid == videoMid) {
            defaultST = _resolvePlayUrlStartTime(
              lastPlayTime: data.lastPlayTime,
              lastPlayCid: data.lastPlayCid,
            );
          } else if (resumeInfo != null) {
            defaultST = _resolvePlayUrlStartTime(
              lastPlayTime: resumeInfo.lastPlayTime ?? 0,
              lastPlayCid: resumeInfo.lastPlayCid,
            );
            if (defaultST != null) {
              _playbackResume = PlaybackResume(defaultST!);
            }
          }
        }
        _initialProgressSelected = true;
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          '该视频为专属视频，仅提供试看',
          displayTime: const Duration(seconds: 3),
        );
      }
      final dash = data.dash;
      if (dash == null) {
        if (data.durl case final durl?) {
          // it will cause all files to be opened simultaneously
          if (durl.length > 1) {
            // TODO: refa
            final sb = StringBuffer('edl://!no_chapters;');
            for (var i in durl) {
              final video = VideoUtils.getCdnUrl(i.playUrls);
              sb.write('%${video.length}%$video,length=${i.length! / 1000};');
            }
            videoUrl = sb.toString();
          } else {
            videoUrl = VideoUtils.getCdnUrl(durl.single.playUrls);
          }

          audioUrl = '';

          // 实际为FLV/MP4格式，但已被淘汰，这里仅做兜底处理
          final videoQuality = VideoQuality.fromFormat(
            data.quality!,
            data.supportFormats,
          );
          firstVideo = VideoItem(
            id: data.quality!,
            baseUrl: videoUrl,
            codecs: 'avc1',
            quality: videoQuality,
          );
          _setVideoHeight();
          currentDecodeFormats = VideoDecodeFormatType.AVC;
          currentVideoQa.value = videoQuality;
          if (reinitializePlayer) {
            await initPlayerIfNeeded(autoFullScreenFlag);
          } else {
            // 从 PiP 返回时，重新初始化 SponsorBlock
            if (plPlayerController.enableSponsorBlock &&
                segmentList.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                initSkip();
              });
            }
          }
          return;
        } else {
          SmartDialog.showToast('视频资源不存在');
          _autoPlay.value = false;
          videoState.value = false;
          if (plPlayerController.isFullScreen.value) {
            plPlayerController.triggerFullScreen(status: false);
          }
          return;
        }
      }

      final video = dash.video;
      if (video == null || video.isEmpty) {
        Utils.reportError(
          'null or empty dash video:\n'
          'bvid: $bvid, cid: $cid, seasonId: $seasonId, epId: $epId, '
          'videoType: $_actualVideoType',
        );
        return;
      }
      final cacheVideoQa = plPlayerController.cacheVideoQa!;
      final (
        int targetQuality,
        FormatItem targetFormat,
        VideoDecodeFormatType targetDecode,
        VideoItem targetVideo,
      ) = VideoUtils.findTargetVideo(
        video,
        cacheVideoQa,
        response.acceptQuality,
        response.supportFormats!,
        preferCodecs,
      );
      firstVideo = targetVideo;
      currentDecodeFormats = targetDecode;
      currentVideoQa.value = VideoQuality.fromCode(targetQuality);
      _setVideoHeight();
      videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

      AudioItem? firstAudio;
      final audioList = dash.audio;
      if (audioList != null && audioList.isNotEmpty) {
        firstAudio = VideoUtils.findTargetAudio(
          audioList,
          plPlayerController.cacheAudioQa,
        );
        audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
        currentAudioQa = AudioQuality.fromCode(firstAudio.id);
      } else {
        audioUrl = '';
      }
      if (reinitializePlayer) {
        await initPlayerIfNeeded(autoFullScreenFlag);
      } else {
        // 从 PiP 返回时，播放器已在运行，但需要重新初始化 SponsorBlock 的跳过监听器
        if (plPlayerController.enableSponsorBlock && segmentList.isNotEmpty) {
          // 等待播放器就绪
          WidgetsBinding.instance.addPostFrameCallback((_) {
            initSkip();
          });
        }
      }
    } else {
      _autoPlay.value = false;
      videoState.value = false;
      if (plPlayerController.isFullScreen.value) {
        plPlayerController.triggerFullScreen(status: false);
      }
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(
        PostSegmentModel(
          segment: Pair(
            first: 0,
            second: plPlayerController.positionInMilliseconds / 1000,
          ),
          category: SegmentType.sponsor,
          actionType: ActionType.skip,
        ),
      );
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  RxList<Subtitle> subtitles = RxList<Subtitle>();
  final danmakuMaskController = DanmakuMaskController();
  final Map<int, ({bool isData, String id})> vttSubtitles = {};
  late final RxInt vttSubtitlesIndex = (-1).obs;
  late final RxBool showVP = Pref.showViewPointsOverlay.obs;
  late final RxList<ViewPointSegment> viewPointList = <ViewPointSegment>[].obs;

  ({
    List<SegmentItemModel> items,
    bool useBlockConfig,
    bool isBlockSource,
  })?
  _resolveLocalSkipSegments(DownloadPlaybackMeta meta) {
    final clipInfo = meta.clipInfo;
    if (entry.ep != null &&
        plPlayerController.enablePgcSkip &&
        clipInfo != null &&
        clipInfo.items.isNotEmpty) {
      return (
        items: clipInfo.toSegmentItemModels(),
        useBlockConfig: false,
        isBlockSource: false,
      );
    }
    final sponsorBlock = meta.sponsorBlock;
    if (plPlayerController.enableSponsorBlock &&
        sponsorBlock != null &&
        sponsorBlock.items.isNotEmpty) {
      return (
        items: sponsorBlock.toSegmentItemModels(),
        useBlockConfig: true,
        isBlockSource: true,
      );
    }
    return null;
  }

  Future<void> _loadLocalPlaybackMeta() async {
    final localEntry = entry;
    final localCid = cid.value;
    final metaFile = File(
      path.join(entry.entryDirPath, PathUtils.playbackMetaName),
    );
    if (!metaFile.existsSync()) {
      return;
    }
    try {
      final meta = DownloadPlaybackMeta.fromJson(
        (jsonDecode(await metaFile.readAsString()) as Map)
            .cast<String, dynamic>(),
      );
      if (isClosed || entry != localEntry || cid.value != localCid) return;
      final durationMs = data.timeLength ?? entry.totalTimeMilli;
      final chapters = meta.chapters;
      if (plPlayerController.showViewPoints &&
          durationMs > 0 &&
          viewPointList.isEmpty &&
          chapters != null) {
        viewPointList.assignAll(
          chapters.items.where((item) => item.toMs != null).map((item) {
            final toMs = item.toMs!;
            return ViewPointSegment(
              end: (toMs / durationMs).clamp(0.0, 1.0),
              title: item.content,
              url: item.imgUrl,
              from: item.fromMs == null ? null : item.fromMs! ~/ 1000,
              to: toMs ~/ 1000,
            );
          }).toList(),
        );
      }
      final resolved = entry.segments?.isNotEmpty == true
          ? null : _resolveLocalSkipSegments(meta);
      if (resolved != null) {
        resetBlock();
        await handleSBData(
          resolved.items,
          useBlockConfig: resolved.useBlockConfig,
          isBlockSource: resolved.isBlockSource,
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('load local playback meta failed: $e');
      }
    }
  }

  Future<void> _loadFileSubtitles() async {
    final localEntry = entry;
    final localCid = cid.value;
    await setSecondarySubtitle(0);
    final validSubs = <Subtitle>[
      ...?entry.subtitles?.whereType<LocalSubtitle>()
          .where((sub) => File(sub.path).existsSync()),
    ];
    if (isClosed || entry != localEntry || cid.value != localCid) return;
    final indexFile = File(
      path.join(
        entry.entryDirPath,
        PathUtils.subtitlesDirName,
        PathUtils.subtitleIndexName,
      ),
    );
    var loaded = <Subtitle>[];
    if (indexFile.existsSync()) {
      try {
        final jsonList = (jsonDecode(await indexFile.readAsString()) as List)
            .cast<Map<String, dynamic>>();
        loaded = jsonList.map(Subtitle.fromJson).toList();
      } catch (e) {
        if (kDebugMode) debugPrint('_loadFileSubtitles parse failed: $e');
      }
    }

    if (isClosed || entry != localEntry || cid.value != localCid) return;

    final languages = validSubs.map((sub) => sub.lan).toSet();
    final legacyPaths = <Subtitle, String>{};
    for (final sub in loaded) {
      if (languages.contains(sub.lan)) continue;
      final vttPath = path.join(
        entry.entryDirPath,
        PathUtils.subtitlesDirName,
        PathUtils.subtitleVttName(sub.lan),
      );
      if (File(vttPath).existsSync()) {
        legacyPaths[sub] = vttPath;
        languages.add(sub.lan);
        validSubs.add(sub);
      }
    }
    if (validSubs.isEmpty || isClosed || entry != localEntry || cid.value != localCid) return;

    validSubs.sort();
    vttSubtitles.clear();
    for (var i = 0; i < validSubs.length; i++) {
      final legacyPath = legacyPaths[validSubs[i]];
      if (legacyPath != null) {
        vttSubtitles[i] = (isData: false, id: legacyPath);
      }
    }
    await _setSubtitle(validSubs);
  }

  Future<SubtitleData?> loadFileSubtitle({
    required String path,
    required String fileName,
    int? cacheIndex,
  }) async {
    final subtitleCid = cid.value;
    SubtitleData? data;
    final length = cacheIndex ?? subtitles.length;
    if (SubtitleUtils.isJson(fileName)) {
      final file = File(path);
      final stream = file.openRead().transform(utf8.decoder);
      final buffer = StringBuffer();
      await for (final chunk in stream) {
        if (isClosed || cid.value != subtitleCid) return null;
        buffer.write(chunk);
      }
      if (isClosed || cid.value != subtitleCid) return null;
      String sub = buffer.toString();
      sub = await compute<List, String>(
        SubtitleUtils.json2Vtt,
        jsonDecode(sub)['body'],
      );
      if (isClosed || cid.value != subtitleCid) return null;
      data = (isData: true, id: sub);
      vttSubtitles[length] = data;
    } else {
      data = (isData: false, id: path);
      vttSubtitles[length] = data;
    }
    return data;
  }

  // 设定字幕轨道
  Future<void> setSubtitle(int index) async {
    if (index <= 0) {
      await plPlayerController.videoPlayerController?.setSubtitleTrack(.no());
      vttSubtitlesIndex.value = index;
      return;
    }

    // 防御性兜底:主副不能同轨。正常路径下选择器已将副字幕所在轨置灰,
    // 此处仅防绕过 UI 的调用或面板打开期间的状态竞态;冲突时副字幕让位。
    if (index == vttSecondarySubtitlesIndex.value) {
      await setSecondarySubtitle(0);
    }

    final subUri = await _resolveVttUri(index - 1);
    if (isClosed || subUri == null) return;
    final sub = subtitles[index - 1];
    await plPlayerController.videoPlayerController?.setSubtitleTrack(
      SubtitleTrack(subUri, sub.lanDoc, sub.lan, uri: true),
    );
    vttSubtitlesIndex.value = index;
  }

  // 副字幕(双语字幕):0 表示关闭,>0 对应 subtitles[index - 1]
  late final RxInt vttSecondarySubtitlesIndex = 0.obs;

  Future<void> setSecondarySubtitle(int index) async {
    final player = plPlayerController.videoPlayerController;

    // index == 主字幕轨为防御性兜底(UI 已置灰该项),与 setSubtitle 的
    // 守卫同规则:冲突时副字幕让位,即视为关闭副字幕。
    if (index <= 0 || index == vttSubtitlesIndex.value) {
      vttSecondarySubtitlesIndex.value = 0;
      await player?.setSecondarySubtitleTrack(.no());
      return;
    }

    if (player == null) return;

    final subUri = await _resolveVttUri(index - 1);
    if (isClosed || subUri == null) return;
    final sub = subtitles[index - 1];
    await player.setSecondarySubtitleTrack(
      SubtitleTrack(subUri, sub.lanDoc, sub.lan, uri: true),
    );
    vttSecondarySubtitlesIndex.value = index;
  }

  /// 取 subtitles[subIdx] 的 VTT 播放地址(本地文件路径或 memory:// 数据),
  /// 网络字幕转换结果缓存于 [vttSubtitles]。
  Future<String?> _resolveVttUri(int subIdx) async {
    if (subIdx < 0 || subIdx >= subtitles.length) return null;
    final rawSub = subtitles[subIdx];
    final subtitleCid = cid.value;
    var subtitle = vttSubtitles[subIdx];
    try {
      if (subtitle == null) {
        if (rawSub is LocalSubtitle) {
          subtitle = await loadFileSubtitle(
            path: rawSub.path, fileName: PathUtils.subtitleExt, cacheIndex: subIdx,
          );
        } else if (rawSub.subtitleUrl case final url? when url.isNotEmpty) {
          final result = await VideoHttp.getSubtitles(url);
          if (result != null) subtitle = (isData: true, id: result);
        }
      }
      if (isClosed || cid.value != subtitleCid ||
          subIdx >= subtitles.length || !identical(rawSub, subtitles[subIdx]) ||
          subtitle == null) {
        return null;
      }
      vttSubtitles[subIdx] = subtitle;
      return subtitle.isData ? 'memory://${subtitle.id}' : subtitle.id;
    } catch (e) {
      if (!isClosed) SmartDialog.showToast('字幕加载失败: $e');
      return null;
    }
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;

  Future<void> getSteinEdgeInfo([int? edgeId]) async {
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo error: ${res.data['message']}');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo: $e');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  Duration? _resolvePlayUrlStartTime({
    required int lastPlayTime,
    required int? lastPlayCid,
  }) {
    return lastPlayTime > 0 && _canUseLastPlayTime(lastPlayCid)
        ? Duration(milliseconds: lastPlayTime)
        : null;
  }

  bool _canUseLastPlayTime(int? lastPlayCid) {
    if (lastPlayCid != null && lastPlayCid != 0) {
      return lastPlayCid == cid.value;
    }
    // PGC/PUGV progress can come from watch_progress without last_play_cid.
    return (_actualVideoType ?? videoType) != VideoType.ugc;
  }

  Future<LoadingState<PlayInfoData>> _getPlayInfo() {
    final mid = Accounts.get(AccountType.heartbeat).mid;
    if (_playInfoMid != mid) _playInfoFuture = null;
    _playInfoMid = mid;
    return _playInfoFuture ??= VideoHttp.playInfo(
      bvid: bvid,
      cid: cid.value,
      seasonId: seasonId,
      epId: epId,
    ).catchError((Object e) => Error(e.toString()));
  }

  Future<void> _queryPlayInfo() async {
    final revision = _sourceRevision;
    final requestedCid = cid.value;
    final requestedBvid = bvid;
    final recordingMid = Accounts.get(AccountType.heartbeat).mid;
    bool isCurrent() => _ownsPlayback && revision == _sourceRevision &&
        requestedCid == cid.value && requestedBvid == bvid &&
        recordingMid == Accounts.get(AccountType.heartbeat).mid &&
        plPlayerController.isCurrentVideoSource(bvid: requestedBvid, cid: requestedCid);
    vttSubtitlesIndex.value = 0;
    final res = await _getPlayInfo();
    if (!isCurrent()) return;
    vttSubtitles.clear();
    // 副字幕不跨 P/视频保留;同时清掉 mpv 的 secondary-sid 选项,
    // 避免残留选项与下个视频 sub-add 产生的轨道 id 冲突
    await setSecondarySubtitle(0);
    if (!isCurrent()) return;
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    if (res case Success(:final response)) {
      if (requestedCid == cid.value) {
        final dmMask = response.dmMask;
        danmakuMaskController.setSource(
          dmMask?.cid == requestedCid ? dmMask : null,
        );
      }
      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if (ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('handle stein: $e');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (plPlayerController.showViewPoints &&
          response.viewPoints?.firstOrNull?.type == 2) {
        try {
          final duration = (data.timeLength! / 1000);
          viewPointList.value = response.viewPoints!
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {}
      }

      if (response.subtitle?.subtitles case final sub? when (sub.isNotEmpty)) {
        _setSubtitle(sub);
      } else if (!Accounts.heartbeat.isLogin) {
        final res = await DmGrpc.dmView(aid, cid.value);
        if (!isCurrent()) return;
        if (res case Success(:final response)) {
          if (DmGrpc.dmViewToSubtitle(response) case final sub?
              when (sub.isNotEmpty)) {
            _setSubtitle(sub);
          }
        } else {
          res.toast();
        }
      }
    }
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    final subtitleCid = cid.value;
    subtitles.value = sub;
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await FlutterVolumeController.getVolume() ?? 0.0) <= 0.0)
            ? 1
            : 0,
    };
    if (!isClosed && cid.value == subtitleCid && identical(subtitles.firstOrNull, sub.firstOrNull)) {
      await setSubtitle(idx);
    }
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _listOrder.isDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      );
    }
  }

  void makeHeartBeat() {
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          playbackResume: _playbackResume,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  bool _resourcesDisposed = false;
  int _pendingStaleRouteDeletes = 0;

  /// Pop 收起动画未结束即被新页面复用时，标记即将到达的旧路由延迟删除，
  /// 防止旧路由 dispose 误关闭已复用的活跃 controller。
  void expectStaleRouteDelete() {
    _pendingStaleRouteDeletes++;
  }

  void _disposeOwnedResources() {
    cancelBlockListener();
    _unbindBlackBarSubscriptions();
    _disposeMetadataWorkers();
    stopSkipTimer();
    _dmTrendTaskId++;
    _dmFetchTaskId++;
    cid.close();
    introScrollCtr?.dispose();
    introScrollCtr = null;
    if (tabCtr.animation != null) {
      tabCtr.dispose();
    }
    _scrollCtr?.dispose();
    _scrollCtr = null;
    animController
      ?..removeListener(_animListener)
      ..dispose();
    animController = null;
    _fitHeightAnimController
      ?..removeListener(_onFitHeightAnimTick)
      ..dispose();
    _fitHeightAnimController = null;
    _fitHeightAnimating = false;
    subtitles.clear();
    vttSubtitles.clear();
    _acceptingAudioSync = false;
    _pendingAudioSyncPosition = null;
    danmakuMaskController.dispose();
    Get.delete<AiChatController>(tag: heroTag);
  }

  /// 退休小窗保活的旧视频详情 controller：路由 pop 时 onClose 因 isEnteringPip
  /// 跳过了清理，小窗关闭或被抢占后在 overlay 移除且脱离 build 阶段后调用。
  /// 仅当单例仍绑定本实例回调时才解绑 onNeedsPlayerInit，且不 pause，避免误伤新视频。
  void disposeAfterPip() {
    isEnteringPip = false;
    _pendingStaleRouteDeletes = 0;
    _unbindNeedsPlayerInitIfOwned();
    if (_resourcesDisposed) return;
    _resourcesDisposed = true;
    _disposeOwnedResources();
    super.onClose();
  }

  @override
  void onClose() {
    if (_pendingStaleRouteDeletes > 0) {
      _pendingStaleRouteDeletes--;
      $reopenLifeCycle();
      return;
    }
    if (isEnteringPip) {
      // 正在进入小窗，保留资源与 onNeedsPlayerInit 回调
      return;
    }
    _unbindNeedsPlayerInitIfOwned();
    if (_resourcesDisposed) return;
    _resourcesDisposed = true;
    // 页面 pop 后 GetX 才延迟触发 onClose，此时播放器单例可能已被下层视频页
    // 重新接管（didPopNext -> playerInit 恢复播放）；仅当单例仍持有本页内容时
    // 才暂停，否则会与下层页面的恢复播放竞速
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      plPlayerController.pause();
    }
    if (isFileSource) {
      cacheLocalProgress();
    }
    _disposeOwnedResources();
    super.onClose();
  }

  void onReset({bool isStein = false}) {
    if (isFileSource) {
      cacheLocalProgress();
    }

    playedTime = null;
    _acceptingAudioSync = false;
    _pendingAudioSyncPosition = null;
    _sourceRevision++;
    isQuerying = false;
    _playInfoFuture = null;
    _initialProgressSelected = false;
    _playbackResume = PlaybackResume();
    _dmTrendTaskId++;
    dmTrend.value = null;
    // 切分P/视频时作废全量弹幕任务并清空弹幕数
    _dmFetchTaskId++;
    _dmElemsFuture = null;
    _dmElemsCid = null;
    dmCount.value = null;
    defaultST = null;
    videoUrl = null;
    audioUrl = null;
    _resetFitForNewSource();

    // danmaku
    savedDanmaku = null;
    danmakuMaskController.setSource(null);

    // subtitle
    subtitles.clear();
    vttSubtitlesIndex.value = -1;
    vttSubtitles.clear();

    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    // 小窗模式保留播放进度上下文，不重置跳过片段（上游无小窗概念，条件来自本 fork）
    if (!PipOverlayService.isInPipMode && blockConfig.enableBlock) {
      resetBlock();
    }

    // volume
    volume = null;

    if (!isFileSource) {
      // language
      languages.value = null;
      currLang.value = null;

      // interactive video
      if (!isStein) {
        graphVersion = null;
      }
      steinEdgeInfo = null;
      showSteinEdgeInfo.value = false;
    }
  }

  late final Rx<LoadingState<List<double>>?> dmTrend =
      Rx<LoadingState<List<double>>?>(null);
  late final RxBool showDmTrendChart = true.obs;
  int _dmTrendTaskId = 0;

  /// 当前分P弹幕数（null 表示尚未就绪）
  late final Rx<int?> dmCount = Rx<int?>(null);
  int _dmFetchTaskId = 0;
  int? _dmElemsCid;
  Future<List<DanmakuElem>?>? _dmElemsFuture;

  /// 拉取当前分P的全量弹幕；同一分P内进行中的请求与成功结果共享，
  /// 避免弹幕数（[_getDmCount]）与高能进度条（[_tryBuildLocalDmTrend]）各发一次请求
  Future<List<DanmakuElem>?> _fetchAllDanmaku() {
    final cid = this.cid.value;
    final cached = _dmElemsFuture;
    if (_dmElemsCid == cid && cached != null) {
      return cached;
    }
    final taskId = ++_dmFetchTaskId;
    bool shouldCancel() => taskId != _dmFetchTaskId || isClosed;
    final durationMs =
        data.timeLength ?? plPlayerController.durationInMilliseconds;
    final future = DanmakuDensityTrend.fetchAll(
      cid: cid,
      durationMs: durationMs,
      shouldCancel: shouldCancel,
    ).then((elems) {
      // 失败不留缓存，同一分P内下次触发可重试；被更新的任务顶掉时不动缓存
      if (elems == null && taskId == _dmFetchTaskId) {
        _dmElemsCid = null;
        _dmElemsFuture = null;
      }
      return elems;
    });
    _dmElemsCid = cid;
    _dmElemsFuture = future;
    return future;
  }

  Future<void> _getDmCount() async {
    if (isFileSource) return;
    final requestCid = cid.value;
    final elems = await _fetchAllDanmaku();
    if (elems == null || isClosed || cid.value != requestCid) return;
    dmCount.value = elems.length;
  }

  Future<void> ensureDmCount() async {
    if (!isClosed && !isFileSource && dmCount.value == null && videoState.value) {
      await _getDmCount();
    }
  }

  Future<void> _getDmTrend() async {
    final source = plPlayerController.dmChartSource;
    if (!source.isEnabled || (isFileSource && !source.enableLocalDensity)) {
      dmTrend.value = null;
      return;
    }

    final taskId = ++_dmTrendTaskId;
    final requestCid = cid.value;
    final localDir = isFileSource ? entry.entryDirPath : null;
    bool shouldCancel() =>
        taskId != _dmTrendTaskId ||
        isClosed ||
        cid.value != requestCid ||
        (localDir != null && entry.entryDirPath != localDir);

    dmTrend.value = LoadingState<List<double>>.loading();

    if (localDir != null) {
      var durationMs = entry.totalTimeMilli;
      if (durationMs <= 0 &&
          plPlayerController.isCurrentVideoSource(bvid: bvid, cid: requestCid)) {
        final localSource = plPlayerController.dataSource;
        if (localSource is FileSource && localSource.dir == localDir) {
          durationMs = plPlayerController.videoPlayerController
              ?.state.duration.inMilliseconds ?? 0;
        }
      }
      final local = await DanmakuDensityTrend.buildFromFile(
        filePath: path.join(localDir, PathUtils.danmakuName),
        cid: requestCid,
        durationMs: durationMs,
        shouldCancel: shouldCancel,
      );
      if (shouldCancel()) return;
      dmTrend.value = local?.isNotEmpty == true
          ? Success(local!)
          : const Error(null);
      return;
    }

    if (source.enableOfficial) {
      final official = await _tryGetOfficialDmTrend();
      if (shouldCancel()) return;
      if (official?.isNotEmpty == true) {
        dmTrend.value = Success(official!);
        return;
      }
      if (!source.enableLocalDensity) {
        dmTrend.value = const Error(null);
        return;
      }
    }

    if (source.enableLocalDensity) {
      final local = await _tryBuildLocalDmTrend(shouldCancel);
      if (shouldCancel()) return;
      if (local?.isNotEmpty == true) {
        dmTrend.value = Success(local!);
        return;
      }
    }

    dmTrend.value = const Error(null);
  }

  Future<List<double>?> _tryGetOfficialDmTrend() async {
    try {
      final res = await Request().get(
        'https://bvc.bilivideo.com/pbp/data',
        queryParameters: {
          'aid': aid,
          'bvid': bvid,
          'cid': cid.value,
          'r': 'loader',
        },
        options: Options(
          headers: {
            'user-agent': BrowserUa.pc,
            'origin': 'https://www.bilibili.com',
            'referer': 'https://www.bilibili.com/video/$bvid',
          },
        ),
      );
      dynamic json;
      try {
        json = (res.data['modules'] as List).first['params']['data'];
      } catch (_) {
        json = res.data;
      }
      final data = PbpData.fromJson(json);
      final stepSec = data.stepSec ?? 0;
      if (stepSec != 0 && data.events?.eDefault?.isNotEmpty == true) {
        return data.events!.eDefault!;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('_tryGetOfficialDmTrend: $e');
    }
    return null;
  }

  Future<List<double>?> _tryBuildLocalDmTrend(
    bool Function() shouldCancel,
  ) async {
    try {
      final durationMs =
          data.timeLength ?? plPlayerController.durationInMilliseconds;
      final elems = await _fetchAllDanmaku();
      if (shouldCancel() || elems == null) return null;
      return await DanmakuDensityTrend.build(
        cid: cid.value,
        durationMs: durationMs,
        elems: elems,
      );
    } catch (e, s) {
      if (kDebugMode) debugPrint('_tryBuildLocalDmTrend: $e');
      Utils.reportError(e, s);
      return null;
    }
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onSkip(item);
          onRemoveItem(listData.indexOf(item), item);
          return true;
        }
      }
    } catch (e, s) {
      Utils.reportError(e, s);
    }
    return false;
  }

  void toAudioPage() {
    int? id;
    int? extraId;
    PlaylistSource from = PlaylistSource.UP_ARCHIVE;
    if (isPlayAll) {
      id = args['mediaId'];
      extraId = sourceType.extraId;
      from = sourceType.playlistSource!;
    } else if (isUgc) {
      try {
        id = ugcIntroCtr.videoDetail.value.ugcSeason?.id;
        if (id != null) {
          extraId = 8;
          from = PlaylistSource.MEDIA_LIST;
        }
      } catch (_) {}
    }
    _pendingAudioSyncPosition = null;
    _acceptingAudioSync = _autoPlay.value;
    AudioPage.toAudioPage(
      itemType: 1,
      id: id,
      oid: aid,
      subId: [cid.value],
      from: from,
      heroTag: _autoPlay.value ? heroTag : null,
      start: playedTime,
      audioUrl: audioUrl,
      extraId: extraId,
    );
  }

  Future<void> onDownload(BuildContext context) async {
    VideoDetailData? videoDetail;
    List<ugc.BaseEpisodeItem>? episodes;
    PgcInfoModel? pgcItem;
    if (isUgc) {
      try {
        videoDetail = ugcIntroCtr.videoDetail.value;
        if (videoDetail.ugcSeason?.sections case final sections?) {
          episodes = <ugc.BaseEpisodeItem>[];
          for (final i in sections) {
            if (i.episodes case final e?) {
              episodes.addAll(e);
            }
          }
        } else {
          episodes = videoDetail.pages;
        }
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download ugc: $e\n\n$s');
        }
      }
    } else {
      try {
        pgcItem = pgcIntroCtr.pgcItem;
        episodes = pgcItem.episodes;
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download pgc: $e\n\n$s');
        }
      }
    }
    if (episodes != null && episodes.isNotEmpty) {
      final downloadService = Get.find<DownloadService>();
      await downloadService.waitForInitialization;
      if (!context.mounted) {
        return;
      }
      final Set<int> cidSet = downloadService.downloadList
          .followedBy(downloadService.waitDownloadQueue)
          .map((e) => e.cid)
          .toSet();
      final targetCid = isUgc && videoDetail?.hasSeason == true
          ? ugcIntroCtr.seasonCid ?? cid.value
          : cid.value;
      final index = episodes.indexWhere((e) => e.cid == targetCid);

      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: min(640, MediaQuery.shortestSideOf(context)),
        ),
        builder: (context) {
          final maxChildSize =
              PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
              ? 1.0
              : 0.7;
          return DraggableScrollableSheet(
            snap: true,
            expand: false,
            minChildSize: 0,
            snapSizes: [maxChildSize],
            maxChildSize: maxChildSize,
            initialChildSize: maxChildSize,
            builder: (context, scrollController) => DownloadPanel(
              index: index,
              videoDetail: videoDetail,
              pgcItem: pgcItem,
              episodes: episodes!,
              scrollController: scrollController,
              videoDetailController: this,
              heroTag: heroTag,
              ugcIntroController: isUgc ? ugcIntroCtr : null,
              cidSet: cidSet,
            ),
          );
        },
      );
    }
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: const Text('播放地址'),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  ThemeData get theme => ThemeUtils.theme;

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast('不支持投屏');
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        } else {
          title = Get.find<PgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint(title);
      }
      Get.toNamed(
        '/dlna',
        parameters: {
          'url': url,
          'title': ?title,
        },
      );
    } else {
      res.toast();
    }
  }
}
