import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

/// A dialog for editing a list of strings with add/remove/edit functionality
/// Follows Material Design 3 style
class ListEditorDialog extends StatefulWidget {
  final String title;
  final List<String> initialItems;
  final String hintText;
  final String? searchHint;
  final String itemLabel;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String)? validator;

  /// 判断单项是否能编译为正则，返回 false 的项会在行下方标注错误。
  final bool Function(String)? patternValidator;
  // When false, existing items use SelectableText instead of editable TextField
  final bool allowEdit;

  const ListEditorDialog({
    super.key,
    required this.title,
    required this.initialItems,
    this.hintText = '点击添加按钮添加项目',
    this.searchHint,
    this.itemLabel = '项目',
    this.keyboardType,
    this.inputFormatters,
    this.validator,
    this.patternValidator,
    this.allowEdit = true,
  });

  @override
  State<ListEditorDialog> createState() => _ListEditorDialogState();
}

class _ListEditorDialogState extends State<ListEditorDialog> {
  late List<String> _items;
  late List<TextEditingController> _controllers;
  final TextEditingController _addController = TextEditingController();
  final _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _searching = false;
  final FocusNode _addFocusNode = FocusNode();
  final Set<int> _invalidEditIndexes = {};
  final Set<int> _invalidPatternIndexes = {};
  String? _addError;

  @override
  void initState() {
    super.initState();
    _items = List<String>.from(widget.initialItems);
    _controllers = _items.map((e) => TextEditingController(text: e)).toList();
    _revalidatePatterns();
  }

  /// 整表重算，仅在增删项时调用：下标会移位，无法逐项维护。
  void _revalidatePatterns() {
    final check = widget.patternValidator;
    _invalidPatternIndexes.clear();
    if (check == null) return;
    for (int i = 0; i < _items.length; i++) {
      if (!check(_items[i])) _invalidPatternIndexes.add(i);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    _addController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    _addFocusNode.dispose();
    super.dispose();
  }

  bool _addItem() {
    final value = _addController.text.trim();
    if (value.isEmpty) return true;

    if (widget.validator != null) {
      final error = widget.validator!(value);
      if (error != null) {
        setState(() => _addError = error);
        return false;
      }
    }

    if (!_items.contains(value)) {
      setState(() {
        _items.add(value);
        _controllers.add(TextEditingController(text: value));
        _addController.clear();
        _addError = null;
        _revalidatePatterns();
      });
      return true;
    } else {
      _showDuplicateToast();
      return false;
    }
  }

  bool _commitEdit(int index) {
    final value = _controllers[index].text.trim();
    if (value.isEmpty) {
      _controllers[index].text = _items[index];
      _clearSlot(index);
      return true;
    }
    if (value == _items[index]) {
      _clearSlot(index);
      return true;
    }

    if (widget.validator != null) {
      final error = widget.validator!(value);
      if (error != null) {
        SmartDialog.showToast(error);
        setState(() => _invalidEditIndexes.add(index));
        return false;
      }
    }

    if (_items.indexOf(value) case final duplicateIndex
        when duplicateIndex != -1 && duplicateIndex != index) {
      _showDuplicateToast();
      _invalidEditIndexes.add(index);
      return false;
    }

    setState(() {
      _items[index] = value;
      _invalidEditIndexes.remove(index);
      if (widget.patternValidator?.call(value) case final valid?) {
        valid
            ? _invalidPatternIndexes.remove(index)
            : _invalidPatternIndexes.add(index);
      }
    });
    return true;
  }

  void _showDuplicateToast() {
    SmartDialog.showToast('该${widget.itemLabel}已存在');
  }

  /// 两个错误集合按槽位独立清理：
  /// 值回退或恢复为原值时，校验错误没被捕捉，但残留的模式错误仍应显示。
  void _clearSlot(int index) {
    _invalidEditIndexes.remove(index);
    final original = _items[index];
    if (widget.patternValidator?.call(original) case final valid?) {
      valid
          ? _invalidPatternIndexes.remove(index)
          : _invalidPatternIndexes.add(index);
    }
  }

  void _removeItem(int index) {
    _controllers[index].dispose();
    _invalidEditIndexes.clear();
    setState(() {
      _items.removeAt(index);
      _controllers.removeAt(index);
      _revalidatePatterns();
    });
  }

  String? _errorTextOf(int index) {
    if (_invalidPatternIndexes.contains(index)) return '无效的正则表达式';
    if (_invalidEditIndexes.contains(index)) return '该项未通过校验';
    return null;
  }

  void _resetScroll() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _exitSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _searchController.clear();
    });
    _resetScroll();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _searchController.text.trim().toLowerCase();
    final matches = query.isEmpty
        ? null
        : [
            for (final (index, item) in _items.indexed)
              if (item.toLowerCase().contains(query)) index,
          ];
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.title)),
          if (_items.isNotEmpty || _searching)
            IconButton(
              tooltip: _searching ? '退出筛选' : '筛选',
              icon: Icon(_searching ? Icons.close : Icons.search),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() {
                  _searching = !_searching;
                  _searchController.clear();
                });
                _resetScroll();
              },
            ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_searching)
              TextField(
                controller: _searchController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: widget.searchHint ?? '筛选${widget.itemLabel}',
                  isDense: true,
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空筛选',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            setState(_searchController.clear);
                            _resetScroll();
                          },
                        ),
                ),
                onChanged: (_) {
                  setState(() {});
                  _resetScroll();
                },
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _addController,
                      focusNode: _addFocusNode,
                      keyboardType: widget.keyboardType,
                      inputFormatters: widget.inputFormatters,
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        isDense: true,
                        errorText: _addError,
                      ),
                      onChanged: (_) {
                        if (_addError != null) setState(() => _addError = null);
                      },
                      onSubmitted: (_) => _addItem(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: _addItem,
                    tooltip: '添加',
                  ),
                ],
              ),
            const SizedBox(height: 12),
            if (_items.isEmpty || matches?.isEmpty == true)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    _items.isEmpty ? '暂无${widget.itemLabel}' : '没有匹配的结果',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
              )
            else
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.builder(
                    controller: _scrollController,
                    shrinkWrap: true,
                    itemCount: matches?.length ?? _items.length,
                    itemBuilder: (context, position) {
                      final index = matches?[position] ?? position;
                      return Card(
                        key: ObjectKey(_controllers[index]),
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(
                            left: 12,
                            right: 4,
                            top: 4,
                            bottom: 4,
                          ),
                          title: widget.allowEdit
                              ? TextField(
                                  controller: _controllers[index],
                                  keyboardType: widget.keyboardType,
                                  inputFormatters: widget.inputFormatters,
                                  style: theme.textTheme.bodyMedium,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    errorText: _errorTextOf(index),
                                  ),
                                  onChanged: (_) {
                                    _invalidEditIndexes.remove(index);
                                  },
                                  onSubmitted: (_) => _commitEdit(index),
                                  onTapOutside: (_) => _commitEdit(index),
                                )
                              : SelectableText(
                                  _items[index],
                                  style: theme.textTheme.bodyMedium,
                                ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () => _removeItem(index),
                            tooltip: '删除',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
        FilledButton(
          onPressed: () {
            // A focus-loss validation may run before this button callback.
            if (_invalidEditIndexes.isNotEmpty) {
              _exitSearch();
              SmartDialog.showToast('存在未修正的编辑项');
              return;
            }
            // Commit any in-progress edits before saving
            for (int i = 0; i < _items.length; i++) {
              if (!_commitEdit(i)) {
                _exitSearch();
                return;
              }
            }
            // Include text that has not been explicitly added yet.
            if (!_addItem()) {
              _exitSearch();
              return;
            }
            Get.back(result: _items);
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}
