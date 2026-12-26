import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/api_failure.dart';

void main() {
  group('status-only classification is conservative', () {
    test('401 is an authentication failure', () {
      expect(ApiFailure.fromStatusCode(401), const UnauthenticatedFailure());
    });

    test('403 is a permission failure', () {
      expect(ApiFailure.fromStatusCode(403), const PermissionFailure());
    });

    test('500 is a server failure carrying the status', () {
      final ApiFailure failure = ApiFailure.fromStatusCode(500);
      expect(failure, isA<ServerFailure>());
      expect(failure.statusCode, 500);
    });

    test('503 is a server failure', () {
      expect(ApiFailure.fromStatusCode(503).code, 'server');
    });

    test('499 is not a server failure but 500 is', () {
      expect(ApiFailure.fromStatusCode(499), isA<UnexpectedStatusFailure>());
      expect(ApiFailure.fromStatusCode(500), isA<ServerFailure>());
    });

    test('404 is reported as an unexpected status, not an outage', () {
      final ApiFailure failure = ApiFailure.fromStatusCode(404);
      expect(failure, isA<UnexpectedStatusFailure>());
      expect(failure.statusCode, 404);
    });

    test('417 alone is NOT a CSRF failure', () {
      final ApiFailure failure = ApiFailure.fromStatusCode(417);
      expect(failure, isNot(isA<CsrfFailure>()));
      expect(failure, isA<UnexpectedStatusFailure>());
      expect(failure.statusCode, 417);
      expect(failure.code, 'unexpected_status');
    });

    test('400 alone is NOT a CSRF failure', () {
      final ApiFailure failure = ApiFailure.fromStatusCode(400);
      expect(failure, isNot(isA<CsrfFailure>()));
      expect(failure, isA<UnexpectedStatusFailure>());
      expect(failure.code, 'unexpected_status');
    });
  });

  group('CSRF is recognised from the safe exc_type', () {
    test('bare class name matches', () {
      expect(ApiFailure.isCsrfErrorType('CSRFTokenError'), isTrue);
    });

    test('dotted class name matches', () {
      expect(
        ApiFailure.isCsrfErrorType('frappe.exceptions.CSRFTokenError'),
        isTrue,
      );
    });

    test('matching is case-insensitive and trimmed', () {
      expect(ApiFailure.isCsrfErrorType('csrftokenerror'), isTrue);
      expect(ApiFailure.isCsrfErrorType('  CSRFTokenError  '), isTrue);
    });

    test('validation errors do not match', () {
      expect(ApiFailure.isCsrfErrorType('ValidationError'), isFalse);
      expect(
        ApiFailure.isCsrfErrorType('frappe.exceptions.ValidationError'),
        isFalse,
      );
    });

    test('lookalike names do not match', () {
      expect(ApiFailure.isCsrfErrorType('NotACSRFTokenError'), isFalse);
    });

    test('absent or empty types do not match', () {
      expect(ApiFailure.isCsrfErrorType(null), isFalse);
      expect(ApiFailure.isCsrfErrorType(''), isFalse);
      expect(ApiFailure.isCsrfErrorType('   '), isFalse);
    });
  });

  group('fromResponse combines status and exc_type', () {
    test('400 with CSRFTokenError is CSRF', () {
      final ApiFailure failure = ApiFailure.fromResponse(
        statusCode: 400,
        errorType: 'CSRFTokenError',
      );
      expect(failure, const CsrfFailure());
    });

    test('417 with CSRFTokenError is CSRF', () {
      final ApiFailure failure = ApiFailure.fromResponse(
        statusCode: 417,
        errorType: 'frappe.exceptions.CSRFTokenError',
      );
      expect(failure, const CsrfFailure());
    });

    test('CSRF is recognised whatever the status', () {
      for (final int status in <int>[400, 401, 417, 500]) {
        expect(
          ApiFailure.fromResponse(
            statusCode: status,
            errorType: 'CSRFTokenError',
          ),
          const CsrfFailure(),
          reason: 'status $status with an explicit CSRF exc_type',
        );
      }
    });

    test('417 with a validation error is not CSRF', () {
      final ApiFailure failure = ApiFailure.fromResponse(
        statusCode: 417,
        errorType: 'ValidationError',
      );
      expect(failure, isNot(isA<CsrfFailure>()));
      expect(failure, isA<UnexpectedStatusFailure>());
      expect(failure.statusCode, 417);
    });

    test('400 with a validation error is not CSRF', () {
      final ApiFailure failure = ApiFailure.fromResponse(
        statusCode: 400,
        errorType: 'frappe.exceptions.ValidationError',
      );
      expect(failure, isNot(isA<CsrfFailure>()));
      expect(failure.statusCode, 400);
    });

    test('no exc_type falls back to the conservative status mapping', () {
      expect(
        ApiFailure.fromResponse(statusCode: 401),
        const UnauthenticatedFailure(),
      );
      expect(
        ApiFailure.fromResponse(statusCode: 500),
        isA<ServerFailure>(),
      );
      expect(
        ApiFailure.fromResponse(statusCode: 417),
        isA<UnexpectedStatusFailure>(),
      );
    });
  });

  group('value semantics', () {
    test('failures with the same class and status compare equal', () {
      expect(ApiFailure.fromStatusCode(500), ApiFailure.fromStatusCode(500));
      expect(
        ApiFailure.fromStatusCode(500).hashCode,
        ApiFailure.fromStatusCode(500).hashCode,
      );
    });

    test('different classes never compare equal', () {
      expect(const UnauthenticatedFailure() == const PermissionFailure(),
          isFalse);
    });

    test('CSRF failures are equal regardless of how they were detected', () {
      expect(
        ApiFailure.fromResponse(statusCode: 400, errorType: 'CSRFTokenError'),
        ApiFailure.fromResponse(statusCode: 417, errorType: 'CSRFTokenError'),
      );
    });

    test('const instances are canonicalized', () {
      expect(identical(const NetworkFailure(), const NetworkFailure()), isTrue);
    });
  });

  group('safe rendering', () {
    test('toString shows only the classification', () {
      expect(const TimeoutFailure().toString(), 'ApiFailure(timeout)');
      expect(
        const UnauthenticatedFailure().toString(),
        'ApiFailure(unauthenticated 401)',
      );
      expect(const ServerFailure(statusCode: 502).toString(),
          'ApiFailure(server 502)');
    });

    test('CSRF toString implies no status', () {
      expect(const CsrfFailure().toString(), 'ApiFailure(csrf)');
      expect(const CsrfFailure().statusCode, isNull);
    });

    test('every failure codes distinctly', () {
      final Set<String> codes = <String>{
        const NetworkFailure().code,
        const TimeoutFailure().code,
        const UnauthenticatedFailure().code,
        const PermissionFailure().code,
        const CsrfFailure().code,
        const ServerFailure(statusCode: 500).code,
        const MalformedResponseFailure().code,
        const UnexpectedStatusFailure(statusCode: 418).code,
      };
      expect(codes, hasLength(8));
    });
  });
}
