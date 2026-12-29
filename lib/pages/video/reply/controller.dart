import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show MainListReply, ReplyInfo;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/dynamic/dyn_mention/item.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:PiliPlus/pages/common/reply/fold/reply_fold_mixin.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:PiliPlus/pages/common/reply/vote/reply_vote_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/reply_reply/view.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart' show BoxConstraints, WidgetsBinding;
import 'package:easy_debounce/easy_throttle.dart';
import 'package:get/get.dart';

class VideoReplyController extends ReplyController<MainListReply>
    with
        ReplyVoteMixin,
        GetSingleTickerProviderStateMixin,
        ReplyLocateMixin,
        MainReplyLocateMixin,
        BaseReplyFoldMixin<MainListReply>,
        ReplyFoldMixin,
        CommonReloadMixin {
  VideoReplyController({
    required this.heroTag,
  });
  late final isPugv = videoCtr.videoType == .pugv;

  @override
  int get oid => isPugv ? videoCtr.epId! : videoCtr.aid;

  @override
  int get replyType => videoCtr.videoType.replyType;

  final String heroTag;
  late final videoCtr = Get.find<VideoDetailController>(tag: heroTag);

  // 是否正在进入应用内小窗
  bool isEnteringPip = false;
  bool _resourcesDisposed = false;
  int _pendingStaleRouteDeletes = 0;

  /// Pop 收起动画未结束即被新页面复用时，标记即将到达的旧路由延迟删除。
  void expectStaleRouteDelete() {
    _pendingStaleRouteDeletes++;
  }

  /// 退休小窗保活的旧评论 controller：路由 pop 时 onClose 因 isEnteringPip
  /// 跳过了清理，小窗关闭或被抢占后在此补执行资源释放。
  void disposeAfterPip() {
    isEnteringPip = false;
    _pendingStaleRouteDeletes = 0;
    if (_resourcesDisposed) return;
    _resourcesDisposed = true;
    super.onClose();
  }

  MentionItem? get mentionItem {
    if (videoCtr.isUgc) {
      try {
        return videoCtr.ugcIntroCtr.videoDetail.value.owner?.mentionItem;
      } catch (_) {
        if (kDebugMode) rethrow;
      }
    }
    return null;
  }

  @override
  dynamic get sourceId => IdUtils.av2bv(videoCtr.aid);

  @override
  void onAnimRootReply(ReplyInfo rootReply) {
    if (args[secondRpIdKey] case final int secondRpId) {
      clearTargetRootRpId();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => replyReply(rootReply, secondRpId),
      );
    } else {
      super.onAnimRootReply(rootReply);
    }
  }

  void replyReply(ReplyInfo replyItem, int? id) {
    EasyThrottle.throttle('replyReply', const Duration(milliseconds: 500), () {
      videoCtr.childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => VideoReplyReplyPanel(
          id: id,
          oid: replyItem.oid.toInt(),
          rpid: replyItem.id.toInt(),
          firstFloor: replyItem.replyControl.isNote ? null : replyItem,
          replyType: videoCtr.videoType.replyType,
          isVideoDetail: true,
          isNested: videoCtr.nestedKey.currentContext != null,
          heroTag: heroTag,
          upMid: upMid,
        ),
      );
    });
  }

  @override
  Future<LoadingState<MainListReply>> customGetData() => ReplyGrpc.mainList(
    oid: oid,
    rpid: rootRpId,
    type: replyType,
    mode: mode,
    offset: nextOffset,
  );

  @override
  void onClose() {
    if (kDebugMode) {
      print(
        '[PiliNara] VideoReplyController onClose called, isEnteringPip: $isEnteringPip',
      );
    }
    if (_pendingStaleRouteDeletes > 0) {
      _pendingStaleRouteDeletes--;
      $reopenLifeCycle();
      return;
    }
    if (isEnteringPip || _resourcesDisposed) {
      return;
    }
    _resourcesDisposed = true;
    super.onClose();
  }
}
