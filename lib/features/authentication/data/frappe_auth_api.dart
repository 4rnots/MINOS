import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/network/auth/session_cookie_parser.dart';
import '../../../core/network/auth/set_cookie_headers.dart';
import '../../../core/network/frappe_envelope.dart';
import '../../../core/session/session_identity.dart';
import '../../../core/session/session_tokens.dart';
import 'sign_in_result.dart';

/// Validates a cashier sign-in against Frappe's session login endpoint.
///
/// This class **validates**; it does not authenticate the terminal. A response
/// that merely carries `Set-Cookie` establishes nothing: the message must be
/// exactly [expectedLoginMessage], the `sid` must parse as a plausible cookie
/// value, and `full_name` must be present before a [ValidatedSignIn] is
/// returned. Everything else is a [SignInRejected], so a half-successful login
/// cannot be mistaken for a signed-in state.
///
/// ## No store, therefore no installation
///
/// Installation belongs to `AuthenticationController`. The controller is the
/// only code that knows whether the attempt still owns the session epoch, and
/// whether its own notifier is still alive, at the moment the response lands.
/// This class cannot perform that check, so it is given no store at all: an
/// install from here is not guarded against, it is unrepresentable. The epoch
/// is still captured — by the controller, before it calls [signIn].
///
/// No credential is stored: `password` is a parameter that lives for the
/// duration of one request body and is never placed in a field, a log, or an
/// exception. The returned [ValidatedSignIn] holds the credential for exactly
/// one frame — the caller's, until it either installs it or drops it.
class FrappeAuthApi {
  FrappeAuthApi({
    required this.dio,
    this.loginPath = defaultLoginPath,
  });

  /// Frappe's session login route. Login itself is implicit in Frappe
  /// (`handler.py` executes nothing for this cmd): authentication happens while
  /// the request is initialised, and the response is the session result.
  static const String defaultLoginPath = '/api/method/login';

  /// The one message Frappe sends for a completed login.
  ///
  /// `200` alone is not success: `"Password Reset"` and the two-factor branch
  /// also return `200`.
  static const String expectedLoginMessage = 'Logged In';

  final Dio dio;
  final String loginPath;

  /// Attempts a sign-in. Never throws; every failure is a [SignInFailure].
  ///
  /// Returns a [ValidatedSignIn] carrying the credential and the identity the
  /// server confirmed — **not** an installed session. Installation belongs to
  /// `AuthenticationController`, which is the only code that knows whether the
  /// attempt still owns the session epoch when the response lands. This class
  /// cannot install because it has no store, which makes a stale installation
  /// unrepresentable rather than merely guarded.
  Future<SignInResult> signIn({
    required String username,
    required String password,
  }) async {
    final String user = username.trim();
    if (user.isEmpty || password.isEmpty) {
      // Refuse locally: an empty attempt would still count against Frappe's
      // per-IP and per-user login throttle.
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.emptyCredentials),
      );
    }

    try {
      final Response<Object?> response = await dio.post<Object?>(
        loginPath,
        data: <String, String>{'usr': user, 'pwd': password},
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      return _completeSignIn(response, userId: user);
    } on DioException catch (error) {
      return SignInRejected(classifyDioFailure(error));
    } on FrappeEnvelopeFormatException {
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.unexpectedPayload),
      );
    }
  }

  SignInResult _completeSignIn(
    Response<Object?> response, {
    required String userId,
  }) {
    final FrappeEnvelope envelope = FrappeEnvelope.parse(response.data);
    // Exact equality, no trim: a message padded with whitespace is not the
    // contract, and normalising it here would accept a response this client
    // cannot otherwise vouch for.
    if (envelope.messageAsString != expectedLoginMessage) {
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.unexpectedMessage),
      );
    }
    final String? sid = SessionCookieParser.extractSid(
      setCookieValues(response.headers),
    );
    if (sid == null) {
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.missingSessionCookie),
      );
    }
    final SessionTokens tokens;
    try {
      tokens = SessionTokens(sid: sid);
    } on ArgumentError {
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.invalidSessionCookie),
      );
    }
    // `full_name` is the only server-confirmed human name Frappe gives us, and
    // it arrives as a sibling of `message` (verified on sandbox 15.53.0, where
    // the response carries `message`, `full_name` and `home_page` and no
    // `user_id`). A missing or blank value fails closed: a display name is
    // never invented from the username, because an invented name is a name the
    // cashier would see attached to a real credential.
    final String? displayName = envelope.fullNameAsString;
    if (displayName == null) {
      return const SignInRejected(
        LoginRejected(LoginRejectionReason.identityUnavailable),
      );
    }
    // Validation is complete. The session is *described*, not installed: only
    // the controller may do that, once it has confirmed this attempt still
    // owns the epoch and that its notifier is alive.
    return ValidatedSignIn(
      tokens: tokens,
      identity: SessionIdentity(
        userId: userId,
        displayName: displayName,
        since: tokens.issuedAt,
      ),
    );
  }

  /// Maps a transport failure to a sign-in failure.
  ///
  /// Public so the mapping can be tested without a socket. `401` becomes
  /// [InvalidCredentials] **only here**, because that is the login endpoint's
  /// own contract; other endpoints keep mapping `401` through [ApiFailure].
  static SignInFailure classifyDioFailure(DioException error) {
    final Response<Object?>? response = error.response;
    if (response != null) {
      final int? status = response.statusCode;
      if (status == 401) {
        return const InvalidCredentials();
      }
      if (status != null) {
        return BackendAuthFailure(
          ApiFailure.fromResponse(
            statusCode: status,
            errorType: _errorTypeOf(response.data),
          ),
        );
      }
      return const BackendAuthFailure(MalformedResponseFailure());
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.transformTimeout =>
        const BackendAuthFailure(TimeoutFailure()),
      DioExceptionType.connectionError ||
      DioExceptionType.badCertificate =>
        const BackendAuthFailure(NetworkFailure()),
      // Cancellation and unclassifiable errors are reported as unusable
      // responses rather than guessed into a network fault.
      DioExceptionType.cancel ||
      DioExceptionType.badResponse ||
      DioExceptionType.unknown =>
        const BackendAuthFailure(MalformedResponseFailure()),
    };
  }

  static String? _errorTypeOf(Object? data) {
    final Object? decoded = data is String ? _tryDecode(data) : data;
    if (decoded is! Map) {
      return null;
    }
    try {
      return FrappeEnvelope.parse(decoded).errorType;
    } on FrappeEnvelopeFormatException {
      return null;
    }
  }

  static Object? _tryDecode(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }
}
