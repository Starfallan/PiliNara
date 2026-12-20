import 'dart:async';

import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/ai_chat/models.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/services/ai_chat/ai_chat_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class AiChatController extends GetxController {
  final messages = <ChatMessage>[].obs;
  final isRequesting = false.obs;
  final subtitleWarning = false.obs;
  final hasVideoContext = false.obs;

  /// 多P场景下已载入上下文的分P列表（按分P序号升序，只增不减，重置时清空）。
  final loadedParts = <LoadedPartContext>[].obs;

  /// 当前正在拉取字幕的分P序号集合，用于上下文条的局部加载态展示。
  final loadingPartPages = <int>{}.obs;

  /// 最近一次追加成功的分P序号集合，用于触发新入队胶囊的弹性入场动效。
  final newlyAddedPartPages = <int>{}.obs;

  final String heroTag;
  late final VideoDetailController _videoCtl;

  AiChatController({required this.heroTag});

  // --- Dynamic system prompts ---
  static const _systemPromptA =
      '你是一个智能问答助手。当前对话尚未关联任何视频内容。请使用你的通用知识库回答用户的问题。'
      '如果用户的提问明确指向某个特定视频的内容（如"视频里说了什么"），'
      '请委婉地提示用户：『抱歉，您还没有载入视频信息，请先点击【载入上下文】按钮补充上下文。』';

  static const _systemPromptB =
      '你是一个视频内容分析与互动学习助手。当前对话已成功关联视频上下文。请严格基于注入的视频内容解答用户的疑问。\n'
      '要求：\n'
      '1. 回复语言为中文，使用 Markdown 格式。\n'
      '2. 只要输出内容涉及到具体的视频时间点，必须统一使用 [mm:ss] 或 [hh:mm:ss] 格式。'
      '时间戳前后必须保留一个空格。时间段请使用 [开始] - [结束] 格式。'
      '严禁用代码块或反引号包裹时间戳（如 `[03:12]` 是错误的）。\n'
      '3. 如果用户询问的概念超出了视频本身的信息范围，请勿提示无法分析，'
      '而是主动调用通用知识补充解答，并在该段落前明确声明：'
      '『*视频中未提及此概念，为您补充相关背景知识：*』\n'
      '4. 【无字幕兜底策略】：如果你发现系统注入的"字幕"数据缺失（标记为"【警告：当前视频未提供字幕数据】"），'
      '请仅基于"标题"和"简介"进行分析，并在回复开头醒目地提示用户：'
      '『⚠️ 当前视频未提取到字幕，以下分析仅基于视频标题与简介：』。'
      '切勿捏造或猜测视频内部的画面与台词。';

  static const _systemPromptMultiPart =
      '你是一个多P视频内容分析与互动学习助手。当前系统消息已提供视频总标题、简介与完整分P目录；'
      '各分P的字幕内容会在后续对话流中随用户需要以『【已载入分P上下文】』陆续注入。\n'
      '要求：\n'
      '1. 回复语言为中文，使用 Markdown 格式。\n'
      '2. 严格基于已注入的分P字幕和视频目录作答，切勿捏造尚未注入分P的具体台词或画面；'
      '如果用户问及尚未载入的分P，可结合分P目录告知对应分P位置并提示用户载入该分P以深入分析。\n'
      '3. 【跨P时间戳规范】：只要输出内容涉及具体的视频时间点，必须统一使用 [P编号 mm:ss] 或 [P编号 hh:mm:ss] 格式'
      '（例如 [P2 03:12]、[P1 01:05:20]），前后必须保留一个空格；'
      '时间段请使用 [P2 03:12] - [P2 05:00] 格式；严禁用代码块或反引号包裹时间戳。\n'
      '4. 如果用户询问的概念超出了视频本身的信息范围，请主动调用通用知识补充解答，并在该段落前明确声明：'
      '『*视频中未提及此概念，为您补充相关背景知识：*』\n'
      '5. 【无字幕兜底策略】：如果某个已载入分P标记为"【警告：当前分P未提供字幕数据】"，'
      '对该分P请仅基于视频标题、简介及该分P标题作答，并在回复中明确提示该分P未提取到字幕，切勿捏造台词。';

  static const int _batchFetchConcurrency = 3;

  // --- Cached video context for system message injection ---
  String? _cachedVideoContext;
  String? _cachedMultiPartBaseContext;
  int _contextLoadIndex = -1;
  CancelToken? _requestToken;
  ChatMessage? _responseMessage;

  /// 已载入但尚未经过分析/提问消费的分P序号（用于选项A「分析」自动聚焦最新批次）。
  final List<int> _pendingFocusPartPages = [];

  // --- 思考耗时计时器（约 100ms 刷新，正文首字或流结束时冻结）---
  Timer? _reasoningTimer;
  ChatMessage? _reasoningTimerMsg;

  // --- 长文本提示自动收起计时器 ---
  Timer? _subtitleWarningTimer;

  @override
  void onInit() {
    super.onInit();
    _videoCtl = Get.find<VideoDetailController>(tag: heroTag);
  }

  @override
  void onClose() {
    cancelRequest();
    _stopReasoningTimer();
    _hideSubtitleWarning();
    super.onClose();
  }

  void _showSubtitleWarning() {
    _subtitleWarningTimer?.cancel();
    subtitleWarning.value = true;
    _subtitleWarningTimer = Timer(const Duration(seconds: 4), () {
      if (!isClosed) subtitleWarning.value = false;
    });
  }

  void _hideSubtitleWarning() {
    _subtitleWarningTimer?.cancel();
    _subtitleWarningTimer = null;
    subtitleWarning.value = false;
  }

  UgcIntroController? get _ugcIntroCtl =>
      Get.isRegistered<UgcIntroController>(tag: heroTag)
      ? Get.find<UgcIntroController>(tag: heroTag)
      : null;

  bool get hasSubtitles => _videoCtl.subtitles.isNotEmpty;

  /// 当前视频的全部分P列表（响应式读取 `videoDetail.value.pages`）。
  List<Part> get videoParts => _ugcIntroCtl?.videoDetail.value.pages ?? const [];

  /// 是否为多P视频（严格只在 pages.length > 1 时启用多P UI 与协议）。
  bool get isMultiPart => videoParts.length > 1;

  /// 当前正在播放的 cid（响应式）。
  int get currentCid => _videoCtl.cid.value;

  /// 当前正在播放的分P对象。
  Part? get currentPart {
    final parts = videoParts;
    if (parts.isEmpty) return null;
    final cid = currentCid;
    return parts.firstWhereOrNull((p) => p.cid == cid) ?? parts.first;
  }

  int partPageOf(Part part, [int? fallbackIndex]) {
    if (part.page != null && part.page! > 0) return part.page!;
    if (fallbackIndex != null) return fallbackIndex + 1;
    final idx = videoParts.indexOf(part);
    return idx >= 0 ? idx + 1 : 1;
  }

  int get currentPartPage {
    final parts = videoParts;
    if (parts.isEmpty) return 1;
    final cid = currentCid;
    final idx = parts.indexWhere((p) => p.cid == cid);
    if (idx >= 0) return partPageOf(parts[idx], idx);
    return partPageOf(parts.first, 0);
  }

  int get maxPartPage {
    final parts = videoParts;
    if (parts.isEmpty) return 1;
    var maxPage = parts.length;
    for (var i = 0; i < parts.length; i++) {
      final p = partPageOf(parts[i], i);
      if (p > maxPage) maxPage = p;
    }
    return maxPage;
  }

  Part? findPartByPage(int page) {
    final parts = videoParts;
    if (parts.isEmpty || page < 1) return null;
    for (var i = 0; i < parts.length; i++) {
      if (partPageOf(parts[i], i) == page) return parts[i];
    }
    if (page <= parts.length) return parts[page - 1];
    return null;
  }

  bool isPartLoaded(int? cid) =>
      cid != null && loadedParts.any((e) => e.cid == cid);

  bool get isCurrentPartLoaded {
    if (!isMultiPart) return hasVideoContext.value;
    return isPartLoaded(currentCid);
  }

  int get totalLoadedChars =>
      loadedParts.fold<int>(0, (sum, e) => sum + e.charCount);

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

  String _buildVideoInfo() {
    String info = '';
    try {
      final videoDetail = _ugcIntroCtl?.videoDetail.value;
      final title = videoDetail?.title;
      final desc = videoDetail?.desc;
      if (title != null && title.isNotEmpty) {
        info = '视频标题：$title\n';
      }
      if (desc != null && desc.isNotEmpty) {
        info += '视频简介：$desc\n';
      }
      if (info.isNotEmpty) info += '\n';
    } catch (_) {}
    return info;
  }

  String _buildMultiPartBaseContext() {
    final sb = StringBuffer(_buildVideoInfo());
    final parts = videoParts;
    if (parts.isNotEmpty) {
      sb.writeln('## 分P目录（共 ${parts.length} 个分P）');
      for (var i = 0; i < parts.length; i++) {
        final p = parts[i];
        final page = partPageOf(p, i);
        final title = (p.part?.trim().isNotEmpty ?? false)
            ? p.part!.trim()
            : '第$page分P';
        final dur = _formatDuration(p.duration);
        sb.writeln(dur.isNotEmpty ? '- P$page [$dur] $title' : '- P$page $title');
      }
    }
    return sb.toString().trimRight();
  }

  /// 单P：只载入上下文，不请求 AI；多P：载入当前播放分P。
  Future<void> loadVideoContext() async {
    if (isMultiPart) {
      await loadCurrentPartContext();
      return;
    }
    if (hasVideoContext.value) return;
    await _runRequest(loadContext: true, errorPrefix: '载入失败');
  }

  /// 多P快捷入口：一键载入当前正在播放的分P。
  Future<void> loadCurrentPartContext() async {
    final part = currentPart;
    if (part == null) return;
    if (isPartLoaded(part.cid)) return;
    await loadPartsContext([part]);
  }

  /// 多P批量入口：将选中的未载入分P追加进上下文流。
  Future<void> loadPartsContext(List<Part> parts) async {
    if (!isMultiPart) {
      await loadVideoContext();
      return;
    }
    final targets = parts
        .where((p) => p.cid != null && !isPartLoaded(p.cid))
        .toList();
    if (targets.isEmpty) {
      SmartDialog.showToast('所选分P均已载入');
      return;
    }
    await _runRequest(partsToLoad: targets, errorPrefix: '载入失败');
  }

  Future<void> _loadVideoContext(CancelToken token) async {
    final videoInfo = _buildVideoInfo();
    final hasSubs = hasSubtitles;
    String? subtitleText;

    if (hasSubs) {
      final subtitle = _videoCtl.subtitles.first;
      final body = await VideoHttp.fetchSubtitleBody(
        subtitle.subtitleUrl!,
        cancelToken: token,
      );
      if (!_isCurrentRequest(token)) return;
      if (body == null || body.isEmpty) {
        SmartDialog.showToast('获取字幕数据失败');
        return;
      }
      final processed = VideoHttp.preprocessSubtitlesForAi(body);
      subtitleText = processed.text;
      if (processed.isTooLong) {
        _showSubtitleWarning();
      } else {
        _hideSubtitleWarning();
      }
    }

    if (!_isCurrentRequest(token)) return;
    _cachedVideoContext = _assembleVideoContext(videoInfo, subtitleText);
    hasVideoContext.value = true;

    _contextLoadIndex = messages.length;
    messages.add(ChatMessage(role: 'system', content: '', isDivider: true));
    if (!hasSubs) {
      messages.add(ChatMessage(
        role: 'assistant',
        content: '⚠️ 已载入视频标题与简介。由于未获取到字幕，AI 分析深度可能受限，请提问。',
        isLocalNotice: true,
      ));
    }
  }

  /// 拉取单个分P的字幕文本。区分「明确无字幕」与「网络/接口异常」。
  Future<
    ({
      Part part,
      int page,
      String title,
      bool failed,
      bool hasSubtitle,
      String? subtitleText,
      int charCount,
    })
  >
  _fetchPartSubtitle(Part part, int page, CancelToken token) async {
    final title = (part.part?.trim().isNotEmpty ?? false)
        ? part.part!.trim()
        : '第$page分P';
    final cid = part.cid;
    if (cid == null) {
      return (
        part: part,
        page: page,
        title: title,
        failed: true,
        hasSubtitle: false,
        subtitleText: null,
        charCount: 0,
      );
    }

    try {
      String? subtitleUrl;
      if (cid == _videoCtl.cid.value && _videoCtl.subtitles.isNotEmpty) {
        subtitleUrl = _videoCtl.subtitles.first.subtitleUrl;
      } else {
        final playInfoRes = await VideoHttp.playInfo(
          bvid: _videoCtl.bvid,
          cid: cid,
          cancelToken: token,
        );
        if (!_isCurrentRequest(token)) {
          return (
            part: part,
            page: page,
            title: title,
            failed: true,
            hasSubtitle: false,
            subtitleText: null,
            charCount: 0,
          );
        }
        if (playInfoRes case Success(:final response)) {
          final subs = response.subtitle?.subtitles;
          if (subs != null && subs.isNotEmpty) {
            subtitleUrl = subs.first.subtitleUrl;
          } else if (!Accounts.heartbeat.isLogin) {
            final dmRes = await DmGrpc.dmView(_videoCtl.aid, cid);
            if (!_isCurrentRequest(token)) {
              return (
                part: part,
                page: page,
                title: title,
                failed: true,
                hasSubtitle: false,
                subtitleText: null,
                charCount: 0,
              );
            }
            if (dmRes case Success(:final response)) {
              subtitleUrl = DmGrpc.dmViewToSubtitle(response)?.firstOrNull?.subtitleUrl;
            } else {
              return (
                part: part,
                page: page,
                title: title,
                failed: true,
                hasSubtitle: false,
                subtitleText: null,
                charCount: 0,
              );
            }
          }
        } else {
          return (
            part: part,
            page: page,
            title: title,
            failed: true,
            hasSubtitle: false,
            subtitleText: null,
            charCount: 0,
          );
        }
      }

      if (subtitleUrl == null || subtitleUrl.isEmpty) {
        return (
          part: part,
          page: page,
          title: title,
          failed: false,
          hasSubtitle: false,
          subtitleText: null,
          charCount: 0,
        );
      }

      final body = await VideoHttp.fetchSubtitleBody(
        subtitleUrl,
        cancelToken: token,
      );
      if (!_isCurrentRequest(token)) {
        return (
          part: part,
          page: page,
          title: title,
          failed: true,
          hasSubtitle: false,
          subtitleText: null,
          charCount: 0,
        );
      }
      if (body == null || body.isEmpty) {
        return (
          part: part,
          page: page,
          title: title,
          failed: true,
          hasSubtitle: false,
          subtitleText: null,
          charCount: 0,
        );
      }

      final processed = VideoHttp.preprocessSubtitlesForAi(body);
      return (
        part: part,
        page: page,
        title: title,
        failed: false,
        hasSubtitle: processed.text.isNotEmpty,
        subtitleText: processed.text,
        charCount: processed.text.length,
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      return (
        part: part,
        page: page,
        title: title,
        failed: true,
        hasSubtitle: false,
        subtitleText: null,
        charCount: 0,
      );
    } catch (_) {
      return (
        part: part,
        page: page,
        title: title,
        failed: true,
        hasSubtitle: false,
        subtitleText: null,
        charCount: 0,
      );
    }
  }

  /// 并发受限地批量拉取多个分P上下文并追加到对话流（不截断已有分P历史）。
  Future<bool> _loadMultiPartContexts(
    List<Part> rawParts,
    CancelToken token, {
    bool showNoSubtitleNotice = true,
  }) async {
    final entries = <({Part part, int page})>[];
    final seenCid = <int>{};
    for (final p in rawParts) {
      final cid = p.cid;
      if (cid == null || isPartLoaded(cid) || !seenCid.add(cid)) continue;
      entries.add((part: p, page: partPageOf(p)));
    }
    if (entries.isEmpty) return true;
    entries.sort((a, b) => a.page.compareTo(b.page));

    loadingPartPages.addAll(entries.map((e) => e.page));
    try {
      final results = List<
        ({
          Part part,
          int page,
          String title,
          bool failed,
          bool hasSubtitle,
          String? subtitleText,
          int charCount,
        })?
      >.filled(entries.length, null);

      var cursor = 0;
      final workerCount = entries.length < _batchFetchConcurrency
          ? entries.length
          : _batchFetchConcurrency;

      Future<void> runWorker() async {
        while (true) {
          if (!_isCurrentRequest(token)) return;
          final index = cursor++;
          if (index >= entries.length) return;
          final entry = entries[index];
          results[index] = await _fetchPartSubtitle(
            entry.part,
            entry.page,
            token,
          );
        }
      }

      await Future.wait(List.generate(workerCount, (_) => runWorker()));
      if (!_isCurrentRequest(token)) return false;

      final succeeded = results
          .whereType<
            ({
              Part part,
              int page,
              String title,
              bool failed,
              bool hasSubtitle,
              String? subtitleText,
              int charCount,
            })
          >()
          .where((r) => !r.failed)
          .toList();
      final failedCount = entries.length - succeeded.length;

      if (succeeded.isEmpty) {
        SmartDialog.showToast('获取分P字幕信息失败，请重试');
        return false;
      }

      final isFirstLoad = !hasVideoContext.value;
      if (isFirstLoad) {
        _cachedMultiPartBaseContext = _buildMultiPartBaseContext();
        _contextLoadIndex = messages.length;
        hasVideoContext.value = true;
      }

      final payloadBuf = StringBuffer();
      for (final item in succeeded) {
        if (payloadBuf.isNotEmpty) payloadBuf.writeln();
        final dur = _formatDuration(item.part.duration);
        payloadBuf.writeln(
          dur.isNotEmpty
              ? '### P${item.page}：${item.title}（时长 $dur）'
              : '### P${item.page}：${item.title}',
        );
        if (item.hasSubtitle && item.subtitleText != null) {
          payloadBuf.writeln(item.subtitleText);
        } else {
          payloadBuf.writeln('【警告：当前分P未提供字幕数据】');
        }

        loadedParts.add(
          LoadedPartContext(
            cid: item.part.cid!,
            page: item.page,
            title: item.title,
            durationSeconds: item.part.duration,
            hasSubtitle: item.hasSubtitle,
            charCount: item.charCount,
          ),
        );
        if (!_pendingFocusPartPages.contains(item.page)) {
          _pendingFocusPartPages.add(item.page);
        }
      }
      loadedParts.sort((a, b) => a.page.compareTo(b.page));
      _pendingFocusPartPages.sort();

      final addedPages = succeeded.map((e) => e.page).toSet();
      newlyAddedPartPages
        ..clear()
        ..addAll(addedPages);

      if (totalLoadedChars > 20000) {
        _showSubtitleWarning();
      } else {
        _hideSubtitleWarning();
      }

      final dividerText = _formatMultiPartDivider(
        succeeded,
        isFirstLoad: isFirstLoad,
      );
      messages.add(
        ChatMessage(
          role: 'system',
          content: '',
          isDivider: true,
          dividerText: dividerText,
          contextPayload: payloadBuf.toString().trimRight(),
        ),
      );

      if (failedCount > 0) {
        SmartDialog.showToast(
          '已载入 ${succeeded.length} 个分P，另有 $failedCount 个分P拉取失败',
        );
      } else if (showNoSubtitleNotice &&
          succeeded.length == 1 &&
          !succeeded.first.hasSubtitle) {
        messages.add(
          ChatMessage(
            role: 'assistant',
            content:
                '⚠️ P${succeeded.first.page}《${succeeded.first.title}》未提取到字幕，已仅载入分P标题与视频简介。',
            isLocalNotice: true,
            defaultPartPage: succeeded.first.page,
          ),
        );
      }
      return true;
    } finally {
      if (identical(_requestToken, token)) {
        loadingPartPages.removeAll(entries.map((e) => e.page));
      }
    }
  }

  String _formatMultiPartDivider(
    List<
      ({
        Part part,
        int page,
        String title,
        bool failed,
        bool hasSubtitle,
        String? subtitleText,
        int charCount,
      })
    >
    succeeded, {
    required bool isFirstLoad,
  }) {
    final prefix = isFirstLoad ? '已载入目录及 ' : '已追加 ';
    if (succeeded.length == 1) {
      final item = succeeded.first;
      final suffix = item.hasSubtitle ? '' : '（无字幕）';
      return '${prefix}P${item.page}：${item.title}$suffix';
    }
    final labels = succeeded.map((e) => 'P${e.page}').join('、');
    final noSubCount = succeeded.where((e) => !e.hasSubtitle).length;
    final suffix = noSubCount > 0 ? '（含 $noSubCount 个无字幕）' : '';
    return '$prefix$labels（共 ${succeeded.length} 个分P）$suffix';
  }

  /// Assemble the video context string for system message injection (single-part).
  String _assembleVideoContext(String videoInfo, String? subtitleText) {
    final sb = StringBuffer();
    if (videoInfo.isNotEmpty) sb.write(videoInfo);
    if (subtitleText != null && subtitleText.isNotEmpty) {
      sb
        ..writeln('## 字幕内容')
        ..writeln(subtitleText);
    } else {
      sb.writeln('## 字幕内容\n【警告：当前视频未提供字幕数据】');
    }
    return sb.toString();
  }

  /// Start analysis with a template prompt.
  ///
  /// 多P模式下采用选项 A：若当前播放分P尚未载入，先自动补导当前分P再发送模板。
  Future<void> startAnalysis(String templatePrompt, {String? templateName}) {
    if (isMultiPart) {
      final cur = currentPart;
      final needAutoLoad = cur != null && !isPartLoaded(cur.cid);
      return _runRequest(
        prompt: templatePrompt,
        templateName: templateName,
        isTemplateAnalysis: true,
        partsToLoad: needAutoLoad ? [cur] : null,
        errorPrefix: '分析失败',
      );
    }
    return _runRequest(
      prompt: templatePrompt,
      templateName: templateName,
      isTemplateAnalysis: true,
      loadContext: true,
      errorPrefix: '分析失败',
    );
  }

  /// Send a follow-up message.
  Future<void> sendFollowUp(String text) async {
    if (text.trim().isEmpty) return;
    await _runRequest(prompt: text.trim(), errorPrefix: '请求失败');
  }

  bool _isCurrentRequest(CancelToken token) =>
      identical(_requestToken, token) && !token.isCancelled && !isClosed;

  ({String? apiContent, int? defaultPartPage}) _resolveMultiPartPromptScope(
    String prompt, {
    required bool isTemplateAnalysis,
  }) {
    if (!isMultiPart || !hasVideoContext.value) {
      return (apiContent: null, defaultPartPage: null);
    }

    if (isTemplateAnalysis) {
      final focusPages = _pendingFocusPartPages.isNotEmpty
          ? List<int>.from(_pendingFocusPartPages)
          : (isCurrentPartLoaded ? [currentPartPage] : <int>[]);
      _pendingFocusPartPages.clear();

      if (focusPages.length == 1) {
        final page = focusPages.first;
        final ctx = loadedParts.firstWhereOrNull((e) => e.page == page);
        final label = ctx != null ? 'P$page《${ctx.title}》' : 'P$page';
        return (
          apiContent: '请重点针对 $label 执行以下分析任务（如与此前已载入分P有关联可适当对照）：\n\n$prompt',
          defaultPartPage: page,
        );
      }
      if (focusPages.length > 1) {
        final labels = focusPages.map((p) => 'P$p').join('、');
        return (
          apiContent: '请重点针对最新载入的 $labels 执行以下分析任务（如与此前已载入分P有关联可适当对照）：\n\n$prompt',
          defaultPartPage: null,
        );
      }
    } else {
      _pendingFocusPartPages.clear();
    }

    return (
      apiContent: null,
      defaultPartPage: loadedParts.length == 1 ? loadedParts.first.page : null,
    );
  }

  Future<void> _runRequest({
    String? prompt,
    String? templateName,
    bool isTemplateAnalysis = false,
    bool loadContext = false,
    List<Part>? partsToLoad,
    required String errorPrefix,
  }) async {
    if (_requestToken != null || isClosed) return;
    final token = CancelToken();
    _requestToken = token;
    isRequesting.value = true;
    var removeEmpty = false;

    try {
      if (partsToLoad != null && partsToLoad.isNotEmpty) {
        final ok = await _loadMultiPartContexts(
          partsToLoad,
          token,
          showNoSubtitleNotice: prompt == null,
        );
        if (!_isCurrentRequest(token) || !ok) return;
      } else if (loadContext && !hasVideoContext.value) {
        await _loadVideoContext(token);
        if (!_isCurrentRequest(token) || !hasVideoContext.value) return;
      }
      if (prompt == null || !_isCurrentRequest(token)) return;

      final scope = _resolveMultiPartPromptScope(
        prompt,
        isTemplateAnalysis: isTemplateAnalysis,
      );

      final response = ChatMessage(
        role: 'assistant',
        content: '',
        isStreaming: true,
        defaultPartPage: scope.defaultPartPage,
      );
      _responseMessage = response;
      messages.addAll([
        ChatMessage(
          role: 'user',
          content: prompt,
          templateName: templateName,
          apiContent: scope.apiContent,
        ),
        response,
      ]);

      await _streamResponse(token, response);
    } catch (e) {
      if (_isCurrentRequest(token)) {
        removeEmpty = true;
        if (e is! DioException || !CancelToken.isCancel(e)) {
          SmartDialog.showToast('$errorPrefix: $e');
        }
      }
    } finally {
      _finishRequest(token, removeEmpty: removeEmpty);
    }
  }

  void cancelRequest() {
    final token = _requestToken;
    if (token == null) return;
    token.cancel('用户停止请求');
    _finishRequest(token, removeEmpty: true);
  }

  void _finishRequest(CancelToken token, {bool removeEmpty = false}) {
    // 停止后可以立即重发，旧请求的 finally 不能结束新请求。
    if (!identical(_requestToken, token)) return;
    final response = _responseMessage;
    _requestToken = null;
    _responseMessage = null;
    loadingPartPages.clear();
    if (response != null) {
      response.isStreaming = false;
      _freezeReasoningDuration(response);
      if (removeEmpty && response.content.isEmpty && !response.hasReasoning) {
        messages.remove(response);
      } else {
        messages.refresh();
      }
    }
    isRequesting.value = false;
  }

  List<Map<String, String>> _buildOutboundMessages() {
    final startIdx = _contextLoadIndex >= 0 ? _contextLoadIndex : 0;

    // 多P已载入模式：单条开头 system（规则 + 总标题简介 + 完整分P目录），
    // 分P字幕按时间线合并附着到紧随其后的 user 消息开头，保证不出现连续 user。
    if (hasVideoContext.value && _cachedMultiPartBaseContext != null) {
      final chatMessages = <Map<String, String>>[
        {
          'role': 'system',
          'content': '$_systemPromptMultiPart\n\n$_cachedMultiPartBaseContext',
        },
      ];
      final pendingContexts = <String>[];
      for (final m in messages.skip(startIdx)) {
        if (m.isDivider) {
          if (m.contextPayload != null && m.contextPayload!.isNotEmpty) {
            pendingContexts.add(m.contextPayload!);
          }
          continue;
        }
        if (m.isLocalNotice) continue;
        if (m.role == 'assistant') {
          if (m.content.isEmpty) continue;
          chatMessages.add({'role': 'assistant', 'content': m.content});
          continue;
        }
        if (m.role == 'user') {
          final baseText = m.apiContent ?? m.content;
          final content = pendingContexts.isNotEmpty
              ? '【已载入分P上下文】\n${pendingContexts.join('\n\n')}\n\n【用户请求】\n$baseText'
              : baseText;
          pendingContexts.clear();
          chatMessages.add({'role': 'user', 'content': content});
        }
      }
      return chatMessages;
    }

    // 单P或未载入上下文模式：沿用原有消息拼装。
    final chatMessages = <Map<String, String>>[
      {
        'role': 'system',
        'content': hasVideoContext.value ? _systemPromptB : _systemPromptA,
      },
    ];

    if (hasVideoContext.value && _cachedVideoContext != null) {
      chatMessages.add({
        'role': 'system',
        'content': _cachedVideoContext!,
      });
    }

    for (final m in messages.skip(startIdx)) {
      if (m.isDivider || m.isLocalNotice) continue;
      if (m.role == 'assistant' && m.content.isEmpty) continue;
      chatMessages.add({'role': m.role, 'content': m.apiContent ?? m.content});
    }
    return chatMessages;
  }

  Future<void> _streamResponse(CancelToken token, ChatMessage response) async {
    final chatMessages = _buildOutboundMessages();

    await for (final delta in AiChatService.streamChat(
      messages: chatMessages,
      reasoningEffort: Pref.aiReasoningEffort,
      cancelToken: token,
    )) {
      if (!_isCurrentRequest(token)) return;
      if (delta.reasoningDelta.isNotEmpty) {
        _appendReasoningDelta(response, delta.reasoningDelta);
      }
      if (delta.contentDelta.isNotEmpty) {
        _appendContentDelta(response, delta.contentDelta);
      }
    }
  }

  /// 追加思考增量。首次非空增量记录起始时刻，正文仍空时默认展开为限高卡片
  void _appendReasoningDelta(ChatMessage msg, String delta) {
    if (msg.reasoningStartedAt == null) {
      msg.reasoningStartedAt = DateTime.now();
      if (msg.content.isEmpty) {
        msg
          ..isReasoningExpanded = true
          ..isReasoningFullHeight = false;
      }
      _startReasoningTimer(msg);
    }
    msg.appendReasoningContent(delta);
    messages.refresh();
  }

  /// 追加正文增量。第一个正文字符到达时强制收成胶囊并冻结思考耗时
  void _appendContentDelta(ChatMessage msg, String delta) {
    if (msg.content.isEmpty) {
      _freezeReasoningDuration(msg);
      msg.isReasoningExpanded = false;
    }
    msg.appendContent(delta);
    messages.refresh();
  }

  /// 进行中的秒数由 [ChatMessage.reasoningSeconds] 实时计算，
  /// 这里只负责约每 100ms 触发一次刷新
  void _startReasoningTimer(ChatMessage msg) {
    _stopReasoningTimer();
    _reasoningTimerMsg = msg;
    _reasoningTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final target = _reasoningTimerMsg;
      if (target == null || target.reasoningDurationSeconds != null) {
        _stopReasoningTimer();
        return;
      }
      messages.refresh();
    });
  }

  void _stopReasoningTimer() {
    _reasoningTimer?.cancel();
    _reasoningTimer = null;
    _reasoningTimerMsg = null;
  }

  /// 按当前时刻冻结思考耗时：第一个正文字符到达或流结束时调用
  void _freezeReasoningDuration(ChatMessage msg) {
    if (msg.reasoningStartedAt != null) {
      msg.reasoningDurationSeconds = msg.reasoningSeconds;
    }
    if (identical(_reasoningTimerMsg, msg)) _stopReasoningTimer();
  }

  void clearMessages() {
    cancelRequest();
    _stopReasoningTimer();
    _hideSubtitleWarning();
    messages.clear();
    loadedParts.clear();
    loadingPartPages.clear();
    newlyAddedPartPages.clear();
    _pendingFocusPartPages.clear();
    hasVideoContext.value = false;
    _cachedVideoContext = null;
    _cachedMultiPartBaseContext = null;
    _contextLoadIndex = -1;
  }
}
