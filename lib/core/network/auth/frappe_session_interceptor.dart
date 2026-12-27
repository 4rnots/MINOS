import 'package:dio/dio.dart';

import '../../session/session_record.dart';
import '../../session/session_store.dart';
import 'session_cookie_parser.dart';
import 'set_cookie_headers.dart';

/// Attaches the current session cookie and observes explicit server deletions.
///
/// This interceptor is **not** an authentication mechanism. It never validates
/// a login, never reads a response body, and has no way to call
/// [SessionStore.install]: a `Set-Cookie` seen on any response is evidence that
/// a cookie exists, not evidence that a login succeeded. Only `FrappeAuthApi`
/// may create a session, and only after checking the login contract.
///
/// ## Placement
///
/// Registered **after** `OriginGuardInterceptor`, so `onRequest` runs second.
/// That is a security property, not a style choice: a request the guard is
/// about to reject must not first be dressed with a bearer credential.
///
/// ## Cookie ownership
///
/// This interceptor owns the `Cookie` header outright. Any caller-supplied
/// value is removed before the session is applied, so a header written by
/// accident — or by a screen trying to be clever — cannot smuggle a second
/// credential past the store, and cannot silently outlive a sign-out.
///
/// ## Deletion detection runs on both paths
///
/// The client accepts `2xx` only (`validateStatus` is left at Dio's default), so
/// a `403` carrying `Set-Cookie: sid=…; Max-Age=0` reaches us through [onError],
/// not [onResponse]. Observing only successful responses would miss precisely
/// the case that matters. The status code itself is *not* interpreted here:
/// deciding what a 403 means is the API layer's job, and Task 2A deliberately
/// draws no conclusion about expiry.
///
/// ## Deletions are attributed to the session that asked
///
/// [onRequest] records the [SessionStore.generation] the request set out under.
/// A deletion observed on the way back clears **only** that generation, so a
/// response from an old session cannot end a newer one, and a request that set
/// out unauthenticated cannot end a session installed while it was in flight.
final class FrappeSessionInterceptor extends Interceptor {
  FrappeSessionInterceptor({
    required this.store,
    this.loginPath = defaultLoginPath,
  });

  /// Requests to this path are exempt from cookie attachment, so a stale
  /// session is never presented alongside fresh credentials.
  static const String defaultLoginPath = '/api/method/login';

  /// The `extra` key carrying the epoch a request started under. Internal, and
  /// only ever read back on the same `RequestOptions`.
  static const String generationKey = 'minos.session.generation';

  static const String _cookieHeader = 'cookie';

  final SessionStore store;
  final String loginPath;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[generationKey] = store.generation;
    _discardCallerCookie(options.headers);

    final SessionRecord? session = store.read();
    if (session != null && !_isLoginPath(options)) {
      options.headers[_cookieHeader] = 'sid=${session.tokens.sid}';
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    _observeDeletion(response);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final Response<Object?>? response = err.response;
    if (response != null) {
      _observeDeletion(response);
    }
    handler.next(err);
  }

  void _observeDeletion(Response<Object?> response) {
    // Nothing to end: a stray deletion while signed out must not touch the
    // epoch, because advancing it would invalidate a login that is in flight.
    if (!store.hasSession) {
      return;
    }
    final List<String>? values = setCookieValues(response.headers);
    if (values == null) {
      return;
    }
    if (!SessionCookieParser.isSidDeletion(values)) {
      return;
    }
    final Object? recorded =
        response.requestOptions.extra[generationKey];
    if (recorded is! int) {
      // The deletion cannot be attributed to a session generation, so it is not
      // acted on: an unattributable deletion is not evidence about *this*
      // session.
      return;
    }
    store.clear(
      SessionEndReason.serverDeletedCookie,
      expectedGeneration: recorded,
    );
  }

  /// Exact match, not `endsWith`.
  ///
  /// A suffix test would exempt `/api/method/logout/api/method/login` and would
  /// hide a configuration mistake, so the request path is compared for
  /// equality after removing the client's own base path (a deployment may mount
  /// Frappe under `/erp`, where the wire path is `/erp/api/method/login`).
  bool _isLoginPath(RequestOptions options) {
    final String path = options.uri.path;
    final String basePath = Uri.parse(options.baseUrl).path;
    final String prefix = basePath.endsWith('/') && basePath.length > 1
        ? basePath.substring(0, basePath.length - 1)
        : basePath;
    final String relative = prefix.isNotEmpty &&
            prefix != '/' &&
            path.startsWith('$prefix/')
        ? path.substring(prefix.length)
        : path;
    return relative == loginPath;
  }

  /// Removes every casing of the `Cookie` header, leaving the store as the only
  /// source of the session cookie.
  static void _discardCallerCookie(Map<String, Object?> headers) {
    final List<String> stale = <String>[
      for (final String key in headers.keys)
        if (key.toLowerCase() == _cookieHeader) key,
    ];
    for (final String key in stale) {
      headers.remove(key);
    }
  }
}
