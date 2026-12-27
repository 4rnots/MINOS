/// Why a backend call did not produce a usable result.
///
/// A classification, not a transport object: no Dio type, no `Response`, no
/// headers, no URL, no raw body. Anything crossing this boundary is safe to
/// show to a cashier or write to a log.
library;

sealed class ApiFailure {
  const ApiFailure({this.statusCode});

  /// HTTP status that produced this failure, when a status is meaningful.
  ///
  /// `CsrfFailure` and the transport failures carry `null`: they are identified
  /// by cause, not by status code.
  final int? statusCode;

  /// Stable, machine-readable identifier. Safe for logs and telemetry.
  String get code;

  /// Classifies a failure from the status code alone.
  ///
  /// Deliberately conservative: a status can say "you are not authenticated" or
  /// "the server broke", but it cannot say "this was a CSRF rejection". Frappe
  /// answers a missing CSRF token with **400** in some versions and **417** in
  /// others, and uses 417 for validation errors too. So a status-only guess would
  /// mislabel ordinary validation failures as security events. CSRF is decided by
  /// [fromResponse], which also sees the safe `exc_type`.
  factory ApiFailure.fromStatusCode(int statusCode) {
    if (statusCode == 401) {
      return const UnauthenticatedFailure();
    }
    if (statusCode == 403) {
      return const PermissionFailure();
    }
    if (statusCode == 429) {
      return const RateLimitedFailure();
    }
    if (statusCode >= 500 && statusCode < 600) {
      return ServerFailure(statusCode: statusCode);
    }
    return UnexpectedStatusFailure(statusCode: statusCode);
  }

  /// Classifies a failure from the status code plus the envelope's safe
  /// `exc_type`.
  ///
  /// [errorType] is the exception *class name* reported by Frappe (for example
  /// `CSRFTokenError` or `frappe.exceptions.ValidationError`). It is never a
  /// traceback: `exception` and `exc` are not read anywhere in this codebase.
  ///
  /// An explicit CSRF class name wins over the status code, because the server is
  /// stating the cause directly and [isCsrfErrorType] recognises it whether the
  /// status is 400, 417 or anything else.
  factory ApiFailure.fromResponse({
    required int statusCode,
    String? errorType,
  }) {
    if (isCsrfErrorType(errorType)) {
      return const CsrfFailure();
    }
    return ApiFailure.fromStatusCode(statusCode);
  }

  /// True when [errorType] names Frappe's CSRF rejection.
  ///
  /// Compares the last dotted segment case-insensitively, so both
  /// `CSRFTokenError` and `frappe.exceptions.CSRFTokenError` match, while
  /// `ValidationError` and lookalikes such as `NotACSRFTokenError` do not.
  static bool isCsrfErrorType(String? errorType) {
    if (errorType == null) {
      return false;
    }
    final String trimmed = errorType.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    final int lastDot = trimmed.lastIndexOf('.');
    final String leaf = lastDot == -1 ? trimmed : trimmed.substring(lastDot + 1);
    return leaf.toLowerCase() == 'csrftokenerror';
  }

  @override
  bool operator ==(Object other) =>
      other is ApiFailure &&
      other.runtimeType == runtimeType &&
      other.statusCode == statusCode;

  @override
  int get hashCode => Object.hash(runtimeType, statusCode);

  @override
  String toString() =>
      'ApiFailure($code${statusCode == null ? '' : ' $statusCode'})';
}

/// The request never reached the server: no route, DNS failure, refused
/// connection, TLS handshake failure.
final class NetworkFailure extends ApiFailure {
  const NetworkFailure();

  @override
  String get code => 'network';
}

/// The request was sent but no response arrived in time.
///
/// Callers must not assume a timeout means the server did nothing: the write may
/// have succeeded. That is why automatic POST retries are forbidden.
final class TimeoutFailure extends ApiFailure {
  const TimeoutFailure();

  @override
  String get code => 'timeout';
}

/// The server rejected the session: no cookie, expired session, or 401.
final class UnauthenticatedFailure extends ApiFailure {
  const UnauthenticatedFailure() : super(statusCode: 401);

  @override
  String get code => 'unauthenticated';
}

/// The session is valid but the user lacks permission: 403.
final class PermissionFailure extends ApiFailure {
  const PermissionFailure() : super(statusCode: 403);

  @override
  String get code => 'permission';
}

/// The server identified a CSRF rejection through `exc_type`.
///
/// No status is recorded, on purpose: Frappe has been observed answering 400 and
/// 417 for this, so a status here would imply a rule that does not exist.
final class CsrfFailure extends ApiFailure {
  const CsrfFailure();

  @override
  String get code => 'csrf';
}

/// The server refused the request because too many attempts were made: 429.
///
/// Frappe throttles repeated failed logins per IP address **and** per user, so
/// this is not a credential verdict: the password may well be correct and the
/// caller must wait rather than try again. Automatic retries would deepen the
/// throttle, which is why nothing in this client resends on 429.
final class RateLimitedFailure extends ApiFailure {
  const RateLimitedFailure() : super(statusCode: 429);

  @override
  String get code => 'rate_limited';
}

/// The server failed while handling the request: 5xx.
final class ServerFailure extends ApiFailure {
  const ServerFailure({required int statusCode}) : super(statusCode: statusCode);

  @override
  String get code => 'server';
}

/// A response arrived and was not a usable Frappe envelope.
///
/// Kept apart from [ServerFailure] because the server believes it succeeded:
/// retrying may duplicate work, so this needs a human.
final class MalformedResponseFailure extends ApiFailure {
  const MalformedResponseFailure();

  @override
  String get code => 'malformed_response';
}

/// A status this client does not classify further: 404, 422, 417 without a CSRF
/// `exc_type`, and so on.
final class UnexpectedStatusFailure extends ApiFailure {
  const UnexpectedStatusFailure({required int statusCode})
      : super(statusCode: statusCode);

  @override
  String get code => 'unexpected_status';
}
