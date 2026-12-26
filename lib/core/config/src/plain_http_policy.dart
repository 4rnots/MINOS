/// Internal HTTP-scheme policy for `AppConfig`.
///
/// This lives in `src/` so it is not part of the public surface. Production code
/// always calls [plainHttpPolicy] with the real `kReleaseMode` constant and
/// there is no parameter anywhere that can override that decision.
///
/// The release branch is unreachable in an ordinary debug test run, so tests
/// import this file directly to exercise it instead of exposing an override on
/// `AppConfig` — an override would let a caller fake "not a release build" in a
/// shipped binary and re-open cleartext.
library;

/// What a plain `http://` base URL resolves to.
enum PlainHttpPolicy {
  /// Plain HTTP is permitted: a debug build that explicitly opted in.
  allowed,

  /// Rejected because this is a release build. Never overridable.
  rejectedInRelease,

  /// Rejected because the debug build did not opt in.
  rejectedWithoutOptIn,
}

/// Decides whether a plain `http://` base URL may be used.
///
/// [isReleaseBuild] must be supplied from `kReleaseMode`. A release build
/// rejects plain HTTP regardless of [allowInsecure], so `MINOS_ALLOW_INSECURE`
/// cannot re-open cleartext in a shipped application.
PlainHttpPolicy plainHttpPolicy({
  required bool allowInsecure,
  required bool isReleaseBuild,
}) {
  if (isReleaseBuild) {
    return PlainHttpPolicy.rejectedInRelease;
  }
  if (!allowInsecure) {
    return PlainHttpPolicy.rejectedWithoutOptIn;
  }
  return PlainHttpPolicy.allowed;
}
