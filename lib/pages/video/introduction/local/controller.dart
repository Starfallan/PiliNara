import 'dart:async' show unawaited;

import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_playback.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat_detail.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/scroll_offset_helper.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollController;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:get/get.dart';

class LocalIntroController extends CommonIntroController {
  @override
  void queryVideoIntro() {}

  @override
  int get copyright => throw UnimplementedError();

  @override
  void actionLikeVideo() {}

  @override
  void actionShareVideo(context) {}

  @override
  void actionTriple() {}

  @override
  Future<void> actionFavVideo({bool isQuick = false}) async {}

  @override
  (Object, int) get getFavRidType => throw UnimplementedError();

  @override
  StatDetail? getStat() => null;

  @override
  bool get isShowOnlineTotal => false;

  // 是否正在进入应用内小窗
  bool isEnteringPip = false;
  @override
  void onChangeEpisode(BaseEpisodeItem episode) => throw UnimplementedError();

  late final Set<String> aidSet = {};

  @override
  void onClose() {
    if (isEnteringPip) return;
    super.onClose();
  }

  @override
  bool get hasEpisodes => list.length > 1;

  @override
  void onInit() {
    super.onInit();
    videoDetail.value.title = videoDetailCtr.args['title'];
    unawaited(
      _initPlaylist(
        Get.find<DownloadLibraryService>(),
        DownloadVideoPlayContext.fromArguments(videoDetailCtr.args),
      ),
    );
  }

  /// 播放列表直接取缓存库的分组结果：带合集上下文时只放该合集，否则放全部
  /// 缓存；顺序都是 合集 → 视频/分P 页 → 分P序号，且只含已缓存完成的条目。
  Future<void> _initPlaylist(
    DownloadLibraryService libraryService,
    DownloadVideoPlayContext? playContext,
  ) async {
    await libraryService.waitForInitialization;
    if (isClosed) {
      return;
    }
    final list = libraryService.resolvePlaylist(playContext);
    this.list.value = list;
    final currCid = videoDetailCtr.cid.value;
    final index = list.indexWhere((e) => e.cid == currCid);
    this.index.value = index == -1 ? 0 : index;
    if (list.isNotEmpty && PlatformUtils.isMobile) {
      onVideoDetailChange(list[this.index.value]);
    }
    if (this.index.value != 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final (double offset, double remain) = calcFixedItemOffset(
          index: index,
          itemCount: list.length,
          // bottomPadding: ignore view padding
        );
        try {
          final state = videoDetailCtr.scrollKey.currentState;
          if (state != null && state.mounted) {
            final position =
                (state.innerController as ExtendedNestedScrollController)
                    .nestedPositions
                    .first;
            final adjustOffset = adjustScrollOffset(
              offset: offset,
              remain: remain,
              viewportDimension: position.viewportDimension,
            );
            position.localJumpTo(adjustOffset);
          } else if (videoDetailCtr.introScrollCtr?.hasClients ?? false) {
            final position = videoDetailCtr.introScrollCtr!.position;
            final adjustOffset = adjustScrollOffset(
              offset: offset,
              remain: remain,
              viewportDimension: position.viewportDimension,
            );
            position.jumpTo(adjustOffset);
          }
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      });
    }
  }

  final index = (-1).obs;
  final list = RxList<BiliDownloadEntryInfo>();

  @override
  bool nextPlay({bool manual = false}) {
    final next = index.value + 1;
    if (next < list.length) {
      playIndex(next);
      return true;
    } else {
      final playCtr = videoDetailCtr.plPlayerController;
      if (playCtr.playRepeat == PlayRepeat.listCycle) {
        if (list.length == 1) {
          if (playCtr.videoPlayerController case final ctr?) {
            ctr.seek(Duration.zero).whenComplete(ctr.play);
          }
        } else {
          playIndex(0);
        }
        return true;
      }
    }
    return false;
  }

  @override
  bool prevPlay({bool manual = false}) {
    final prev = index.value - 1;
    if (prev >= 0) {
      playIndex(prev);
      return true;
    }
    return false;
  }

  void playIndex(
    int index, {
    BiliDownloadEntryInfo? entry,
  }) {
    entry ??= list[index];
    videoDetailCtr
      ..onReset()
      ..cover.value = entry.cover
      ..aid = entry.avid
      ..bvid = entry.bvid
      ..cid.value = entry.cid
      ..args['dirPath'] = entry.entryDirPath
      ..initFileSource(entry)
      ..initPlayerIfNeeded(false);
    videoDetail
      ..value.title = entry.showTitle
      ..refresh();
    this.index.value = index;
    if (PlatformUtils.isMobile) {
      onVideoDetailChange(entry);
    }
  }

  void onVideoDetailChange(BiliDownloadEntryInfo entry) {
    videoPlayerServiceHandler?.onVideoDetailChange(entry, entry.cid, heroTag);
  }
}
