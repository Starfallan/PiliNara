import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 上游缺陷 #17（fork 修复）：楼中楼操作行上游为裸 `Row + ...leftButtons +
/// Spacer + rightButton`，左侧 cardLabels（服务端「UP主觉得很赞」等标签）
/// 不收缩，把右端 ZanButtonGrpc 点赞/点踩顶出屏幕裁切（1440px 宽的机型也犯）。
///
/// 修复（`ReplyActionBar`）：cardLabels 文本包 `Flexible` + 单行 ellipsis，
/// 右端按钮恒在可视区内；无 cardLabels 时布局与旧行为一致（正对照）。
///
/// 真实 `ReplyItemGrpc` 依赖 gRPC 模型/Hive 存储/网络头像，widget 测试不可达，
/// 故按生产结构 pump 公开的 `ReplyActionBar`：左侧按钮按生产
/// `_replyTextButton` 的紧凑样式复刻，右端用同宽的点赞按钮替身。
///
/// 阴性对照：去掉 `ReplyActionBar` 里 cardLabels 的 `Flexible`（回到裸 Text）
/// → 360dp 用例 RenderFlex overflow，本文件变红。
void main() {
  const zanKey = ValueKey('zan-stand-in');

  // 生产 _replyTextButton 同款：compact + shrinkWrap + zero padding。
  Widget actionButton(String label, {Icon? icon}) => SizedBox(
        height: 32,
        child: TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
          ),
          onPressed: () {},
          child: icon == null
              ? Text(label, style: const TextStyle(height: 1, fontSize: 12))
              : Row(
                  spacing: 3,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    Text(label, style: const TextStyle(height: 1, fontSize: 12)),
                  ],
                ),
        ),
      );

  // ZanButtonGrpc 同宽替身：点踩(min 40) + 点赞(icon+数字) ≈ 74–84px。
  Widget zanStandIn() => SizedBox(
        key: zanKey,
        height: 32,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.thumb_down_alt_outlined, size: 16),
            SizedBox(width: 8),
            Icon(Icons.thumb_up_alt_outlined, size: 16),
            SizedBox(width: 4),
            Text('1.2万', style: TextStyle(fontSize: 12)),
          ],
        ),
      );

  Widget host(double width, {required bool withCardLabels}) => MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 32,
              child: ReplyActionBar(
                noPad: false,
                leftButtons: [
                  actionButton('回复', icon: const Icon(Icons.reply, size: 18)),
                  actionButton('查看对话'),
                ],
                cardLabels: withCardLabels
                    ? const ['UP主觉得很赞', '历史最高赞', '热议中']
                    : const [],
                cardLabelsStyle: const TextStyle(
                  height: 1,
                  fontSize: 12,
                  color: Color(0xFF6D6D6D),
                ),
                rightButton: zanStandIn(),
              ),
            ),
          ),
        ),
      );

  Future<void> pumpAndAssert(
    WidgetTester tester,
    double width, {
    required bool withCardLabels,
  }) async {
    // 把测试表面钉到目标宽度，使全局坐标 == 屏内坐标（默认 800x600 表面会让
    // Center 居中后的全局 right 超出目标宽度，造成假阳性）。
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(width, withCardLabels: withCardLabels));
    await tester.pump();
    final scene = withCardLabels ? '含 cardLabels' : '不含 cardLabels';
    expect(tester.takeException(), isNull,
        reason: '$scene、宽 $width：不应有 RenderFlex overflow');
    final right = tester.getRect(find.byKey(zanKey)).right;
    expect(right, lessThanOrEqualTo(width),
        reason: '$scene、宽 $width：右端点赞控件 right=$right 超出屏宽 $width');
  }

  testWidgets('360dp 含 cardLabels：无溢出且右端点赞控件在屏内', (tester) async {
    await pumpAndAssert(tester, 360, withCardLabels: true);
  });

  testWidgets('411dp 含 cardLabels：无溢出且右端点赞控件在屏内', (tester) async {
    await pumpAndAssert(tester, 411, withCardLabels: true);
  });

  testWidgets('正对照：360dp 无 cardLabels 时布局与旧行为一致（右端在行尾、无溢出）',
      (tester) async {
    await pumpAndAssert(tester, 360, withCardLabels: false);
    // 正对照额外断言：右端控件被 Spacer 推到行尾（行尾还有 SizedBox(width:5)）。
    final right = tester.getRect(find.byKey(zanKey)).right;
    expect(right, greaterThan(300));
  });

  testWidgets('正对照：411dp 无 cardLabels 时布局与旧行为一致', (tester) async {
    await pumpAndAssert(tester, 411, withCardLabels: false);
  });
}
