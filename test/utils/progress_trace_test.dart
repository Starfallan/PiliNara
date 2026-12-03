import 'dart:convert';

import 'package:PiliPlus/utils/progress_trace.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final originalPrint = debugPrint;
  final lines = <String>[];
  const prefix = '[ProgressTrace] ';

  setUp(() {
    lines.clear();
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) lines.add(message);
    };
  });
  tearDown(() => debugPrint = originalPrint);

  test('events retain identity, time and exact heartbeat values', () {
    ProgressTrace.event('test.heartbeat', {'progressSec': -1, 'cid': 43040703456});
    if (!ProgressTrace.enabled) {
      expect(lines, isEmpty);
      return;
    }
    final event = jsonDecode(lines.last.substring(prefix.length)) as Map;
    expect(event['event'], 'test.heartbeat');
    expect(event['progressSec'], -1);
    expect(event['cid'], 43040703456);
    expect(event['session'], isNotEmpty);
    expect(event['seq'], isPositive);
    expect(event['elapsedMs'], greaterThanOrEqualTo(0));
    expect(DateTime.tryParse(event['at'] as String), isNotNull);
  });

  test('native messages and nested fields do not expose credentials or URLs', () {
    ProgressTrace.event('test.redaction', {
      'text': 'Failed https://media.example/video.m4s?token=secret-url',
      'nested': {
        'Cookie': 'secret-cookie',
        'logs': ['Authorization: secret-header', 'edl://secret-edl'],
      },
    });
    if (!ProgressTrace.enabled) {
      expect(lines, isEmpty);
      return;
    }
    final output = lines.join();
    expect(output, isNot(contains('secret-')));
    expect(output, contains('media.example'));
    expect(output, contains('redacted'));
  });

  test('long Unicode records fit logcat and can be reconstructed without loss', () {
    final text = List.filled(200, '播放😀"\\').join();
    ProgressTrace.event('test.long', {'first': text, 'second': text});
    if (!ProgressTrace.enabled) {
      expect(lines, isEmpty);
      return;
    }
    final chunks = lines.map((line) {
      expect(utf8.encode(line).length, lessThan(3100));
      expect(line, startsWith(prefix));
      return jsonDecode(line.substring(prefix.length)) as Map;
    }).where((event) => event['event'] == 'trace.chunk').toList();
    expect(chunks.length, greaterThan(1));
    for (var i = 0; i < chunks.length; i++) {
      expect(chunks[i]['part'], i + 1);
      expect(chunks[i]['parts'], chunks.length);
      expect(chunks[i]['seq'], chunks.first['seq']);
    }
    final event = jsonDecode(chunks.map((chunk) => chunk['data']).join()) as Map;
    expect(event['event'], 'test.long');
    expect(event['first'], text);
    expect(event['second'], text);
  });

  test('unencodable diagnostics never interrupt the caller or later events', () {
    expect(() => ProgressTrace.event('test.invalid', {'value': Object()}), returnsNormally);
    ProgressTrace.event('test.afterInvalid');
    if (!ProgressTrace.enabled) {
      expect(lines, isEmpty);
      return;
    }
    expect(lines.last, contains('test.afterInvalid'));
  });
}
