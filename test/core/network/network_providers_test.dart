import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/config/app_config_providers.dart';
import 'package:minos/core/network/auth/frappe_session_interceptor.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';
import 'package:minos/core/network/network_providers.dart';
import 'package:minos/core/network/origin_guard_interceptor.dart';
import 'package:minos/features/authentication/application/authentication_providers.dart';

AppConfig get _config =>
    AppConfig.resolve(rawBaseUrl: 'https://erp.example.com');

ProviderContainer _container() {
  final ProviderContainer container = ProviderContainer(
    overrides: [appConfigProvider.overrideWithValue(_config)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('appConfigProvider has no default and refuses to be read', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(appConfigProvider),
      throwsA(isA<ProviderException>()),
    );
  });

  test('dioProvider puts the origin guard outermost', () {
    final Dio dio = _container().read(dioProvider);

    final int guard =
        dio.interceptors.indexWhere((Interceptor i) => i is OriginGuardInterceptor);
    final int session = dio.interceptors
        .indexWhere((Interceptor i) => i is FrappeSessionInterceptor);
    expect(guard, isNonNegative);
    expect(session, greaterThan(guard));
    expect(dio.options.baseUrl, 'https://erp.example.com');
    expect(dio.options.followRedirects, isFalse);
  });

  test('the interceptor shares the provider session store', () {
    final ProviderContainer container = _container();

    final SessionStore store = container.read(sessionStoreProvider);
    final FrappeSessionInterceptor interceptor = container
        .read(dioProvider)
        .interceptors
        .whereType<FrappeSessionInterceptor>()
        .single;

    expect(interceptor.store, same(store));
  });

  test('sessionStoreProvider stays stable for the container lifetime', () {
    final ProviderContainer container = _container();

    expect(
      identical(
        container.read(sessionStoreProvider),
        container.read(sessionStoreProvider),
      ),
      isTrue,
    );
  });

  test('disposing the container closes the Dio client', () {
    final ProviderContainer container = ProviderContainer(
      overrides: [appConfigProvider.overrideWithValue(_config)],
    );
    final _CloseRecorder recorder = _CloseRecorder();
    container.read(dioProvider).httpClientAdapter = recorder;

    container.dispose();

    expect(recorder.closed, isTrue, reason: 'a leaked client holds sockets open');
    expect(recorder.force, isTrue);
  });

  test('the controller never disposes the shared store', () {
    final ProviderContainer container = _container();
    final SessionStore store = container.read(sessionStoreProvider);
    final List<SessionEndReason> reasons = <SessionEndReason>[];
    store.addEndListener(reasons.add);

    container.read(authenticationControllerProvider.notifier).signOut();

    // The store is still the same live instance, and still notifying.
    expect(container.read(sessionStoreProvider), same(store));
    expect(
      store.install(
        SessionRecord(
          tokens: SessionTokens(sid: 'later-sid'),
          identity: SessionIdentity(
            userId: 'cashier@example.com',
            displayName: 'Cashier',
            since: DateTime.utc(2026, 1, 1),
          ),
        ),
        expectedGeneration: store.generation,
      ),
      SessionInstallOutcome.installed,
    );
    store.clear(SessionEndReason.serverDeletedCookie);
    expect(reasons, <SessionEndReason>[SessionEndReason.serverDeletedCookie]);
  });
}

/// Records whether a client was closed, and with what force.
final class _CloseRecorder implements HttpClientAdapter {
  bool closed = false;
  bool force = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw UnimplementedError('no request is expected in this test');
  }

  @override
  void close({bool force = false}) {
    closed = true;
    this.force = force;
  }
}
