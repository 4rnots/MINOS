import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/network/dio_client.dart';

/// Proves against real sockets — loopback only, never an external network —
/// that a redirect is not followed and that no header reaches a second origin.
///
/// The unit tests use RecordingAdapter, which cannot follow a redirect, so they
/// prove configuration and failure surface. This test is the one that exercises
/// dart:io's own redirect handling.
void main() {
  test('a redirect is never followed and a CSRF token never reaches another origin',
      () async {
    int backendHits = 0;
    final List<String> foreignHits = <String>[];

    final HttpServer foreign =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    foreign.listen((HttpRequest request) {
      foreignHits.add(request.uri.path);
      request.response.statusCode = 200;
      request.response.write('{}');
      request.response.close();
    });

    final HttpServer backend =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    backend.listen((HttpRequest request) {
      backendHits++;
      request.response.statusCode = 302;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        'http://127.0.0.1:${foreign.port}/stolen',
      );
      request.response.close();
    });

    addTearDown(() async {
      await backend.close(force: true);
      await foreign.close(force: true);
    });

    final Dio dio = createDioClient(
      config: AppConfig.resolve(
        rawBaseUrl: 'http://127.0.0.1:${backend.port}',
        allowInsecure: true,
      ),
    );

    await expectLater(
      dio.get<Object?>(
        '/api/method/ping',
        options: Options(
          headers: <String, Object?>{'x-frappe-csrf-token': 'SECRET-CSRF'},
        ),
      ),
      throwsA(
        isA<DioException>().having(
          (DioException error) => error.response?.statusCode,
          'statusCode',
          302,
        ),
      ),
    );

    // The 302 and not the foreign server's 200: the hop was never taken.
    expect(backendHits, 1);
    expect(foreignHits, isEmpty);
  });
}
