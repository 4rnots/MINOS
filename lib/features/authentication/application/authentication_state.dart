import '../../../core/session/session_identity.dart';
import '../../../core/session/session_store.dart';
import '../data/sign_in_result.dart';

/// What the terminal currently knows about the session.
///
/// Carries identity, never credentials: the `sid` lives only in `SessionStore`.
sealed class AuthenticationState {
  const AuthenticationState();
}

/// Nobody is signed in. [failure] explains the most recent attempt, if any.
final class SignedOut extends AuthenticationState {
  const SignedOut({this.failure});

  final SignInFailure? failure;

  @override
  String toString() =>
      failure == null ? 'SignedOut()' : 'SignedOut(failure: $failure)';
}

/// A sign-in request is in flight.
final class SigningIn extends AuthenticationState {
  const SigningIn();

  @override
  String toString() => 'SigningIn()';
}

/// A validated session exists in `SessionStore`.
final class SignedIn extends AuthenticationState {
  const SignedIn(this.identity);

  final SessionIdentity identity;

  @override
  String toString() => 'SignedIn(${identity.userId})';
}

/// The session ended outside this controller's control.
///
/// For `serverDeletedCookie` this means only what was observed: the server
/// stopped recognising the cookie. It is not proof that the session expired,
/// and no expiry policy is applied here.
final class SessionEnded extends AuthenticationState {
  const SessionEnded(this.reason);

  final SessionEndReason reason;

  @override
  String toString() => 'SessionEnded(${reason.name})';
}
