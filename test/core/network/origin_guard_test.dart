import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/network/dio_client.dart';
import 'package:minos/core/network/origin_guard_interceptor.dart';

import 'support/recording_adapter.dart';

({Dio dio, RecordingAdapter adapter}) _client({
  String url = 'https://erp.example.com',
}) {
  final Dio dio = createDioClient(config: AppConfig.resolve(rawBaseUrl: url));
  final RecordingAdapter adapter = RecordingAdapter();
  dio.httpClientAdapter = adapter;
  return (dio: dio, adapter: adapter);
}

Matcher _originViolation() => throwsA(
      isA<DioException>().having(
        (DioException error) => error.error,
        'error',
        isA<RequestOriginViolation>(),
      ),
    );

void main() {
  group('absolute urls cannot escape the configured origin', () {
    test('an absolute url is rejected before dispatch', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await expectLater(
        c.dio.get<Object?>('https://evil.example/steal'),
        _originViolation(),
      );
      expect(c.adapter.requests, isEmpty);
    });

    test('a protocol-relative url is rejected', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await expectLater(
        c.dio.get<Object?>('//evil.example/steal'),
        _originViolation(),
      );
      expect(c.adapter.requests, isEmpty);
    });

    test('a per-request baseUrl override is rejected', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await expectLater(
        c.dio.fetch<Object?>(
          RequestOptions(
            path: '/api/method/ping',
            baseUrl: 'https://evil.example',
          ),
        ),
        _originViolation(),
      );
      expect(c.adapter.requests, isEmpty);
    });

    test('a same-origin request still reaches the adapter', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.get<Object?>('/api/method/ping');
      expect(c.adapter.requests, hasLength(1));
    });

    test('an http base is guarded by its own origin', () async {
      final Dio dio = createDioClient(
        config: AppConfig.resolve(
          rawBaseUrl: 'http://127.0.0.1:8080',
          allowInsecure: true,
        ),
      );
      final RecordingAdapter adapter = RecordingAdapter();
      dio.httpClientAdapter = adapter;
      await expectLater(
        dio.get<Object?>('https://127.0.0.1:8080/x'),
        _originViolation(),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('path contract', () {
    test('a path without a leading slash is normalised', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.get<Object?>('api/method/ping');
      expect(c.adapter.requests.single.path, '/api/method/ping');
      expect(
        c.adapter.requests.single.uri.toString(),
        'https://erp.example.com/api/method/ping',
      );
    });

    test('a slash-less path cannot forge a hostname on a sub-path base',
        () async {
      final ({Dio dio, RecordingAdapter adapter}) c =
          _client(url: 'https://erp.example.com/erp');
      await c.dio.get<Object?>('api/method/ping');
      expect(c.adapter.requests.single.uri.host, 'erp.example.com');
      expect(
        c.adapter.requests.single.uri.toString(),
        'https://erp.example.com/erp/api/method/ping',
      );
    });

    test('the violation is safe to stringify', () {
      const RequestOriginViolation violation =
          RequestOriginViolation('absolute request paths are not allowed');
      expect(violation.toString(), isNot(contains('http')));
    });
  });
}
