import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/hot/controller.dart';
import 'package:PiliPlus/pages/hot/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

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

HotVideoItemModel _hotItem(int aid, {String tname = '单机游戏'}) =>
    HotVideoItemModel.fromJson({
      'aid': aid,
      'cid': aid * 10,
      'bvid': 'BV$aid',
      'title': 'video-$aid',
      'tname': tname,
      'pic': '',
      'pubdate': 1700000000,
      'duration': 120,
      'owner': {'mid': aid, 'name': 'up-$aid', 'face': ''},
      'stat': {'view': 1000, 'like': 100, 'danmaku': 10},
    });

class _TestHotController extends HotController {
  _TestHotController({
    required this.handler,
    super.delay,
    super.now,
    super.isFilterActive,
  });

  final Future<LoadingState<HotVideoListData>> Function(int pn) handler;
  final List<int> requestedPages = <int>[];

  @override
  Future<LoadingState<HotVideoListData>> customGetData() {
    requestedPages.add(page);
    return handler(page);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = _MemoryBox();
    GStorage.localCache = _MemoryBox();
    GStorage.video = _MemoryBox();
    await GStorage.setting.put(SettingBoxKey.showHotRcmd, false);
  });

  setUp(() {
    Get.testMode = true;
  });

  tearDown(Get.reset);

  test('截图2场景：第1页剩2条、第2页过滤空(立即发)、第3页补齐(等1.2s)', () async {
    var clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        clock = clock.add(const Duration(milliseconds: 50));
        return switch (pn) {
          1 => Success(
            HotVideoListData(
              list: [_hotItem(1), _hotItem(2)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          2 => const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          ),
          3 => Success(
            HotVideoListData(
              list: [_hotItem(3), _hotItem(4), _hotItem(5), _hotItem(6)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          _ => const Success(
            HotVideoListData(list: [], noMore: true, rawCount: 0),
          ),
        };
      },
    );

    await controller.onRefresh();
    expect(controller.requestedPages, [1]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [1, 2]);
    expect(controller.isEnd, isFalse);
    expect(controller.hitAutoLoadCap, isFalse);
    expect(delays, isEmpty);

    // 紧接渲染最后一条触发首次 onLoadMore：pn=2 应立即发出，空页后 pn=3 等满 1200ms
    await controller.onLoadMore();
    expect(controller.requestedPages, [1, 2, 3]);
    expect(delays, [const Duration(milliseconds: 1200)]);
    expect(
      controller.loadingState.value.data?.map((e) => e.aid),
      [1, 2, 3, 4, 5, 6],
    );
    expect(controller.isEnd, isFalse);
    expect(controller.hitAutoLoadCap, isTrue);
    expect(controller.page, 4);
  });

  test('连续空页在3页预算耗尽后暂停自动续拉，手动继续加载重置预算', () async {
    var clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        if (pn <= 3) {
          return const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          );
        }
        return Success(
          HotVideoListData(
            list: [_hotItem(pn)],
            noMore: false,
            rawCount: 20,
          ),
        );
      },
    );

    await controller.onRefresh();
    // pn=1 立即, pn=2 立即, pn=3 等 1200ms，随后触发 3 页上限停止
    expect(controller.requestedPages, [1, 2, 3]);
    expect(delays, [const Duration(milliseconds: 1200)]);
    expect(controller.loadingState.value.data, isEmpty);
    expect(controller.hasFilteredOut, isTrue);
    expect(controller.isEnd, isFalse);
    expect(controller.hitAutoLoadCap, isTrue);

    // 达到上限后自动 onLoadMore 应被忽略
    await controller.onLoadMore();
    expect(controller.requestedPages, [1, 2, 3]);

    // 立即手动点击「继续加载」：先补足 1200ms 冷却防连点，再从 pn=4 恢复
    await controller.onManualLoadMore();
    expect(controller.requestedPages, [1, 2, 3, 4]);
    expect(delays, [
      const Duration(milliseconds: 1200),
      const Duration(milliseconds: 1200),
    ]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [4]);
    expect(controller.hitAutoLoadCap, isFalse);
  });

  test('稀疏结果(共3条)达3页预算后停止自动加载，用户滚动后重置预算', () async {
    var clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        return switch (pn) {
          1 => Success(
            HotVideoListData(
              list: [_hotItem(1), _hotItem(2)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          2 => const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          ),
          3 => Success(
            HotVideoListData(
              list: [_hotItem(3)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          4 => Success(
            HotVideoListData(
              list: [_hotItem(4)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          _ => const Success(
            HotVideoListData(list: [], noMore: true, rawCount: 0),
          ),
        };
      },
    );

    await controller.onRefresh();
    await controller.onLoadMore();
    expect(controller.requestedPages, [1, 2, 3]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [1, 2, 3]);
    expect(controller.hitAutoLoadCap, isTrue);

    // 预算已耗尽，再次自动 onLoadMore 不发请求
    await controller.onLoadMore();
    expect(controller.requestedPages, [1, 2, 3]);

    // 模拟过了 2 秒后用户真实滚动靠近底部，应重置预算并无缝拉取 pn=4（无需冷却等待）
    clock = clock.add(const Duration(seconds: 2));
    controller.onUserScroll(nearBottom: true);
    await Future<void>.delayed(Duration.zero);
    expect(controller.requestedPages, [1, 2, 3, 4]);
    expect(delays, [const Duration(milliseconds: 1200)]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [1, 2, 3, 4]);
  });

  test('服务端真实 noMore=true 时不再补拉并正确区分过滤空与原始空', () async {
    final filteredEmpty = _TestHotController(
      isFilterActive: () => true,
      handler: (_) async => const Success(
        HotVideoListData(list: [], noMore: true, rawCount: 20),
      ),
    );
    await filteredEmpty.onRefresh();
    expect(filteredEmpty.requestedPages, [1]);
    expect(filteredEmpty.isEnd, isTrue);
    expect(filteredEmpty.hasFilteredOut, isTrue);
    expect(filteredEmpty.hitAutoLoadCap, isFalse);

    final rawEmpty = _TestHotController(
      isFilterActive: () => true,
      handler: (_) async => const Success(
        HotVideoListData(list: [], noMore: true, rawCount: 0),
      ),
    );
    await rawEmpty.onRefresh();
    expect(rawEmpty.requestedPages, [1]);
    expect(rawEmpty.isEnd, isTrue);
    expect(rawEmpty.hasFilteredOut, isFalse);
  });

  test('在加载更多冷却等待期间下拉刷新会作废旧请求并从第1页重启', () async {
    final clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delayCompleter = Completer<void>();
    var refreshRound = 0;

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (_) => delayCompleter.future,
      handler: (pn) async {
        if (pn == 1) {
          refreshRound++;
          return Success(
            HotVideoListData(
              list: [_hotItem(refreshRound * 100 + 1)],
              noMore: false,
              rawCount: 20,
            ),
          );
        }
        return const Success(
          HotVideoListData(list: [], noMore: false, rawCount: 20),
        );
      },
    );

    await controller.onRefresh();
    expect(controller.loadingState.value.data?.map((e) => e.aid), [101]);

    // 触发 onLoadMore：pn=2 立即返回空，进入 pn=3 的冷却等待
    final loadMoreFuture = controller.onLoadMore();
    await Future<void>.delayed(Duration.zero);
    expect(controller.requestedPages, [1, 2]);
    expect(controller.isLoadingMore.value, isTrue);

    // 冷却尚未结束时用户下拉刷新
    await controller.onRefresh();
    delayCompleter.complete();
    await loadMoreFuture;

    expect(controller.requestedPages, [1, 2, 1]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [201]);
    expect(controller.page, 2);
    expect(controller.isLoading, isFalse);
    expect(controller.isLoadingMore.value, isFalse);
  });

  test('未开启过滤时不施加延时与3页预算上限', () async {
    final delays = <Duration>[];
    final controller = _TestHotController(
      isFilterActive: () => false,
      delay: (d) async => delays.add(d),
      handler: (pn) async => Success(
        HotVideoListData(
          list: [_hotItem(pn)],
          noMore: false,
          rawCount: 1,
        ),
      ),
    );

    await controller.onRefresh();
    await controller.onLoadMore();
    await controller.onLoadMore();
    await controller.onLoadMore();

    expect(controller.requestedPages, [1, 2, 3, 4]);
    expect(delays, isEmpty);
    expect(controller.hitAutoLoadCap, isFalse);
  });

  test('removeItem 按对象移除并标记 hasFilteredOut', () async {
    final item1 = _hotItem(1);
    final item2 = _hotItem(2);
    final controller = _TestHotController(
      isFilterActive: () => true,
      handler: (_) async => Success(
        HotVideoListData(
          list: [item1, item2],
          noMore: false,
          rawCount: 2,
        ),
      ),
    );

    await controller.onRefresh();
    expect(controller.hasFilteredOut, isFalse);

    controller.removeItem(item1);
    expect(controller.hasFilteredOut, isTrue);
    expect(controller.loadingState.value.data, [item2]);
  });

  test('请求进行中持续收到滚动通知不会清零轮次计数或绕过1.2s冷却与3页上限', () async {
    var clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delays = <Duration>[];
    late _TestHotController controller;

    var rejectedDuringLoad = false;
    controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        // 冷却等待期间持续收到多次滚动通知，不应重置正在进行的轮次且返回 false
        rejectedDuringLoad |= !controller.onUserScroll(nearBottom: true);
        rejectedDuringLoad |= !controller.onUserScroll(nearBottom: true);
        clock = clock.add(d);
      },
      handler: (pn) async {
        // 请求在途期间持续收到滚动通知，也不应重置轮次且返回 false
        rejectedDuringLoad |= !controller.onUserScroll(nearBottom: true);
        clock = clock.add(const Duration(milliseconds: 50));
        return switch (pn) {
          1 => Success(
            HotVideoListData(
              list: [_hotItem(1), _hotItem(2)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          2 => const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          ),
          3 => const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          ),
          _ => Success(
            HotVideoListData(
              list: [_hotItem(pn)],
              noMore: false,
              rawCount: 20,
            ),
          ),
        };
      },
    );

    await controller.onRefresh();
    await controller.onLoadMore();

    expect(rejectedDuringLoad, isTrue);
    expect(controller.requestedPages, [1, 2, 3]);
    expect(delays, [const Duration(milliseconds: 1200)]);
    expect(controller.hitAutoLoadCap, isTrue);
    expect(controller.isLoading, isFalse);

    // 加载完成后用户继续拖动触发 onUserScroll，应返回 true 并接受重置
    clock = clock.add(const Duration(seconds: 2));
    expect(controller.onUserScroll(nearBottom: true), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(controller.requestedPages, [1, 2, 3, 4]);
  });

  testWidgets('HotPage挂载底部按钮后由列表构建触发加载不会在build阶段抛setState异常', (
    tester,
  ) async {
    var clock = DateTime(2026, 12, 19, 23, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        clock = clock.add(const Duration(milliseconds: 50));
        return switch (pn) {
          1 => Success(
            HotVideoListData(
              list: [_hotItem(1), _hotItem(2)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          2 => const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          ),
          3 => Success(
            HotVideoListData(
              list: [_hotItem(3)],
              noMore: false,
              rawCount: 20,
            ),
          ),
          _ => const Success(
            HotVideoListData(list: [], noMore: true, rawCount: 0),
          ),
        };
      },
    );

    Get.put<HotController>(controller);

    // Get.put 已触发 onInit -> pn=1；pumpWidget 后渲染 2 条视频 + 挂载底部 Obx 按钮并调度帧末加载
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HotPage())));
    await tester.pump();
    // 推进异步微任务与帧末回调：触发 pn=2(空) -> pn=3(1条)，全程不应抛 build 期 setState 异常
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(controller.requestedPages, [1, 2, 3]);
    expect(delays, [const Duration(milliseconds: 1200)]);
    expect(controller.loadingState.value.data?.map((e) => e.aid), [1, 2, 3]);
    expect(controller.isLoading, isFalse);
    expect(controller.isLoadingMore.value, isFalse);
    expect(controller.hitAutoLoadCap, isTrue);
    expect(find.text('继续加载'), findsOneWidget);
  });

  test('开启过滤但每页正常剩余超过5条时，连续快速翻1~6页全程0延迟且不触发上限', () async {
    var clock = DateTime(2026, 12, 26, 10, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        // 模拟每次请求仅耗时 50ms，且过滤掉 2 条仍剩 18 条正常视频
        clock = clock.add(const Duration(milliseconds: 50));
        return Success(
          HotVideoListData(
            list: List.generate(18, (i) => _hotItem(pn * 100 + i)),
            noMore: false,
            rawCount: 20,
          ),
        );
      },
    );

    await controller.onRefresh();
    for (var pn = 2; pn <= 6; pn++) {
      // 模拟用户快速下滑（每页仅间隔 200ms，远小于 1200ms），且经过 onUserScroll
      clock = clock.add(const Duration(milliseconds: 200));
      controller.onUserScroll(nearBottom: false);
      await controller.onLoadMore();
    }

    expect(controller.requestedPages, [1, 2, 3, 4, 5, 6]);
    expect(delays, isEmpty);
    expect(controller.hitAutoLoadCap, isFalse);
    expect(controller.loadingState.value.data?.length, 18 * 6);
  });

  test('正常翻页中途偶发1页过滤为空时立即跨过并清零计数，不拖慢后续翻页', () async {
    var clock = DateTime(2026, 12, 26, 10, 0, 0);
    final delays = <Duration>[];

    final controller = _TestHotController(
      isFilterActive: () => true,
      now: () => clock,
      delay: (d) async {
        delays.add(d);
        clock = clock.add(d);
      },
      handler: (pn) async {
        clock = clock.add(const Duration(milliseconds: 50));
        if (pn == 3) {
          return const Success(
            HotVideoListData(list: [], noMore: false, rawCount: 20),
          );
        }
        return Success(
          HotVideoListData(
            list: List.generate(10, (i) => _hotItem(pn * 100 + i)),
            noMore: false,
            rawCount: 20,
          ),
        );
      },
    );

    await controller.onRefresh(); // pn=1 (10条)
    clock = clock.add(const Duration(milliseconds: 200));
    await controller.onLoadMore(); // pn=2 (10条)
    clock = clock.add(const Duration(milliseconds: 200));
    await controller.onLoadMore(); // pn=3 (0条) -> 立即自动跨到 pn=4 (10条) -> 计数清零
    clock = clock.add(const Duration(milliseconds: 200));
    await controller.onLoadMore(); // pn=5 (10条) -> 仍为 0ms

    expect(controller.requestedPages, [1, 2, 3, 4, 5]);
    expect(delays, isEmpty);
    expect(controller.hitAutoLoadCap, isFalse);
    expect(controller.loadingState.value.data?.length, 40);
  });
}
