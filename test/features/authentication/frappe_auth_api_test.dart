import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/network/api_failure.dart';
import 'package:minos/core/network/auth/frappe_session_interceptor.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';
import 'package:minos/core/network/dio_client.dart';
import 'package:minos/features/authentication/data/frappe_auth_api.dart';
import 'package:minos/features/authentication/data/sign_in_result.dart';

import '../../core/network/support/gated_adapter.dart';
import '../../core/network/support/recording_adapter.dart';

/// Fixed clock for identity fixtures: `since` is not what these tests judge.
final DateTime _epoch = DateTime.utc(2026, 1, 1);

const String _successBody = '{"message":"Logged In"}';

/// The shape sandbox 15.53.0 returns: `message`, `full_name` and `home_page`
/// as siblings, and no `user_id`.
const String _successBodyWithName =
    '{"message":"Logged In","full_name":"Dewi Lestari","home_page":"/desk"}';
const String _liveCookie = 'sid=abc123; Path=/; HttpOnly; SameSite=Lax';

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
    String body = _successBodyWithName,
    List<String>? setCookie = const <String>[_liveCookie],
    String contentType = 'application/json',
    bool gated = false,
  }) {
    store = SessionStore();
    final Map<String, List<String>> headers = <String, List<String>>{
      Headers.contentTypeHeader: <String>[contentType],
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
    dio = createDioClient(
      config: AppConfig.resolve(rawBaseUrl: 'https://erp.example.com'),
    );
    dio.interceptors.add(FrappeSessionInterceptor(store: store));
    dio.httpClientAdapter = _gated ?? _recording!;
    api = FrappeAuthApi(dio: dio);
  }

  late final SessionStore store;
  late final Dio dio;
  late final FrappeAuthApi api;

  RecordingAdapter? _recording;
  GatedAdapter? _gated;

  List<RequestOptions> get requests => _gated?.requests ?? _recording!.requests;

  List<String> get requestBodies => _recording!.requestBodies;

  GatedAdapter get gate => _gated!;

  Future<SignInResult> signIn({
    String username = 'cashier@example.com',
    String password = r'p@ss word',
  }) => api.signIn(username: username, password: password);

  RequestOptions get sent => requests.single;
}

SignInFailure _failureOf(SignInResult result) {
  expect(result, isA<SignInRejected>());
  return (result as SignInRejected).failure;
}

LoginRejectionReason _reasonOf(SignInFailure failure) {
  expect(failure, isA<LoginRejected>());
  return (failure as LoginRejected).reason;
}

void main() {
  test('sends a form-encoded body and no credential in any header', () async {
    final _Harness h = _Harness();

    await h.signIn();

    final RequestOptions sent = h.sent;
    expect(sent.path, '/api/method/login');
    expect(sent.method, 'POST');
    expect(
      sent.contentType ?? _header(sent, 'content-type'),
      contains('application/x-www-form-urlencoded'),
    );
    expect(h.requestBodies.single, contains('usr=cashier'));
    expect(h.requestBodies.single, contains('&pwd='));
    expect(h.requestBodies.single, isNot(contains('{')));
    expect(_header(sent, 'cookie'), isNull);
    expect(_header(sent, 'authorization'), isNull);
    for (final Object? value in sent.headers.values) {
      expect(value.toString(), isNot(contains('p@ss')));
    }
  });

  test('returns a validated login, and installs nothing itself', () async {
    final _Harness h = _Harness();

    final SignInResult result = await h.signIn();

    expect(result, isA<ValidatedSignIn>());
    final ValidatedSignIn validated = result as ValidatedSignIn;
    expect(validated.tokens.sid, 'abc123');
    expect(validated.identity.userId, 'cashier@example.com');
    // `full_name` is server-confirmed; the username is not a display name.
    expect(validated.identity.displayName, 'Dewi Lestari');
    // Validation is not installation: the store is still empty, and only the
    // controller may fill it.
    expect(h.store.hasSession, isFalse);
    // Neither half may print the credential.
    expect(validated.toString(), isNot(contains('abc123')));
    expect(validated.identity.toString(), isNot(contains('abc123')));
  });

  group('the display name comes from the server, or the login fails closed', () {
    test('a missing full_name refuses the login', () async {
      final _Harness h = _Harness(body: _successBody);

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.identityUnavailable);
      expect(h.store.hasSession, isFalse);
    });

    test('a blank full_name refuses the login', () async {
      final _Harness h = _Harness(
        body: '{"message":"Logged In","full_name":"   "}',
      );

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.identityUnavailable);
    });

    test('a non-string full_name refuses the login', () async {
      final _Harness h = _Harness(
        body: '{"message":"Logged In","full_name":42}',
      );

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.identityUnavailable);
    });

    test('a padded full_name is trimmed, not rejected', () async {
      final _Harness h = _Harness(
        body: '{"message":"Logged In","full_name":"  Dewi Lestari  "}',
      );

      final SignInResult result = await h.signIn();

      expect(
        (result as ValidatedSignIn).identity.displayName,
        'Dewi Lestari',
      );
    });

    test('home_page is ignored, and cannot stand in for a name', () async {
      final _Harness h = _Harness(
        body: '{"message":"Logged In","home_page":"/desk"}',
      );

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.identityUnavailable);
    });
  });

  group('the success message must match exactly', () {
    test('a leading space is not the contract', () async {
      final _Harness h = _Harness(body: '{"message":" Logged In"}');

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.unexpectedMessage);
      expect(h.store.hasSession, isFalse);
    });

    test('a trailing space is not the contract', () async {
      final _Harness h = _Harness(body: '{"message":"Logged In "}');

      final SignInFailure failure = _failureOf(await h.signIn());

      expect(_reasonOf(failure), LoginRejectionReason.unexpectedMessage);
      expect(h.store.hasSession, isFalse);
    });

    test('a padded message does not install despite a valid cookie', () async {
      final _Harness h = _Harness(
        body: '{"message":"  Logged In  "}',
        setCookie: <String>[_liveCookie],
      );

      await h.signIn();

      expect(h.store.hasSession, isFalse);
    });
  });

  test('rejects a 200 that is not a completed login', () async {
    final _Harness h = _Harness(body: '{"message":"Password Reset"}');

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(_reasonOf(failure), LoginRejectionReason.unexpectedMessage);
    expect(h.store.hasSession, isFalse);
  });

  test('rejects a 200 with no session cookie', () async {
    final _Harness h = _Harness(setCookie: null);

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(_reasonOf(failure), LoginRejectionReason.missingSessionCookie);
    expect(h.store.hasSession, isFalse);
  });

  test('rejects an implausible session cookie value', () async {
    final _Harness h = _Harness(setCookie: <String>['sid=ab c; Path=/']);

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(_reasonOf(failure), LoginRejectionReason.invalidSessionCookie);
    expect(h.store.hasSession, isFalse);
  });

  test('rejects an ambiguous cookie response instead of picking one', () async {
    final _Harness h = _Harness(
      setCookie: <String>['sid=first; Path=/', 'sid=second; Path=/'],
    );

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(_reasonOf(failure), LoginRejectionReason.missingSessionCookie);
    expect(h.store.hasSession, isFalse);
  });

  group('the API never creates a session', () {
    test('a login while a session is held still installs nothing', () async {
      final _Harness h = _Harness();
      h.store.install(
        SessionRecord(
          tokens: SessionTokens(sid: 'existing-sid'),
          identity: SessionIdentity(
            userId: 'other@example.com',
            displayName: 'Someone Else',
            since: _epoch,
          ),
        ),
        expectedGeneration: h.store.generation,
      );

      // The API no longer sees the store: refusing this login is the
      // controller's job, and the store refuses the install independently.
      final SignInResult result = await h.signIn();

      expect(result, isA<ValidatedSignIn>());
      expect(h.store.read()!.tokens.sid, 'existing-sid');
      expect(h.store.read()!.identity.userId, 'other@example.com');
    });

    test('a sign-out during the attempt changes nothing the API returns', () async {
      final _Harness h = _Harness(gated: true);
      final Future<SignInResult> pending = h.signIn();
      await h.gate.started.future;

      // The cashier abandons the attempt while it is on the wire.
      h.store.clear(SessionEndReason.signedOut);

      h.gate.release();
      final SignInResult result = await pending;

      // The response still describes a valid login — deciding it is obsolete
      // belongs to the controller, which holds the epoch it captured.
      expect(result, isA<ValidatedSignIn>());
      expect(h.store.hasSession, isFalse, reason: 'and nothing was installed');
    });

    test('a store disposed mid-flight is not touched by the API', () async {
      final _Harness h = _Harness(gated: true);
      final Future<SignInResult> pending = h.signIn();
      await h.gate.started.future;

      h.store.dispose();

      h.gate.release();
      final SignInResult result = await pending;

      expect(result, isA<ValidatedSignIn>());
      expect(h.store.hasSession, isFalse, reason: 'the store is terminal');
    });
  });



  test('refuses empty credentials without touching the throttle', () async {
    final _Harness h = _Harness();

    final SignInFailure failure = _failureOf(await h.signIn(password: ''));

    expect(_reasonOf(failure), LoginRejectionReason.emptyCredentials);
    expect(h.requests, isEmpty);
  });

  test('does not trim the password, only the username', () async {
    final _Harness h = _Harness();

    await h.signIn(username: '  cashier@example.com  ', password: ' secret ');

    expect(
      h.requestBodies.single,
      contains(RegExp(r'usr=cashier%40example\.com(&|$)')),
    );
    expect(h.requestBodies.single, contains('pwd=+secret+'));
  });

  test('maps the login 401 to invalid credentials', () async {
    final _Harness h = _Harness(
      statusCode: 401,
      body: '{"exc_type":"AuthenticationError"}',
      setCookie: null,
    );

    expect(_failureOf(await h.signIn()), isA<InvalidCredentials>());
    expect(h.store.hasSession, isFalse);
  });

  test('maps 429 to RateLimitedFailure', () async {
    final _Harness h = _Harness(
      statusCode: 429,
      body: '{"exc_type":"TooManyRequestsError"}',
      setCookie: null,
    );

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(failure, isA<BackendAuthFailure>());
    expect((failure as BackendAuthFailure).cause, isA<RateLimitedFailure>());
    expect(h.store.hasSession, isFalse);
  });

  test('maps a CSRF rejection to CsrfFailure', () async {
    final _Harness h = _Harness(
      statusCode: 400,
      body: '{"exc_type":"CSRFTokenError"}',
      setCookie: null,
    );

    final SignInFailure failure = _failureOf(await h.signIn());

    expect((failure as BackendAuthFailure).cause, isA<CsrfFailure>());
  });

  test('maps 403 and 500 through the shared hierarchy', () async {
    final _Harness forbidden = _Harness(
      statusCode: 403,
      body: '{"exc_type":"PermissionError"}',
      setCookie: null,
    );
    expect(
      (_failureOf(await forbidden.signIn()) as BackendAuthFailure).cause,
      isA<PermissionFailure>(),
    );

    final _Harness broken =
        _Harness(statusCode: 500, body: '{}', setCookie: null);
    expect(
      (_failureOf(await broken.signIn()) as BackendAuthFailure).cause,
      isA<ServerFailure>(),
    );
  });

  test('treats an unparseable 200 as a rejected login', () async {
    final _Harness h = _Harness(
      body: '<html>proxy error</html>',
      contentType: 'text/html',
    );

    final SignInFailure failure = _failureOf(await h.signIn());

    expect(_reasonOf(failure), LoginRejectionReason.unexpectedPayload);
    expect(h.store.hasSession, isFalse);
  });

  group('classifyDioFailure', () {
    DioException bare(DioExceptionType type) => DioException(
          requestOptions: RequestOptions(path: '/api/method/login'),
          type: type,
        );

    test('maps transport faults without inventing a status', () {
      for (final DioExceptionType type in <DioExceptionType>[
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.transformTimeout,
      ]) {
        expect(
          (FrappeAuthApi.classifyDioFailure(bare(type)) as BackendAuthFailure)
              .cause,
          isA<TimeoutFailure>(),
        );
      }
      for (final DioExceptionType type in <DioExceptionType>[
        DioExceptionType.connectionError,
        DioExceptionType.badCertificate,
      ]) {
        expect(
          (FrappeAuthApi.classifyDioFailure(bare(type)) as BackendAuthFailure)
              .cause,
          isA<NetworkFailure>(),
        );
      }
    });

    test('401 is only credentials here, not elsewhere', () {
      final DioException error = DioException(
        requestOptions: RequestOptions(path: '/api/method/login'),
        response: Response<Object?>(
          requestOptions: RequestOptions(path: '/api/method/login'),
          statusCode: 401,
        ),
      );
      expect(FrappeAuthApi.classifyDioFailure(error), isA<InvalidCredentials>());
      // The shared hierarchy keeps its own reading of 401 for business calls.
      expect(ApiFailure.fromStatusCode(401), isA<UnauthenticatedFailure>());
    });
  });
}
