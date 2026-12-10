import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:http2/http2.dart';

const _retryableMethods = {'GET', 'HEAD', 'OPTIONS'};
const _maxBackoffMs = 8000;

/// 默认只重试幂等方法；写操作需显式 `extra['retryable'] = true`。
bool isRetryableRequest(RequestOptions options) =>
    options.extra['retryable'] == true ||
    _retryableMethods.contains(options.method.toUpperCase());

/// 只重试「请求可能未到达服务器」的错误类型，4xx/5xx 不重试。
bool isRetryableError(DioExceptionType type) => switch (type) {
  DioExceptionType.connectionError ||
  DioExceptionType.connectionTimeout ||
  DioExceptionType.sendTimeout ||
  DioExceptionType.unknown => true,
  _ => false,
};

/// 指数退避 `min(base * 2^attempt, 8000ms)`，再叠加 ±20% jitter。
Duration retryBackoff({
  required int attempt,
  required int baseDelayMs,
  Random? random,
}) {
  final exponential = attempt >= 16
      ? _maxBackoffMs
      : baseDelayMs * (1 << attempt);
  final cappedMs = exponential > _maxBackoffMs ? _maxBackoffMs : exponential;
  final jitter = 0.8 + (random ?? Random()).nextDouble() * 0.4;
  return Duration(milliseconds: (cappedMs * jitter).round());
}

class RetryInterceptor extends Interceptor {
  final Dio _client;
  final int _count;
  final int _delay;

  RetryInterceptor(this._client, this._count, this._delay);

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    if (options.responseType == ResponseType.stream) {
      return handler.next(err);
    }
    if (err.response != null) {
      if (options.followRedirects && options.maxRedirects > 0) {
        final status = err.response!.statusCode;
        if (status != null && 300 <= status && status < 400) {
          var redirectUrl = err.response!.headers.value('location');
          if (redirectUrl != null) {
            var uri = Uri.parse(redirectUrl);
            if (!uri.hasScheme) {
              uri = options.uri.resolveUri(uri);
              redirectUrl = uri.toString();
            }
            (options..path = redirectUrl).maxRedirects--;
            if (status == 303) {
              options
                ..data = null
                ..method = 'GET';
            }
            _client
                .fetch(options)
                .then(
                  (i) => handler.resolve(
                    i
                      ..redirects.add(
                        RedirectRecord(status, options.method, uri),
                      )
                      ..isRedirect = true,
                  ),
                )
                .onError<DioException>((error, _) => handler.next(error));
            return;
          }
        }
      }
      return handler.next(err);
    }

    if (!isRetryableRequest(options) || !isRetryableError(err.type)) {
      return handler.next(err);
    }
    if (err.error is TransportConnectionException) {
      // 网络中断, 此时请求可能已经被服务器所接收
      return handler.next(err);
    }
    final retried = (options.extra['_rt'] as int?) ?? 0;
    if (retried >= _count) {
      return handler.next(err);
    }
    options.extra['_rt'] = retried + 1;
    Timer(
      retryBackoff(attempt: retried, baseDelayMs: _delay),
      () => _client
          .fetch(options)
          .then(handler.resolve)
          .onError<DioException>((error, _) => handler.reject(error)),
    );
  }

  RetryInterceptor copyWith({Dio? client, int? count, int? delay}) =>
      .new(client ?? _client, count ?? _count, delay ?? _delay);
}
