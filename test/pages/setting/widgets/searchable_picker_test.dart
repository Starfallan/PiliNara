import 'package:PiliPlus/pages/setting/widgets/searchable_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('filterSearchablePickerItems', () {
    const items = <SearchablePickerItem<String>>[
      SearchablePickerItem(value: 'openai/gpt-5.4', label: 'openai/gpt-5.4'),
      SearchablePickerItem(
        value: 'openai/gpt-5.4-mini',
        label: 'openai/gpt-5.4-mini',
      ),
      SearchablePickerItem(
        value: 'anthropic/claude-sonnet-4.5',
        label: 'anthropic/claude-sonnet-4.5',
      ),
      SearchablePickerItem(
        value: 'custom_key_1',
        label: 'Noto Sans SC',
        searchText: 'Noto Sans SC 思源黑体',
      ),
    ];

    test('空查询或纯空白直接返回原列表引用', () {
      expect(
        identical(filterSearchablePickerItems(items, ''), items),
        isTrue,
      );
      expect(
        identical(filterSearchablePickerItems(items, '   \t '), items),
        isTrue,
      );
    });

    test('大小写不敏感、支持空格分词与自定义 searchText', () {
      final lower = [
        for (final item in items)
          (item.searchText ?? item.label).toLowerCase(),
      ];
      expect(
        filterSearchablePickerItems(
          items,
          'CLAUDE 4',
          lowercasedSearchTexts: lower,
        ).map((e) => e.value),
        equals(['anthropic/claude-sonnet-4.5']),
      );
      expect(
        filterSearchablePickerItems(
          items,
          '思源 noto',
          lowercasedSearchTexts: lower,
        ).map((e) => e.value),
        equals(['custom_key_1']),
      );
      expect(
        filterSearchablePickerItems(
          items,
          'gemini 3',
          lowercasedSearchTexts: lower,
        ),
        isEmpty,
      );
    });
  });

  group('showSearchablePicker', () {
    Widget buildHost({
      required String title,
      required List<SearchablePickerItem<String>> items,
      required String? selectedValue,
      required bool useDialog,
      required ValueChanged<String?> onResult,
      TextStyle? Function(SearchablePickerItem<String>, TextStyle)?
          itemTextStyleBuilder,
      Widget? Function(BuildContext, SearchablePickerItem<String>)?
          itemTrailingBuilder,
      String? Function(String)? customValueParser,
      String Function(String)? customValueLabelBuilder,
      MediaQueryData? mediaQueryOverride,
    }) {
      Widget app = MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                final res = await showSearchablePicker<String>(
                  context: context,
                  title: title,
                  items: items,
                  selectedValue: selectedValue,
                  itemTextStyleBuilder: itemTextStyleBuilder,
                  itemTrailingBuilder: itemTrailingBuilder,
                  customValueParser: customValueParser,
                  customValueLabelBuilder: customValueLabelBuilder,
                  useDialogOverride: useDialog,
                );
                onResult(res);
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      if (mediaQueryOverride != null) {
        app = MediaQuery(data: mediaQueryOverride, child: app);
      }
      return app;
    }

    testWidgets('大列表（2000 项）仅挂载视口附近条目且直接定位到已选项', (tester) async {
      final items = List<SearchablePickerItem<String>>.generate(
        2000,
        (i) {
          final name = 'provider/model-${i.toString().padLeft(4, '0')}';
          return SearchablePickerItem(value: name, label: name);
        },
      );
      String? picked;

      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: 'provider/model-1200',
          useDialog: true,
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 仅渲染当前视口附近，远端首尾条目未挂载
      expect(find.text('provider/model-1200'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('provider/model-0000'), findsNothing);
      expect(find.text('provider/model-1999'), findsNothing);
      expect(find.text('共 2000 项'), findsOneWidget);

      await tester.tap(find.text('provider/model-1200'));
      await tester.pumpAndSettle();
      expect(picked, 'provider/model-1200');
    });

    testWidgets('选中尾部项时首帧滚动偏移已钳位，不超界回弹', (tester) async {
      final items = List<SearchablePickerItem<String>>.generate(
        2000,
        (i) {
          final name = 'model-${i.toString().padLeft(4, '0')}';
          return SearchablePickerItem(value: name, label: name);
        },
      );

      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: 'model-1999',
          useDialog: true,
          onResult: (_) {},
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump();

      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      final position = scrollable.position;
      expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
      expect(position.pixels, greaterThan(0));
      expect(find.text('model-1999'), findsOneWidget);
    });

    testWidgets('搜索过滤、精确匹配隐藏自定义入口、大小写不敏感回车优先选中精确项', (tester) async {
      const items = <SearchablePickerItem<String>>[
        SearchablePickerItem(
          value: 'openai/gpt-5.4-mini',
          label: 'openai/gpt-5.4-mini',
        ),
        SearchablePickerItem(
          value: 'openai/gpt-5.4',
          label: 'openai/gpt-5.4',
        ),
        SearchablePickerItem(
          value: 'anthropic/claude-sonnet-4.5',
          label: 'anthropic/claude-sonnet-4.5',
        ),
      ];
      String? picked;

      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: null,
          useDialog: true,
          customValueParser: (q) => q,
          customValueLabelBuilder: (q) => '使用自定义模型：$q',
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'gpt-5.4');
      await tester.pump();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('使用自定义模型：gpt-5.4'), findsOneWidget);

      // 大小写完全同名时隐藏自定义入口
      await tester.enterText(find.byType(TextField), 'openai/gpt-5.4');
      await tester.pump();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('使用自定义模型：openai/gpt-5.4'), findsNothing);

      // 大写输入依然优先精确命中 openai/gpt-5.4 而非首项 mini
      await tester.enterText(find.byType(TextField), 'OPENAI/GPT-5.4');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(picked, 'openai/gpt-5.4');
    });

    testWidgets('无 customValueParser 时（字体场景）回车依然优先命中精确名称', (tester) async {
      const items = <SearchablePickerItem<String>>[
        SearchablePickerItem(value: 'Consolas Light', label: 'Consolas Light'),
        SearchablePickerItem(value: 'Consolas', label: 'Consolas'),
      ];
      String? picked;

      await tester.pumpWidget(
        buildHost(
          title: '选择字体',
          items: items,
          selectedValue: null,
          useDialog: true,
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'consolas');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(picked, 'Consolas');
    });

    testWidgets('无匹配时按 customValueParser 控制是否允许直接返回自定义值', (tester) async {
      const items = <SearchablePickerItem<String>>[
        SearchablePickerItem(value: 'openai/gpt-5.4', label: 'openai/gpt-5.4'),
      ];
      String? picked;

      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: null,
          useDialog: true,
          customValueParser: (q) => q,
          customValueLabelBuilder: (q) => '使用自定义模型：$q',
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'my-private-model');
      await tester.pump();
      expect(find.text('未找到匹配项'), findsOneWidget);
      expect(find.text('使用自定义模型：my-private-model'), findsOneWidget);

      await tester.tap(find.text('使用自定义模型：my-private-model'));
      await tester.pumpAndSettle();
      expect(picked, 'my-private-model');
    });

    testWidgets('支持自定义文本样式与行尾操作（字体选择器场景）', (tester) async {
      const items = <SearchablePickerItem<String>>[
        SearchablePickerItem(value: 'custom_font_key', label: 'MyCustomFont'),
        SearchablePickerItem(value: '', label: '系统默认'),
        SearchablePickerItem(value: 'Consolas', label: 'Consolas'),
      ];
      String? picked;
      String? removed;

      await tester.pumpWidget(
        buildHost(
          title: '选择字体',
          items: items,
          selectedValue: '',
          useDialog: true,
          itemTextStyleBuilder: (item, baseStyle) => item.value.isEmpty
              ? baseStyle
              : baseStyle.copyWith(fontFamily: item.value),
          itemTrailingBuilder: (pickerContext, item) {
            if (item.value != 'custom_font_key') return null;
            return IconButton(
              tooltip: '移除',
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                Navigator.pop(pickerContext);
                removed = item.value;
              },
            );
          },
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 空串 sentinel（系统默认）正常高亮选中，自定义字体应用 fontFamily
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      final customFontText = tester.widget<Text>(find.text('MyCustomFont'));
      expect(customFontText.style?.fontFamily, 'custom_font_key');

      // 不允许自定义值时，无匹配搜索不展示自定义入口且回车不关闭弹窗
      await tester.enterText(find.byType(TextField), 'NoSuchFont');
      await tester.pump();
      expect(find.byIcon(Icons.add_circle_outline_rounded), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      // 清空后点击行尾移除按钮：关闭弹窗且不触发选中
      await tester.tap(find.byTooltip('清空'));
      await tester.pump();
      await tester.tap(find.byTooltip('移除'));
      await tester.pumpAndSettle();
      expect(removed, 'custom_font_key');
      expect(picked, isNull);
    });

    testWidgets('移动端 BottomSheet 模式正常展示且不自动聚焦搜索框', (tester) async {
      final items = List<SearchablePickerItem<String>>.generate(
        500,
        (i) => SearchablePickerItem(value: 'item-$i', label: 'item-$i'),
      );
      String? picked;

      await tester.pumpWidget(
        buildHost(
          title: '选择项',
          items: items,
          selectedValue: 'item-1',
          useDialog: false,
          onResult: (v) => picked = v,
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.autofocus, isFalse);
      expect(find.text('item-499'), findsNothing);

      await tester.tap(find.text('item-2'));
      await tester.pumpAndSettle();
      expect(picked, 'item-2');
    });

    testWidgets('低矮横屏加键盘与大字号窄屏场景均不发生布局溢出', (tester) async {
      final items = List<SearchablePickerItem<String>>.generate(
        50,
        (i) => SearchablePickerItem(value: 'item-$i', label: 'item-$i'),
      );

      // 场景 1：横屏小窗口 Dialog + 240dp 键盘
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: 'item-1',
          useDialog: true,
          customValueParser: (q) => q,
          onResult: (_) {},
          mediaQueryOverride: const MediaQueryData(
            size: Size(640, 360),
            padding: EdgeInsets.only(top: 24),
            viewInsets: EdgeInsets.only(bottom: 240),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();

      // 场景 2：窄屏 320dp + 2x 大字号 Dialog
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        buildHost(
          title: '这是一个很长的选择器标题文案',
          items: items,
          selectedValue: 'item-1',
          useDialog: true,
          onResult: (_) {},
          mediaQueryOverride: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2.0),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();

      // 场景 3：低矮移动端 BottomSheet + 220dp 键盘
      tester.view.physicalSize = const Size(360, 360);
      await tester.pumpWidget(
        buildHost(
          title: '选择模型',
          items: items,
          selectedValue: 'item-1',
          useDialog: false,
          customValueParser: (q) => q,
          onResult: (_) {},
          mediaQueryOverride: const MediaQueryData(
            size: Size(360, 360),
            padding: EdgeInsets.only(top: 24),
            viewInsets: EdgeInsets.only(bottom: 220),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
