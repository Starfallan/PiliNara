import 'dart:math' as math;

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

/// 可搜索虚拟化选择器的单条选项。
class SearchablePickerItem<T> {
  const SearchablePickerItem({
    required this.value,
    required this.label,
    this.searchText,
  });

  /// 选中后返回的值
  final T value;

  /// 主展示文案
  final String label;

  /// 可选附加检索文案；为空时按 [label] 匹配
  final String? searchText;
}

/// 按空格分词对选项列表做大小写不敏感匹配；空查询直接返回原列表引用。
List<SearchablePickerItem<T>> filterSearchablePickerItems<T>(
  List<SearchablePickerItem<T>> items,
  String rawQuery, {
  List<String>? lowercasedSearchTexts,
}) {
  final trimmed = rawQuery.trim().toLowerCase();
  if (trimmed.isEmpty) return items;

  final tokens = trimmed.split(RegExp(r'\s+'));
  final result = <SearchablePickerItem<T>>[];
  for (var i = 0; i < items.length; i++) {
    final candidate = lowercasedSearchTexts != null
        ? lowercasedSearchTexts[i]
        : (items[i].searchText ?? items[i].label).toLowerCase();
    var matched = true;
    for (final token in tokens) {
      if (!candidate.contains(token)) {
        matched = false;
        break;
      }
    }
    if (matched) {
      result.add(items[i]);
    }
  }
  return result;
}

/// 弹出通用的可搜索、虚拟化渲染选择器：
/// - 桌面端或宽屏（>= 600dp）：居中 Dialog，自动聚焦搜索框并显示滚动条
/// - 移动端窄屏：底部 ModalBottomSheet，避让软键盘且不主动弹起输入法
Future<T?> showSearchablePicker<T>({
  required BuildContext context,
  required String title,
  required List<SearchablePickerItem<T>> items,
  T? selectedValue,
  String searchHint = '搜索（支持空格分词）',
  String emptyText = '未找到匹配项',
  double itemExtent = 40.0,
  TextStyle? Function(SearchablePickerItem<T> item, TextStyle baseStyle)?
      itemTextStyleBuilder,
  Widget? Function(BuildContext context, SearchablePickerItem<T> item)?
      itemTrailingBuilder,
  T? Function(String trimmedQuery)? customValueParser,
  String Function(String trimmedQuery)? customValueLabelBuilder,
  bool? useDialogOverride,
}) {
  final size = MediaQuery.sizeOf(context);
  final useDialog =
      useDialogOverride ?? (PlatformUtils.isDesktop || size.width >= 600);

  if (useDialog) {
    return showDialog<T>(
      context: context,
      builder: (context) => _SearchablePickerDialog<T>(
        title: title,
        items: items,
        selectedValue: selectedValue,
        searchHint: searchHint,
        emptyText: emptyText,
        itemExtent: itemExtent,
        itemTextStyleBuilder: itemTextStyleBuilder,
        itemTrailingBuilder: itemTrailingBuilder,
        customValueParser: customValueParser,
        customValueLabelBuilder: customValueLabelBuilder,
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    clipBehavior: Clip.hardEdge,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (context) => _SearchablePickerSheet<T>(
      title: title,
      items: items,
      selectedValue: selectedValue,
      searchHint: searchHint,
      emptyText: emptyText,
      itemExtent: itemExtent,
      itemTextStyleBuilder: itemTextStyleBuilder,
      itemTrailingBuilder: itemTrailingBuilder,
      customValueParser: customValueParser,
      customValueLabelBuilder: customValueLabelBuilder,
    ),
  );
}

class _PickerMetrics {
  const _PickerMetrics({
    required this.itemExtent,
    required this.headerHeight,
    required this.searchFieldHeight,
    required this.customTileHeight,
  });

  factory _PickerMetrics.of(
    BuildContext context, {
    required double baseItemExtent,
    required bool isDialog,
  }) {
    final textScale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14.0) / 14.0,
    );
    return _PickerMetrics(
      itemExtent: baseItemExtent * textScale,
      headerHeight: (isDialog ? 44.0 : 32.0) * textScale,
      searchFieldHeight: 40.0 * textScale,
      customTileHeight: 38.0 * textScale,
    );
  }

  static const double listVerticalPadding = 8.0;
  static const double searchBottomGap = 6.0;
  static const double dividerHeight = 1.0;

  final double itemExtent;
  final double headerHeight;
  final double searchFieldHeight;
  final double customTileHeight;

  /// 标题行 + 搜索框 + 分割线的固定头部高度
  double get chromeHeight =>
      headerHeight + searchFieldHeight + searchBottomGap + dividerHeight;

  /// 按总条目数计算稳定容器高度，搜索筛选时不随命中数跳动，且永不超出 [maxHeight]
  double preferredHeight({
    required int totalCount,
    required double maxHeight,
  }) {
    if (maxHeight <= 0) return 0;
    final desired =
        chromeHeight + listVerticalPadding + totalCount * itemExtent + 44.0;
    final minHeight = math.min(260.0, maxHeight);
    return desired.clamp(minHeight, maxHeight);
  }
}

class _SearchablePickerDialog<T> extends StatelessWidget {
  const _SearchablePickerDialog({
    required this.title,
    required this.items,
    required this.selectedValue,
    required this.searchHint,
    required this.emptyText,
    required this.itemExtent,
    required this.itemTextStyleBuilder,
    required this.itemTrailingBuilder,
    required this.customValueParser,
    required this.customValueLabelBuilder,
  });

  final String title;
  final List<SearchablePickerItem<T>> items;
  final T? selectedValue;
  final String searchHint;
  final String emptyText;
  final double itemExtent;
  final TextStyle? Function(SearchablePickerItem<T> item, TextStyle baseStyle)?
      itemTextStyleBuilder;
  final Widget? Function(BuildContext context, SearchablePickerItem<T> item)?
      itemTrailingBuilder;
  final T? Function(String trimmedQuery)? customValueParser;
  final String Function(String trimmedQuery)? customValueLabelBuilder;

  @override
  Widget build(BuildContext context) {
    final metrics = _PickerMetrics.of(
      context,
      baseItemExtent: itemExtent,
      isDialog: true,
    );

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      // Dialog 已自动扣除 viewInsets 与 insetPadding，按真实布局约束定高避免低矮窗口溢出
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width - 48.0;
          final availHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : math.max(0.0, MediaQuery.sizeOf(context).height - 48.0);
          final maxHeight = availHeight < 260.0
              ? availHeight
              : math.min(600.0, availHeight * 0.85);
          final targetHeight = metrics.preferredHeight(
            totalCount: items.length,
            maxHeight: maxHeight,
          );
          final listViewportHeight = math.max(
            0.0,
            targetHeight - metrics.chromeHeight,
          );

          return SizedBox(
            width: math.min(500.0, availWidth),
            height: targetHeight,
            child: _SearchablePickerBody<T>(
              title: title,
              items: items,
              selectedValue: selectedValue,
              searchHint: searchHint,
              emptyText: emptyText,
              metrics: metrics,
              initialViewportHeight: listViewportHeight,
              itemTextStyleBuilder: itemTextStyleBuilder,
              itemTrailingBuilder: itemTrailingBuilder,
              customValueParser: customValueParser,
              customValueLabelBuilder: customValueLabelBuilder,
              isDialog: true,
            ),
          );
        },
      ),
    );
  }
}

class _SearchablePickerSheet<T> extends StatelessWidget {
  const _SearchablePickerSheet({
    required this.title,
    required this.items,
    required this.selectedValue,
    required this.searchHint,
    required this.emptyText,
    required this.itemExtent,
    required this.itemTextStyleBuilder,
    required this.itemTrailingBuilder,
    required this.customValueParser,
    required this.customValueLabelBuilder,
  });

  final String title;
  final List<SearchablePickerItem<T>> items;
  final T? selectedValue;
  final String searchHint;
  final String emptyText;
  final double itemExtent;
  final TextStyle? Function(SearchablePickerItem<T> item, TextStyle baseStyle)?
      itemTextStyleBuilder;
  final Widget? Function(BuildContext context, SearchablePickerItem<T> item)?
      itemTrailingBuilder;
  final T? Function(String trimmedQuery)? customValueParser;
  final String Function(String trimmedQuery)? customValueLabelBuilder;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    final bottomPadding = bottomInset > 0 ? 0.0 : media.viewPadding.bottom;
    final metrics = _PickerMetrics.of(
      context,
      baseItemExtent: itemExtent,
      isDialog: false,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      // 外层 BottomSheet 已处理 SafeArea 与 drag handle，这里直接读取真实剩余高度
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : math.max(0.0, media.size.height - media.padding.top - bottomInset);
          final usableHeight = math.max(0.0, availHeight - bottomPadding);
          final maxHeight = usableHeight < 260.0
              ? usableHeight
              : math.min(
                  640.0,
                  usableHeight * (bottomInset > 0 ? 0.95 : 0.78),
                );
          final targetHeight = metrics.preferredHeight(
            totalCount: items.length,
            maxHeight: maxHeight,
          );
          final listViewportHeight = math.max(
            0.0,
            targetHeight - metrics.chromeHeight,
          );

          return SizedBox(
            height: targetHeight + bottomPadding,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomPadding),
              child: _SearchablePickerBody<T>(
                title: title,
                items: items,
                selectedValue: selectedValue,
                searchHint: searchHint,
                emptyText: emptyText,
                metrics: metrics,
                initialViewportHeight: listViewportHeight,
                itemTextStyleBuilder: itemTextStyleBuilder,
                itemTrailingBuilder: itemTrailingBuilder,
                customValueParser: customValueParser,
                customValueLabelBuilder: customValueLabelBuilder,
                isDialog: false,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SearchablePickerBody<T> extends StatefulWidget {
  const _SearchablePickerBody({
    required this.title,
    required this.items,
    required this.selectedValue,
    required this.searchHint,
    required this.emptyText,
    required this.metrics,
    required this.initialViewportHeight,
    required this.itemTextStyleBuilder,
    required this.itemTrailingBuilder,
    required this.customValueParser,
    required this.customValueLabelBuilder,
    required this.isDialog,
  });

  final String title;
  final List<SearchablePickerItem<T>> items;
  final T? selectedValue;
  final String searchHint;
  final String emptyText;
  final _PickerMetrics metrics;
  final double initialViewportHeight;
  final TextStyle? Function(SearchablePickerItem<T> item, TextStyle baseStyle)?
      itemTextStyleBuilder;
  final Widget? Function(BuildContext context, SearchablePickerItem<T> item)?
      itemTrailingBuilder;
  final T? Function(String trimmedQuery)? customValueParser;
  final String Function(String trimmedQuery)? customValueLabelBuilder;
  final bool isDialog;

  @override
  State<_SearchablePickerBody<T>> createState() =>
      _SearchablePickerBodyState<T>();
}

class _SearchablePickerBodyState<T> extends State<_SearchablePickerBody<T>> {
  static const _itemRadius = BorderRadius.all(Radius.circular(10));

  late final TextEditingController _searchCtl;
  late final ScrollController _scrollCtl;
  late final List<String> _lowercasedSearchTexts;
  late final Set<T> _valueSet;

  late List<SearchablePickerItem<T>> _filtered;
  String _trimmedQuery = '';

  @override
  void initState() {
    super.initState();
    _searchCtl = TextEditingController();
    _lowercasedSearchTexts = [
      for (final item in widget.items)
        (item.searchText ?? item.label).toLowerCase(),
    ];
    _valueSet = {for (final item in widget.items) item.value};
    _filtered = widget.items;

    final selectedIndex = widget.selectedValue == null
        ? -1
        : widget.items.indexWhere((e) => e.value == widget.selectedValue);
    final itemExtent = widget.metrics.itemExtent;
    final totalExtent =
        widget.items.length * itemExtent + _PickerMetrics.listVerticalPadding;
    final maxScrollExtent = math.max(
      0.0,
      totalExtent - widget.initialViewportHeight,
    );
    final rawOffset = selectedIndex > 3 ? (selectedIndex - 3) * itemExtent : 0.0;
    // 钳位到 [0, maxScrollExtent]，防止选中尾部项或短列表时首帧超界回弹
    final initialOffset = rawOffset.clamp(0.0, maxScrollExtent);
    _scrollCtl = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  T? get _parsedCustomValue {
    if (_trimmedQuery.isEmpty) return null;
    return widget.customValueParser?.call(_trimmedQuery);
  }

  bool _isExactValueMatch(T? candidate) =>
      candidate != null && _valueSet.contains(candidate);

  /// 与 customValueParser 解耦的选项精确匹配：
  /// 1. 大小写敏感精确匹配 label
  /// 2. 大小写不敏感精确匹配 label（或自定义 searchText）
  /// 3. 经 customValueParser 解析后的精确 value 匹配
  SearchablePickerItem<T>? _findExactOptionMatch(T? parsedCustomValue) {
    final lowerQuery = _trimmedQuery.toLowerCase();
    SearchablePickerItem<T>? caseInsensitiveMatch;
    SearchablePickerItem<T>? valueMatch;

    for (final item in _filtered) {
      if (item.label == _trimmedQuery) return item;
      if (caseInsensitiveMatch == null &&
          (item.label.toLowerCase() == lowerQuery ||
              (item.searchText != null &&
                  item.searchText!.toLowerCase() == lowerQuery))) {
        caseInsensitiveMatch = item;
      }
      if (valueMatch == null &&
          parsedCustomValue != null &&
          item.value == parsedCustomValue) {
        valueMatch = item;
      }
    }
    return caseInsensitiveMatch ?? valueMatch;
  }

  void _onQueryChanged(String value) {
    final nextTrimmed = value.trim();
    if (nextTrimmed == _trimmedQuery) return;

    final nextFiltered = filterSearchablePickerItems(
      widget.items,
      nextTrimmed,
      lowercasedSearchTexts: _lowercasedSearchTexts,
    );
    setState(() {
      _trimmedQuery = nextTrimmed;
      _filtered = nextFiltered;
    });
    if (_scrollCtl.hasClients && _scrollCtl.offset != 0) {
      _scrollCtl.jumpTo(0);
    }
  }

  void _onSubmitted(String _) {
    if (_trimmedQuery.isEmpty) return;
    final customValue = _parsedCustomValue;
    final exactOption = _findExactOptionMatch(customValue);
    if (exactOption != null) {
      Navigator.pop<T>(context, exactOption.value);
    } else if (_filtered.isNotEmpty) {
      Navigator.pop<T>(context, _filtered.first.value);
    } else if (customValue != null) {
      Navigator.pop<T>(context, customValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final metrics = widget.metrics;
    final totalCount = widget.items.length;
    final countLabel = _trimmedQuery.isEmpty
        ? '共 $totalCount 项'
        : '${_filtered.length} / $totalCount';
    final customValue = _parsedCustomValue;
    final canUseCustom = customValue != null && !_isExactValueMatch(customValue);
    final showCustomFooter = _filtered.isNotEmpty && canUseCustom;
    final footerHeight = showCustomFooter
        ? _PickerMetrics.dividerHeight + metrics.customTileHeight + 8.0
        : 0.0;
    final minUnscrolledHeight =
        metrics.chromeHeight + footerHeight + metrics.itemExtent;

    return LayoutBuilder(
      builder: (context, constraints) {
        final header = _buildHeader(theme, colorScheme, countLabel, metrics);
        final searchBar = _buildSearchBar(theme, colorScheme, metrics);
        final divider = Divider(
          height: _PickerMetrics.dividerHeight,
          thickness: 1,
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        );
        final listContent = _buildListContent(
          theme: theme,
          colorScheme: colorScheme,
          metrics: metrics,
          customValue: canUseCustom ? customValue : null,
        );
        final customFooter = showCustomFooter
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  divider,
                  _buildCustomValueTile(
                    theme: theme,
                    colorScheme: colorScheme,
                    metrics: metrics,
                    value: customValue,
                  ),
                ],
              )
            : null;

        // 极端低矮视口（如横屏弹键盘）下退化为整体可滚，彻底避免固定头部 RenderFlex overflow
        if (constraints.maxHeight.isFinite &&
            constraints.maxHeight < minUnscrolledHeight) {
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                searchBar,
                divider,
                SizedBox(
                  height: metrics.itemExtent * 3,
                  child: listContent,
                ),
                ?customFooter,
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            searchBar,
            divider,
            Expanded(child: listContent),
            ?customFooter,
          ],
        );
      },
    );
  }

  Widget _buildHeader(
    ThemeData theme,
    ColorScheme colorScheme,
    String countLabel,
    _PickerMetrics metrics,
  ) {
    return SizedBox(
      height: metrics.headerHeight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          widget.isDialog ? 4 : 0,
          widget.isDialog ? 8 : 16,
          0,
        ),
        child: Row(
          children: [
            Flexible(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              countLabel,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.outline,
              ),
            ),
            if (widget.isDialog) ...[
              const Spacer(),
              IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close, size: 18),
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(
    ThemeData theme,
    ColorScheme colorScheme,
    _PickerMetrics metrics,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        12,
        0,
        12,
        _PickerMetrics.searchBottomGap,
      ),
      child: SizedBox(
        height: metrics.searchFieldHeight,
        child: TextField(
          controller: _searchCtl,
          autofocus: widget.isDialog,
          textInputAction: TextInputAction.done,
          onChanged: _onQueryChanged,
          onSubmitted: _onSubmitted,
          style: theme.textTheme.bodyMedium,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colorScheme.surfaceContainerHighest,
            hintText: widget.searchHint,
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            prefixIcon: Icon(
              Icons.search,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 36,
            ),
            suffixIcon: _trimmedQuery.isNotEmpty
                ? IconButton(
                    tooltip: '清空',
                    icon: const Icon(Icons.clear, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: () {
                      _searchCtl.clear();
                      _onQueryChanged('');
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildListContent({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required _PickerMetrics metrics,
    required T? customValue,
  }) {
    if (_filtered.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        colorScheme: colorScheme,
        metrics: metrics,
        customValue: customValue,
      );
    }
    return Scrollbar(
      controller: _scrollCtl,
      thumbVisibility: widget.isDialog && _filtered.length > 15,
      child: ListView.builder(
        controller: _scrollCtl,
        padding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: _PickerMetrics.listVerticalPadding / 2,
        ),
        itemExtent: metrics.itemExtent,
        itemCount: _filtered.length,
        itemBuilder: (context, index) => _buildItemRow(
          context,
          _filtered[index],
          theme,
          colorScheme,
        ),
      ),
    );
  }

  Widget _buildItemRow(
    BuildContext context,
    SearchablePickerItem<T> item,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final selected =
        widget.selectedValue != null && item.value == widget.selectedValue;
    final foregroundColor =
        selected ? colorScheme.onSecondaryContainer : colorScheme.onSurface;
    final baseStyle = (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
      letterSpacing: 0.1,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: foregroundColor,
    );
    final effectiveStyle =
        widget.itemTextStyleBuilder?.call(item, baseStyle) ?? baseStyle;
    final trailing = widget.itemTrailingBuilder?.call(context, item);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: selected ? colorScheme.secondaryContainer : Colors.transparent,
        borderRadius: _itemRadius,
        child: InkWell(
          borderRadius: _itemRadius,
          onTap: () => Navigator.pop<T>(context, item.value),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              0,
              trailing != null ? 4 : 12,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: effectiveStyle,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.onSecondaryContainer,
                  ),
                ],
                if (trailing != null) ...[
                  const SizedBox(width: 4),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required _PickerMetrics metrics,
    required T? customValue,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      children: [
        Center(
          child: Text(
            widget.emptyText,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.outline,
            ),
          ),
        ),
        if (customValue != null) ...[
          const SizedBox(height: 10),
          _buildCustomValueTile(
            theme: theme,
            colorScheme: colorScheme,
            metrics: metrics,
            value: customValue,
            bordered: true,
          ),
        ],
      ],
    );
  }

  Widget _buildCustomValueTile({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required _PickerMetrics metrics,
    required T value,
    bool bordered = false,
  }) {
    final label =
        widget.customValueLabelBuilder?.call(_trimmedQuery) ??
        '使用自定义项：$_trimmedQuery';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Material(
        color: bordered
            ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.6)
            : Colors.transparent,
        borderRadius: _itemRadius,
        child: InkWell(
          borderRadius: _itemRadius,
          onTap: () => Navigator.pop<T>(context, value),
          child: SizedBox(
            height: metrics.customTileHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.add_circle_outline_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
