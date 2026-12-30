import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/video/reply_reply/controller.dart';
import 'package:PiliPlus/pages/video/reply_reply/tree.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

class _MemoryBox extends Fake implements Box<dynamic> {
  final Map<dynamic, dynamic> _data = <dynamic, dynamic>{};

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _data.containsKey(key) ? _data[key] : defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    _data[key] = value;
  }
}

ReplyInfo _makeReply({
  required int id,
  required int root,
  required int parent,
  required int dialog,
  required String message,
  int ctime = 1000,
  int mid = 100,
}) {
  return ReplyInfo(
    id: Int64(id),
    oid: Int64(1),
    type: Int64(1),
    mid: Int64(mid),
    root: Int64(root),
    parent: Int64(parent),
    dialog: Int64(dialog),
    ctime: Int64(ctime),
    member: Member(
      mid: Int64(mid),
      name: 'user-$mid',
      level: Int64(5),
    ),
    content: Content(message: message),
  );
}

DetailListReply _makeDetailResponse({
  required int rootId,
  required List<ReplyInfo> replies,
  int? totalCount,
  bool isEnd = true,
}) {
  return DetailListReply(
    subjectControl: SubjectControl(upMid: Int64(999)),
    root: ReplyInfo(
      id: Int64(rootId),
      oid: Int64(1),
      type: Int64(1),
      mid: Int64(10),
      count: Int64(totalCount ?? replies.length),
      replies: replies,
    ),
    cursor: CursorReply(isEnd: isEnd),
    paginationReply: FeedPaginationReply(nextOffset: ''),
  );
}

DialogListReply _makeDialogResponse({
  required List<ReplyInfo> replies,
  bool isEnd = true,
}) {
  return DialogListReply(
    subjectControl: SubjectControl(upMid: Int64(999)),
    replies: replies,
    cursor: CursorReply(isEnd: isEnd),
    paginationReply: FeedPaginationReply(nextOffset: ''),
  );
}

class _TestReplyReplyController extends VideoReplyReplyController {
  _TestReplyReplyController({
    required this.fetcher,
    super.dialog,
    super.rpid = 1000,
  }) : super(
         hasRoot: false,
         id: null,
         oid: 1,
         replyType: 1,
       );

  final Future<LoadingState> Function() fetcher;
  int fetchCount = 0;

  @override
  Future<LoadingState> customGetData() {
    fetchCount++;
    return fetcher();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GStorage.setting = _MemoryBox();
    GStorage.localCache = _MemoryBox();
    GStorage.video = _MemoryBox();
  });

  setUp(() {
    Get.testMode = true;
    ReplyGrpc.replyRegExp = [RegExp('节奏', caseSensitive: false)];
    ReplyGrpc.enableFilter = true;
    ReplyGrpc.replyUpNameRegExp = const [];
    ReplyGrpc.enableUpNameFilter = false;
    ReplyGrpc.replyBlockedMids = const {};
    ReplyGrpc.replyMinLevel = 0;
    ReplyGrpc.antiGoodsReply = false;
    ReplyGrpc.blockAtOnlyReply = false;
    ReplyGrpc.blockReplyAtCount = null;
  });

  tearDown(() {
    ReplyGrpc.replyRegExp = const [];
    ReplyGrpc.enableFilter = false;
    Get.reset();
  });

  test('平铺模式临时切换过滤保持原顺序且零额外请求', () async {
    final r1 = _makeReply(
      id: 1,
      root: 1000,
      parent: 1000,
      dialog: 1,
      message: '不要带节奏',
      ctime: 100,
    );
    final r2 = _makeReply(
      id: 2,
      root: 1000,
      parent: 1,
      dialog: 1,
      message: '正常回复',
      ctime: 200,
    );
    final r3 = _makeReply(
      id: 3,
      root: 1000,
      parent: 1000,
      dialog: 3,
      message: '这期节奏很好',
      ctime: 300,
    );

    final ctr = _TestReplyReplyController(
      fetcher: () async => Success(
        _makeDetailResponse(rootId: 1000, replies: [r1, r2, r3]),
      ),
    )..onInit();
    await Future<void>.delayed(Duration.zero);

    expect(ctr.fetchCount, 1);
    expect(ctr.blockedCount.value, 2);
    expect(ctr.showBlocked.value, isFalse);
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [2]);

    ctr.toggleShowBlocked();
    expect(ctr.fetchCount, 1);
    expect(ctr.showBlocked.value, isTrue);
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [1, 2, 3]);

    ctr.toggleShowBlocked();
    expect(ctr.fetchCount, 1);
    expect(ctr.showBlocked.value, isFalse);
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [2]);

    ctr.onClose();
  });

  test('全楼仅1条且命中过滤时可安全建树并在切换开关后正常展示与恢复', () async {
    final r1 = _makeReply(
      id: 1,
      root: 1000,
      parent: 1000,
      dialog: 1,
      message: '这期节奏真好',
      ctime: 100,
    );

    final ctr = _TestReplyReplyController(
      fetcher: () async => Success(
        _makeDetailResponse(rootId: 1000, replies: [r1]),
      ),
    )..onInit();
    await Future<void>.delayed(Duration.zero);

    expect(ctr.blockedCount.value, 1);
    expect(ctr.loadingState.value.data, isEmpty);

    ctr.buildTree();
    expect(ctr.showReplyTree, isFalse);
    expect(ctr.replyTree.value, isNull);

    ctr.toggleShowBlocked();
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [1]);

    ctr.buildTree();
    expect(ctr.showReplyTree, isTrue);
    expect(ctr.replyTree.value?.length, 1);
    expect(ctr.replyTree.value![0].reason, isNull);

    ctr.toggleShowBlocked();
    expect(ctr.showBlocked.value, isFalse);
    expect(ctr.showReplyTree, isFalse);
    expect(ctr.replyTree.value, isNull);
    expect(ctr.loadingState.value.data, isEmpty);

    ctr.onClose();
  });

  test('树状模式支持原地点击单条已屏蔽节点展开、全局切换及安全删除', () async {
    final parentBlocked = _makeReply(
      id: 1,
      root: 1000,
      parent: 1000,
      dialog: 1,
      message: '带节奏的父评',
      ctime: 100,
    );
    final childVisible = _makeReply(
      id: 2,
      root: 1000,
      parent: 1,
      dialog: 1,
      message: '正常子回复',
      ctime: 200,
    );
    final leafBlocked = _makeReply(
      id: 3,
      root: 1000,
      parent: 2,
      dialog: 1,
      message: '带节奏的叶子评',
      ctime: 300,
    );

    final ctr = _TestReplyReplyController(
      fetcher: () async => Success(
        _makeDetailResponse(
          rootId: 1000,
          replies: [parentBlocked, childVisible, leafBlocked],
        ),
      ),
    )..onInit();
    await Future<void>.delayed(Duration.zero);

    ctr.buildTree();
    final tree1 = ctr.replyTree.value!;
    expect(tree1.length, 2);
    expect(tree1[0].reply.id.toInt(), 1);
    expect(tree1[0].reason, ReasonType.blocked);
    expect(tree1[1].reply.id.toInt(), 2);

    // 原地点击展开单条被屏蔽父评，叶子仍保持隐藏
    ctr.revealBlockedTreeNode(0);
    expect(ctr.replyTree.value![0].reason, isNull);
    expect(ctr.replyTree.value!.length, 2);

    // 全局切换显示后，叶子也正常进入树中且全部无 reason
    ctr.toggleShowBlocked();
    final treeAll = ctr.replyTree.value!;
    expect(treeAll.length, 3);
    expect(treeAll.map((n) => n.reply.id.toInt()), [1, 2, 3]);
    expect(treeAll.every((n) => n.reason == null), isTrue);

    // 恢复过滤后再原地展开并删除该节点，不应越界且 blockedCount 同步扣减
    ctr.toggleShowBlocked();
    expect(ctr.replyTree.value!.length, 2);
    expect(ctr.replyTree.value![0].reason, ReasonType.blocked);
    ctr
      ..revealBlockedTreeNode(0)
      ..onRemoveByTreeNode(0, parentBlocked);
    expect(ctr.replyTree.value![0].reason, ReasonType.deleted);
    expect(ctr.blockedCount.value, 1);

    ctr.onClose();
  });

  test('对话列表支持统计并临时切换被屏蔽评论', () async {
    final r1 = _makeReply(
      id: 10,
      root: 1000,
      parent: 1000,
      dialog: 10,
      message: '对话里的节奏',
      ctime: 100,
    );
    final r2 = _makeReply(
      id: 11,
      root: 1000,
      parent: 10,
      dialog: 10,
      message: '正常对话',
      ctime: 200,
    );

    final ctr = _TestReplyReplyController(
      dialog: 10,
      fetcher: () async => Success(_makeDialogResponse(replies: [r1, r2])),
    )..onInit();
    await Future<void>.delayed(Duration.zero);

    expect(ctr.blockedCount.value, 1);
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [11]);

    ctr.toggleShowBlocked();
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [10, 11]);

    ctr.onClose();
  });

  test('无命中过滤时 blockedCount 为 0', () async {
    final r1 = _makeReply(
      id: 1,
      root: 1000,
      parent: 1000,
      dialog: 1,
      message: '一切正常',
      ctime: 100,
    );

    final ctr = _TestReplyReplyController(
      fetcher: () async => Success(
        _makeDetailResponse(rootId: 1000, replies: [r1]),
      ),
    )..onInit();
    await Future<void>.delayed(Duration.zero);

    expect(ctr.blockedCount.value, 0);
    expect(ctr.loadingState.value.data?.map((e) => e.id.toInt()), [1]);

    ctr.onClose();
  });
}
