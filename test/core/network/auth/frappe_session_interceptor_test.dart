import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/network/auth/frappe_session_interceptor.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';
import 'package:minos/core/network/dio_client.dart';
import 'package:minos/core/network/origin_guard_interceptor.dart';

import '../support/gated_adapter.dart';
import '../support/recording_adapter.dart';

const String _liveCookie = 'sid=abc123; Path=/; HttpOnly; SameSite=Lax';
const String _deletedCookie =
    'sid=; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Max-Age=0; Path=/';

String? _header(RequestOptions options, String name) {
  for (final MapEntry<String, Object?> entry in options.headers.entries) {
    if (entry.key.toLowerCase() == name) {
      return entry.value?.toString();
    }
  }
  return null;
}

class _Harness {
  _Harness({
    int statusCode = 200,
    String body = '{}',
    List<String>? setCookie,
    String baseUrl = 'https://erp.example.com',
    bool gated = false,
  }) {
    store = SessionStore();
    final Map<String, List<String>> headers = <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      'set-cookie': ?setCookie,
    };
    if (gated) {
      _gated = GatedAdapter(
        statusCode: statusCode,
        body: body,
        headers: headers,
      );
    } else {
      _recording = RecordingAdapter(
        statusCode: statusCode,
        body: body,
        headers: headers,
      );
    }
    dio = createDioClient(config: AppConfig.resolve(rawBaseUrl: baseUrl));
    dio.interceptors.add(FrappeSessionInterceptor(store: store));
    dio.httpClientAdapter = _gated ?? _recording!;
  }

  late final SessionStore store;
  late final Dio dio;

  RecordingAdapter? _recording;
  GatedAdapter? _gated;

  List<RequestOptions> get requests => _gated?.requests ?? _recording!.requests;

  GatedAdapter get gate => _gated!;

  /// Installs through the real epoch protocol, as a caller must. The store
  /// admits a whole record only, so a session always has an identity too.
  void signIn(String sid) => store.install(
        SessionRecord(
          tokens: SessionTokens(sid: sid),
          identity: SessionIdentity(
            userId: 'cashier@example.com',
            displayName: 'Cashier',
            since: DateTime.utc(2026, 1, 1),
          ),
        ),
        expectedGeneration: store.generation,
      );
}

void main() {
  test('attaches the session cookie to a normal request', () async {
    final _Harness h = _Harness();
    h.signIn('abc123');

    await h.dio.get<Object?>('/api/resource/Item');

    expect(_header(h.requests.single, 'cookie'), 'sid=abc123');
  });

  test('sends no cookie when no session exists', () async {
    final _Harness h = _Harness();

    await h.dio.get<Object?>('/api/resource/Item');

    expect(_header(h.requests.single, 'cookie'), isNull);
  });

  test('never presents a stale cookie to the login endpoint', () async {
    final _Harness h = _Harness();
    h.signIn('stale-sid');

    await h.dio.post<Object?>('/api/method/login');

    expect(_header(h.requests.single, 'cookie'), isNull);
  });

  group('login exemption is an exact path match', () {
    test('a lookup that merely starts with the login path still gets the '
        'cookie', () async {
      final _Harness h = _Harness();
      h.signIn('abc123');

      await h.dio.get<Object?>('/api/method/loginx');

      expect(_header(h.requests.single, 'cookie'), 'sid=abc123');
    });

    test('a sub-path of the login route is not the login route', () async {
      final _Harness h = _Harness();
      h.signIn('abc123');

      await h.dio.get<Object?>('/api/method/login/anything');

      expect(_header(h.requests.single, 'cookie'), 'sid=abc123');
    });

    test('the exemption survives a base path prefix', () async {
      final _Harness h = _Harness(baseUrl: 'https://erp.example.com/erp');
      h.signIn('abc123');

      await h.dio.post<Object?>('/api/method/login');

      expect(h.requests.single.uri.path, '/erp/api/method/login');
      expect(_header(h.requests.single, 'cookie'), isNull);
    });

    test('a prefixed non-login route still gets the cookie', () async {
      final _Harness h = _Harness(baseUrl: 'https://erp.example.com/erp');
      h.signIn('abc123');

      await h.dio.get<Object?>('/api/resource/Item');

      expect(_header(h.requests.single, 'cookie'), 'sid=abc123');
    });
  });

  group('the interceptor owns the Cookie header', () {
    test('a caller supplied cookie cannot replace the session cookie', () async {
      final _Harness h = _Harness();
      h.signIn('abc123');

      await h.dio.get<Object?>(
        '/api/resource/Item',
        options: Options(headers: <String, Object?>{'cookie': 'sid=explicit'}),
      );

      expect(_header(h.requests.single, 'cookie'), 'sid=abc123');
    });

    test('a caller supplied cookie is dropped entirely when signed out',
        () async {
      final _Harness h = _Harness();

      await h.dio.get<Object?>(
        '/api/resource/Item',
        options: Options(headers: <String, Object?>{'Cookie': 'sid=smuggled'}),
      );

      expect(_header(h.requests.single, 'cookie'), isNull);
    });

    test('a caller supplied cookie cannot be smuggled to the login endpoint',
        () async {
      final _Harness h = _Harness();

      await h.dio.post<Object?>(
        '/api/method/login',
        options: Options(headers: <String, Object?>{'cookie': 'sid=smuggled'}),
      );

      expect(_header(h.requests.single, 'cookie'), isNull);
    });
  });

  test('never establishes a session from a Set-Cookie on a plain response',
      () async {
    final _Harness h = _Harness(setCookie: <String>[_liveCookie]);

    await h.dio.get<Object?>('/api/resource/Item');

    expect(h.store.hasSession, isFalse);
    expect(h.store.read(), isNull);
  });

  test('does not silently replace an existing session with a new sid', () async {
    final _Harness h = _Harness(setCookie: <String>['sid=rotated; Path=/']);
    h.signIn('abc123');

    await h.dio.get<Object?>('/api/resource/Item');

    expect(h.store.read()!.tokens.sid, 'abc123');
  });

  test('clears the session when a 403 deletes the cookie (error path)',
      () async {
    final _Harness h = _Harness(
      statusCode: 403,
      body: '{"exc_type":"PermissionError"}',
      setCookie: <String>[_deletedCookie],
    );
    h.signIn('abc123');
    final List<SessionEndReason> reasons = <SessionEndReason>[];
    h.store.addEndListener(reasons.add);

    await expectLater(
      h.dio.get<Object?>('/api/resource/Item'),
      throwsA(isA<DioException>()),
    );

    expect(h.store.hasSession, isFalse);
    expect(reasons, <SessionEndReason>[SessionEndReason.serverDeletedCookie]);
  });

  test('clears the session when a 200 deletes the cookie', () async {
    final _Harness h = _Harness(setCookie: <String>[_deletedCookie]);
    h.signIn('abc123');

    await h.dio.get<Object?>('/api/resource/Item');

    expect(h.store.hasSession, isFalse);
  });

  test('ignores a malformed sid instead of storing it', () async {
    final _Harness h = _Harness(setCookie: <String>['sid=ab c; Path=/']);
    h.signIn('abc123');

    await h.dio.get<Object?>('/api/resource/Item');

    expect(h.store.read()!.tokens.sid, 'abc123');
  });

  test('attaches no CSRF header in Task 2A', () async {
    final _Harness h = _Harness();
    h.signIn('abc123');

    await h.dio.post<Object?>('/api/method/thing');

    expect(_header(h.requests.single, 'x-frappe-csrf-token'), isNull);
  });

  group('stale responses cannot end a newer session', () {
    test('a deletion response from an older session leaves the new one alone',
        () async {
      final _Harness h = _Harness(
        statusCode: 403,
        body: '{"exc_type":"PermissionError"}',
        setCookie: <String>[_deletedCookie],
        gated: true,
      );
      h.signIn('old-sid');
      expect(h.store.generation, 1);

      final Future<Response<Object?>> pending =
          h.dio.get<Object?>('/api/resource/Item');
      await h.gate.started.future;

      // The operator signs out and a fresh session is established while the
      // old request is still in flight.
      h.store.clear(SessionEndReason.signedOut);
      h.signIn('new-sid');

      final Future<void> caught =
          expectLater(pending, throwsA(isA<DioException>()));
      h.gate.release();
      await caught;

      expect(h.store.read()!.tokens.sid, 'new-sid');
    });

    test('a request that started signed out cannot end a session established '
        'later', () async {
      final _Harness h = _Harness(
        statusCode: 403,
        body: '{"exc_type":"PermissionError"}',
        setCookie: <String>[_deletedCookie],
        gated: true,
      );

      final Future<Response<Object?>> pending =
          h.dio.get<Object?>('/api/resource/Item');
      await h.gate.started.future;
      expect(h.store.hasSession, isFalse);

      h.signIn('late-session');

      final Future<void> caught =
          expectLater(pending, throwsA(isA<DioException>()));
      h.gate.release();
      await caught;

      expect(h.store.read()!.tokens.sid, 'late-session');
    });

    test('a deletion attributed to the current session still clears it',
        () async {
      final _Harness h = _Harness(
        setCookie: <String>[_deletedCookie],
        gated: true,
      );
      h.signIn('current');
      final int epoch = h.store.generation;

      final Future<Response<Object?>> pending =
          h.dio.get<Object?>('/api/resource/Item');
      await h.gate.started.future;
      expect(h.store.generation, epoch);

      h.gate.release();
      await pending;

      expect(h.store.hasSession, isFalse);
    });
  });

  test('is registered after the origin guard, so it cannot dress a rejected '
      'request with a credential', () async {
    final _Harness h = _Harness();
    h.signIn('abc123');

    final int guard = h.dio.interceptors
        .indexWhere((Interceptor i) => i is OriginGuardInterceptor);
    final int session = h.dio.interceptors
        .indexWhere((Interceptor i) => i is FrappeSessionInterceptor);
    expect(guard, isNonNegative);
    expect(session, greaterThan(guard));

    await expectLater(
      h.dio.fetch<Object?>(
        RequestOptions(
          path: '/api/resource/Item',
          baseUrl: 'https://evil.example',
        ),
      ),
      throwsA(isA<DioException>()),
    );
    expect(h.requests, isEmpty);
  });
}
