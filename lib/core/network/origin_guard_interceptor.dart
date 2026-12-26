import 'package:dio/dio.dart';

/// Raised when a request would leave the origin that AppConfig validated.
///
/// Carries no URL: the offending value may be attacker-supplied, so this object
/// is safe to log and safe to surface.
final class RequestOriginViolation implements Exception {
  const RequestOriginViolation(this.reason);

  /// Short, non-sensitive statement of the rule that was broken.
  final String reason;

  @override
  String toString() => 'RequestOriginViolation: $reason';
}

/// Keeps every request inside the backend origin AppConfig validated.
///
/// Two rules, both enforced before dispatch:
///
/// 1. A path must be relative. Dio resolves `baseUrl + path` by plain string
///    concatenation and ignores `baseUrl` entirely when the path has a scheme,
///    so an absolute path would send the request — and, once cookies exist, the
///    session cookie — to whatever host it names.
/// 2. A path must begin with `/`. Concatenation means `api/method/x` against
///    `https://host` produces the host `hostapi`: a DNS failure far from the
///    real bug. Such a path is normalised rather than rejected.
///
/// The resolved origin is re-checked afterwards, which also catches a
/// per-request `RequestOptions(baseUrl: ...)` override passed to `dio.fetch`.
final class OriginGuardInterceptor extends Interceptor {
  OriginGuardInterceptor({required this.allowedOrigin});

  /// Scheme, host and port the backend was configured with.
  final String allowedOrigin;

  static final RegExp _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:');

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final String path = options.path;

    if (_scheme.hasMatch(path) || path.startsWith('//')) {
      _reject(options, handler, 'request path must be relative');
      return;
    }

    if (!path.startsWith('/')) {
      options.path = '/$path';
    }

    final String origin;
    try {
      origin = options.uri.origin;
    } on FormatException {
      _reject(options, handler, 'request path is not a valid URI');
      return;
    }

    if (origin != allowedOrigin) {
      _reject(options, handler, 'request escaped the configured origin');
      return;
    }

    handler.next(options);
  }

  void _reject(
    RequestOptions options,
    RequestInterceptorHandler handler,
    String reason,
  ) {
    handler.reject(
      DioException(
        requestOptions: options,
        error: RequestOriginViolation(reason),
        type: DioExceptionType.unknown,
      ),
    );
  }
}
