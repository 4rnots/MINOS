/// Compile-time configuration for the MINOS client.
///
/// Endpoint settings arrive through `--dart-define` so that no environment
/// detail — and no credential — is ever committed to the repository:
///
/// ```sh
/// fvm flutter run \
///   --dart-define=MINOS_BASE_URL=https://erp.example.com
/// ```
///
/// There is deliberately no default endpoint. A client silently pointed at the
/// wrong site would price real goods against the wrong branch, so construction
/// fails loudly instead.
///
/// Security rules enforced here:
///
///  * A release build rejects plain `http://` unconditionally. The check reads
///    `kReleaseMode` directly and no caller can override it, so
///    `MINOS_ALLOW_INSECURE` cannot re-open cleartext in a shipped build.
///  * URLs carrying credentials (`https://user:secret@host`) are rejected, so
///    secrets cannot travel inside configuration.
///  * No exception, error message or `toString()` ever echoes the configured
///    value. Diagnostics name the offending define and the rule it broke.
library;

import 'package:flutter/foundation.dart' show kReleaseMode;

import 'src/plain_http_policy.dart';

/// Thrown when [AppConfig] cannot be built from the supplied configuration.
///
/// Messages deliberately describe the rule that failed rather than repeating
/// the offending value.
class AppConfigError implements Exception {
  const AppConfigError(this.message);

  final String message;

  @override
  String toString() => 'AppConfigError: $message';
}

/// Validated client configuration.
class AppConfig {
  const AppConfig._(this.baseUri);

  /// Base endpoint, normalised to have no trailing slash.
  final Uri baseUri;

  /// Define carrying the ERPNext base URL.
  static const String baseUrlDefine = 'MINOS_BASE_URL';

  /// Define permitting plain `http://` in debug builds only.
  static const String allowInsecureDefine = 'MINOS_ALLOW_INSECURE';

  /// Reads configuration from `--dart-define` values.
  ///
  /// Throws [AppConfigError] when the base URL is absent or unusable.
  factory AppConfig.fromEnvironment() => AppConfig.resolve(
        rawBaseUrl: const String.fromEnvironment(baseUrlDefine),
        allowInsecure: const bool.fromEnvironment(allowInsecureDefine),
      );

  /// Validates [rawBaseUrl] into an [AppConfig].
  ///
  /// [allowInsecure] only has an effect outside release builds; see
  /// [plainHttpPolicy].
  static AppConfig resolve({
    required String rawBaseUrl,
    bool allowInsecure = false,
  }) {
    final String trimmed = rawBaseUrl.trim();
    if (trimmed.isEmpty) {
      throw const AppConfigError(
        '$baseUrlDefine is not set. Pass it when building or running, for '
        'example --dart-define=$baseUrlDefine=https://erp.example.com',
      );
    }

    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.host.isEmpty) {
      throw const AppConfigError(
        '$baseUrlDefine is not a usable absolute URL. It must include a scheme '
        'and a host, for example https://erp.example.com',
      );
    }

    if (!parsed.isScheme('http') && !parsed.isScheme('https')) {
      throw const AppConfigError(
        '$baseUrlDefine must use http:// or https://. Other schemes are '
        'rejected.',
      );
    }

    if (parsed.userInfo.isNotEmpty) {
      throw const AppConfigError(
        '$baseUrlDefine must not embed credentials. Remove the '
        '"user:password@" part: MINOS authenticates the cashier interactively '
        'and never reads credentials from configuration.',
      );
    }

    if (parsed.hasQuery || parsed.hasFragment) {
      throw const AppConfigError(
        '$baseUrlDefine must not contain a query string or fragment; it is an '
        'endpoint origin, not a request URL.',
      );
    }

    if (parsed.hasPort && (parsed.port < 1 || parsed.port > 65535)) {
      throw const AppConfigError(
        '$baseUrlDefine has an out-of-range port. Valid ports are 1-65535.',
      );
    }

    if (parsed.isScheme('http')) {
      switch (plainHttpPolicy(
        allowInsecure: allowInsecure,
        isReleaseBuild: kReleaseMode,
      )) {
        case PlainHttpPolicy.allowed:
          break;
        case PlainHttpPolicy.rejectedInRelease:
          throw const AppConfigError(
            '$baseUrlDefine must use https://. Plain http:// is never '
            'permitted in a release build and cannot be overridden.',
          );
        case PlainHttpPolicy.rejectedWithoutOptIn:
          throw const AppConfigError(
            '$baseUrlDefine uses plain http://, which is only allowed for local '
            'sandbox builds. Pass --dart-define=$allowInsecureDefine=true if '
            'this is intentional, or use https://.',
          );
      }
    }

    // Strip every trailing slash so `baseUri.resolve('api/method/ping')` and
    // `baseUri.resolve('/api/method/ping')` agree, while leaving a sub-path
    // such as `/erp` intact.
    String path = parsed.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    return AppConfig._(parsed.replace(path: path));
  }

  /// Scheme, host and port only — never credentials, path or query.
  ///
  /// Safe to display or log; this is what the client is actually talking to.
  String get redactedOrigin {
    final String port = baseUri.hasPort ? ':${baseUri.port}' : '';
    return '${baseUri.scheme}://${baseUri.host}$port';
  }

  /// Fully opaque on purpose: configuration details must not reach logs or
  /// crash reports. Use [redactedOrigin] when the origin is genuinely needed.
  @override
  String toString() => 'AppConfig(<redacted>)';
}
