import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/api_failure.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';
import 'package:minos/core/network/network_providers.dart';
import 'package:minos/features/authentication/application/authentication_controller.dart';
import 'package:minos/features/authentication/application/authentication_providers.dart';
import 'package:minos/features/authentication/application/authentication_state.dart';
import 'package:minos/features/authentication/data/frappe_auth_api.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/features/authentication/data/sign_in_result.dart';

final SessionIdentity _identity = SessionIdentity(
  userId: 'cashier@example.com',
  displayName: 'Dewi Lestari',
  since: DateTime.utc(2026, 1, 1),
);

/// A validated login, as `FrappeAuthApi` now returns it: credential and
/// identity together, installed by nobody yet.
ValidatedSignIn _validated({String sid = 'abc123'}) => ValidatedSignIn(
  tokens: SessionTokens(sid: sid, issuedAt: DateTime.utc(2026, 1, 1)),
  identity: _identity,
);

/// Stands in for [FrappeAuthApi]: it validates and returns, and installs
/// nothing — the controller does that. The real API has no store either.
class _FakeAuthApi extends FrappeAuthApi {
  _FakeAuthApi({
    this.result,
    this.throwOnCall = false,
  }) : super(dio: Dio());

  final SignInResult? result;
  final bool throwOnCall;
  final List<String> calls = <String>[];
  Completer<SignInResult>? gate;

  @override
  Future<SignInResult> signIn({
    required String username,
    required String password,
  }) async {
    calls.add(username);
    final SignInResult value = gate != null
        ? await gate!.future
        : result ??
            const SignInRejected(
              LoginRejected(LoginRejectionReason.unexpectedMessage),
            );
    if (throwOnCall) {
      throw StateError('transport exploded');
    }
    return value;
  }
}

void main() {
  late SessionStore store;
  late _FakeAuthApi api;
  late ProviderContainer container;

  void build({
    SignInResult? result,
    bool throwOnCall = false,
    Completer<SignInResult>? gate,
  }) {
    store = SessionStore();
    api = _FakeAuthApi(result: result, throwOnCall: throwOnCall)..gate = gate;
    container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        frappeAuthApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
  }

  AuthenticationState state() =>
      container.read(authenticationControllerProvider);

  AuthenticationController controllerOf() =>
      container.read(authenticationControllerProvider.notifier);

  test('starts signed out with no failure', () {
    build();
    final AuthenticationState initial = state();
    expect(initial, isA<SignedOut>());
    expect((initial as SignedOut).failure, isNull);
    expect(store.hasSession, isFalse);
  });

  test('a successful sign-in becomes SignedIn and holds the session', () async {
    build(result: _validated());

    await controllerOf().signIn(username: 'cashier', password: 'secret');

    final AuthenticationState result = state();
    expect(result, isA<SignedIn>());
    expect((result as SignedIn).identity, _identity);
    expect(store.hasSession, isTrue);
  });

  test('a validated login installs credential and identity together', () async {
    build(result: _validated());

    await controllerOf().signIn(username: 'cashier', password: 'secret');

    final SessionRecord? held = store.read();
    expect(held, isNotNull);
    expect(held!.tokens.sid, 'abc123');
    expect(held.identity, _identity);
    expect(store.generation, 1, reason: 'exactly one install');
  });

  test('a rejected login installs neither half', () async {
    build(result: const SignInRejected(InvalidCredentials()));

    await controllerOf().signIn(username: 'cashier', password: 'wrong');

    expect(store.read(), isNull);
    expect(store.generation, 0);
  });

  test('a rejected sign-in surfaces the failure and keeps no session', () async {
    build(result: const SignInRejected(InvalidCredentials()));

    await controllerOf().signIn(username: 'cashier', password: 'wrong');

    final AuthenticationState result = state();
    expect(result, isA<SignedOut>());
    expect((result as SignedOut).failure, isA<InvalidCredentials>());
    expect(store.hasSession, isFalse);
  });

  test('a transported failure is reported without leaking the credential',
      () async {
    build(
      result: const SignInRejected(
        BackendAuthFailure(ServerFailure(statusCode: 500)),
      ),
    );

    await controllerOf().signIn(username: 'cashier', password: 'secret');

    expect(state().toString(), isNot(contains('secret')));
  });

  group('the controller is not left in SigningIn', () {
    test('an unexpected exception becomes a typed failure', () async {
      build(throwOnCall: true);

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      final AuthenticationState result = state();
      expect(result, isA<SignedOut>());
      expect(result, isNot(isA<SigningIn>()));
      expect((result as SignedOut).failure, isA<BackendAuthFailure>());
      expect(store.hasSession, isFalse);
    });

    test('the thrown message never reaches authentication state', () async {
      build(throwOnCall: true);

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(state().toString(), isNot(contains('transport exploded')));
    });

    test('a later attempt still works after an exception', () async {
      build(throwOnCall: true);
      await controllerOf().signIn(username: 'cashier', password: 'secret');

      api = _FakeAuthApi(result: _validated());
      container.dispose();
      container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          frappeAuthApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(state(), isA<SignedIn>());
    });
  });

  group('sign-in is only accepted from a signed-out state', () {
    test('a second sign-in while authenticated does nothing', () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(api.calls, hasLength(1));
      expect(state(), isA<SignedIn>());
    });

    test('a second sign-in while one is in flight is ignored', () async {
      final Completer<SignInResult> gate = Completer<SignInResult>();
      build(gate: gate);

      final Future<void> first =
          controllerOf().signIn(username: 'cashier', password: 'secret');
      final Future<void> second =
          controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(api.calls, hasLength(1));
      gate.complete(_validated());
      await Future.wait(<Future<void>>[first, second]);
      expect(api.calls, hasLength(1));
      expect(state(), isA<SignedIn>());
    });

    test('signing in is possible again after a sign-out', () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      controllerOf().signOut();

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(api.calls, hasLength(2));
      expect(state(), isA<SignedIn>());
    });

    test('signing in is possible from SessionEnded', () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      store.clear(SessionEndReason.serverDeletedCookie);
      expect(state(), isA<SessionEnded>());

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(state(), isA<SignedIn>());
    });
  });

  group('a sign-out during an in-flight login invalidates it', () {
    test('the pending completion does not restore authentication', () async {
      final Completer<SignInResult> gate = Completer<SignInResult>();
      build(gate: gate);

      final Future<void> pending =
          controllerOf().signIn(username: 'cashier', password: 'secret');
      expect(state(), isA<SigningIn>());

      controllerOf().signOut();
      expect(state(), isA<SignedOut>());

      gate.complete(_validated());
      await pending;

      expect(state(), isA<SignedOut>());
      expect((state() as SignedOut).failure, isNull);
      expect(store.hasSession, isFalse, reason: 'the epoch guard refuses it');
    });

    test('a later successful sign-in is unaffected by the abandoned one',
        () async {
      final Completer<SignInResult> gate = Completer<SignInResult>();
      build(gate: gate);
      final Future<void> abandoned =
          controllerOf().signIn(username: 'cashier', password: 'secret');
      controllerOf().signOut();

      api.gate = null;
      api = _FakeAuthApi(result: _validated());
      container.dispose();
      container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          frappeAuthApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      expect(state(), isA<SignedIn>());

      gate.complete(_validated());
      await abandoned;

      expect(state(), isA<SignedIn>(), reason: 'the stale result is ignored');
    });
  });

  group('controller disposal is not a sign-out', () {
    test('a pending login is abandoned and installs nothing', () async {
      final Completer<SignInResult> gate = Completer<SignInResult>();
      build(gate: gate);

      final Future<void> pending =
          controllerOf().signIn(username: 'cashier', password: 'secret');
      expect(state(), isA<SigningIn>());
      final int beforeDispose = store.generation;

      // Teardown without signOut. The notifier loses the right to write state,
      // and the store's epoch is advanced so any install is refused.
      container.dispose();
      expect(
        store.generation,
        beforeDispose + 1,
        reason: 'disposal abandons in-flight work through the epoch',
      );

      gate.complete(_validated());
      await pending;

      // The late response is a *validated* login — nothing about the response
      // says "discard me". It is the controller's own disposal guard that
      // drops it, and no session exists afterwards.
      expect(store.hasSession, isFalse);
      expect(store.read(), isNull);
    });

    test('an established session survives the controller being disposed',
        () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      expect(store.hasSession, isTrue);

      container.dispose();

      expect(store.hasSession, isTrue, reason: 'disposal is not a sign-out');
      expect(store.read()!.tokens.sid, 'abc123');
      expect(store.read()!.identity, _identity);
    });

    test('a rebuilt controller restores SignedIn from the record', () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      final SessionRecord installed = store.read()!;

      // The container goes away; the store does not, because this test hands
      // the *same* instance to the next container via `overrideWithValue`.
      // In production the store belongs to the container and would be disposed
      // with it — this test is about the controller reading the record back,
      // not about a session surviving a real app teardown.
      container.dispose();

      api = _FakeAuthApi();
      container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          frappeAuthApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      final AuthenticationState rebuilt = state();

      expect(rebuilt, isA<SignedIn>());
      // The identity is the one the server confirmed for this credential, not
      // one reconstructed from the `sid` or the username.
      expect((rebuilt as SignedIn).identity, _identity);
      expect(rebuilt.identity, installed.identity);
      // Reading is not installing, and no request is made. The epoch does move
      // — the old notifier's teardown calls `invalidatePendingOperations` — but
      // the record itself is untouched, and the rebuild installs nothing.
      expect(store.read()!.tokens.sid, 'abc123');
      expect(api.calls, isEmpty);
      expect(
        store.read(),
        same(installed),
        reason: 'a rebuild neither replaces nor re-installs the record',
      );
    });

    test('a rebuild while authenticated refuses a second login', () async {
      build(result: _validated());
      await controllerOf().signIn(username: 'cashier', password: 'secret');
      container.dispose();

      api = _FakeAuthApi(result: _validated(sid: 'other-sid'));
      container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          frappeAuthApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      await controllerOf().signIn(username: 'other', password: 'secret');

      // No silent replacement: the existing session is still the only one.
      expect(store.read()!.tokens.sid, 'abc123');
      expect(store.read()!.identity, _identity);
      expect(api.calls, isEmpty, reason: 'refused before spending a request');
    });

    test('a rebuilt controller can sign in against the same store', () async {
      final Completer<SignInResult> gate = Completer<SignInResult>();
      build(gate: gate);
      final Future<void> abandoned =
          controllerOf().signIn(username: 'cashier', password: 'secret');
      container.dispose();
      gate.complete(_validated());
      await abandoned;

      api = _FakeAuthApi(result: _validated());
      container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          frappeAuthApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      await controllerOf().signIn(username: 'cashier', password: 'secret');

      expect(state(), isA<SignedIn>());
      expect(store.hasSession, isTrue);
    });
  });

  test('a server-deleted cookie ends the session precisely', () async {
    build(result: _validated());
    await controllerOf().signIn(username: 'cashier', password: 'secret');
    expect(state(), isA<SignedIn>());

    store.clear(SessionEndReason.serverDeletedCookie);

    final AuthenticationState result = state();
    expect(result, isA<SessionEnded>());
    expect(
      (result as SessionEnded).reason,
      SessionEndReason.serverDeletedCookie,
    );
    // Observation only: deleting the cookie is not treated as proven expiry.
    expect(result.toString(), 'SessionEnded(serverDeletedCookie)');
  });

  test('a local sign-out is not reported as a server event', () async {
    build(result: _validated());
    await controllerOf().signIn(username: 'cashier', password: 'secret');

    controllerOf().signOut();

    expect(state(), isA<SignedOut>());
    expect(state(), isNot(isA<SessionEnded>()));
  });

  test('signOut clears the whole record and returns to SignedOut', () async {
    build(result: _validated());
    await controllerOf().signIn(username: 'cashier', password: 'secret');

    controllerOf().signOut();

    expect(state(), isA<SignedOut>());
    expect((state() as SignedOut).failure, isNull);
    expect(store.hasSession, isFalse);
    // Credential and identity go together: no half-session survives.
    expect(store.read(), isNull);
  });

  test('signing out then in again yields the new session, not the old', () async {
    build(result: _validated(sid: 'first-sid'));
    await controllerOf().signIn(username: 'cashier', password: 'secret');
    controllerOf().signOut();

    api = _FakeAuthApi(result: _validated(sid: 'second-sid'));
    container.dispose();
    container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        frappeAuthApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);

    await controllerOf().signIn(username: 'cashier', password: 'secret');

    expect(store.read()!.tokens.sid, 'second-sid');
    expect(store.read()!.identity, _identity);
  });

  test('a disposed store refuses the login and clears the record', () async {
    build(result: _validated());
    store.dispose();

    await controllerOf().signIn(username: 'cashier', password: 'secret');

    final AuthenticationState result = state();
    expect(result, isA<SignedOut>());
    expect(
      ((result as SignedOut).failure! as LoginRejected).reason,
      LoginRejectionReason.storeDisposed,
    );
    expect(store.read(), isNull);
  });

  test('a stale login cannot overwrite a newer session', () async {
    final Completer<SignInResult> gate = Completer<SignInResult>();
    build(gate: gate);

    final Future<void> stale =
        controllerOf().signIn(username: 'cashier', password: 'secret');
    expect(state(), isA<SigningIn>());

    // A sign-out moves the epoch, then a newer attempt installs its own
    // session. The first attempt's response arrives afterwards.
    controllerOf().signOut();
    api = _FakeAuthApi(result: _validated(sid: 'winner-sid'));
    container.dispose();
    container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        frappeAuthApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    await controllerOf().signIn(username: 'winner', password: 'secret');

    gate.complete(_validated(sid: 'loser-sid'));
    await stale;

    // The loser never installs, and the winner's record is byte-identical.
    expect(store.read()!.tokens.sid, 'winner-sid');
    expect(store.read()!.identity, _identity);
    expect(state(), isA<SignedIn>());
  });

  test('state never carries the session cookie in its description', () async {
    build(result: _validated());
    await controllerOf().signIn(username: 'cashier', password: 'secret');
    expect(state().toString(), isNot(contains('abc123')));
  });
}
