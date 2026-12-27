import 'sid_value.dart';

/// The credentials of one authenticated Frappe session, held in memory only.
///
/// The `sid` cookie value is a bearer credential: anyone holding it is the
/// signed-in user for as long as the server keeps the session. Three
/// consequences shape this class:
///
/// * **No persistence.** There is no `toJson`, no `copyWith`, no file handle.
///   Losing the object on process death is the intended behaviour, not an
///   oversight, so "remember me" cannot be bolted on by accident.
/// * **No echoing.** [toString] is redacted, and the constructor's error
///   message never includes the rejected value, so a `String` interpolation of
///   a token cannot leak into a log or an error report.
/// * **Plausibility is checked at construction.** A value that could break out
///   of an HTTP header (whitespace, `;`, `,`, quotes, control characters) is
///   refused here rather than at request time, where it would already be
///   travelling. So is every non-ASCII character: a cookie is an ASCII byte
///   string on the wire, and this client has no agreed way to encode anything
///   else.
final class SessionTokens {
  SessionTokens({required this.sid, DateTime? issuedAt})
    : issuedAt = issuedAt ?? DateTime.now() {
    if (!SidValue.isPlausible(sid)) {
      throw ArgumentError(
        'sid is empty, too long, or contains characters that cannot appear in '
        'an HTTP cookie value.',
      );
    }
  }

  /// The raw `sid` cookie value, sent back verbatim in the `Cookie` header.
  final String sid;

  /// When this client obtained the value. Local clock only, used for display
  /// and diagnostics; never a security decision.
  final DateTime issuedAt;

  /// Redacted: this class must be safe to interpolate anywhere.
  @override
  String toString() => 'SessionTokens(<redacted>)';
}
