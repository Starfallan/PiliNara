import 'package:markdown/markdown.dart' as md;

/// 在单条助手消息的自上而下 Markdown 解析过程中追踪当前分P上下文。
///
/// 用于兼容模型在标题或句首写明分P（如 `### P2：...`、`第2P 中提到`）、
/// 后续条目或时间段仅写裸时间戳（如 `[04:18]`、`[P2 03:12] - [05:40]`）的场景。
class PartContextTracker {
  PartContextTracker({
    this.maxPartPage,
    this.defaultPartPage,
  });

  /// 当前视频最大分P序号；为 null 或 <= 1 表示单P视频，不做跨P归属推断。
  final int? maxPartPage;

  /// 消息级别的兜底分P（例如仅载入单个分P或明确分析单个分P时）。
  final int? defaultPartPage;

  int? _currentPartPage;

  bool get isMultiPart => maxPartPage != null && maxPartPage! > 1;

  int? get activePartPage => _currentPartPage ?? defaultPartPage;

  bool isValidPart(int partPage) =>
      isMultiPart && partPage >= 1 && partPage <= maxPartPage!;

  void observe(int partPage) {
    if (isValidPart(partPage)) {
      _currentPartPage = partPage;
    }
  }
}

/// 分P标记提取工具（供 [TimestampSyntax] 与 [PartContextObserverSyntax] 共用）。
class _PartPatterns {
  /// 匹配常见中英文分P写法：
  /// - `第2P` / `第 2 P` / `第2分P` / `第 2 分P`
  /// - `分P2` / `分P 2`
  /// - `Part 2` / `Part2`
  /// - `P2` / `p2`
  ///
  /// 前后用边界断言避免误伤 `1080P`、`MP4`、`P2P`、`HTTP2` 等词。
  static const String partCore =
      r'(?:第\s*(\d{1,3})\s*(?:分\s*)?[Pp]|分\s*[Pp]\s*(\d{1,3})|[Pp]art\s*(\d{1,3})|[Pp](\d{1,3}))(?![A-Za-z0-9])';

  static const String timeCore =
      r'(\d{1,2})[：:](\d{2})(?:[：:](\d{2}))?(?![.\d])';

  static final RegExp standalonePartCue = RegExp(
    '(?<![A-Za-z0-9._])$partCore',
  );

  /// 形态 1：单层括号同时包裹分P与时间戳，如 `[P2 03:12]`、`【P2：01:03:12】`、`(Part 2, 03:12)`、`[第2P 03:12]`
  static final RegExp bracketedPartAndTime = RegExp(
    '([\\[［【\\(（])\\s*$partCore\\s*[\\s:：\\-—/·,，]+\\s*$timeCore\\s*([\\]］】\\)）])',
  );

  /// 形态 2：分P与时间戳各自带括号（或分P带括号+裸时间），如 `[P2][03:12]`、`【P2】 [03:12]`、`(P2) 03:12`
  static final RegExp splitBracketPartAndTime = RegExp(
    '[\\[［【\\(（]\\s*$partCore\\s*[\\]］】\\)）]\\s*[:：\\-—/·,，]?\\s*(?:[\\[［【\\(（]\\s*$timeCore\\s*[\\]］】\\)）]|$timeCore)',
  );

  /// 形态 3：裸分P前缀 + 括号时间或分隔符+裸时间，如 `P2 [03:12]`、`P2[03:12]`、`第2P 03:12`、`Part 2: 03:12`、`分P2 03:12`
  static final RegExp unbracketedPartAndTime = RegExp(
    '(?<![A-Za-z0-9._])$partCore(?:\\s*[:：\\-—/·,，]?\\s*[\\[［【\\(（]\\s*$timeCore\\s*[\\]］】\\)）]|\\s*[\\s:：\\-—/·,，]+\\s*$timeCore)',
  );

  /// 形态 4a：传统括号时间戳，如 `[03:12]`、`【01:03:12】`、`(03:12)`
  static final RegExp bracketedTimeOnly = RegExp(
    '([\\[［【\\(（])\\s*$timeCore\\s*([\\]］】\\)）])',
  );

  /// 形态 4b：传统裸时间戳，如 `03:12`、`01:03:12`、`03：12`
  /// （排除 IP、URL 端口、小数以及非法 `HH:MM:SS` 如 `01:60:00` 的后半截 `60:00`）
  static final RegExp bareTimeOnly = RegExp(
    '(?<![.\\dA-Za-z/])(?<!\\d[:：])$timeCore',
  );

  static int? firstNonNullInt(Match match, List<int> groups) {
    for (final index in groups) {
      final value = match.group(index);
      if (value != null) return int.tryParse(value);
    }
    return null;
  }

  /// 校验括号配对，防止把 `[P2 03:12)` 或混搭括号误并为一个节点。
  static bool isMatchingBracket(String open, String close) {
    return switch (open) {
      '[' => close == ']',
      '［' => close == '］',
      '【' => close == '】',
      '(' => close == ')',
      '（' => close == '）',
      _ => false,
    };
  }

  static int? parseSeconds(String? g1Str, String? g2Str, String? g3Str) {
    if (g1Str == null || g2Str == null) return null;
    final g1 = int.tryParse(g1Str);
    final g2 = int.tryParse(g2Str);
    final g3 = g3Str != null ? int.tryParse(g3Str) : null;
    if (g1 == null || g2 == null) return null;
    if (g2 > 59 || (g3 != null && g3 > 59)) return null;
    if (g3 != null) {
      return g1 * 3600 + g2 * 60 + g3;
    }
    return g1 * 60 + g2;
  }
}

/// 非消费型分P上下文观测语法：在多P模式下放于 [TimestampSyntax] 之后，
/// 扫过标题/加粗/正文中的分P线索（如 `### P2：...`、`第2分P`、`Part 3`）并更新 [tracker]，
/// 始终返回 `false` 以保持原有 Markdown 节点与文本完全不变。
class PartContextObserverSyntax extends md.InlineSyntax {
  PartContextObserverSyntax(this.tracker) : super(_PartPatterns.standalonePartCue.pattern);

  final PartContextTracker tracker;

  @override
  bool tryMatch(md.InlineParser parser, [int? startMatchPos]) {
    if (!tracker.isMultiPart) return false;
    final pos = startMatchPos ?? parser.pos;
    final match = _PartPatterns.standalonePartCue.matchAsPrefix(parser.source, pos);
    if (match != null) {
      final part = _PartPatterns.firstNonNullInt(match, const [1, 2, 3, 4]);
      if (part != null) {
        tracker.observe(part);
      }
    }
    return false;
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) => false;
}

/// 兼容单P与跨P的高容错时间戳 InlineSyntax。
///
/// 覆写 [tryMatch] 确保校验失败时返回 `false`（不消费也不触发解析器死循环）。
class TimestampSyntax extends md.InlineSyntax {
  TimestampSyntax({this.tracker}) : super(r'(?!x)x');

  final PartContextTracker? tracker;

  @override
  bool tryMatch(md.InlineParser parser, [int? startMatchPos]) {
    final pos = startMatchPos ?? parser.pos;
    final source = parser.source;
    final multiPart = tracker?.isMultiPart ?? false;

    ({String text, int seconds, int? part, bool explicitPart})? parsed;

    if (multiPart) {
      parsed ??= _tryBracketedPartAndTime(source, pos);
      parsed ??= _trySplitBracketPartAndTime(source, pos);
      parsed ??= _tryUnbracketedPartAndTime(source, pos);
    }
    parsed ??= _tryBracketedTimeOnly(source, pos);
    parsed ??= _tryBareTimeOnly(source, pos);

    if (parsed == null) return false;

    // 显式指定了分P但编号越界（如视频只有 6P 却输出 [P99 03:12]）：
    // 将整段作为普通文本消费，避免后续继续扫描把其中的 03:12 误降级成其他分P链接。
    if (parsed.explicitPart &&
        (parsed.part == null || !(tracker?.isValidPart(parsed.part!) ?? false))) {
      parser
        ..writeText()
        ..addNode(md.Text(parsed.text))
        ..consume(parsed.text.length);
      return true;
    }

    final resolvedPart = parsed.explicitPart
        ? parsed.part
        : tracker?.activePartPage;

    if (parsed.explicitPart && parsed.part != null) {
      tracker?.observe(parsed.part!);
    }

    final element = md.Element.text('timestamp', parsed.text);
    element.attributes['seconds'] = '${parsed.seconds}';
    if (resolvedPart != null) {
      element.attributes['part'] = '$resolvedPart';
    }
    parser
      ..writeText()
      ..addNode(element)
      ..consume(parsed.text.length);
    return true;
  }

  ({String text, int seconds, int? part, bool explicitPart})?
      _tryBracketedPartAndTime(String source, int pos) {
    final m = _PartPatterns.bracketedPartAndTime.matchAsPrefix(source, pos);
    if (m == null) return null;
    final open = m.group(1)!;
    final close = m.group(9)!;
    if (!_PartPatterns.isMatchingBracket(open, close)) return null;
    final part = _PartPatterns.firstNonNullInt(m, const [2, 3, 4, 5]);
    if (part == null) return null;
    final seconds = _PartPatterns.parseSeconds(m.group(6), m.group(7), m.group(8));
    if (seconds == null) return null;
    return (text: m.group(0)!, seconds: seconds, part: part, explicitPart: true);
  }

  ({String text, int seconds, int? part, bool explicitPart})?
      _trySplitBracketPartAndTime(String source, int pos) {
    final m = _PartPatterns.splitBracketPartAndTime.matchAsPrefix(source, pos);
    if (m == null) return null;
    final part = _PartPatterns.firstNonNullInt(m, const [1, 2, 3, 4]);
    if (part == null) return null;
    final seconds = _PartPatterns.parseSeconds(m.group(5), m.group(6), m.group(7)) ??
        _PartPatterns.parseSeconds(m.group(8), m.group(9), m.group(10));
    if (seconds == null) return null;
    return (text: m.group(0)!, seconds: seconds, part: part, explicitPart: true);
  }

  ({String text, int seconds, int? part, bool explicitPart})?
      _tryUnbracketedPartAndTime(String source, int pos) {
    final m = _PartPatterns.unbracketedPartAndTime.matchAsPrefix(source, pos);
    if (m == null) return null;
    final part = _PartPatterns.firstNonNullInt(m, const [1, 2, 3, 4]);
    if (part == null) return null;
    final seconds = _PartPatterns.parseSeconds(m.group(5), m.group(6), m.group(7)) ??
        _PartPatterns.parseSeconds(m.group(8), m.group(9), m.group(10));
    if (seconds == null) return null;
    return (text: m.group(0)!, seconds: seconds, part: part, explicitPart: true);
  }

  ({String text, int seconds, int? part, bool explicitPart})?
      _tryBracketedTimeOnly(String source, int pos) {
    final m = _PartPatterns.bracketedTimeOnly.matchAsPrefix(source, pos);
    if (m == null) return null;
    final open = m.group(1)!;
    final close = m.group(5)!;
    if (!_PartPatterns.isMatchingBracket(open, close)) return null;
    final seconds = _PartPatterns.parseSeconds(m.group(2), m.group(3), m.group(4));
    if (seconds == null) return null;
    return (text: m.group(0)!, seconds: seconds, part: null, explicitPart: false);
  }

  ({String text, int seconds, int? part, bool explicitPart})?
      _tryBareTimeOnly(String source, int pos) {
    final m = _PartPatterns.bareTimeOnly.matchAsPrefix(source, pos);
    if (m == null) return null;
    final seconds = _PartPatterns.parseSeconds(m.group(1), m.group(2), m.group(3));
    if (seconds == null) return null;
    return (text: m.group(0)!, seconds: seconds, part: null, explicitPart: false);
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) => false;
}
