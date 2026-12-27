import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_config.dart';

/// The active [AppConfig] for this process.
///
/// Deliberately has **no default**. A silent fallback here would let the app
/// boot against an unintended backend, so an unconfigured container fails
/// loudly instead of guessing. Bootstrap overrides this provider once
/// (`ProviderScope(overrides: [appConfigProvider.overrideWithValue(config)])`).
///
/// This mirrors `activePosContextProvider`: configuration is supplied by the
/// composition root and is never invented at the point of use.
final Provider<AppConfig> appConfigProvider = Provider<AppConfig>((Ref ref) {
  throw StateError(
    'appConfigProvider has no default. Override it at bootstrap with the '
    'AppConfig resolved from build-time configuration.',
  );
});
