import 'session_identity.dart';
import 'session_tokens.dart';

/// One authenticated session: the credential **and** the identity it belongs
/// to, held together or not at all.
///
/// This type exists to make an inconsistent session unrepresentable. A `sid`
/// with no recoverable identity is not merely untidy: the network layer would
/// keep attaching it to requests while the UI, unable to name the user, would
/// report `SignedOut`. Pairing the two in one value means the store cannot
/// hold half a session, [SessionStore.install] cannot accept half a session,
/// and a controller rebuild can always reconstruct a genuine `SignedIn`.
///
/// There is no public constructor that takes one field, no `copyWith`, and no
/// way to mutate either half.
final class SessionRecord {
  const SessionRecord({required this.tokens, required this.identity});

  /// The bearer credential. Never printed; see [SessionTokens.toString].
  final SessionTokens tokens;

  /// Who the credential belongs to, as confirmed by the server.
  final SessionIdentity identity;

  /// Redacted: the credential must not reach a log through a record.
  @override
  String toString() => 'SessionRecord(user: ${identity.userId})';
}
