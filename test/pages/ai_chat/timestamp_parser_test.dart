import 'package:PiliPlus/pages/ai_chat/timestamp_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

List<({String text, int seconds, int? part})> _extractTimestamps(
  String markdown, {
  int? maxPartPage,
  int? defaultPartPage,
}) {
  final tracker = maxPartPage != null
      ? PartContextTracker(
          maxPartPage: maxPartPage,
          defaultPartPage: defaultPartPage,
        )
      : null;
  final doc = md.Document(
    inlineSyntaxes: [
      TimestampSyntax(tracker: tracker),
      if (tracker != null) PartContextObserverSyntax(tracker),
    ],
  );
  final nodes = doc.parse(markdown);
  final results = <({String text, int seconds, int? part})>[];

  void walk(List<md.Node> list) {
    for (final node in list) {
      if (node is md.Element) {
        if (node.tag == 'timestamp') {
          results.add((
            text: node.textContent,
            seconds: int.parse(node.attributes['seconds']!),
            part: int.tryParse(node.attributes['part'] ?? ''),
          ));
        } else if (node.children != null) {
          walk(node.children!);
        }
      }
    }
  }

  walk(nodes);
  return results;
}

void main() {
  group('TimestampSyntax - 跨P显式格式兼容', () {
    test('支持中英文括号与多种分隔符的显式分P时间戳', () {
      const text = '''
- 标准格式 [P2 03:12] 与小时格式 [P1 01:05:20]
- 小写与全角括号 【p3 12:30】 （P4：04:15） (P5: 00:45) ［P6-09:08］
- 分离括号 [P2][03:12] 、【P3】 [07:20] 、(P4) 02:10
- 裸前缀 P2 [03:12] 、P3[04:00] 、P4 05:30 、P5：06:40 、P6-07:50
- 中文写法 [第2P 03:12] 、第 3 P [04:10] 、第4分P：05:20 、分P5 06:30 、分P 6 [07:40]
- 英文写法 [Part 2 08:15] 、Part3: 09:25 、(Part 4, 10:35)
''';
      final ts = _extractTimestamps(text, maxPartPage: 6);
      expect(
        ts.map((e) => (e.part, e.seconds)).toList(),
        equals([
          (2, 192),
          (1, 3920),
          (3, 750),
          (4, 255),
          (5, 45),
          (6, 548),
          (2, 192),
          (3, 440),
          (4, 130),
          (2, 192),
          (3, 240),
          (4, 330),
          (5, 400),
          (6, 470),
          (2, 192),
          (3, 250),
          (4, 320),
          (5, 390),
          (6, 460),
          (2, 495),
          (3, 565),
          (4, 635),
        ]),
      );
    });

    test('支持时间段省略后半段分P前缀并继承前半段分P', () {
      const text = '''
[P2 03:12] - [05:40] 讨论方案取舍
[P3 01:00 - 02:30] 演示翻车复盘
P4 10:00~12:15 听众连麦
''';
      final ts = _extractTimestamps(text, maxPartPage: 6);
      expect(
        ts.map((e) => (e.part, e.seconds)).toList(),
        equals([
          (2, 192),
          (2, 340),
          (3, 60),
          (3, 150),
          (4, 600),
          (4, 735),
        ]),
      );
    });
  });

  group('PartContextObserverSyntax - 标题与段落上下文继承', () {
    test('模型在标题写明分P而列表只写裸时间戳时自动归属正确分P', () {
      const text = '''
### P2：AI 编程助手真实体验
- [04:18] 嘉宾交代项目背景
- [13:40] 给出判断标准

### 第3分P：独立产品冷启动
- 在 02:10 提到定价策略
- [09:05] 复盘获客渠道

**Part 5** 讨论跨平台框架：见 (14:30)
''';
      final ts = _extractTimestamps(text, maxPartPage: 6);
      expect(
        ts.map((e) => (e.part, e.seconds)).toList(),
        equals([
          (2, 258),
          (2, 820),
          (3, 130),
          (3, 545),
          (5, 870),
        ]),
      );
    });

    test('无前文分P线索时回退到 defaultPartPage，且不误拒中文冒号前缀', () {
      final ts = _extractTimestamps(
        '本段重点在 [03:15]、时间：05:30 与 08:20。',
        maxPartPage: 6,
        defaultPartPage: 2,
      );
      expect(
        ts.map((e) => (e.part, e.seconds)).toList(),
        equals([(2, 195), (2, 330), (2, 500)]),
      );
    });
  });

  group('边界防护与防误判', () {
    test('不误伤 IP、URL 端口、1080P、P2P、越界分P号与非法秒数（且不死循环）', () {
      const text = '''
访问 http://192.168.1.1:8080 或 https://example.com:80 测试 1080P 与 P2P 网络。
非法时间 12:99 与 [01:60:00] 不应解析，也不得死循环。
越界分P P99 不会改写上下文，真正的有效时间在 [03:20]。
''';
      final ts = _extractTimestamps(
        text,
        maxPartPage: 6,
        defaultPartPage: 1,
      );
      expect(ts.length, 1);
      expect(ts.single.part, 1);
      expect(ts.single.seconds, 200);
    });

    test('越界显式分P时间戳不得降级为其他分P链接', () {
      const text = '''
模型幻觉输出 [P99 03:12]、[P99][04:15]、P99 05:20、第99P [06:30]、Part 0 07:40 不应生成可点击链接。
但真正的有效时间 [03:20] 仍可正常回退到默认分P。
''';
      final ts = _extractTimestamps(
        text,
        maxPartPage: 6,
        defaultPartPage: 1,
      );
      expect(ts.length, 1);
      expect(ts.single.part, 1);
      expect(ts.single.seconds, 200);
    });

    test('单P模式下不附加 part 属性', () {
      final ts = _extractTimestamps('单P要点 [03:12] 与 01:02:03');
      expect(
        ts.map((e) => (e.part, e.seconds)).toList(),
        equals([(null, 192), (null, 3723)]),
      );
    });
  });
}
