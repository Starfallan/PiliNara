import 'dart:io';

import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/ai_chat/controller.dart';
import 'package:PiliPlus/pages/ai_chat/models.dart';
import 'package:PiliPlus/pages/ai_chat/timestamp_parser.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/services/ai_chat/ai_chat_service.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/common/widgets/flutter/popup_menu.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:material_ui/material_ui.dart' hide TextField;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_markdown_plus_latex/flutter_markdown_plus_latex.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:markdown/markdown.dart' as md;

class AiChatPage extends CommonSlidePage {
  const AiChatPage({super.key, required this.heroTag});

  final String heroTag;

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage>
    with SingleTickerProviderStateMixin, CommonSlideMixin {
  late final AiChatController chatCtl;
  final _inputCtl = RichTextEditingController();
  final _focusNode = FocusNode(onKeyEvent: _handleKeyEvent);
  final _scrollCtl = ScrollController();
  final _ribbonScrollCtl = ScrollController();
  late List<AiPromptTemplate> _templates;
  int _selectedPromptIndex = 0;
  bool _isAtBottom = true;
  bool _scrollScheduled = false;
  bool _ribbonShowRightFade = false;
  int _lastLoadedPartCount = 0;

  /// 手指拖拽中，此时不自动滚动，避免和手指抢滚动位置
  bool _userDragging = false;

  /// 思考框限高档是否已消费本次滚轮事件
  bool _reasoningWheelConsumed = false;

  /// 控制栏收起进度：0 完全展开，1 完全收起，由用户滚动位移驱动。
  final _barCollapse = ValueNotifier<double>(0);

  /// 顶部提示词栏的布局 key：取它布局后的自然高度，用于把滚动量换算成
  /// 收起进度，并保证滚动补偿与实际布局位移一致。
  final _promptBarKey = GlobalKey();

  /// 布局完成前的兜底高度，数值与提示词栏的默认高度接近。
  static const double _defaultPromptBarHeight = 64.0;

  /// 顶部提示词/分析栏的自然高度（含提示条、分割线）。
  double get _promptBarHeight =>
      _promptBarKey.currentContext?.size?.height ?? _defaultPromptBarHeight;

  /// 小屏设备（手表/小折叠屏）紧凑布局：仅压缩间距与控件密度，不缩放字号。
  bool get _isCompact => MediaQuery.sizeOf(context).height < 600;

  /// Desktop: Enter sends, Shift+Enter inserts newline.
  /// Mobile: consume Enter to prevent it from bubbling up to PlayerFocus
  /// (which would open the danmaku input panel).
  static KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter) {
      if (Platform.isAndroid || Platform.isIOS) {
        // On mobile, stop the KeyEvent from propagating to ancestor focus
        // handlers (e.g. PlayerFocus → send danmaku), but let the platform
        // IME process it as text input so the newline gets inserted.
        return KeyEventResult.skipRemainingHandlers;
      }
      if (!HardwareKeyboard.instance.isShiftPressed) {
        final state =
            node.context?.findAncestorStateOfType<_AiChatPageState>();
        if (state != null && !state.chatCtl.isRequesting.value) {
          state._sendCustomPrompt();
        }
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  void initState() {
    super.initState();
    chatCtl = Get.find<AiChatController>(tag: widget.heroTag);
    _templates = AiChatService.getTemplates();
    _scrollCtl.addListener(_onScroll);
    _ribbonScrollCtl.addListener(_updateRibbonFadeMask);
    _focusNode.addListener(_onFocusChanged);
    _lastLoadedPartCount = chatCtl.loadedParts.length;
  }

  @override
  void dispose() {
    // 请求由视频页持有的 controller 管理，关闭面板后继续接收结果。
    _inputCtl.dispose();
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _scrollCtl
      ..removeListener(_onScroll)
      ..dispose();
    _ribbonScrollCtl
      ..removeListener(_updateRibbonFadeMask)
      ..dispose();
    _barCollapse.dispose();
    super.dispose();
  }

  void _updateRibbonFadeMask() {
    if (!_ribbonScrollCtl.hasClients) return;
    final pos = _ribbonScrollCtl.position;
    final shouldShow = pos.maxScrollExtent > 2 &&
        pos.pixels < pos.maxScrollExtent - 4;
    if (shouldShow != _ribbonShowRightFade && mounted) {
      setState(() => _ribbonShowRightFade = shouldShow);
    }
  }

  void _syncRibbonAfterUpdate(int loadedCount) {
    final grew = loadedCount > _lastLoadedPartCount;
    _lastLoadedPartCount = loadedCount;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ribbonScrollCtl.hasClients) return;
      if (grew) {
        final maxExtent = _ribbonScrollCtl.position.maxScrollExtent;
        if (maxExtent > 0) {
          _ribbonScrollCtl.animateTo(
            maxExtent,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        }
      }
      _updateRibbonFadeMask();
    });
  }

  void _onScroll() {
    if (!_scrollCtl.hasClients) return;
    _syncFollowState(_scrollCtl.position.userScrollDirection);
  }

  /// 跟随开关：回看历史停跟随，滚向最新且贴底 100px 内恢复。
  ///
  /// 用 userScrollDirection 而非比较位移：程序滚动只会产生 idle，
  /// 不会把自动跟随或控制栏补偿误判成「用户回到最新」
  void _syncFollowState(ScrollDirection direction) {
    if (direction == ScrollDirection.forward) {
      if (_isAtBottom) setState(() => _isAtBottom = false);
    } else if (direction == ScrollDirection.reverse && !_isAtBottom) {
      final position = _scrollCtl.position;
      if (position.maxScrollExtent - position.pixels <= 100) {
        setState(() => _isAtBottom = true);
      }
    }
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) return;
    final value = _barCollapse.value;
    if (value == 0) return;
    final height = _promptBarHeight;
    _barCollapse.value = 0;
    // 控制栏弹回会把列表上边缘压下同样高度，补偿滚动位置避免消息跳动
    if (_scrollCtl.hasClients) {
      _scrollCtl.position.correctBy(value * height);
    }
  }

  /// 只有用户手势滚动才收放控制栏。
  ///
  /// [ScrollUpdateNotification.dragDetails]、[OverscrollNotification.dragDetails]
  /// 为空时说明是惯性滑动或程序自动滚动（AI 流式回复时的自动滚到底部），
  /// 此时控制栏保持不动；鼠标滚轮、触控板没有 dragDetails，
  /// 由 [_onPointerSignal] 单独处理。
  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // 思考框限高档的内层滚动不参与顶栏收放与列表贴底判定
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) _userDragging = true;
    } else if (notification is ScrollEndNotification) {
      // 程序滚动（correctBy 等）也会发 ScrollEnd，只有拖拽结束才复位
      if (notification.dragDetails != null) _userDragging = false;
    } else if (notification is UserScrollNotification) {
      // 拖拽接惯性时上面那次来自 ballistic，用 idle 兜底复位
      if (notification.direction == ScrollDirection.idle) {
        _userDragging = false;
      }
    } else if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails == null) return false;
      _handleUserScroll(notification.scrollDelta ?? 0);
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      // 列表到顶/到底后继续拖拽也能把控制栏平移回来
      _updateBarCollapse(notification.overscroll, _promptBarHeight);
    }
    return false;
  }

  /// 鼠标滚轮、触控板滚动只发指针信号，不产生带 dragDetails 的滚动通知。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (_reasoningWheelConsumed) {
      _reasoningWheelConsumed = false;
      return;
    }
    final scrollDelta = event.scrollDelta.dy;
    if (scrollDelta == 0) return;
    if (_scrollCtl.hasClients) {
      final position = _scrollCtl.position;
      // 已在边界时滚轮不会真的滚动，只收放控制栏，不补偿滚动位置
      final canScroll = scrollDelta > 0
          ? position.pixels < position.maxScrollExtent
          : position.pixels > position.minScrollExtent;
      if (!canScroll) {
        _updateBarCollapse(scrollDelta, _promptBarHeight);
        return;
      }
    }
    _handleUserScroll(scrollDelta);
  }

  /// 按用户滚动的位移量收放控制栏，并补偿列表滚动位置。
  void _handleUserScroll(double scrollDelta) {
    final height = _promptBarHeight;
    final value = _barCollapse.value;
    if (!_updateBarCollapse(scrollDelta, height)) return;
    // 顶栏收起会让列表上边缘上移同样高度，补偿滚动位置以保证内容跟手 1:1
    if (_scrollCtl.hasClients) {
      _scrollCtl.position.correctBy((value - _barCollapse.value) * height);
    }
  }

  /// 按滚动量更新控制栏进度，返回进度是否发生变化。
  ///
  /// [height] 为顶栏的实际高度：累计滚动量与它相等时正好完全收起。
  bool _updateBarCollapse(double scrollDelta, double height) {
    if (scrollDelta == 0 || height <= 0) return false;
    final next = clampDouble(
      _barCollapse.value + scrollDelta / height,
      0.0,
      1.0,
    );
    if (next == _barCollapse.value) return false;
    _barCollapse.value = next;
    return true;
  }

  void _jumpToLatest() {
    if (!_scrollCtl.hasClients) return;
    if (!_isAtBottom) {
      setState(() => _isAtBottom = true);
    }
    _scrollCtl.animateTo(
      _scrollCtl.position.maxScrollExtent,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  /// 思考框限高档内层滚到顶/底后，把剩余位移交给外层对话列表
  void _scrollOuterBy(double delta) {
    if (!_scrollCtl.hasClients || delta == 0) return;
    final position = _scrollCtl.position;
    final target = clampDouble(
      position.pixels + delta,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    position.jumpTo(target);
    // jumpTo 不产生 forward/reverse，按交接方向补一次跟随判定
    _syncFollowState(
      delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    );
  }

  void _scrollToBottom() {
    // 手指还按在屏幕上时不抢滚动位置，松手后由下一次刷新接着跟随
    if (_userDragging) return;
    if (!_scrollCtl.hasClients || !_isAtBottom || _scrollScheduled) {
      return;
    }
    if (!Pref.aiAutoScroll) {
      _scrollScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollScheduled = false;
        if (mounted &&
            _scrollCtl.hasClients &&
            _isAtBottom &&
            _scrollCtl.position.maxScrollExtent -
                    _scrollCtl.position.pixels >
                100) {
          setState(() => _isAtBottom = false);
        }
      });
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (_scrollCtl.hasClients && _isAtBottom) {
        _scrollCtl.animateTo(
          _scrollCtl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendSelectedPrompt() {
    if (_templates.isEmpty) return;
    if (!chatCtl.isMultiPart && !chatCtl.hasSubtitles) {
      SmartDialog.showToast('当前视频无字幕，请「载入上下文」后直接提问');
      return;
    }
    if (_selectedPromptIndex >= 0 && _selectedPromptIndex < _templates.length) {
      final t = _templates[_selectedPromptIndex];
      chatCtl.startAnalysis(t.prompt, templateName: t.name);
    }
  }

  void _sendCustomPrompt() {
    if (chatCtl.isRequesting.value) return;
    final text = _inputCtl.text.trim();
    if (text.isEmpty) return;
    _inputCtl.clear();
    chatCtl.sendFollowUp(text);
  }

  void _copyMessage(ChatMessage msg) {
    if (msg.content.isEmpty) return;
    Clipboard.setData(ClipboardData(text: msg.content));
    SmartDialog.showToast('已复制到剪贴板');
  }

  @override
  Widget buildPage() {
    _templates = AiChatService.getTemplates();
    final colorScheme = theme.colorScheme;
    return FocusScope(
      child: Material(
        color: colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Column(
          children: [
          // Drag handle
          GestureDetector(
            onTap: Get.back,
            child: SizedBox(
              height: _isCompact ? 24 : 35,
              child: Center(
                child: Container(
                  width: 32,
                  height: 3,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    borderRadius: const BorderRadius.all(Radius.circular(3)),
                  ),
                ),
              ),
            ),
          ),

          // Title bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, color: colorScheme.primary, size: _isCompact ? 18 : 22),
                const SizedBox(width: 8),
                Text(
                  'AI 视频助手',
                  style: (_isCompact ? theme.textTheme.titleSmall : theme.textTheme.titleMedium)?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                _buildCollapsedPartPill(theme),
                const Spacer(),
                 Obx(() {
                  if (chatCtl.messages.isNotEmpty) {
                    return TextButton.icon(
                      onPressed: chatCtl.clearMessages,
                      style: _isCompact
                          ? TextButton.styleFrom(visualDensity: VisualDensity.compact)
                          : null,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('重置'),
                    );
                  }
                  return const SizedBox.shrink();
                }),
              ],
            ),
          ),
          SizedBox(height: _isCompact ? 4 : 8),

          // Prompt selector + analyze button
          _collapsibleBar(
            slideUp: true,
            child: Column(
              key: _promptBarKey,
              children: [
                _buildPromptBar(theme),
                Obx(
                  () => chatCtl.isMultiPart
                      ? _buildPartContextRibbon(theme)
                      : const SizedBox.shrink(),
                ),
                Divider(height: 1, color: colorScheme.outlineVariant),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Obx(() {
                    if (!chatCtl.subtitleWarning.value) {
                      return const SizedBox.shrink();
                    }
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      color: colorScheme.errorContainer,
                      child: Text(
                        '提示：当前视频文本较长，AI 首次阅读需要几秒钟，请耐心等待',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),

          // Content area (slideable)
          Expanded(
            child: enableSlide ? slideList() : buildList(),
          ),

          // Input bar
          Obx(() => _collapsibleBar(
            slideUp: false,
            keepVisible: chatCtl.isRequesting.value,
            child: _buildInputBar(theme),
          )),
        ],
      ),
      ),
    );
  }

  /// 让控制栏随 [_barCollapse] 连续平移收起与展开。
  ///
  /// [slideUp] 为 true（顶部提示词栏）时内容贴住容器下边缘向上平移滑出，
  /// 与首页顶栏的 CustomHeightWidget（高度减少 + 向上平移）等价；
  /// 为 false（底部输入栏）时内容贴住容器上边缘向下平移滑出，
  /// 被裁掉的是输入栏底部的留白。两者都是平移加高度减少，
  /// 高度减少腾出的空间由消息列表接管。
  ///
  /// 用 [SizeTransition] 而非 CustomHeightWidget：这里需要裁剪溢出内容，
  /// 提示词栏上方还有标题栏，不裁剪会画到标题栏上。
  Widget _collapsibleBar({
    required bool slideUp,
    required Widget child,
    bool keepVisible = false,
  }) {
    return ValueListenableBuilder<double>(
      valueListenable: _barCollapse,
      child: child,
      builder: (context, progress, child) => SizeTransition(
        sizeFactor: AlwaysStoppedAnimation(keepVisible ? 1.0 : 1 - progress),
        alignment: slideUp ? Alignment.bottomLeft : Alignment.topLeft,
        child: child,
      ),
    );
  }

  @override
  Widget buildList() {
    return Listener(
      // 鼠标滚轮/触控板滚动没有 dragDetails，由指针信号单独跟随
      onPointerSignal: _onPointerSignal,
      child: _buildContent(theme),
    );
  }

  Widget _buildPromptBar(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: _isCompact ? 4 : 8),
      child: Row(
        children: [
          Expanded(
            child: _templates.isEmpty
                ? Text(
                    '暂无模板，请在设置中添加',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.outline,
                    ),
                  )
                : _buildTemplateSelector(theme),
          ),
          const SizedBox(width: 12),
          Obx(() {
            final requesting = chatCtl.isRequesting.value;
            final hasContext = chatCtl.hasVideoContext.value;
            final hasSubs = chatCtl.hasSubtitles;
            final multiPart = chatCtl.isMultiPart;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!multiPart && (!hasContext || !hasSubs))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      onPressed: (requesting || hasContext) ? null : () => chatCtl.loadVideoContext(),
                      icon: Icon(Icons.post_add, size: _isCompact ? 18 : 22),
                      tooltip: '载入上下文',
                    ),
                  ),
                FilledButton.icon(
                  onPressed: requesting ? null : _sendSelectedPrompt,
                  style: _isCompact
                      ? FilledButton.styleFrom(visualDensity: VisualDensity.compact)
                      : null,
                  icon: const Icon(Icons.play_arrow, size: 20),
                  label: const Text('分析'),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  /// MD3E 风格的模板选择下拉框：复用项目统一的 [StaticPopupMenuButton] 与
  /// [CustomPopupMenuItem]（16dp 菜单容器圆角、12dp 选中胶囊高亮与勾选图标）。
  Widget _buildTemplateSelector(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final selectedIndex = _selectedPromptIndex < _templates.length
        ? _selectedPromptIndex
        : 0;
    final selectedName = _templates[selectedIndex].name;
    const radius = BorderRadius.all(Radius.circular(12));

    return LayoutBuilder(
      builder: (context, constraints) {
        final menuWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 220.0;
        return StaticPopupMenuButton<int>(
          initialValue: selectedIndex,
          borderRadius: radius,
          constraints: BoxConstraints(
            minWidth: menuWidth,
            maxWidth: menuWidth,
          ),
          itemBuilder: (context) => [
            for (var i = 0; i < _templates.length; i++)
              CustomPopupMenuItem<int>(
                value: i,
                height: 40,
                selected: i == selectedIndex,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _templates[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (i == selectedIndex) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ],
                  ],
                ),
              ),
          ],
          onSelected: (value) {
            if (value != _selectedPromptIndex) {
              setState(() => _selectedPromptIndex = value);
            }
          },
          child: Ink(
            height: _isCompact ? 34 : 40,
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: radius,
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selectedName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Obx(() {
      final msgs = chatCtl.messages;

      // Empty state
      if (msgs.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 48,
                  color: colorScheme.outline,
                ),
                const SizedBox(height: 16),
                Text(
                  chatCtl.isMultiPart
                      ? '当前播放 P${chatCtl.currentPartPage}（共 ${chatCtl.videoParts.length} 个分P）\n点击「分析」自动载入当前P，或在上方分P栏批量勾选'
                      : chatCtl.hasVideoContext.value
                          ? '视频上下文已载入，请输入你的问题'
                          : chatCtl.hasSubtitles
                              ? '选择提示词后点击「分析」或「载入上下文」'
                              : '输入问题开始对话',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colorScheme.outline, height: 1.5),
                ),
              ],
            ),
          ),
        );
      }

      _scrollToBottom();

       return NotificationListener<ScrollNotification>(
         onNotification: _onScrollNotification,
         child: Stack(
           children: [
             ListView.builder(
               controller: _scrollCtl,
               padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
               itemCount: msgs.length,
               itemBuilder: (context, index) {
                 final msg = msgs[index];
                 if (msg.isDivider) return _buildDivider(msg, theme);
                 if (msg.role == 'user') {
                   final displayText = msg.templateName != null
                       ? '/${msg.templateName}'
                       : msg.content;
                   return _buildUserMessage(displayText, theme);
                 }
                 return _buildAssistantMessage(msg, theme);
               },
             ),
             if (!_isAtBottom)
               Positioned(
                 right: 16,
                 bottom: 16,
                 child: FloatingActionButton.small(
                   heroTag: null,
                   tooltip: '回到最新',
                   onPressed: _jumpToLatest,
                   child: const Icon(Icons.keyboard_arrow_down_rounded),
                 ),
               ),
           ],
         ),
       );
    });
  }

  Widget _buildDivider(ChatMessage msg, ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: _isCompact ? 8 : 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: colorScheme.outlineVariant)),
          Flexible(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                msg.dividerText ?? '已载入视频上下文',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.outline,
                ),
              ),
            ),
          ),
          Expanded(child: Divider(color: colorScheme.outlineVariant)),
        ],
      ),
    );
  }

  /// 顶栏收起后在标题栏右侧平滑淡入的分P状态胶囊（仅多P视频生效）。
  Widget _buildCollapsedPartPill(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return ValueListenableBuilder<double>(
      valueListenable: _barCollapse,
      builder: (context, progress, _) {
        final visible = progress > 0.55;
        return Obx(() {
          if (!chatCtl.isMultiPart) return const SizedBox.shrink();
          final total = chatCtl.videoParts.length;
          final loadedCount = chatCtl.loadedParts.length;
          final curUnloaded = !chatCtl.isCurrentPartLoaded;
          final requesting = chatCtl.isRequesting.value;
          return IgnorePointer(
            ignoring: !visible,
            child: AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: AnimatedScale(
                scale: visible ? 1.0 : 0.9,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: Material(
                  color: curUnloaded
                      ? colorScheme.primaryContainer
                      : colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(99),
                  child: InkWell(
                    onTap: requesting ? null : _showPartPickerSheet,
                    borderRadius: BorderRadius.circular(99),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(9, 4, 5, 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (curUnloaded) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: colorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            '分P $loadedCount/$total',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: curUnloaded
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSecondaryContainer,
                            ),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: curUnloaded
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSecondaryContainer,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        });
      },
    );
  }

  /// 方案 3（MD3E 精修版）：位于模板栏下方的独立分P上下文条。
  Widget _buildPartContextRibbon(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final loaded = chatCtl.loadedParts;
    final total = chatCtl.videoParts.length;
    final curCid = chatCtl.currentCid;
    final curPage = chatCtl.currentPartPage;
    final curLoaded = chatCtl.isCurrentPartLoaded;
    final requesting = chatCtl.isRequesting.value;
    final loadingPages = chatCtl.loadingPartPages;
    final isLoadingCur = loadingPages.contains(curPage);
    final isBatchLoading =
        loadingPages.isNotEmpty && !(loadingPages.length == 1 && isLoadingCur);
    final newlyAdded = chatCtl.newlyAddedPartPages;
    final isNarrow = MediaQuery.sizeOf(context).width < 375;

    _syncRibbonAfterUpdate(loaded.length);

    final loadedStrip = loaded.isEmpty
        ? Text(
            '尚未载入分P上下文',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colorScheme.outline),
          )
        : ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: _ribbonShowRightFade
                  ? const [Colors.black, Colors.black, Colors.transparent]
                  : const [Colors.black, Colors.black, Colors.black],
              stops: const [0.0, 0.84, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: SingleChildScrollView(
              controller: _ribbonScrollCtl,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < loaded.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _LoadedPartChip(
                      item: loaded[i],
                      isPlaying: loaded[i].cid == curCid,
                      animatePopIn: newlyAdded.contains(loaded[i].page),
                      onTap: () => SmartDialog.showToast(
                        'P${loaded[i].page}《${loaded[i].title}》已在上下文中'
                        '${loaded[i].hasSubtitle ? '' : '（无字幕）'}',
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                ],
              ),
            ),
          );

    return Container(
      color: colorScheme.surfaceContainerLow,
      padding: EdgeInsets.fromLTRB(16, _isCompact ? 1 : 2, 12, _isCompact ? 2 : 4),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 36,
              child: Align(
                alignment: Alignment.centerLeft,
                child: loadedStrip,
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (!curLoaded) ...[
            InkWell(
              onTap: requesting ? null : chatCtl.loadCurrentPartContext,
              borderRadius: BorderRadius.circular(99),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: isLoadingCur
                        ? colorScheme.secondaryContainer
                        : colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(isLoadingCur ? 12 : 99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isLoadingCur) ...[
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '载入 P$curPage',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ] else ...[
                        Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: colorScheme.onPrimaryContainer,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          isNarrow ? 'P$curPage' : '载入 P$curPage',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          InkWell(
            onTap: requesting ? null : _showPartPickerSheet,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Container(
                height: 28,
                padding: const EdgeInsets.fromLTRB(9, 0, 5, 0),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isBatchLoading) ...[
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '载入中',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ] else ...[
                      Text(
                        loaded.isEmpty ? '选P' : '选P ${loaded.length}/$total',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPartPickerSheet() async {
    if (!chatCtl.isMultiPart || chatCtl.isRequesting.value) return;
    final parts = chatCtl.videoParts;
    if (parts.isEmpty) return;

    final selected = await showModalBottomSheet<List<Part>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PartPickerSheet(chatCtl: chatCtl),
    );
    if (selected != null && selected.isNotEmpty) {
      chatCtl.loadPartsContext(selected);
    }
  }

  Widget _buildUserMessage(String content, ThemeData theme) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * (_isCompact ? 0.92 : 0.8),
        ),
        margin: EdgeInsets.symmetric(vertical: _isCompact ? 2 : 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Text(
          content,
          style: TextStyle(
            fontSize: 14,
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantMessage(ChatMessage msg, ThemeData theme) {
    final colorScheme = theme.colorScheme;
    // 既无思考（含只收到空白/标签）也无正文且已停流时不渲染空气泡
    if (!msg.hasReasoning && msg.content.isEmpty && !msg.isStreaming) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * (_isCompact ? 0.95 : 0.85),
            ),
            margin: EdgeInsets.symmetric(vertical: _isCompact ? 2 : 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 思考块是整条助手消息内部第一个子 Widget，不是独立消息
                if (msg.hasReasoning) ...[
                  _ReasoningBlock(
                    msg: msg,
                    onChanged: chatCtl.messages.refresh,
                    onOuterScrollBy: _scrollOuterBy,
                    isOuterAtBottom: () => _isAtBottom,
                    onInnerWheelConsumed: () => _reasoningWheelConsumed = true,
                  ),
                  if (msg.content.isNotEmpty) const SizedBox(height: 8),
                ],
                if (msg.content.isNotEmpty)
                  Builder(
                    builder: (context) {
                      final tracker = chatCtl.isMultiPart
                          ? PartContextTracker(
                              maxPartPage: chatCtl.maxPartPage,
                              defaultPartPage: msg.defaultPartPage,
                            )
                          : null;
                      return SelectionArea(
                        child: MarkdownBody(
                          data: msg.content,
                          blockSyntaxes: [LatexBlockSyntax()],
                          inlineSyntaxes: [
                            LatexInlineSyntax(),
                            TimestampSyntax(tracker: tracker),
                            if (tracker != null)
                              PartContextObserverSyntax(tracker),
                          ],
                          builders: {
                            'latex': LatexElementBuilder(),
                            'timestamp': TimestampBuilder(
                              onTap: _seekToTimestamp,
                            ),
                          },
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(
                          inherit: false,
                          fontSize: 15,
                          height: 1.6,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        h1: TextStyle(
                          inherit: false,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.5,
                        ),
                        h2: TextStyle(
                          inherit: false,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.5,
                        ),
                        h3: TextStyle(
                          inherit: false,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                        h4: TextStyle(
                          inherit: false,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                        h5: TextStyle(
                          inherit: false,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                        h6: TextStyle(
                          inherit: false,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                        a: TextStyle(
                          color: colorScheme.primary,
                          inherit: false,
                        ),
                        blockquote: TextStyle(
                          inherit: false,
                          fontSize: 15,
                          height: 1.6,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        blockquoteDecoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: colorScheme.primary,
                              width: 3,
                            ),
                          ),
                        ),
                        blockquotePadding: const EdgeInsets.only(left: 12),
                        code: TextStyle(
                          inherit: false,
                          fontSize: 13,
                          color: colorScheme.primary,
                          backgroundColor: colorScheme.surfaceContainerHigh,
                        ),
                        codeblockDecoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        codeblockPadding: const EdgeInsets.all(12),
                        listBullet: TextStyle(
                          inherit: false,
                          fontSize: 14,
                          color: colorScheme.primary,
                        ),
                        listIndent: 24,
                        blockSpacing: 8,
                        tableHead: TextStyle(
                          inherit: false,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                        tableBody: TextStyle(
                          inherit: false,
                          fontSize: 14,
                          height: 1.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        tableHeadAlign: TextAlign.center,
                        tableBorder: TableBorder.all(
                          color: colorScheme.outlineVariant,
                        ),
                        tableCellsPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        tableHeadCellsPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        tableHeadCellsDecoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHigh,
                        ),
                        tableCellsDecoration: const BoxDecoration(),
                        tablePadding: const EdgeInsets.only(bottom: 4),
                        checkbox: TextStyle(
                          inherit: false,
                          fontSize: 14,
                          color: colorScheme.primary,
                        ),
                        horizontalRuleDecoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: colorScheme.outlineVariant,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                    },
                  )
                // 流已开始但尚无思考、也无正文时保留原有等待占位
                else if (msg.isStreaming && !msg.hasReasoning)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'AI 正在思考...',
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          // Copy button at bottom-right of bubble, after streaming ends
          if (!msg.isStreaming && msg.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Material(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(16),
                elevation: 2,
                child: InkWell(
                  onTap: () => _copyMessage(msg),
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.copy,
                      size: 16,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatSeekTime(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:'
          '${m.toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _seekToTimestamp(int seconds, {int? partPage}) async {
    try {
      final videoCtl = Get.find<VideoDetailController>(tag: widget.heroTag);
      if (partPage != null && chatCtl.isMultiPart) {
        final targetPart = chatCtl.findPartByPage(partPage);
        if (targetPart == null) {
          SmartDialog.showToast('未找到 P$partPage');
          return;
        }
        if (targetPart.cid != null && targetPart.cid != videoCtl.cid.value) {
          final partDuration = targetPart.duration;
          if (partDuration != null && partDuration > 0 && seconds > partDuration) {
            SmartDialog.showToast('时间戳超出 P$partPage 时长');
            return;
          }
          final ugcIntroCtr = Get.find<UgcIntroController>(tag: widget.heroTag);
          final ok = await ugcIntroCtr.onChangeEpisode(
            targetPart,
            manual: true,
            seekTo: Duration(seconds: seconds),
          );
          if (ok) {
            SmartDialog.showToast(
              '已切换至 P$partPage 并跳转至 ${_formatSeekTime(seconds)}',
            );
          } else {
            SmartDialog.showToast('切换分P失败');
          }
          return;
        }
      }

      final duration = videoCtl.plPlayerController.duration.value;
      if (duration > 0 && seconds > duration) {
        SmartDialog.showToast('时间戳超出视频时长');
        return;
      }
      videoCtl.plPlayerController.seekTo(
        Duration(seconds: seconds),
      );
    } catch (_) {
      SmartDialog.showToast('跳转失败');
    }
  }

  Widget _buildInputBar(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final safeBottom = MediaQuery.of(context).viewPadding.bottom;
    final bottomPadding = bottomInset > 0 ? bottomInset + 4.0 : safeBottom + (_isCompact ? 8.0 : 16.0);
    return Container(
      padding: EdgeInsets.fromLTRB(16, _isCompact ? 4 : 8, 8, bottomPadding),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: RichTextField(
              controller: _inputCtl,
              focusNode: _focusNode,
              maxLines: 3,
              minLines: 1,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: '输入问题继续对话...',
                hintStyle: TextStyle(color: colorScheme.outline),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: _isCompact ? 6 : 10,
                ),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Obx(() {
            final requesting = chatCtl.isRequesting.value;
            return IconButton.filled(
              onPressed: requesting ? chatCtl.cancelRequest : _sendCustomPrompt,
              tooltip: requesting ? '停止生成' : '发送',
              icon: requesting
                  ? SizedBox.square(
                      dimension: 24,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          ),
                          const Icon(Icons.stop_rounded, size: 16),
                        ],
                      ),
                    )
                  : const Icon(Icons.send),
            );
          }),
        ],
      ),
    );
  }
}

/// Renders timestamps as tappable colored text.
class TimestampBuilder extends MarkdownElementBuilder {
  TimestampBuilder({required this.onTap});

  final void Function(int seconds, {int? partPage}) onTap;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final seconds = int.tryParse(element.attributes['seconds'] ?? '') ?? 0;
    final partPage = int.tryParse(element.attributes['part'] ?? '');
    final text = element.textContent;
    final style = (parentStyle ?? const TextStyle()).copyWith(
      color: Theme.of(context).colorScheme.primary,
    );

    return GestureDetector(
      onTap: () => onTap(seconds, partPage: partPage),
      child: Text(text, style: style),
    );
  }
}

/// 上下文条内的已载入分P胶囊，支持新入队时的轻量弹性缩放动效。
class _LoadedPartChip extends StatelessWidget {
  const _LoadedPartChip({
    required this.item,
    required this.isPlaying,
    required this.animatePopIn,
    required this.onTap,
  });

  final LoadedPartContext item;
  final bool isPlaying;
  final bool animatePopIn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final chip = Material(
      color: colorScheme.secondaryContainer,
      shape: StadiumBorder(
        side: isPlaying
            ? BorderSide(
                color: colorScheme.primary.withValues(alpha: 0.72),
                width: 1.2,
              )
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: SizedBox(
          height: 26,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 3),
                Text(
                  'P${item.page}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!animatePopIn) return chip;
    return TweenAnimationBuilder<double>(
      key: ValueKey('part_pop_${item.cid}'),
      tween: Tween(begin: 0.78, end: 1.0),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Transform.scale(
        scale: value,
        child: Opacity(opacity: value.clamp(0.0, 1.0), child: child),
      ),
      child: chip,
    );
  }
}

/// 多P批量选择底部面板（限高 70%，只增不减）。
class _PartPickerSheet extends StatefulWidget {
  const _PartPickerSheet({required this.chatCtl});

  final AiChatController chatCtl;

  @override
  State<_PartPickerSheet> createState() => _PartPickerSheetState();
}

class _PartPickerSheetState extends State<_PartPickerSheet> {
  final Set<int> _selectedCids = <int>{};

  @override
  void initState() {
    super.initState();
    final cur = widget.chatCtl.currentPart;
    if (cur?.cid != null && !widget.chatCtl.isPartLoaded(cur!.cid)) {
      _selectedCids.add(cur.cid!);
    }
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:'
          '${m.toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final chatCtl = widget.chatCtl;
    final parts = chatCtl.videoParts;
    final curCid = chatCtl.currentCid;
    final loadedByCid = {
      for (final item in chatCtl.loadedParts) item.cid: item,
    };
    final unloadedParts = parts
        .where((p) => p.cid != null && !loadedByCid.containsKey(p.cid))
        .toList();
    final allUnloadedSelected = unloadedParts.isNotEmpty &&
        unloadedParts.every((p) => _selectedCids.contains(p.cid));
    final maxHeight = MediaQuery.sizeOf(context).height * 0.70;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '选择要载入上下文的分P',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '已载入 ${loadedByCid.length}/${parts.length} · 只增不减，清空请点「重置」',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 14, 4),
              child: Row(
                children: [
                  Text(
                    unloadedParts.isEmpty
                        ? '全部分P均已载入'
                        : '剩余 ${unloadedParts.length} 个分P可追加',
                    style: TextStyle(fontSize: 12, color: colorScheme.outline),
                  ),
                  const Spacer(),
                  if (unloadedParts.isNotEmpty)
                    Material(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(99),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () {
                          setState(() {
                            if (allUnloadedSelected) {
                              _selectedCids.clear();
                            } else {
                              _selectedCids.addAll(
                                unloadedParts.map((p) => p.cid!),
                              );
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Text(
                            allUnloadedSelected ? '取消全选' : '全选未载入',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                itemCount: parts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final part = parts[index];
                  final cid = part.cid;
                  final page = chatCtl.partPageOf(part, index);
                  final loadedCtx = cid != null ? loadedByCid[cid] : null;
                  final isLoaded = loadedCtx != null;
                  final isSelected = cid != null && _selectedCids.contains(cid);
                  final isPlaying = cid != null && cid == curCid;
                  final title = (part.part?.trim().isNotEmpty ?? false)
                      ? part.part!.trim()
                      : '第$page分P';
                  final dur = _formatDuration(part.duration);

                  return Material(
                    color: isLoaded
                        ? colorScheme.surfaceContainerLow
                        : isSelected
                            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                            : colorScheme.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isLoaded
                            ? Colors.transparent
                            : isSelected
                                ? colorScheme.primary
                                : colorScheme.outlineVariant,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: (isLoaded || cid == null)
                          ? null
                          : () {
                              setState(() {
                                if (!_selectedCids.remove(cid)) {
                                  _selectedCids.add(cid);
                                }
                              });
                            },
                      child: Opacity(
                        opacity: isLoaded ? 0.62 : 1.0,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: isLoaded
                                      ? colorScheme.outline
                                      : isSelected
                                          ? colorScheme.primary
                                          : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isLoaded
                                        ? colorScheme.outline
                                        : isSelected
                                            ? colorScheme.primary
                                            : colorScheme.outline,
                                    width: 1.6,
                                  ),
                                ),
                                child: (isLoaded || isSelected)
                                    ? Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: isLoaded
                                            ? colorScheme.surface
                                            : colorScheme.onPrimary,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'P$page · $title',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (dur.isNotEmpty)
                                          Text(
                                            dur,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: colorScheme.outline,
                                            ),
                                          ),
                                        if (isPlaying)
                                          _PartMiniTag(
                                            label: '正在播放',
                                            bg: colorScheme.primaryContainer,
                                            fg: colorScheme.onPrimaryContainer,
                                          ),
                                        if (isLoaded)
                                          _PartMiniTag(
                                            label: '已载入',
                                            bg: colorScheme
                                                .surfaceContainerHighest,
                                            fg: colorScheme.onSurfaceVariant,
                                          ),
                                        if (isLoaded && !loadedCtx.hasSubtitle)
                                          _PartMiniTag(
                                            label: '无字幕',
                                            bg: colorScheme.errorContainer,
                                            fg: colorScheme.onErrorContainer,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedCids.isEmpty
                            ? '勾选未载入的分P以批量追加'
                            : '已勾选 ${_selectedCids.length} 个分P'
                                '${_selectedCids.length >= 3 ? '（文本可能较长）' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _selectedCids.length >= 3
                              ? colorScheme.primary
                              : colorScheme.outline,
                          fontWeight: _selectedCids.length >= 3
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _selectedCids.isEmpty
                          ? null
                          : () {
                              final chosen = parts
                                  .where(
                                    (p) =>
                                        p.cid != null &&
                                        _selectedCids.contains(p.cid),
                                  )
                                  .toList();
                              Navigator.of(context).pop(chosen);
                            },
                      child: Text(
                        _selectedCids.isEmpty
                            ? '载入已选'
                            : '载入已选 (${_selectedCids.length})',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PartMiniTag extends StatelessWidget {
  const _PartMiniTag({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

/// 助手消息内的思考块（不拆成独立消息）。
///
/// 两套独立状态：
/// - 形态 [ChatMessage.isReasoningExpanded]：true=卡片，false=胶囊
/// - 高度档 [ChatMessage.isReasoningFullHeight]：false=限高 120（内容框内局部
///   滚动），true=放开（无内层滚动，整段跟着对话列表走）
class _ReasoningBlock extends StatefulWidget {
  const _ReasoningBlock({
    required this.msg,
    required this.onChanged,
    required this.onOuterScrollBy,
    required this.isOuterAtBottom,
    required this.onInnerWheelConsumed,
  });

  final ChatMessage msg;
  final VoidCallback onChanged;

  /// 内层滚到顶/底后，把剩余位移交给外层对话列表
  final void Function(double delta) onOuterScrollBy;

  /// 外层对话列表是否贴着底部
  final bool Function() isOuterAtBottom;

  /// 限高档滚轮由内层消费时通知页面，避免外层同时滚动
  final VoidCallback onInnerWheelConsumed;

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  /// 限高档高度（逻辑像素），紧凑布局同样使用 120
  static const double _limitedHeight = 120;

  /// 贴底判定，复用 P0 的 100 像素阈值
  static const double _bottomThreshold = 100;

  final _innerCtl = ScrollController();

  /// 内层是否贴着底部：贴着时新字到达后内层自动滚到最新
  bool _innerFollowing = true;

  /// 待执行的内层定位：落到最新 / 回到顶部
  bool _jumpInnerToLatest = false;
  bool _resetInnerToTop = false;

  @override
  void initState() {
    super.initState();
    _innerCtl.addListener(_onInnerScroll);
  }

  @override
  void dispose() {
    _innerCtl
      ..removeListener(_onInnerScroll)
      ..dispose();
    super.dispose();
  }

  void _onInnerScroll() {
    if (!_innerCtl.hasClients) return;
    final position = _innerCtl.position;
    _innerFollowing =
        position.maxScrollExtent - position.pixels <= _bottomThreshold;
  }

  @override
  void didUpdateWidget(covariant _ReasoningBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.msg.isReasoningExpanded) {
      _jumpInnerToLatest = false;
      _resetInnerToTop = false;
      return;
    }
    if (widget.msg.isReasoningFullHeight &&
        !_jumpInnerToLatest &&
        !_resetInnerToTop) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncInnerScroll());
  }

  /// 限高档流式跟随与点击切换后的内层定位，只在限高档生效
  void _syncInnerScroll() {
    if (!mounted || !_innerCtl.hasClients) return;
    if (!widget.msg.isReasoningExpanded || widget.msg.isReasoningFullHeight) {
      return;
    }
    if (_jumpInnerToLatest || _resetInnerToTop) {
      final toLatest = _jumpInnerToLatest;
      _jumpInnerToLatest = false;
      _resetInnerToTop = false;
      final position = _innerCtl.position;
      final target = toLatest
          ? position.maxScrollExtent
          : position.minScrollExtent;
      if (target != position.pixels) _innerCtl.jumpTo(target);
      return;
    }
    // 贴着内层底部才跟随新字，用户上滑后暂停，回到底部附近后恢复
    if (!_innerFollowing) return;
    final position = _innerCtl.position;
    if (position.pixels < position.maxScrollExtent) {
      _innerCtl.jumpTo(position.maxScrollExtent);
    }
  }

  /// Header 点击：
  /// - 思考中且正文仍空：只切换高度档，不收成胶囊
  /// - 正文已出现：收成胶囊，回看结束后再点即收起
  /// - 流已结束且始终没有正文：放开高度档时收成胶囊，限高时先放开
  void _onHeaderTap() {
    final msg = widget.msg;
    if (msg.content.isNotEmpty) {
      _collapseToCapsule();
    } else if (msg.isStreaming) {
      _toggleHeight();
    } else if (msg.isReasoningFullHeight) {
      _collapseToCapsule();
    } else {
      _toggleHeight();
    }
  }

  /// 限高 ↔ 放开，形态保持卡片
  void _toggleHeight() {
    final msg = widget.msg;
    if (msg.isReasoningFullHeight) {
      // 外层贴底才让内层落到最新
      msg.isReasoningFullHeight = false;
      if (widget.isOuterAtBottom()) {
        _jumpInnerToLatest = true;
      } else {
        _jumpInnerToLatest = false;
        _resetInnerToTop = false;
      }
    } else {
      // 切换前内层贴底才补偿一次滚动，把最新思考滚进可见区
      final wasAtBottom = _innerCtl.hasClients && _innerFollowing;
      final growth =
          _innerCtl.hasClients ? _innerCtl.position.maxScrollExtent : 0.0;
      msg.isReasoningFullHeight = true;
      if (wasAtBottom && growth > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onOuterScrollBy(growth);
        });
      }
    }
    widget.onChanged();
  }

  /// 收成胶囊：只改形态，不改高度档
  void _collapseToCapsule() {
    widget.msg.isReasoningExpanded = false;
    _jumpInnerToLatest = false;
    _resetInnerToTop = false;
    widget.onChanged();
  }

  /// 整条胶囊点击：形态改回卡片、高度档放开，从思考内容顶部开始回看
  void _onCapsuleTap() {
    widget.msg
      ..isReasoningExpanded = true
      ..isReasoningFullHeight = true;
    _resetInnerToTop = true;
    _jumpInnerToLatest = false;
    widget.onChanged();
  }

  /// 限高档滚轮先滚内层，只有内层还能滚时才消费本次事件
  void _onInnerPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_innerCtl.hasClients) return;
    final delta = event.scrollDelta.dy;
    if (delta == 0) return;
    final position = _innerCtl.position;
    final canScroll = delta > 0
        ? position.pixels < position.maxScrollExtent
        : position.pixels > position.minScrollExtent;
    if (canScroll) widget.onInnerWheelConsumed();
  }

  /// 限高档内层滚到顶/底后继续同方向滚动，把剩余位移交给外层对话列表
  bool _onInnerScrollNotification(ScrollNotification notification) {
    if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      widget.onOuterScrollBy(notification.overscroll);
    }
    return false;
  }

  String get _title =>
      '思考了 ${widget.msg.reasoningSeconds.toStringAsFixed(1)} 秒';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      alignment: Alignment.topLeft,
      child: widget.msg.isReasoningExpanded
          ? _buildCard(theme, colorScheme)
          : _buildCapsule(colorScheme),
    );
  }

  Widget _buildCapsule(ColorScheme colorScheme) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: _onCapsuleTap,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 30,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 18,
                    color: colorScheme.outline,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _title,
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.outline,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: colorScheme.outline,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 卡片形态：Header 只切换高度档，内容区只负责滚动和划词
  Widget _buildCard(ThemeData theme, ColorScheme colorScheme) {
    final fullHeight = widget.msg.isReasoningFullHeight;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: _onHeaderTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 18,
                    color: colorScheme.outline,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _title,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.outline,
                      ),
                    ),
                  ),
                  Icon(
                    fullHeight
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: colorScheme.outline,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Divider(
            height: 1,
            thickness: 1,
            color: colorScheme.outline.withValues(alpha: 0.1),
          ),
          const SizedBox(height: 6),
          _buildContent(theme, colorScheme),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeData theme, ColorScheme colorScheme) {
    final text = Container(
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: colorScheme.primary, width: 2),
        ),
      ),
      child: SelectionArea(
        child: Text(
          widget.msg.reasoningContent,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: theme.hintColor,
          ),
        ),
      ),
    );
    // 放开高度档没有内层滚动，整段跟着对话列表走
    if (widget.msg.isReasoningFullHeight) return text;
    return NotificationListener<ScrollNotification>(
      onNotification: _onInnerScrollNotification,
      child: Listener(
        onPointerSignal: _onInnerPointerSignal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _limitedHeight),
          child: SingleChildScrollView(
            controller: _innerCtl,
            physics: const ClampingScrollPhysics(),
            child: text,
          ),
        ),
      ),
    );
  }
}
