import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryBox extends Fake implements Box<dynamic> {
  final _data = <dynamic, dynamic>{};

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _data[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    _data[key] = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GStorage.setting = _MemoryBox();
  });

  setUp(() {
    Get.testMode = true;
  });

  tearDown(Get.reset);

  group('Pref.parseBanWordItems', () {
    test('空串、纯空白及纯竖线返回空列表', () {
      expect(Pref.parseBanWordItems(''), isEmpty);
      expect(Pref.parseBanWordItems('   '), isEmpty);
      expect(Pref.parseBanWordItems('|'), isEmpty);
      expect(Pref.parseBanWordItems('|||'), isEmpty);
      expect(Pref.parseBanWordItems(' | | '), isEmpty);
    });

    test('清洗旧格式单行中的悬空竖线', () {
      expect(Pref.parseBanWordItems('广告|'), ['广告']);
      expect(Pref.parseBanWordItems('|广告'), ['广告']);
      expect(Pref.parseBanWordItems('||广告||'), ['广告']);
      expect(Pref.parseBanWordItems(' 广告 | '), ['广告']);
      expect(Pref.parseBanWordItems('广告|推广'), ['广告', '推广']);
      expect(Pref.parseBanWordItems('广告|推广|'), ['广告', '推广']);
      expect(Pref.parseBanWordItems('|广告||推广|'), ['广告', '推广']);
    });

    test('保留转义竖线并正确处理偶数反斜杠后的悬空竖线', () {
      expect(Pref.parseBanWordItems(r'\|'), [r'\|']);
      expect(Pref.parseBanWordItems(r'foo\|'), [r'foo\|']);
      expect(Pref.parseBanWordItems(r'foo\||'), [r'foo\|']);
      expect(Pref.parseBanWordItems(r'foo\|bar'), [r'foo\|bar']);
      expect(Pref.parseBanWordItems(r'\\|'), [r'\\']);
    });

    test('含正则元字符的多段竖线表达式作为单条正则保留', () {
      expect(Pref.parseBanWordItems('(foo|bar)'), ['(foo|bar)']);
      expect(Pref.parseBanWordItems('[|]'), ['[|]']);
      expect(Pref.parseBanWordItems(r'a\|b|c'), [r'a\|b|c']);
      expect(Pref.parseBanWordItems('[^|]+'), ['[^|]+']);
      expect(Pref.parseBanWordItems('(foo|bar)|'), ['(foo|bar)|']);
    });

    test('多行格式按行拆分并过滤空白行', () {
      expect(
        Pref.parseBanWordItems('抽奖\n  \n广告|\n推广'),
        ['抽奖', '广告|', '推广'],
      );
    });
  });

  group('Pref.encodeBanWordItems', () {
    test('无需区分格式的单项不改变原始内容', () {
      for (final item in ['广告', r'foo\|bar', '(foo|bar)', '[|]']) {
        expect(Pref.encodeBanWordItems([item]), item);
      }
    });

    test('新格式单项保留正则中的空格和分支，空列表清空存储', () {
      final stored = Pref.encodeBanWordItems(['a | b']);
      expect(Pref.parseBanWordItems(stored), ['a | b']);
      final rules = Pref.compileBanWord(stored);
      expect(rules.hasMatch('ab'), isFalse);
      expect(rules.hasMatch('a b'), isTrue);
      expect(Pref.encodeBanWordItems([]), isEmpty);
    });

    test('新格式单项保留未修正的悬空竖线，旧格式仍清洗', () {
      final stored = Pref.encodeBanWordItems(['广告|']);
      expect(Pref.parseBanWordItems(stored), ['广告|']);
      expect(Pref.compileBanWord(stored), isEmpty);
      expect(Pref.parseBanWordItems('广告|'), ['广告']);
    });
  });

  group('Pref.validateBanWordPattern / compileBanWord', () {
    test('区分合法正则、语法非法正则与可匹配空串的正则', () {
      for (final valid in [
        '广告',
        '抽奖|转发',
        r'^【推广】',
        r'\|',
        '[|]',
        'a+',
        r'(.)\1{9,}',
      ]) {
        expect(
          Pref.validateBanWordPattern(valid),
          isNull,
          reason: 'pattern "$valid" should be valid',
        );
        expect(Pref.isBanWordPatternValid(valid), isTrue);
      }

      for (final syntaxErr in ['[', '(unclosed', r'\']) {
        expect(
          Pref.validateBanWordPattern(syntaxErr),
          Pref.invalidBanWordRegexMsg,
          reason: 'pattern "$syntaxErr" should fail syntax check',
        );
        expect(Pref.isBanWordPatternValid(syntaxErr), isFalse);
      }

      for (final matchesEmpty in [
        '广告|',
        '|广告',
        '|',
        'a||b',
        '.*',
        '^',
        r'$',
        r'^$',
        '(?!关键词)',
        '()',
        'a*',
        'a?',
        '(foo|bar)|',
      ]) {
        expect(
          Pref.validateBanWordPattern(matchesEmpty),
          Pref.matchAllBanWordRegexMsg,
          reason: 'pattern "$matchesEmpty" matches the empty string',
        );
        expect(Pref.isBanWordPatternValid(matchesEmpty), isFalse);
      }
    });

    test('compileBanWord 跳过语法非法项与空串匹配项，保留同列表其他正常规则', () {
      final rules = Pref.compileBanWord('抽奖\n广告|\n[\n.*\n带货');
      expect(rules.map((e) => e.pattern).toList(), ['抽奖', '带货']);
      expect(rules.hasMatch('日常动态'), isFalse);
      expect(rules.hasMatch('参与抽奖赢好礼'), isTrue);
      expect(rules.hasMatch('好物带货'), isTrue);
    });

    test('compileBanWord 正确兼容旧格式悬空竖线与转义竖线', () {
      final dangling = Pref.compileBanWord('广告|');
      expect(dangling.map((e) => e.pattern).toList(), ['广告']);
      expect(dangling.hasMatch('普通动态'), isFalse);
      expect(dangling.hasMatch('这是一个广告'), isTrue);

      expect(Pref.compileBanWord('|'), isEmpty);

      final escaped = Pref.compileBanWord(r'\|');
      expect(escaped.map((e) => e.pattern).toList(), [r'\|']);
      expect(escaped.hasMatch('普通文本'), isFalse);
      expect(escaped.hasMatch('a|b'), isTrue);
    });
  });

  group('ListEditorDialog 正则校验与历史项标红', () {
    List<RegExp>? compiled;

    Future<void> pumpDialog(
      WidgetTester tester,
      String stored,
    ) async {
      compiled = null;
      await GStorage.setting.put(SettingBoxKey.banWordForDyn, stored);
      final model = getListBanWordModel(
        title: '动态关键词过滤',
        key: SettingBoxKey.banWordForDyn,
        onChanged: (rules) => compiled = rules,
      ) as NormalModel;
      await tester.pumpWidget(
        GetMaterialApp(
          navigatorObservers: [FlutterSmartDialog.observer],
          builder: FlutterSmartDialog.init(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => model.onTap!(context, () {}),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
    }

    Future<void> saveDialog(WidgetTester tester) async {
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      await tester.pump(SmartDialog.config.toast.displayTime);
      await tester.pumpAndSettle();
    }

    testWidgets('打开历史列表时区分语法错误与空串匹配，拦截新增空串匹配项', (
      tester,
    ) async {
      await pumpDialog(tester, '广告|\n[bad\n正常词');

      expect(find.text(Pref.matchAllBanWordRegexMsg), findsOneWidget);
      expect(find.text(Pref.invalidBanWordRegexMsg), findsOneWidget);

      // 新增的空串匹配规则应被拦在顶部输入框
      final addField = find.byType(TextField).first;
      await tester.enterText(addField, '.*');
      await tester.tap(find.byTooltip('添加'));
      await tester.pumpAndSettle();

      expect(find.text(Pref.matchAllBanWordRegexMsg), findsNWidgets(2));

      // 清空顶部输入框后仍可直接保存（不阻止已有历史项保存）
      await tester.enterText(addField, '');
      await saveDialog(tester);

      expect(Pref.parseBanWordItems(Pref.banWordForDyn), [
        '广告|',
        '[bad',
        '正常词',
      ]);
      expect(compiled?.single.pattern, '正常词');
    });

    testWidgets('删除其他关键词并保存后，剩余的历史错误项仍标红且停用', (tester) async {
      await pumpDialog(tester, '广告|\n推广');
      await tester.tap(find.byTooltip('删除').last);
      await tester.pumpAndSettle();
      expect(find.text(Pref.matchAllBanWordRegexMsg), findsOneWidget);

      await saveDialog(tester);
      expect(compiled, isEmpty);
      expect(Pref.parseBanWordItems(Pref.banWordForDyn), ['广告|']);
      expect(Pref.compileBanWord(Pref.banWordForDyn), isEmpty);

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text(Pref.matchAllBanWordRegexMsg), findsOneWidget);
    });

    testWidgets('修正坏项后错误提示消失且可正常保存', (tester) async {
      await pumpDialog(tester, '广告|\n');

      expect(find.text(Pref.matchAllBanWordRegexMsg), findsOneWidget);

      // 列表中第一项的 TextField（下标 0 是顶部新增框）
      final itemField = find.byType(TextField).at(1);
      await tester.enterText(itemField, '广告');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text(Pref.matchAllBanWordRegexMsg), findsNothing);

      await saveDialog(tester);
      expect(Pref.parseBanWordItems(Pref.banWordForDyn), ['广告']);
      expect(compiled?.single.pattern, '广告');
    });
  });
}
