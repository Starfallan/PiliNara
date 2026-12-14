// ignore_for_file: implementation_imports

import 'dart:async';
import 'dart:ffi';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/ffi/src/allocation.dart';
import 'package:media_kit/ffi/src/utf8.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as generated;
import 'package:media_kit/media_kit.dart';

abstract final class VolumeBoost {
  static final _players = Expando<_VolumeBoostState>();

  static Future<void> setVolume(Player player, double volume) {
    if (!volume.isFinite || volume < 0) {
      throw ArgumentError.value(volume, 'volume');
    }
    if (player.disposed) return Future.value();
    return (_players[player] ??= _VolumeBoostState(player)).setVolume(volume);
  }
}

class _VolumeBoostState {
  _VolumeBoostState(this.player) {
    // 原生流随 Player 销毁关闭；只在播放重新初始化时恢复最新增益。
    player.playbackRestart.listen((_) {
      unawaited(_enqueue(() async {
        _nativeOnly = false;
        // 滤镜图重建后会恢复为 --af 列表里最初写入的 level_in。
        _appliedGain = _attached ? _attachedGain : null;
        await _apply(_targetVolume);
      }).catchError((Object error, StackTrace stack) {
        debugPrint('VolumeBoost: $error\n$stack');
      }));
    });
  }

  static const _label = 'pilinara_volume_boost';
  static const _filterTarget = 'alimiter';

  final Player player;
  Future<void> _update = Future.value();
  double _targetVolume = 1;
  bool? _available;
  bool _attached = false;
  String? _attachedGain;
  String? _appliedGain;
  bool _nativeOnly = false;

  Future<void> setVolume(double volume) {
    _targetVolume = volume;
    return _enqueue(() => _apply(volume));
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final previous = _update;
    return _update = () async {
      try {
        await previous;
      } catch (_) {}
      if (player.disposed) return;
      await action();
    }();
  }

  Future<void> _apply(double volume) async {
    if (volume <= 1) {
      await _removeFilter();
      await player.setVolume(volume * 100);
      return;
    }
    if (_nativeOnly) {
      await player.setVolume(volume * 100);
      return;
    }
    final available = _available ??= _hasAlimiter();
    if (available != true) {
      _nativeOnly = available == null;
      await player.setVolume(volume * 100);
      return;
    }

    // 与原生 volume 一样使用连续的三次方增益，不再为避免重建而按 dB 取整。
    final gain = math.pow(volume, 3).toDouble().toStringAsFixed(6);
    if (!_attached) {
      await _attachOrReplace(gain, volume);
      return;
    }
    if (_appliedGain == gain) return;

    // 显式指定 target='alimiter'，避免默认 target='all' 时被图中
    // abuffer/abuffersink/aresample 等滤镜覆写返回 ENOSYS。
    final result = await player.commandWithResult([
      'af-command', _label, 'level_in', gain, _filterTarget,
    ]);
    if (result >= 0) {
      _appliedGain = gain;
      return;
    }
    // 缓冲中或首帧音频尚未建立滤镜图时 af-command 可能失败，先按同 label
    // 原地替换 --af 条目，仍失败再回退原生音量。
    await _attachOrReplace(gain, volume);
  }

  Future<void> _attachOrReplace(String gain, double volume) async {
    await player.setVolume(100);
    final result = await player.commandWithResult([
      'af',
      'add',
      '@$_label:lavfi=[alimiter=level_in=$gain:limit=1:level=0]',
    ]);
    if (result < 0) {
      await _fallback(volume);
      return;
    }
    _attached = true;
    _attachedGain = gain;
    _appliedGain = gain;
  }

  Future<void> _fallback(double volume) async {
    await _removeFilter();
    _nativeOnly = true;
    await player.setVolume(volume * 100);
    debugPrint('VolumeBoost: command failed, using native volume until playback restart');
  }

  Future<void> _removeFilter() async {
    if (!_attached) return;
    final result = await player.commandWithResult(['af', 'remove', '@$_label']);
    if (result < 0) {
      throw StateError('Failed to remove volume boost filter ($result)');
    }
    _attached = false;
    _attachedGain = null;
    _appliedGain = null;
  }

  bool? _hasAlimiter() {
    final name = 'option-info/af/choices'.toNativeUtf8();
    final value = calloc<generated.mpv_node>();
    var loaded = false;
    try {
      final result = NativePlayer.mpv.mpv_get_property(
        player.ctx,
        name,
        generated.mpv_format.MPV_FORMAT_NODE,
        value.cast(),
      );
      if (result < 0) return null;
      loaded = true;
      if (value.ref.format != generated.mpv_format.MPV_FORMAT_NODE_ARRAY) {
        return null;
      }
      final list = value.ref.u.list.ref;
      for (var i = 0; i < list.num; i++) {
        final item = list.values[i];
        if (item.format == generated.mpv_format.MPV_FORMAT_STRING &&
            item.u.string.toDartString() == 'alimiter') {
          return true;
        }
      }
      return false;
    } finally {
      if (loaded) NativePlayer.mpv.mpv_free_node_contents(value);
      calloc
        ..free(value)
        ..free(name);
    }
  }
}
