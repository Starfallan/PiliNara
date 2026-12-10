import 'dart:math';

import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  group('isRetryableRequest', () {
    test('idempotent methods are retryable by default', () {
      for (final method in ['GET', 'HEAD', 'OPTIONS', 'get']) {
        expect(
          isRetryableRequest(RequestOptions(path: '/', method: method)),
          isTrue,
          reason: method,
        );
      }
    });

    test('write methods are not retryable by default', () {
      for (final method in ['POST', 'PUT', 'DELETE', 'PATCH']) {
        expect(
          isRetryableRequest(RequestOptions(path: '/', method: method)),
          isFalse,
          reason: method,
        );
      }
    });

    test('explicit retryable extra opts a write request in', () {
      expect(
        isRetryableRequest(
          RequestOptions(
            path: '/',
            method: 'POST',
            extra: {'retryable': true},
          ),
        ),
        isTrue,
      );
      expect(
        isRetryableRequest(
          RequestOptions(
            path: '/',
            method: 'POST',
            extra: {'retryable': false},
          ),
        ),
        isFalse,
      );
    });
  });

  group('isRetryableError', () {
    test('network and unknown errors are retryable', () {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.unknown,
      ]) {
        expect(isRetryableError(type), isTrue, reason: '$type');
      }
    });

    test('bad response, cancel and receive timeout are not retried', () {
      for (final type in [
        DioExceptionType.badResponse,
        DioExceptionType.cancel,
        DioExceptionType.badCertificate,
        DioExceptionType.receiveTimeout,
      ]) {
        expect(isRetryableError(type), isFalse, reason: '$type');
      }
    });
  });

  group('retryBackoff', () {
    test('first retry stays around the configured base delay', () {
      expect(
        retryBackoff(
          attempt: 0,
          baseDelayMs: 500,
          random: _FixedRandom(0),
        ),
        const Duration(milliseconds: 400),
      );
      expect(
        retryBackoff(
          attempt: 0,
          baseDelayMs: 500,
          random: _FixedRandom(0.5),
        ),
        const Duration(milliseconds: 500),
      );
      expect(
        retryBackoff(
          attempt: 0,
          baseDelayMs: 500,
          random: _FixedRandom(1),
        ),
        const Duration(milliseconds: 600),
      );
    });

    test('delay grows exponentially', () {
      final random = _FixedRandom(0.5);
      expect(retryBackoff(attempt: 1, baseDelayMs: 500, random: random),
          const Duration(milliseconds: 1000));
      expect(retryBackoff(attempt: 2, baseDelayMs: 500, random: random),
          const Duration(milliseconds: 2000));
      expect(retryBackoff(attempt: 3, baseDelayMs: 500, random: random),
          const Duration(milliseconds: 4000));
    });

    test('cap is 8000ms before jitter', () {
      final random = _FixedRandom(0.5);
      expect(retryBackoff(attempt: 4, baseDelayMs: 500, random: random),
          const Duration(milliseconds: 8000));
      expect(retryBackoff(attempt: 8, baseDelayMs: 500, random: random),
          const Duration(milliseconds: 8000));
      // jitter is applied after the cap (+/-20%)
      expect(
        retryBackoff(
          attempt: 8,
          baseDelayMs: 500,
          random: _FixedRandom(1),
        ),
        const Duration(milliseconds: 9600),
      );
    });

    test('jitter stays within +/-20% without injection', () {
      final random = Random(42);
      for (var attempt = 0; attempt < 6; attempt++) {
        final delay = retryBackoff(
          attempt: attempt,
          baseDelayMs: 500,
          random: random,
        ).inMilliseconds;
        final capped =
            min(500 * (1 << attempt), 8000).toDouble();
        expect(delay, greaterThanOrEqualTo((capped * 0.8).round()));
        expect(delay, lessThanOrEqualTo((capped * 1.2).round()));
      }
    });
  });
}
