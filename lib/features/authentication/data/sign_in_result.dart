import '../../../core/network/api_failure.dart';
import '../../../core/session/session_identity.dart';
import '../../../core/session/session_tokens.dart';

/// Outcome of one sign-in attempt. Returned, never thrown.
sealed class SignInResult {
  const SignInResult();
}

/// A login the server validated, with its credential **not yet installed**.
///
/// Produced by `FrappeAuthApi` and consumed by `AuthenticationController`,
/// which is the only code permitted to install it. Holding this object does not
/// authenticate the terminal: until `SessionStore.install` accepts it, no
/// request carries a `Cookie` header, and signing out cannot leave a session
/// behind because none was created yet.
///
/// The credential travels in the same value as the identity it belongs to, so
/// an installation can never pair a `sid` with the wrong user — or with no user
/// at all.
final class ValidatedSignIn extends SignInResult {
  const ValidatedSignIn({required this.tokens, required this.identity});

  /// The bearer credential, valid for this one returned value.
  final SessionTokens tokens;

  /// Who the server confirmed the credential belongs to.
  final SessionIdentity identity;

  /// Redacted: never prints the credential.
  @override
  String toString() => 'ValidatedSignIn(${identity.userId})';
}

final class SignInRejected extends SignInResult {
  const SignInRejected(this.failure);

  final SignInFailure failure;
}

/// Why a sign-in attempt failed.
///
/// [InvalidCredentials] exists only to express the login endpoint own 401
/// contract. Every other endpoint keeps mapping 401 through [ApiFailure].
sealed class SignInFailure {
  const SignInFailure();
}

/// Contract violations, as opposed to transport or server failures.
enum LoginRejectionReason {
  emptyCredentials,
  unexpectedMessage,
  missingSessionCookie,
  invalidSessionCookie,
  unexpectedPayload,

  /// The server authenticated the credentials but sent no usable `full_name`,
  /// so there is no verified name to attach to the credential.
  ///
  /// Fail closed: the credential is dropped rather than paired with an invented
  /// display name. Frappe's response has no `user_id` field either (verified on
  /// sandbox 15.53.0), and `frappe.auth.get_logged_user` is not whitelisted
  /// there, so there is no second place to ask.
  identityUnavailable,

  /// A session was already held while this attempt still owned the current
  /// epoch. Replacing it is a lifecycle transition (`SessionStore.clear` then
  /// install), never something a login race may do on its own.
  ///
  /// An attempt whose epoch has moved reports [supersededSignIn] instead: it is
  /// obsolete whatever the store holds, and telling it to clear and retry is
  /// exactly the resurrection the epoch exists to prevent.
  sessionAlreadyActive,

  /// The attempt began before the current session epoch and has been overtaken
  /// — by a sign-out, by a newer attempt, or by its owner being torn down — so
  /// its result is discarded.
  supersededSignIn,

  /// The session store was disposed while the attempt was in flight. The store
  /// is terminal, so there is nowhere for the credentials to go.
  storeDisposed,
}

/// The server answered, but not with a sign-in we can trust.
final class LoginRejected extends SignInFailure {
  const LoginRejected(this.reason);

  final LoginRejectionReason reason;

  @override
  String toString() => 'LoginRejected(${reason.name})';
}

/// The login endpoint rejected the credentials (its 401 contract).
final class InvalidCredentials extends SignInFailure {
  const InvalidCredentials();

  @override
  String toString() => 'InvalidCredentials()';
}

/// Anything else, carrying the shared [ApiFailure] subtype.
final class BackendAuthFailure extends SignInFailure {
  const BackendAuthFailure(this.cause);

  final ApiFailure cause;

  @override
  String toString() => 'BackendAuthFailure(${cause.code})';
}
