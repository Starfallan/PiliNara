import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;

class SponsorBlockServer {
  const SponsorBlockServer({
    required this.url,
    required this.role,
    this.owner = '',
    this.upstreamUrl = '',
    this.region = '',
    this.mode = '',
    this.ipStack = '',
    this.providerName = '',
    this.providerUrl = '',
  });

  final String url;
  final String role;
  final String owner;
  final String upstreamUrl;
  final String region;
  final String mode;
  final String ipStack;
  final String providerName;
  final String providerUrl;

  bool get isPrimary => role == 'primary';
  bool get isReadOnly => mode == 'read-only';
  bool get isIpv6Only => ipStack.toLowerCase() == 'ipv6';

  String get host => Uri.tryParse(url)?.host ?? url;

  String get displayName {
    if (providerName.isNotEmpty) return providerName;
    if (owner.isNotEmpty) return owner;
    return host;
  }

  String get title => region.isNotEmpty ? '$displayName · $region' : displayName;

  String? get modeLabel => switch (mode) {
    'read-write' => '可读写',
    'upstream-first' => '上游优先',
    'read-only' => '仅读',
    _ => null,
  };

  String? get ipStackLabel => switch (ipStack.toLowerCase()) {
    'ipv4' => 'IPv4',
    'ipv6' => '仅 IPv6',
    'all' => 'IPv4/IPv6',
    _ => null,
  };

  String get metaSummary {
    final parts = <String>[
      isPrimary ? '主站' : '镜像',
      ?modeLabel,
      ?ipStackLabel,
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'owner': owner,
    'url': url,
    'upstreamUrl': upstreamUrl,
    'role': role,
    'region': region,
    'mode': mode,
    'ipStack': ipStack,
    'provider': {
      'name': providerName,
      'url': providerUrl,
    },
  };
}

class SponsorBlockProbeResult {
  const SponsorBlockProbeResult.ok(this.latencyMs) : error = null;
  const SponsorBlockProbeResult.fail(this.error) : latencyMs = null;

  final int? latencyMs;
  final String? error;

  bool get isOk => latencyMs != null;

  String get label => isOk ? '${latencyMs}ms' : (error ?? '不可用');
}

/// 空降助手服务器列表（数据源自 BilibiliSponsorBlock/server_list，
/// assets 快照保底，可多源回退手动刷新）。
abstract final class SponsorBlockServerStore {
  static const _sources = [
    'https://cdn.jsdelivr.net/gh/BilibiliSponsorBlock/server_list@main/data/servers.json',
    'https://gh-proxy.com/https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json',
    'https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json',
  ];

  static const _legacyDefaultHosts = {
    'www.bsbsb.top',
    'bsbsb.top',
  };

  static List<SponsorBlockServer>? _servers;
  static Future<List<SponsorBlockServer>>? _loading;

  static List<SponsorBlockServer>? get serversOrNull => _servers;

  static DateTime? get updateTime {
    final ts = GStorage.localCache.get(
      LocalCacheKey.sponsorBlockServerListTime,
    );
    return ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  static Future<List<SponsorBlockServer>> load() => _loading ??= _load();

  static Future<List<SponsorBlockServer>> _load() async {
    final cached = GStorage.localCache.get(
      LocalCacheKey.sponsorBlockServerList,
    );
    if (cached is String) {
      try {
        final parsed = parseServers(jsonDecode(cached));
        if (parsed != null) {
          return _servers = parsed;
        }
      } catch (_) {}
    }
    final raw = await rootBundle.loadString(
      'assets/sponsor_block_servers.json',
    );
    return _servers = parseServers(jsonDecode(raw))!;
  }

  /// 多源回退拉取最新列表，校验通过才落缓存。返回 null 表示成功，否则为错误提示。
  static Future<String?> refresh() async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        responseType: ResponseType.plain,
        headers: {'user-agent': BrowserUa.pc},
      ),
    );
    try {
      for (final url in _sources) {
        try {
          final res = await dio.get(url);
          final parsed = parseServers(jsonDecode(res.data as String));
          if (parsed == null) {
            continue;
          }
          _servers = parsed;
          await GStorage.localCache.put(
            LocalCacheKey.sponsorBlockServerList,
            jsonEncode({
              'servers': parsed.map((e) => e.toJson()).toList(),
            }),
          );
          await GStorage.localCache.put(
            LocalCacheKey.sponsorBlockServerListTime,
            DateTime.now().millisecondsSinceEpoch,
          );
          return null;
        } catch (_) {
          continue;
        }
      }
      return '更新失败，请检查网络后重试';
    } finally {
      dio.close(force: true);
    }
  }

  /// 归一化并校验服务器地址。
  /// [httpsOnly] 为 true 时仅接受公开可访问的 https 地址（用于远程列表校验）；
  /// 为 false 时允许 http（兼容局域网/自建服务手动输入），且无协议前缀时自动补 https://。
  static String? normalizeUrl(String? value, {bool httpsOnly = false}) {
    final trimmed = value?.trim();
    if (trimmed == null ||
        trimmed.isEmpty ||
        trimmed.contains(RegExp(r'\s'))) {
      return null;
    }
    final candidate = !httpsOnly && !trimmed.contains('://')
        ? 'https://$trimmed'
        : trimmed;
    final uri = Uri.tryParse(candidate);
    if (uri == null || !uri.hasScheme) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (httpsOnly ? scheme != 'https' : (scheme != 'https' && scheme != 'http')) {
      return null;
    }
    if (uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    if (httpsOnly && _isPrivateOrLocalHost(uri.host)) {
      return null;
    }
    final cleanedPath = uri.path.replaceFirst(RegExp(r'/+$'), '');
    final hasExplicitPort =
        uri.hasPort &&
        !((scheme == 'https' && uri.port == 443) ||
            (scheme == 'http' && uri.port == 80));
    final hostPart = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    final portPart = hasExplicitPort ? ':${uri.port}' : '';
    return '$scheme://$hostPart$portPart$cleanedPath';
  }

  static bool _isPrivateOrLocalHost(String host) {
    final lower = host.toLowerCase();
    if (lower == 'localhost' ||
        lower.endsWith('.localhost') ||
        lower.endsWith('.local')) {
      return true;
    }
    final ip = InternetAddress.tryParse(lower);
    if (ip == null) {
      return false;
    }
    if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) {
      return true;
    }
    final raw = ip.rawAddress;
    if (raw.length == 4) {
      final a = raw[0];
      final b = raw[1];
      if (a == 0 ||
          a == 10 ||
          (a == 100 && b >= 64 && b <= 127) ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168)) {
        return true;
      }
    } else if (raw.length == 16) {
      // fc00::/7 ULA, :: unspecified
      if ((raw[0] & 0xfe) == 0xfc || raw.every((byte) => byte == 0)) {
        return true;
      }
    }
    return false;
  }

  /// 是否为已停服的原版默认地址（www.bsbsb.top / bsbsb.top）
  static bool isLegacyDefaultServer(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final cleanedPath = uri.path.replaceFirst(RegExp(r'/+$'), '');
    return _legacyDefaultHosts.contains(host) && cleanedPath.isEmpty;
  }

  /// 宽松解析远程/本地 servers.json（不强绑定 schemaVersion，向前兼容）。
  /// 非法条目丢弃，按主站在前、镜像在后排序并按归一化 URL 去重；无有效条目返回 null。
  static List<SponsorBlockServer>? parseServers(dynamic json) {
    if (json is! Map) {
      return null;
    }
    final rawList = json['servers'];
    if (rawList is! List) {
      return null;
    }
    final primaries = <SponsorBlockServer>[];
    final mirrors = <SponsorBlockServer>[];
    final seen = <String>{};

    for (final item in rawList) {
      if (item is! Map) {
        continue;
      }
      final rawUrl = item['url'];
      if (rawUrl is! String) {
        continue;
      }
      final url = normalizeUrl(rawUrl, httpsOnly: true);
      if (url == null || !seen.add(url)) {
        continue;
      }
      final role = item['role'] == 'primary' ? 'primary' : 'mirror';
      final provider = item['provider'];
      final providerName = provider is Map && provider['name'] is String
          ? (provider['name'] as String).trim()
          : '';
      final providerUrl = provider is Map && provider['url'] is String
          ? (provider['url'] as String).trim()
          : '';
      final upstreamRaw = item['upstreamUrl'];
      final upstreamUrl = upstreamRaw is String
          ? (normalizeUrl(upstreamRaw, httpsOnly: true) ?? '')
          : '';
      final server = SponsorBlockServer(
        url: url,
        role: role,
        owner: item['owner'] is String ? (item['owner'] as String).trim() : '',
        upstreamUrl: upstreamUrl,
        region:
            item['region'] is String ? (item['region'] as String).trim() : '',
        mode: item['mode'] is String ? (item['mode'] as String).trim() : '',
        ipStack:
            item['ipStack'] is String ? (item['ipStack'] as String).trim() : '',
        providerName: providerName,
        providerUrl: providerUrl,
      );
      if (server.isPrimary) {
        primaries.add(server);
      } else {
        mirrors.add(server);
      }
    }

    final result = [...primaries, ...mirrors];
    return result.isEmpty ? null : result;
  }

  /// 反查已加载列表中的节点信息
  static SponsorBlockServer? findByUrl(String url) {
    final normalized = normalizeUrl(url);
    if (normalized == null) {
      return null;
    }
    final list = _servers;
    if (list == null) {
      return null;
    }
    for (final server in list) {
      if (server.url == normalized) {
        return server;
      }
    }
    return null;
  }

  /// 探测单个节点的可用性与往返延迟：
  /// 优先请求 /api/ready（2xx 即通过），若返回 404 则回退 /api/status/uptime（兼容旧版自建服务端）。
  /// 使用独立无拦截器 Dio，绝不携带 B 站 Cookie。
  static Future<SponsorBlockProbeResult> probeServer(
    String baseUrl, {
    Dio? dio,
    CancelToken? cancelToken,
  }) async {
    final normalized = normalizeUrl(baseUrl);
    if (normalized == null) {
      return const SponsorBlockProbeResult.fail('地址无效');
    }
    final ownDio = dio == null;
    final client =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 5),
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: {'user-agent': BrowserUa.pc},
          ),
        );
    try {
      final sw = Stopwatch()..start();
      final readyRes = await client.get(
        '$normalized/api/ready',
        cancelToken: cancelToken,
      );
      sw.stop();
      final readyCode = readyRes.statusCode;
      if (readyCode != null && readyCode >= 200 && readyCode < 300) {
        return SponsorBlockProbeResult.ok(sw.elapsedMilliseconds);
      }
      if (readyCode == 404) {
        sw
          ..reset()
          ..start();
        final uptimeRes = await client.get(
          '$normalized/api/status/uptime',
          cancelToken: cancelToken,
        );
        sw.stop();
        if (uptimeRes.statusCode == 200 &&
            uptimeRes.data is String &&
            Utils.isStringNumeric((uptimeRes.data as String).trim())) {
          return SponsorBlockProbeResult.ok(sw.elapsedMilliseconds);
        }
        return SponsorBlockProbeResult.fail(
          uptimeRes.statusCode == null ? '不可用' : 'HTTP ${uptimeRes.statusCode}',
        );
      }
      return SponsorBlockProbeResult.fail(
        readyCode == null ? '不可用' : 'HTTP $readyCode',
      );
    } on DioException catch (e) {
      return switch (e.type) {
        DioExceptionType.cancel => const SponsorBlockProbeResult.fail('已取消'),
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout =>
          const SponsorBlockProbeResult.fail('超时'),
        DioExceptionType.badCertificate =>
          const SponsorBlockProbeResult.fail('证书错误'),
        _ => const SponsorBlockProbeResult.fail('不可达'),
      };
    } catch (_) {
      return const SponsorBlockProbeResult.fail('不可用');
    } finally {
      if (ownDio) {
        client.close(force: true);
      }
    }
  }
}
