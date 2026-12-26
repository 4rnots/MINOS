import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/config/src/plain_http_policy.dart';

AppConfigError _error(void Function() body) {
  try {
    body();
  } on AppConfigError catch (e) {
    return e;
  }
  fail('expected AppConfigError');
}

AppConfig _ok(String url, {bool insecure = false}) =>
    AppConfig.resolve(rawBaseUrl: url, allowInsecure: insecure);

void main() {
  group('unusable base URLs are rejected', () {
    const bad = <String>[
      '',
      '   ',
      'erp.example.com',
      'erp.example.com:8080',
      'ftp://erp.example.com',
      'https://',
      'https://erp.example.com/api?x=1',
      'https://erp.example.com/#frag',
    ];
    for (final String url in bad) {
      test('rejects "$url"', () {
        expect(_error(() => _ok(url)), isA<AppConfigError>());
      });
    }

    test('missing define names the define, not a value', () {
      expect(_error(() => _ok('')).message, contains(AppConfig.baseUrlDefine));
    });
  });

  group('plain http in debug builds', () {
    test('rejected without the opt-in flag', () {
      final AppConfigError e = _error(() => _ok('http://sandbox.example'));
      expect(e.message, contains(AppConfig.allowInsecureDefine));
    });

    test('allowed with the opt-in flag', () {
      expect(
        _ok('http://100.123.183.103:8080', insecure: true).baseUri.scheme,
        'http',
      );
    });

    test('resolve consults the real kReleaseMode constant', () {
      expect(kReleaseMode, isFalse, reason: 'test runs are debug builds');
      expect(
        _ok('http://sandbox.example', insecure: true).baseUri.scheme,
        'http',
      );
    });
  });

  group('release policy rejects http even with the opt-in', () {
    test('release + allowInsecure=true is rejected', () {
      expect(
        plainHttpPolicy(allowInsecure: true, isReleaseBuild: true),
        PlainHttpPolicy.rejectedInRelease,
      );
    });

    test('release + allowInsecure=false is rejected', () {
      expect(
        plainHttpPolicy(allowInsecure: false, isReleaseBuild: true),
        PlainHttpPolicy.rejectedInRelease,
      );
    });

    test('debug + allowInsecure=true is allowed', () {
      expect(
        plainHttpPolicy(allowInsecure: true, isReleaseBuild: false),
        PlainHttpPolicy.allowed,
      );
    });

    test('debug + allowInsecure=false is rejected', () {
      expect(
        plainHttpPolicy(allowInsecure: false, isReleaseBuild: false),
        PlainHttpPolicy.rejectedWithoutOptIn,
      );
    });
  });

  group('embedded credentials are rejected and redacted', () {
    test('rejects user:password and bare user', () {
      for (final String url in <String>[
        'https://user:secret@erp.example.com',
        'https://user@erp.example.com',
      ]) {
        expect(_error(() => _ok(url)), isA<AppConfigError>());
      }
    });

    test('rejects credentials even when http is otherwise allowed', () {
      expect(
        _error(() => _ok('http://user:secret@sandbox.example', insecure: true)),
        isA<AppConfigError>(),
      );
    });

    test('message leaks neither password, username nor host', () {
      final AppConfigError e =
          _error(() => _ok('https://svc-minos:t0p-s3cr3t@erp.example.com'));
      expect(e.message, isNot(contains('t0p-s3cr3t')));
      expect(e.message, isNot(contains('svc-minos')));
      expect(e.message, isNot(contains('erp.example.com')));
      expect(e.message, contains('credential'));
    });
  });

  group('ports are validated', () {
    test('accepts a custom port', () {
      expect(_ok('https://erp.example.com:8443').baseUri.port, 8443);
    });

    test('accepts the top of the range', () {
      expect(_ok('https://erp.example.com:65535').baseUri.port, 65535);
    });

    test('rejects port 0', () {
      expect(_error(() => _ok('https://erp.example.com:0')).message,
          contains('port'));
    });

    test('rejects ports above 65535', () {
      expect(_error(() => _ok('https://erp.example.com:65536')),
          isA<AppConfigError>());
    });

    test('rejects non-numeric ports', () {
      expect(_error(() => _ok('https://erp.example.com:abc')),
          isA<AppConfigError>());
    });
  });

  group('trailing slashes are normalised without harming subpaths', () {
    test('strips a single trailing slash', () {
      expect(_ok('https://erp.example.com/').baseUri.toString(),
          'https://erp.example.com');
    });

    test('strips repeated trailing slashes', () {
      expect(_ok('https://erp.example.com///').baseUri.toString(),
          'https://erp.example.com');
    });

    test('preserves a subpath', () {
      expect(_ok('https://erp.example.com/erp-site').baseUri.path, '/erp-site');
    });

    test('preserves a subpath while stripping trailing slashes', () {
      expect(_ok('https://erp.example.com/erp-site//').baseUri.path, '/erp-site');
    });

    test('preserves a subpath with a port', () {
      final AppConfig c = _ok('https://erp.example.com:8443/erp-site/');
      expect(c.baseUri.path, '/erp-site');
      expect(c.baseUri.port, 8443);
    });

    test('trims surrounding whitespace', () {
      expect(_ok('  https://erp.example.com  ').baseUri.host, 'erp.example.com');
    });
  });

  group('diagnostics never expose the configured URL', () {
    test('toString is fully opaque', () {
      final AppConfig c = _ok('https://erp.example.com:8443/erp-site/');
      expect(c.toString(), 'AppConfig(<redacted>)');
      expect(c.toString(), isNot(contains('erp.example.com')));
      expect(c.toString(), isNot(contains('8443')));
      expect(c.toString(), isNot(contains('erp-site')));
    });

    test('redactedOrigin exposes only scheme, host and port', () {
      expect(_ok('https://erp.example.com/erp-site/').redactedOrigin,
          'https://erp.example.com');
      expect(_ok('https://erp.example.com:8443/erp-site/').redactedOrigin,
          'https://erp.example.com:8443');
    });

    test('error messages never echo the raw input', () {
      for (final String url in <String>[
        'ftp://erp.example.com',
        'https://erp.example.com/api?x=1',
        'https://svc-minos:t0p-s3cr3t@erp.example.com',
        'http://erp.example.com',
      ]) {
        expect(_error(() => _ok(url)).message, isNot(contains(url)));
      }
    });
  });

  group('environment wiring', () {
    test('define names are stable', () {
      expect(AppConfig.baseUrlDefine, 'MINOS_BASE_URL');
      expect(AppConfig.allowInsecureDefine, 'MINOS_ALLOW_INSECURE');
    });

    test('fromEnvironment fails fast when the define is absent', () {
      if (const String.fromEnvironment(AppConfig.baseUrlDefine).isNotEmpty) {
        return;
      }
      expect(() => AppConfig.fromEnvironment(), throwsA(isA<AppConfigError>()));
    });
  });
}
