import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../config/app_config_providers.dart';
import '../session/session_store.dart';
import 'auth/frappe_session_interceptor.dart';
import 'dio_client.dart';

/// The process-wide session holder.
///
/// One instance per container so the interceptor and the login API can never
/// disagree about which session is current.
///
/// ## Lifetime: the container owns it, not the controller
///
/// The store is created here and disposed by this provider's `ref.onDispose`,
/// which runs when the **`ProviderContainer` itself is torn down**. Nothing
/// else disposes it — not `AuthenticationController`, not the interceptor, not
/// `FrappeAuthApi` (which has no reference to it at all).
///
/// That gives three distinct lifetimes, and it matters not to confuse them:
///
/// * **Rebuilding or disposing the controller while its container lives** —
///   e.g. a provider invalidation, a hot reload, a screen being torn down —
///   leaves this store, and its [SessionRecord], exactly where it was. The
///   controller's `ref.onDispose` only advances the generation so in-flight
///   logins are abandoned; it never clears the record. A rebuilt controller
///   reads the record back and publishes `SignedIn` with the genuine identity.
/// * **Disposing the whole container** — an app teardown, or a test's
///   `container.dispose()` — runs `store.dispose()`, which drops the record and
///   makes the store terminal. The in-memory session is gone. This is the
///   *intended* behaviour: there is no persistence, so process death loses the
///   session by construction.
/// * **Cross-container reuse in tests** — a test that disposes one container
///   and builds another keeps the session **only because it passes the same
///   store explicitly** via `sessionStoreProvider.overrideWithValue(store)`.
///   That proves the controller reads the store rather than caching a session
///   of its own; it is not evidence that a session survives a real app
///   container teardown, which it does not.
final Provider<SessionStore> sessionStoreProvider = Provider<SessionStore>((
  Ref ref,
) {
  final SessionStore store = SessionStore();
  ref.onDispose(store.dispose);
  return store;
});

/// The app's single `Dio` client, with both interceptors installed in order.
///
/// `createDioClient` installs `OriginGuardInterceptor` first; the session
/// interceptor is appended, so every outgoing request is origin-checked before
/// a cookie can be attached to it. Redirects remain disabled upstream, so no
/// hop exists in which the cookie could be forwarded to another origin.
///
/// The client is closed by this provider when it is disposed, so the connection
/// pool and any open sockets die with the container instead of leaking across a
/// rebuild. There is exactly one `Dio` per container and one `SessionStore`
/// behind it; both are rebuilt together, never mixed.
final Provider<Dio> dioProvider = Provider<Dio>((Ref ref) {
  final AppConfig config = ref.watch(appConfigProvider);
  final SessionStore store = ref.watch(sessionStoreProvider);

  final Dio dio = createDioClient(config: config);
  dio.interceptors.add(FrappeSessionInterceptor(store: store));
  ref.onDispose(() => dio.close(force: true));
  return dio;
});
