/// Who is signed in on this terminal.
///
/// Contains no session credential: identity is safe to show and to log.
///
/// Lives in `core/session` because a [SessionRecord] pairs it with the
/// credential and the network layer must be able to read a record without
/// depending on `features/authentication`.
final class SessionIdentity {
  const SessionIdentity({
    required this.userId,
    required this.displayName,
    required this.since,
  });

  /// The login name the successful sign-in submitted.
  ///
  /// Frappe's login response does not carry a `user_id` field, so this is the
  /// only value available: the username that the server just accepted. It is
  /// not a display name and is never used as one.
  final String userId;

  /// The server-confirmed human name, taken from the login response's
  /// `full_name` field.
  ///
  /// Never derived from [userId] or from the `sid`: a missing `full_name` makes
  /// the login fail closed rather than be papered over with an invented name.
  final String displayName;

  /// When this client obtained the credential. Local clock only, used for
  /// display and diagnostics; never a security decision.
  final DateTime since;

  @override
  bool operator ==(Object other) =>
      other is SessionIdentity &&
      other.userId == userId &&
      other.displayName == displayName &&
      other.since == since;

  @override
  int get hashCode => Object.hash(userId, displayName, since);

  @override
  String toString() => 'SessionIdentity(user: $userId, since: $since)';
}
