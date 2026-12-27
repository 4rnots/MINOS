import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/api_failure.dart';
import 'package:minos/core/session/session_record.dart';
import 'package:minos/core/session/session_store.dart';
import 'package:minos/core/session/session_tokens.dart';
import 'package:minos/features/authentication/application/authentication_state.dart';
import 'package:minos/core/session/session_identity.dart';
import 'package:minos/features/authentication/data/sign_in_result.dart';

/// A value distinctive enough that any leak into a description is detectable.
const String _sid = 'abc123-super-secret-sid';
const String _password = 'p@ss word';

final SessionIdentity _identity = SessionIdentity(
  userId: 'cashier@example.com',
  displayName: 'Cashier',
  since: DateTime.utc(2026, 1, 1),
);

void main() {
  test('no value type prints the credential', () {
    final SessionStore store = SessionStore();
    final SessionTokens tokens = SessionTokens(sid: _sid);
    store.install(
      SessionRecord(tokens: tokens, identity: _identity),
      expectedGeneration: store.generation,
    );

    final List<String> descriptions = <String>[
      tokens.toString(),
      SessionRecord(tokens: tokens, identity: _identity).toString(),
      ValidatedSignIn(tokens: tokens, identity: _identity).toString(),
      store.toString(),
      const SignedOut().toString(),
      const SigningIn().toString(),
      SignedIn(_identity).toString(),
      const SessionEnded(SessionEndReason.serverDeletedCookie).toString(),
      _identity.toString(),
      const LoginRejected(LoginRejectionReason.missingSessionCookie).toString(),
      const InvalidCredentials().toString(),
      const BackendAuthFailure(ServerFailure(statusCode: 500)).toString(),
      SignedOut(failure: const InvalidCredentials()).toString(),
    ];

    for (final String description in descriptions) {
      expect(description, isNot(contains(_sid)), reason: description);
      expect(description, isNot(contains(_password)), reason: description);
      expect(description, isNot(contains('sid=')), reason: description);
    }
  });

  test('failures still identify themselves for support', () {
    expect(const RateLimitedFailure().toString(), contains('rate_limited'));
    expect(
      const BackendAuthFailure(ServerFailure(statusCode: 502)).toString(),
      contains('server'),
    );
    expect(
      const LoginRejected(LoginRejectionReason.unexpectedMessage).toString(),
      contains('unexpectedMessage'),
    );
  });
}
