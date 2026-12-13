import 'package:PiliPlus/common/widgets/loading_widget/m3e_loading_indicator.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/pages/setting/widgets/cdn_select_dialog.dart'
    show M3eOptionItem;
import 'package:PiliPlus/utils/sponsor_block_server_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

sealed class SponsorBlockServerResult {
  const SponsorBlockServerResult();
}

final class SponsorBlockServerSelected extends SponsorBlockServerResult {
  const SponsorBlockServerSelected(this.url);

  final String url;
}

final class SponsorBlockServerReset extends SponsorBlockServerResult {
  const SponsorBlockServerReset();
}

typedef _ProbeState = ({bool loading, SponsorBlockProbeResult? result});

/// 空降助手服务器选择对话框（内置快照保底 + 手动在线更新 + 单节点点按测延迟 + 手动输入）
class SponsorBlockServerDialog extends StatefulWidget {
  const SponsorBlockServerDialog({
    super.key,
    required this.currentServer,
  });

  final String currentServer;

  @override
  State<SponsorBlockServerDialog> createState() =>
      _SponsorBlockServerDialogState();
}

class _SponsorBlockServerDialogState extends State<SponsorBlockServerDialog> {
  late final Future<List<SponsorBlockServer>> _future =
      SponsorBlockServerStore.load();
  Dio? _probeDio;
  final List<CancelToken> _tokens = [];
  final Map<String, ValueNotifier<_ProbeState>> _probeStates = {};
  bool _refreshing = false;

  late final String _normalizedCurrent =
      SponsorBlockServerStore.normalizeUrl(widget.currentServer) ??
      widget.currentServer;

  Dio get _dio => _probeDio ??= Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
      responseType: ResponseType.plain,
      validateStatus: (_) => true,
      headers: {'user-agent': BrowserUa.pc},
    ),
  );

  @override
  void dispose() {
    for (final token in List.of(_tokens)) {
      token.cancel();
    }
    _tokens.clear();
    _probeDio?.close(force: true);
    for (final notifier in _probeStates.values) {
      notifier.dispose();
    }
    super.dispose();
  }

  Future<void> _probeNode(String url) async {
    final notifier = _probeStates.putIfAbsent(
      url,
      () => ValueNotifier<_ProbeState>((loading: false, result: null)),
    );
    if (notifier.value.loading) {
      return;
    }
    notifier.value = (loading: true, result: null);
    final token = CancelToken();
    _tokens.add(token);
    try {
      final res = await SponsorBlockServerStore.probeServer(
        url,
        dio: _dio,
        cancelToken: token,
      );
      if (mounted) {
        notifier.value = (loading: false, result: res);
      }
    } finally {
      _tokens.remove(token);
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final error = await SponsorBlockServerStore.refresh();
    if (!mounted) {
      return;
    }
    setState(() => _refreshing = false);
    SmartDialog.showToast(error ?? '服务器列表已更新');
  }

  Future<void> _inputCustom() async {
    final result = await showDialog<SponsorBlockServerResult>(
      context: context,
      builder: (context) =>
          _ServerInputDialog(initialValue: _normalizedCurrent),
    );
    if (result != null && mounted) {
      Navigator.pop(context, result);
    }
  }

  String _formatTime(DateTime time) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${pad(time.month)}-${pad(time.day)} '
        '${pad(time.hour)}:${pad(time.minute)}';
  }

  Widget _buildProbeTrailing(String url, bool selected) {
    final notifier = _probeStates.putIfAbsent(
      url,
      () => ValueNotifier<_ProbeState>((loading: false, result: null)),
    );
    return ValueListenableBuilder<_ProbeState>(
      valueListenable: notifier,
      builder: (context, state, _) {
        if (state.loading) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: M3ELoadingIndicator(size: Size.square(20)),
          );
        }
        final result = state.result;
        if (result == null) {
          return IconButton(
            tooltip: '测延迟',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.speed),
            onPressed: () => _probeNode(url),
          );
        }
        final colorScheme = ColorScheme.of(context);
        final color = result.isOk
            ? (selected
                  ? colorScheme.onSecondaryContainer
                  : colorScheme.primary)
            : colorScheme.error;
        return GestureDetector(
          onTap: () => _probeNode(url),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 72),
            child: Text(
              result.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(BuildContext context, String label) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        label,
        style: textTheme.labelMedium!.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildServerTile(BuildContext context, SponsorBlockServer server) {
    final selected = server.url == _normalizedCurrent;
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final metaColor = selected
        ? colorScheme.onSecondaryContainer.withValues(alpha: 0.8)
        : colorScheme.onSurfaceVariant;
    return M3eOptionItem(
      selected: selected,
      selectionControl: true,
      title: Text(
        server.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            server.host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            server.metaSummary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall!.copyWith(color: metaColor),
          ),
        ],
      ),
      trailing: _buildProbeTrailing(server.url, selected),
      onTap: () =>
          Navigator.pop(context, SponsorBlockServerSelected(server.url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      title: const Text('服务器地址'),
      constraints: const BoxConstraints.tightFor(width: 340),
      contentPadding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      content: FutureBuilder<List<SponsorBlockServer>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 120,
              child: Center(child: M3ELoadingIndicator()),
            );
          }
          final servers =
              SponsorBlockServerStore.serversOrNull ?? snapshot.data ?? const [];
          final primaries = servers.where((s) => s.isPrimary).toList();
          final mirrors = servers.where((s) => !s.isPrimary).toList();
          final isInList = servers.any((s) => s.url == _normalizedCurrent);
          final updateTime = SponsorBlockServerStore.updateTime;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isInList) ...[
                M3eOptionItem(
                  selected: true,
                  selectionControl: true,
                  title: const Text('自定义服务器'),
                  subtitle: Text(
                    _normalizedCurrent,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _buildProbeTrailing(_normalizedCurrent, true),
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(height: 4),
              ],
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (primaries.isNotEmpty) ...[
                      _buildSectionHeader(context, '主站（${primaries.length}）'),
                      for (final server in primaries)
                        _buildServerTile(context, server),
                    ],
                    if (mirrors.isNotEmpty) ...[
                      _buildSectionHeader(context, '镜像站（${mirrors.length}）'),
                      for (final server in mirrors)
                        _buildServerTile(context, server),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1, indent: 8, endIndent: 8),
              const SizedBox(height: 4),
              M3eOptionItem(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('手动输入'),
                subtitle: const Text('输入自定义或自建服务器地址'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _inputCustom,
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        updateTime == null
                            ? '内置快照，可在线更新'
                            : '更新于 ${_formatTime(updateTime)}',
                        style: textTheme.bodySmall!.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (_refreshing)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: M3ELoadingIndicator(size: Size.square(18)),
                      )
                    else
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('更新列表'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ServerInputDialog extends StatefulWidget {
  const _ServerInputDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_ServerInputDialog> createState() => _ServerInputDialogState();
}

class _ServerInputDialogState extends State<_ServerInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onConfirm() {
    final url = SponsorBlockServerStore.normalizeUrl(_controller.text);
    if (url == null) {
      setState(() => _errorText = '请输入有效的服务器地址');
      return;
    }
    if (SponsorBlockServerStore.isLegacyDefaultServer(url)) {
      setState(() => _errorText = '原 bsbsb.top 已停服，请使用其他地址');
      return;
    }
    Navigator.pop(context, SponsorBlockServerSelected(url));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('自定义服务器地址'),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.url,
        autofocus: true,
        decoration: InputDecoration(
          hintText: HttpString.sponsorBlockBaseUrl,
          helperText: '支持 https:// 或自建 http:// 地址',
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onSubmitted: (_) => _onConfirm(),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, const SponsorBlockServerReset()),
          child: const Text('重置'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: _onConfirm,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
