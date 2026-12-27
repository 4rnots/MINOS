import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/session/session_record.dart';
import '../../../core/session/session_store.dart';
import '../../../core/network/network_providers.dart';
import '../data/sign_in_result.dart';
import 'authentication_providers.dart';
import 'authentication_state.dart';

/// Drives the authentication state machine. Holds no credential of its own:
/// `FrappeAuthApi` makes and validates the request, and this class is the only
/// code that installs the resulting session into [SessionStore].
///
/// ## Installation is the controller's, and that is the whole point
///
/// The API validates a login and hands back a [ValidatedSignIn]; it has no
/// store and therefore cannot create a session. This class installs, in the
/// same synchronous block that publishes [SignedIn], after re-checking that the
/// attempt is still current and the notifier is alive. There is no `await`
/// between the check and the install, so no teardown can interleave in that
/// window — which is precisely the window that used to leave an authenticated
/// `sid` behind while the UI reported `SignedOut`.
///
/// ## Three guards against a late response
///
/// * [_attempt] — a counter bumped by every entry point that supersedes work in
///   flight (a sign-out, a new attempt). A stale response fails the equality
///   check and neither installs nor touches [state].
/// * [SessionStore.generation] — captured before the request leaves and
///   presented to [SessionStore.install]. A sign-out or a competing login moves
///   the epoch, and the store refuses the install instead of resurrecting it.
/// * [_disposed] — this notifier's own lifetime. A completion that lands after
///   [build]'s teardown must not touch [state] or install a session: Riverpod
///   has already released the element, and a write there is an error rather
///   than a no-op.
///
/// None of them may resurrect authentication on its own: all must pass for
/// [SignedIn] to be reached.
final class AuthenticationController extends Notifier<AuthenticationState> {
  /// Identifies the current attempt. Incremented whenever pending work is
  /// superseded; a completion whose value no longer matches is discarded.
  int _attempt = 0;

  /// Whether this notifier has been torn down. A rebuilt notifier is the same
  /// object, so this is reset in [build] rather than only set on the way out.
  bool _disposed = false;

  @override
  AuthenticationState build() {
    final SessionStore store = ref.watch(sessionStoreProvider);
    _disposed = false;
    store.addEndListener(_onSessionEnded);
    ref.onDispose(() {
      _disposed = true;
      store.removeEndListener(_onSessionEnded);
      // Abandon work this notifier started. The epoch advance is what stops an
      // in-flight login from installing a session after its owner is gone; it
      // deliberately does **not** clear the store, because losing a controller
      // is not a sign-out and an established session must survive it.
      store.invalidatePendingOperations();
    });

    // A rebuild against a live session. The store holds the whole record, so
    // the identity here is the one the server confirmed for this credential —
    // not a guess reconstructed from the `sid` or the username. Nothing is
    // installed and no request is made: this is a read.
    //
    // The store outlives this notifier but **not** its container: disposing
    // the container disposes both, and the session is lost with it. That is
    // the intended no-persistence behaviour, not a gap — a rebuild of the
    // controller is not a teardown of the app.
    final SessionRecord? held = store.read();
    return held == null ? const SignedOut() : SignedIn(held.identity);
  }

  /// Signs in. Credentials are forwarded, never retained.
  ///
  /// Accepted only from `SignedOut` or `SessionEnded`. While `SigningIn` a
  /// second call is ignored (no automatic retries, and the throttle counts
  /// every request); while `SignedIn` there is nothing to do.
  Future<void> signIn({
    required String username,
    required String password,
  }) async {
    if (_disposed) {
      return;
    }
    final AuthenticationState current = state;
    if (current is! SignedOut && current is! SessionEnded) {
      return;
    }

    final SessionStore store = ref.read(sessionStoreProvider);
    if (store.hasSession) {
      // A login must never be the mechanism that swaps sessions. Replacement is
      // an explicit clear-then-install lifecycle transition, so this refuses
      // before spending an attempt against the login throttle. The store
      // refuses independently, so a race cannot slip through between here and
      // the install.
      state = const SignedOut(
        failure: LoginRejected(LoginRejectionReason.sessionAlreadyActive),
      );
      return;
    }

    // Both are captured *before* the request leaves, and both are presented on
    // the way back: the attempt token for this notifier's own liveness, the
    // epoch for everyone else's.
    final int attempt = ++_attempt;
    final int generation = store.generation;
    state = const SigningIn();

    final SignInResult result;
    try {
      result = await ref
          .read(frappeAuthApiProvider)
          .signIn(username: username, password: password);
    } catch (_) {
      // An unexpected throw is still a finished attempt. The exception is
      // neither stored nor surfaced: state carries a typed failure only, so no
      // credential or stack trace can reach the UI. The controller must never be
      // left in SigningIn.
      if (_disposed || attempt != _attempt) {
        return;
      }
      state = const SignedOut(
        failure: BackendAuthFailure(MalformedResponseFailure()),
      );
      return;
    }

    if (_disposed || attempt != _attempt) {
      // Superseded while in flight — a sign-out, a newer attempt, or the
      // notifier's own teardown. Whatever this response says, it belongs to a
      // world that no longer exists, so the credential is dropped without ever
      // being installed. Nothing to unwind: nothing was created.
      return;
    }

    switch (result) {
      case ValidatedSignIn(:final tokens, :final identity):
        // Check (liveness, epoch) → install → publish, with no await between
        // them. The credential becomes the session and the state that names it
        // in the same synchronous step.
        final SessionInstallOutcome outcome = store.install(
          SessionRecord(tokens: tokens, identity: identity),
          expectedGeneration: generation,
        );
        state = switch (outcome) {
          SessionInstallOutcome.installed => SignedIn(identity),
          // The epoch moved between the capture above and the install: a
          // sign-out or a newer attempt claimed the terminal. The validated
          // credential is discarded.
          SessionInstallOutcome.stale => const SignedOut(
            failure: LoginRejected(LoginRejectionReason.supersededSignIn),
          ),
          // A session appeared while this attempt was in flight. Never replace
          // it silently; the existing session is left exactly as it is.
          SessionInstallOutcome.sessionActive => const SignedOut(
            failure: LoginRejected(LoginRejectionReason.sessionAlreadyActive),
          ),
          // The store is terminal: nowhere for the credential to live, and no
          // later attempt against this instance will fare better.
          SessionInstallOutcome.disposed => const SignedOut(
            failure: LoginRejected(LoginRejectionReason.storeDisposed),
          ),
        };
      case SignInRejected(:final failure):
        state = SignedOut(failure: failure);
    }
  }

  /// Local sign-out. Task 2A has no server logout, so the Frappe session stays
  /// alive until its own expiry; the terminal simply forgets the cookie.
  ///
  /// Bumping [_attempt] abandons any sign-in in flight, and the store's epoch
  /// advance means that attempt cannot install a session when its response
  /// eventually arrives. [SessionStore.clear] drops the credential and the
  /// identity together.
  void signOut() {
    if (_disposed) {
      // A torn-down notifier has no lifecycle authority: reaching for `ref`
      // here would throw, and the store it guarded is being disposed with the
      // same container.
      return;
    }
    _attempt++;
    state = const SignedOut();
    ref.read(sessionStoreProvider).clear(SessionEndReason.signedOut);
  }

  void _onSessionEnded(SessionEndReason reason) {
    if (_disposed) {
      return;
    }
    if (reason != SessionEndReason.serverDeletedCookie) {
      return;
    }
    if (state is! SignedIn) {
      // Nothing was authenticated, so nothing ended. A local sign-out has
      // already moved the state, and a deletion observed while signing in must
      // not interrupt that attempt.
      return;
    }
    state = SessionEnded(reason);
  }
}
