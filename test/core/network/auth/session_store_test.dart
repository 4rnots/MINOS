import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';

SessionTokens _token([String sid = 'abc123']) =>
    SessionTokens(sid: sid, issuedAt: DateTime.utc(2026, 1, 1));

/// A complete record: the store only ever holds credential and identity
/// together, so tests must build them together too.
SessionRecord _record([String sid = 'abc123', String user = 'cashier']) =>
    SessionRecord(
      tokens: _token(sid),
      identity: SessionIdentity(
        userId: user,
        displayName: 'Cashier',
        since: DateTime.utc(2026, 1, 1),
      ),
    );

/// Installs through the real epoch protocol, the way a caller must: capture the
/// generation, then present it back.
SessionInstallOutcome _installNow(SessionStore store, [String sid = 'abc123']) =>
    store.install(_record(sid), expectedGeneration: store.generation);

void main() {
  test('starts empty at generation zero', () {
    final SessionStore store = SessionStore();
    expect(store.read(), isNull);
    expect(store.hasSession, isFalse);
    expect(store.generation, 0);
  });

  test('install makes the session readable and advances the epoch', () {
    final SessionStore store = SessionStore();
    final SessionTokens tokens = _token();
    final SessionRecord record = SessionRecord(
      tokens: tokens,
      identity: _record().identity,
    );

    final SessionInstallOutcome outcome = store.install(
      record,
      expectedGeneration: store.generation,
    );

    expect(outcome, SessionInstallOutcome.installed);
    expect(store.read()!.tokens, same(tokens));
    expect(store.hasSession, isTrue);
    expect(store.generation, 1);
  });

  test('a current attempt meets an occupied store and is refused', () {
    final SessionStore store = SessionStore();
    _installNow(store, 'first');

    // The captured epoch is current, so this is the occupancy rule speaking,
    // not the epoch rule.
    final SessionInstallOutcome outcome = _installNow(store, 'second');

    expect(outcome, SessionInstallOutcome.sessionActive);
    expect(store.read()!.tokens.sid, 'first');
    expect(store.generation, 1, reason: 'a refused install changes nothing');
  });

  test('replacement requires an explicit clear between the two installs', () {
    final SessionStore store = SessionStore();
    _installNow(store, 'first');

    expect(store.clear(SessionEndReason.signedOut), isTrue);
    expect(_installNow(store, 'second'), SessionInstallOutcome.installed);
    expect(store.read()!.tokens.sid, 'second');
  });

  test('install refuses an epoch captured before a sign-out', () {
    final SessionStore store = SessionStore();
    final int stale = store.generation;
    // A sign-out with nothing installed still moves the epoch, so a login that
    // was already in flight cannot install afterwards.
    store.clear(SessionEndReason.signedOut);

    final SessionInstallOutcome outcome = store.install(
      _record('late'),
      expectedGeneration: stale,
    );

    expect(outcome, SessionInstallOutcome.stale);
    expect(store.hasSession, isFalse);
  });

  test('install refuses an epoch superseded by another session', () {
    final SessionStore store = SessionStore();
    final int stale = store.generation;
    _installNow(store, 'winner');
    store.clear(SessionEndReason.signedOut);

    expect(
      store.install(_record('loser'), expectedGeneration: stale),
      SessionInstallOutcome.stale,
    );
    expect(store.hasSession, isFalse);
  });

  test('an outdated attempt reports stale even though a session is active', () {
    final SessionStore store = SessionStore();
    // Two logins leave under the same epoch, as two taps would.
    final int loginA = store.generation;
    final int loginB = store.generation;

    expect(
      store.install(_record('session-b'), expectedGeneration: loginB),
      SessionInstallOutcome.installed,
    );

    // A is not merely out of place: reporting `sessionActive` would tell it to
    // clear and retry, which is the resurrection the epoch exists to stop.
    final SessionInstallOutcome outcome = store.install(
      _record('session-a'),
      expectedGeneration: loginA,
    );

    expect(outcome, SessionInstallOutcome.stale);
    expect(store.read()!.tokens.sid, 'session-b', reason: "B's session is untouched");
    expect(store.hasSession, isTrue);
    expect(store.generation, 1, reason: 'a refused install changes nothing');
  });

  test('an epoch captured before a clear is stale, not sessionActive', () {
    final SessionStore store = SessionStore();
    // An older attempt captures the epoch while the first session is held.
    _installNow(store, 'old');
    final int capturedByOldAttempt = store.generation;

    // The operator signs out and a newer attempt installs its own session.
    store.clear(SessionEndReason.signedOut);
    _installNow(store, 'newer');

    // The store is occupied, so both guards could answer. The epoch is checked
    // first: reporting `sessionActive` would invite a clear-and-retry, which is
    // the resurrection the epoch exists to prevent.
    final SessionInstallOutcome outcome = store.install(
      _record('late'),
      expectedGeneration: capturedByOldAttempt,
    );

    expect(outcome, SessionInstallOutcome.stale);
    expect(outcome, isNot(SessionInstallOutcome.sessionActive));
    expect(store.read()!.tokens.sid, 'newer', reason: 'the newer session wins');
    expect(store.generation, 3, reason: 'a refused install moves nothing');
  });

  test('the record carries identity alongside the credential', () {
    final SessionStore store = SessionStore();
    final SessionRecord record = _record('abc123', 'cashier@example.com');

    store.install(record, expectedGeneration: store.generation);

    // Both halves, from the one read: a session cannot be half-held.
    expect(store.read()!.tokens.sid, 'abc123');
    expect(store.read()!.identity.userId, 'cashier@example.com');
    expect(store.read()!.identity.displayName, 'Cashier');
    expect(store.read(), same(record));
  });

  test('clear drops credential and identity together', () {
    final SessionStore store = SessionStore();
    _installNow(store);

    expect(store.clear(SessionEndReason.signedOut), isTrue);

    expect(store.read(), isNull);
    expect(store.hasSession, isFalse);
  });

  test('clear empties the store and reports the reason', () {
    final SessionStore store = SessionStore();
    _installNow(store);
    final List<SessionEndReason> reasons = <SessionEndReason>[];
    store.addEndListener(reasons.add);

    final bool dropped = store.clear(SessionEndReason.serverDeletedCookie);

    expect(dropped, isTrue);
    expect(store.hasSession, isFalse);
    expect(store.read(), isNull);
    expect(reasons, <SessionEndReason>[SessionEndReason.serverDeletedCookie]);
  });

  test('clearing an empty store notifies nobody but still moves the epoch', () {
    final SessionStore store = SessionStore();
    final int before = store.generation;
    int calls = 0;
    store.addEndListener((_) => calls++);

    expect(store.clear(SessionEndReason.signedOut), isFalse);
    expect(store.clear(SessionEndReason.serverDeletedCookie), isFalse);

    expect(calls, 0);
    expect(store.generation, before + 2);
  });

  test('a deletion from an older epoch cannot end a newer session', () {
    final SessionStore store = SessionStore();
    _installNow(store, 'old');
    final int oldEpoch = store.generation;
    // The operator signs out and a new session is established.
    store.clear(SessionEndReason.signedOut);
    _installNow(store, 'new');

    final bool dropped = store.clear(
      SessionEndReason.serverDeletedCookie,
      expectedGeneration: oldEpoch,
    );

    expect(dropped, isFalse);
    expect(store.read()!.tokens.sid, 'new');
  });

  test('a deletion from the current epoch does end the session', () {
    final SessionStore store = SessionStore();
    _installNow(store, 'current');
    final int epoch = store.generation;

    final bool dropped = store.clear(
      SessionEndReason.serverDeletedCookie,
      expectedGeneration: epoch,
    );

    expect(dropped, isTrue);
    expect(store.hasSession, isFalse);
  });

  test('registering the same listener twice notifies it once', () {
    final SessionStore store = SessionStore();
    _installNow(store);
    int calls = 0;
    void listener(SessionEndReason _) => calls++;
    store.addEndListener(listener);
    store.addEndListener(listener);

    store.clear(SessionEndReason.signedOut);

    expect(calls, 1);
  });

  test('a removed listener stops receiving notifications', () {
    final SessionStore store = SessionStore();
    _installNow(store);
    int calls = 0;
    void listener(SessionEndReason _) => calls++;
    store.addEndListener(listener);
    store.removeEndListener(listener);

    store.clear(SessionEndReason.signedOut);

    expect(calls, 0);
  });

  test('a listener removed during notification is still called from the '
      'snapshot', () {
    final SessionStore store = SessionStore();
    _installNow(store);
    int secondCalls = 0;
    late void Function(SessionEndReason) second;
    void first(SessionEndReason _) => store.removeEndListener(second);
    second = (SessionEndReason _) => secondCalls++;
    store.addEndListener(first);
    store.addEndListener(second);

    store.clear(SessionEndReason.signedOut);

    expect(secondCalls, 1);
  });

  test('a throwing listener cannot block the others or escape as an exception',
      () {
    final SessionStore store = SessionStore();
    _installNow(store);
    int calls = 0;
    store.addEndListener((_) => throw StateError('broken observer'));
    store.addEndListener((_) => calls++);

    expect(() => store.clear(SessionEndReason.signedOut), returnsNormally);
    expect(calls, 1);
    expect(store.hasSession, isFalse);
    expect(store.read(), isNull);
  });

  test('dispose drops the session and every listener', () {
    final SessionStore store = SessionStore();
    _installNow(store);
    int calls = 0;
    store.addEndListener((_) => calls++);

    store.dispose();

    expect(store.hasSession, isFalse);
    store.clear(SessionEndReason.signedOut);
    expect(calls, 0);
  });

  group('disposal is terminal', () {
    test('a pending login captured before disposal is refused', () {
      final SessionStore store = SessionStore();
      final int captured = store.generation;

      store.dispose();

      final SessionInstallOutcome outcome = store.install(
        _record('late'),
        expectedGeneration: captured,
      );

      expect(outcome, SessionInstallOutcome.disposed);
      expect(store.hasSession, isFalse);
    });

    test('a current epoch cannot install into a disposed store either', () {
      final SessionStore store = SessionStore();
      store.dispose();

      expect(_installNow(store, 'after'), SessionInstallOutcome.disposed);
      expect(store.read(), isNull);
      expect(store.hasSession, isFalse);
    });

    test('repeated disposal is safe and stays terminal', () {
      final SessionStore store = SessionStore();
      _installNow(store);

      expect(store.dispose, returnsNormally);
      store.dispose();
      store.dispose();

      expect(store.hasSession, isFalse);
      expect(_installNow(store), SessionInstallOutcome.disposed);
    });

    test('disposal notifies no session-end listener', () {
      final SessionStore store = SessionStore();
      _installNow(store);
      final List<SessionEndReason> reasons = <SessionEndReason>[];
      store.addEndListener(reasons.add);

      store.dispose();

      expect(reasons, isEmpty, reason: 'teardown is not a session end');
      expect(store.hasSession, isFalse);
    });

    test('a listener added after disposal is neither retained nor called', () {
      final SessionStore store = SessionStore();
      store.dispose();
      int calls = 0;

      store.addEndListener((_) => calls++);

      expect(store.clear(SessionEndReason.signedOut), isFalse);
      expect(store.clear(SessionEndReason.serverDeletedCookie), isFalse);
      expect(calls, 0);
    });

    test('clear is inert once disposed', () {
      final SessionStore store = SessionStore();
      _installNow(store);
      final int epoch = store.generation;
      store.dispose();

      expect(store.clear(SessionEndReason.signedOut), isFalse);
      expect(store.generation, epoch + 1, reason: 'only disposal moved it');
      expect(store.read(), isNull);
    });
  });

  group('invalidatePendingOperations', () {
    test('refuses an in-flight install without dropping the session', () {
      final SessionStore store = SessionStore();
      _installNow(store, 'held');
      final int inFlight = store.generation;

      store.invalidatePendingOperations();

      expect(
        store.install(_record('late'), expectedGeneration: inFlight),
        SessionInstallOutcome.stale,
      );
      expect(store.read()!.tokens.sid, 'held', reason: 'teardown is not a sign-out');
    });

    test('refuses a pending install on a signed-out store', () {
      final SessionStore store = SessionStore();
      final int inFlight = store.generation;

      store.invalidatePendingOperations();

      expect(
        store.install(_record('late'), expectedGeneration: inFlight),
        SessionInstallOutcome.stale,
      );
      expect(store.hasSession, isFalse);
    });

    test('is a no-op once disposed', () {
      final SessionStore store = SessionStore();
      store.dispose();
      final int epoch = store.generation;

      store.invalidatePendingOperations();

      expect(store.generation, epoch);
    });
  });

  test('toString reports presence only', () {
    final SessionStore store = SessionStore();
    _installNow(store, 'a-very-secret-sid');
    expect(store.toString(), 'SessionStore(active: true)');
    expect(store.toString(), isNot(contains('a-very-secret-sid')));
  });
}
