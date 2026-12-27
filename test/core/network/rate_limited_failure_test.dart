import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/api_failure.dart';

void main() {
  test('429 is the throttle; a bare 400 is not a CSRF verdict', () {
    expect(ApiFailure.fromStatusCode(429), isA<RateLimitedFailure>());
    // CSRF is decided by exc_type, never by a status code alone.
    expect(ApiFailure.fromStatusCode(400), isA<UnexpectedStatusFailure>());
    expect(
      ApiFailure.fromResponse(statusCode: 400, errorType: 'CSRFTokenError'),
      isA<CsrfFailure>(),
    );
    expect(ApiFailure.fromStatusCode(401), isA<UnauthenticatedFailure>());
    expect(ApiFailure.fromStatusCode(403), isA<PermissionFailure>());
    expect(ApiFailure.fromStatusCode(500), isA<ServerFailure>());
  });

  test('RateLimitedFailure reports its own code and status', () {
    const RateLimitedFailure failure = RateLimitedFailure();
    expect(failure.statusCode, 429);
    expect(failure.code, 'rate_limited');
  });
}
