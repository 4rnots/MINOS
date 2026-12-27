import 'session_record.dart';

/// Why a session ended. Carried by [SessionStore] so no caller has to infer it.
enum SessionEndReason {
  /// The cashier signed out on this terminal.
  signedOut,

  /// The server sent an explicit `sid` deletion.
  ///
  /// This says only that the cookie must no longer be presented. It is *not*
  /// proof that the session expired, and it is *not* proof that any business
  /// call was rejected: a session can be closed server-side while the client is
  /// idle, and a deletion can arrive on a response the client never inspects.
  serverDeletedCookie,
}

/// What an [SessionStore.install] attempt did.
enum SessionInstallOutcome {
  /// The session was adopted; [SessionStore.generation] advanced.
  installed,

  /// A session is already held. Replacement is not implicit: a caller must
  /// [SessionStore.clear] first, which is a deliberate lifecycle transition.
  sessionActive,

  /// The caller began its work before the current session epoch. Its result
  /// belongs to a session that no longer exists and must not be adopted.
  stale,

  /// The store has been disposed. It is terminal: no epoch, however fresh, can
  /// reactivate it, and no credential can be adopted again.
  disposed,
}

/// In-memory holder for the current authenticated session.
///
/// This is the **only** place a `sid` lives, and it has exactly one writer per
/// lifecycle event:
///
/// * `AuthenticationController` calls [install] once it has a validated login
///   result and has confirmed its attempt still owns the epoch.
/// * `FrappeSessionInterceptor` calls [clear] with
///   [SessionEndReason.serverDeletedCookie] when the server deletes the cookie.
/// * `AuthenticationController` calls [clear] with [SessionEndReason.signedOut].
///
/// The interceptor deliberately has no way to create a session: a `Set-Cookie`
/// observed on any response is evidence that a cookie exists, not evidence that
/// a login succeeded, and only the login path can validate the latter.
///
/// There is no persistence: no `save`, no serialisation, no file handle. An app
/// restart therefore loses the session by construction, not by convention.
///
/// ## One record, or nothing
///
/// The store holds a [SessionRecord] — credential **and** identity together.
/// There is no state in which a `sid` is present without the identity it
/// belongs to: [install] takes a whole record, and [clear]/[dispose] drop the
/// whole record. That is what lets a rebuilt controller publish a genuine
/// `SignedIn` instead of guessing, and what stops the network from carrying a
/// cookie for a user the app cannot name.
///
/// ## The session generation
///
/// [generation] is a monotonic epoch that advances on **every** accepted
/// lifecycle event, whether or not a session was actually present. An
/// operation captures it before it goes asynchronous and presents it on the way
/// back:
///
/// * [install] admits a result only if the epoch still matches, so a login that
///   was superseded — by sign-out, by another login — cannot create a
///   session after the fact.
/// * [clear] admits a deletion only if the epoch still matches, so a response
///   belonging to an older session can never end a newer one.
///
/// The counter is an `int` that only increases; it identifies epochs within one
/// process lifetime and is never transmitted or persisted.
final class SessionStore {
  SessionRecord? _record;
  int _generation = 0;
  bool _disposed = false;
  final Set<void Function(SessionEndReason)> _endListeners =
      <void Function(SessionEndReason)>{};

  /// The current session, or `null` when signed out.
  ///
  /// Returns the whole record so a caller that needs the identity (a controller
  /// rebuilding its state) and a caller that needs the credential (the
  /// interceptor) read the same fact.
  SessionRecord? read() => _record;

  /// Whether a session is currently held.
  bool get hasSession => _record != null;

  /// The current session epoch. Capture this before an asynchronous operation
  /// and present it when that operation completes.
  int get generation => _generation;

  /// Adopts [record] as the active session. Called by the controller only.
  ///
  /// [expectedGeneration] is the epoch the caller observed when it began.
  ///
  /// ## Precedence: disposal, then epoch, then occupancy
  ///
  /// The epoch is checked **before** occupancy. An attempt that was overtaken —
  /// by a sign-out, by a newer login, by its owner being torn down — is
  /// obsolete whatever the store happens to hold now, and reporting
  /// [SessionInstallOutcome.sessionActive] would invite the caller to clear and
  /// retry, which is precisely the resurrection this guard exists to prevent.
  ///
  /// Only an attempt that still owns the epoch can meet an occupied store, and
  /// that is refused as well: an existing session is never replaced silently,
  /// so swapping sessions is impossible without an explicit [clear] in between.
  ///
  /// A disposed store answers [SessionInstallOutcome.disposed] before either
  /// check: there is no epoch a caller could present that would make it usable
  /// again.
  SessionInstallOutcome install(
    SessionRecord record, {
    required int expectedGeneration,
  }) {
    if (_disposed) {
      return SessionInstallOutcome.disposed;
    }
    if (expectedGeneration != _generation) {
      return SessionInstallOutcome.stale;
    }
    if (_record != null) {
      return SessionInstallOutcome.sessionActive;
    }
    _record = record;
    _generation++;
    return SessionInstallOutcome.installed;
  }

  /// Drops the session, advancing the epoch, and notifies end-listeners once.
  ///
  /// Pass [expectedGeneration] when clearing in response to something the
  /// server said about a *specific* request: the deletion is only honoured
  /// while the epoch still matches the one that request started under.
  ///
  /// Returns whether a session was actually dropped. Clearing an already-empty
  /// store changes nothing observable and notifies nobody, so a stray deletion
  /// cannot move a signed-out app into a "session ended" state — but the epoch
  /// still advances, because signing out must invalidate work that was in
  /// flight even when no session had been installed yet.
  ///
  /// Credential and identity go together: the record is dropped whole.
  ///
  /// A disposed store ignores the event: there is nothing left to end, and its
  /// epoch is already terminal.
  bool clear(SessionEndReason reason, {int? expectedGeneration}) {
    if (_disposed) {
      return false;
    }
    if (expectedGeneration != null && expectedGeneration != _generation) {
      return false;
    }
    final bool hadSession = _record != null;
    _record = null;
    _generation++;
    if (hadSession) {
      _notify(reason);
    }
    return hadSession;
  }

  /// Registers [listener] for session ends. Registering the same listener twice
  /// is a no-op, so a rebuilt owner cannot accumulate duplicate notifications.
  ///
  /// A disposed store keeps no registrations: the call is ignored, so a listener
  /// arriving late cannot be retained by a store that will never notify again.
  void addEndListener(void Function(SessionEndReason) listener) {
    if (_disposed) {
      return;
    }
    _endListeners.add(listener);
  }

  void removeEndListener(void Function(SessionEndReason) listener) {
    _endListeners.remove(listener);
  }

  /// Abandons every operation that is currently in flight, **without** touching
  /// the held session.
  ///
  /// Used when an owner with work outstanding disappears — a disposed
  /// `AuthenticationController` — so a login already on the wire cannot install
  /// a session for an owner that no longer exists. It advances [generation] and
  /// does nothing else: an established session survives, because losing a
  /// consumer is not a sign-out.
  ///
  /// The side effect is deliberate, and worth stating plainly: a pending
  /// *deletion* is refused for the same reason, so a session whose cookie the
  /// server dropped while the owner was being torn down stays in memory until
  /// the next deletion arrives or the terminal is disposed. In the real
  /// lifecycle the controller's container also owns the store, so teardown
  /// disposes both.
  void invalidatePendingOperations() {
    if (_disposed) {
      return;
    }
    _generation++;
  }

  /// Ends the store's life: the record and every listener are released, and
  /// it can never become active again — [install] answers
  /// [SessionInstallOutcome.disposed] forever, whatever epoch a caller presents.
  ///
  /// Disposal is **not** a session end: no listener is notified, because a
  /// teardown is not something the server said about a session, and the state
  /// machine decides for itself what losing its owner means.
  ///
  /// Repeated disposal is a safe no-op: it releases what exists and asserts
  /// nothing about what has already been released.
  ///
  /// Disposal is owned by the Riverpod provider that created the store, never
  /// by the controller that consumes it.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _record = null;
    _generation++;
    _endListeners.clear();
  }

  /// Isolated notification: a listener that throws cannot prevent the others
  /// from running, and cannot turn a completed sign-out into an exception
  /// thrown out of an interceptor.
  ///
  /// The snapshot means a listener may add or remove registrations while being
  /// notified without skipping another one. A listener that throws is isolated
  /// so it cannot prevent the remaining listeners from running, and cannot
  /// leave the store half-cleared: the record is already dropped by the
  /// time this runs.
  void _notify(SessionEndReason reason) {
    for (final void Function(SessionEndReason) listener
        in List<void Function(SessionEndReason)>.of(_endListeners)) {
      try {
        listener(reason);
      } on Object {
        // Deliberately ignored: one broken observer must not turn a completed
        // sign-out into an exception thrown out of an interceptor.
      }
    }
  }

  /// Reports presence only; a holder of a bearer credential must not be
  /// printable.
  @override
  String toString() => 'SessionStore(active: ${_record != null})';
}
