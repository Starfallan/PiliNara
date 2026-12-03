import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;

/// Temporary diagnostics for the multi-account progress debug branch.
abstract final class ProgressTrace {
  static const enabled = bool.fromEnvironment(
    'pili.progressTrace',
    defaultValue: true,
  );
  static final _clock = Stopwatch()..start();
  static final _session = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  static int _sequence = 0;
  static int _operation = 0;
  static bool _started = false;
  static final _url = RegExp(r'(?:https?|edl|file)://[^\s"<>]+');
  static final _credential = RegExp(
    r'cookie|authorization|access_key|csrf|sessdata|bili_jct',
    caseSensitive: false,
  );

  static int get elapsedMs => _clock.elapsedMilliseconds;
  static int nextId() => ++_operation;

  static String clean(Object? value) {
    final text = '$value'.replaceAllMapped(_url, (match) {
      final uri = Uri.tryParse(match[0]!);
      final keepHost = uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
      return '<url:${keepHost ? uri.host : "redacted"}>';
    });
    if (_credential.hasMatch(text)) return '<redacted sensitive text>';
    return text.length > 1400 ? '${text.substring(0, 1400)}…' : text;
  }

  static Object? _sanitize(Object? value) => switch (value) {
    String() => clean(value),
    Map() => {
      for (final entry in value.entries)
        '${entry.key}': _credential.hasMatch('${entry.key}')
            ? '<redacted>' : _sanitize(entry.value),
    },
    Iterable() => value.map(_sanitize).toList(),
    _ => value,
  };

  static String caller() => StackTrace.current.toString().split('\n')
      .skip(1).take(6).join(' | ');

  static void event(String event, [Map<String, Object?> fields = const {}]) {
    if (!enabled) return;
    try {
      if (!_started) {
        _started = true;
        ProgressTrace.event('trace.start', {
          'schema': 1,
          'build': BuildConfig.commitHash,
          'version': BuildConfig.versionName,
          'releaseMode': kReleaseMode,
          'units': 'positions=milliseconds, heartbeat=seconds',
        });
      }
      final sequence = ++_sequence;
      final encoded = jsonEncode({
        'session': _session,
        'seq': sequence,
        'at': DateTime.now().toIso8601String(),
        'elapsedMs': elapsedMs,
        'event': event,
        for (final entry in fields.entries)
          entry.key: _credential.hasMatch(entry.key)
              ? '<redacted>' : _sanitize(entry.value),
      });
      if (utf8.encode(encoded).length <= 3000) {
        debugPrint('[ProgressTrace] $encoded');
      } else {
        // Keep every physical logcat line short, including non-ASCII text.
        final runes = encoded.runes.toList();
        final parts = (runes.length / 650).ceil();
        for (var part = 0; part < parts; part++) {
          debugPrint('[ProgressTrace] ${jsonEncode({
            'session': _session,
            'seq': sequence,
            'event': 'trace.chunk',
            'part': part + 1,
            'parts': parts,
            'data': String.fromCharCodes(runes.skip(part * 650).take(650)),
          })}');
        }
      }
    } catch (_) {
      // Diagnostics must not change playback or request error handling.
    }
  }
}
