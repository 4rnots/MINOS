import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'origin_guard_interceptor.dart';

/// Timeouts for the ERPNext client.
///
/// Tuned for a tablet on store Wi-Fi: short enough that a dead access point
/// surfaces as "offline" instead of a frozen screen, long enough to survive a
/// busy server.
abstract final class DioTimeouts {
  /// Opening the TCP/TLS connection. Long enough for a slow handshake, short
  /// enough that a dead access point is reported as offline.
  static const Duration connect = Duration(seconds: 10);

  /// Uploading a request body. POS payloads are small, so a longer window
  /// would only hide a network that has already failed.
  static const Duration send = Duration(seconds: 20);

  /// Server inactivity. Dio restarts this clock on every received chunk and
  /// separately caps time-to-headers, so it catches a stall rather than
  /// bounding total transfer: a slow but steady response can outlive it.
  static const Duration receive = Duration(seconds: 30);
}

/// Builds the shared Dio client from validated [config].
///
/// What this deliberately does *not* do: no retries, no logging, no cookies
/// and no credentials. Those are later, reviewed steps.
///
/// The one interceptor installed is [OriginGuardInterceptor]: it refuses any
/// request that would leave the configured origin, and normalises a path that
/// lacks a leading slash. Cookies, CSRF, retries and logging belong to later,
/// reviewed steps and are not present here.
///
/// The client keeps Dio's default `validateStatus` (2xx only), so a 4xx/5xx
/// raises a [DioException] instead of arriving as a successful response that
/// callers might mistake for data.
///
/// Dio adds its own `ImplyContentTypeInterceptor` on top of that. There is no
/// logging interceptor, and none may be added.
Dio createDioClient({required AppConfig config}) {
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: config.baseUri.toString(),
      connectTimeout: DioTimeouts.connect,
      sendTimeout: DioTimeouts.send,
      receiveTimeout: DioTimeouts.receive,
      responseType: ResponseType.json,
      contentType: Headers.jsonContentType,
      headers: <String, Object?>{Headers.acceptHeader: Headers.jsonContentType},
      // Redirects are never followed. They are handled inside dart:io's
      // HttpClient, below the interceptor chain, so [OriginGuardInterceptor]
      // cannot inspect the hop: a cross-origin 302 would be dispatched unseen,
      // and would forward headers that dart:io does not strip for a foreign
      // origin (X-Frappe-CSRF-Token, proven by probe).
      // `maxRedirects` is therefore irrelevant. With following disabled it is
      // never consulted, so it stays at Dio's default rather than being set to
      // a misleading 0.
      followRedirects: false,
    ),
  );

  // Installed first, so it is the outermost guard on every request.
  dio.interceptors.add(
    OriginGuardInterceptor(allowedOrigin: config.baseUri.origin),
  );

  return dio;
}
