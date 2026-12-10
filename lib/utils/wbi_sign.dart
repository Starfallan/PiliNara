// Wbi签名 用于生成 REST API 请求中的 w_rid 和 wts 字段
// https://github.com/SocialSisterYi/bilibili-API-collect/blob/master/docs/misc/sign/wbi.md
// import md5 from 'md5'
// import axios from 'axios'
import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_ce/hive.dart';

/// mixinKey 及其写入日期的存储；时间戳为毫秒时间戳（兼容旧缓存）。
abstract class WbiKeyStore {
  int? get timestamp;
  String? get mixinKey;
  Future<void> write(String mixinKey, int timestamp);
  Future<void> clear();
}

class HiveWbiKeyStore implements WbiKeyStore {
  const HiveWbiKeyStore();

  Box get _box => GStorage.localCache;

  @override
  int? get timestamp => _box.get(LocalCacheKey.timeStamp) as int?;

  @override
  String? get mixinKey => _box.get(LocalCacheKey.mixinKey) as String?;

  @override
  Future<void> write(String mixinKey, int timestamp) async {
    await _box.put(LocalCacheKey.mixinKey, mixinKey);
    await _box.put(LocalCacheKey.timeStamp, timestamp);
  }

  @override
  Future<void> clear() async {
    await _box.delete(LocalCacheKey.mixinKey);
    await _box.delete(LocalCacheKey.timeStamp);
  }
}

abstract final class WbiSign {
  static final RegExp _chrFilter = RegExp(r"[!\'\(\)\*]");
  static const _mixinKeyEncTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
  ];

  static Future<String>? _future;

  @visibleForTesting
  static WbiKeyStore store = const HiveWbiKeyStore();

  @visibleForTesting
  static Future<String> Function() fetchKeys = _fetchKeysFromApi;

  /// 完整日期（yyyy-MM-dd）相同才视为新鲜：跨月同号不复用。
  @visibleForTesting
  static bool isFresh(int cachedMillis, DateTime now) {
    final cached = DateTime.fromMillisecondsSinceEpoch(cachedMillis);
    return cached.year == now.year &&
        cached.month == now.month &&
        cached.day == now.day;
  }

  /// 使缓存与单飞 Future 失效，下次 [getWbiKeys] 会重新拉取。
  @visibleForTesting
  static Future<void> invalidate() async {
    _future = null;
    await store.clear();
  }

  // 对 imgKey 和 subKey 进行字符顺序打乱编码
  static String getMixinKey(String orig) {
    return String.fromCharCodes(_mixinKeyEncTab.map(orig.codeUnitAt));
  }

  // 为请求参数进行 wbi 签名
  static void encWbi(Map<String, Object> params, String mixinKey) {
    params['wts'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // 按照 key 重排参数
    final List<String> keys = params.keys.toList()..sort();
    final queryStr = keys
        .map(
          (i) =>
              '${Uri.encodeComponent(i)}=${Uri.encodeComponent(params[i].toString().replaceAll(_chrFilter, ''))}',
        )
        .join('&');
    params['w_rid'] = md5
        .convert(utf8.encode(queryStr + mixinKey))
        .toString(); // 计算 w_rid
  }

  static Future<String> _fetchKeysFromApi() async {
    final resp = await Request().get(Api.userInfo);
    final wbiUrls = resp.data['data']['wbi_img'];

    return getMixinKey(
      Utils.getFileName(wbiUrls['img_url'], fileExt: false) +
          Utils.getFileName(wbiUrls['sub_url'], fileExt: false),
    );
  }

  static FutureOr<String> getWbiKeys() {
    final now = DateTime.now();
    final cachedMixinKey = store.mixinKey;
    final cachedTimestamp = store.timestamp;
    if (cachedMixinKey != null &&
        cachedMixinKey.isNotEmpty &&
        cachedTimestamp != null &&
        isFresh(cachedTimestamp, now)) {
      return cachedMixinKey;
    }
    final pending = _future;
    if (pending != null) {
      return pending;
    }
    final future = _load(now);
    _future = future;
    _resetFutureWhenDone(future);
    return future;
  }

  static Future<String> _load(DateTime now) async {
    try {
      final mixinKey = await fetchKeys();
      if (mixinKey.isEmpty) {
        // 失败不缓存空值，也不写时间戳
        return '';
      }
      await store.write(mixinKey, now.millisecondsSinceEpoch);
      return mixinKey;
    } catch (_) {
      // 失败不写时间戳、不缓存；下次调用重新拉取
      return '';
    }
  }

  static void _resetFutureWhenDone(Future<String> future) {
    void reset() {
      if (identical(_future, future)) {
        _future = null;
      }
    }

    future.then((_) => reset(), onError: (_, _) => reset());
  }

  static Future<Map<String, Object>> makSign(
    Map<String, Object> params,
  ) async {
    // params 为需要加密的请求参数
    final String mixinKey = await getWbiKeys();
    encWbi(params, mixinKey);
    return params;
  }
}
