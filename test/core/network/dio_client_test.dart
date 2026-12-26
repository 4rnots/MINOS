import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/config/app_config.dart';
import 'package:minos/core/network/dio_client.dart';
import 'package:minos/core/network/origin_guard_interceptor.dart';

import 'support/recording_adapter.dart';

AppConfig _config([String url = 'https://erp.example.com']) =>
    AppConfig.resolve(rawBaseUrl: url);

({Dio dio, RecordingAdapter adapter}) _client({
  String url = 'https://erp.example.com',
  int status = 200,
  String body = '{}',
  Map<String, List<String>>? headers,
}) {
  final Dio dio = createDioClient(config: _config(url));
  final RecordingAdapter adapter = RecordingAdapter(
    statusCode: status,
    body: body,
    headers: headers,
  );
  dio.httpClientAdapter = adapter;
  return (dio: dio, adapter: adapter);
}

void main() {
  group('client configuration', () {
    test('baseUrl comes from AppConfig, never a literal', () {
      expect(_client().dio.options.baseUrl, 'https://erp.example.com');
      expect(
        _client(url: 'https://staging.example.com:8443').dio.options.baseUrl,
        'https://staging.example.com:8443',
      );
    });

    test('applies the documented timeouts', () {
      final BaseOptions options = _client().dio.options;
      expect(options.connectTimeout, DioTimeouts.connect);
      expect(options.sendTimeout, DioTimeouts.send);
      expect(options.receiveTimeout, DioTimeouts.receive);
      expect(DioTimeouts.connect, const Duration(seconds: 10));
      expect(DioTimeouts.send, const Duration(seconds: 20));
      expect(DioTimeouts.receive, const Duration(seconds: 30));
    });

    test('speaks JSON in both directions', () {
      final BaseOptions options = _client().dio.options;
      expect(options.responseType, ResponseType.json);
      expect(options.contentType, Headers.jsonContentType);
      expect(
        options.headers[Headers.acceptHeader],
        Headers.jsonContentType,
      );
    });

    test('never follows redirects automatically', () {
      expect(_client().dio.options.followRedirects, isFalse);
    });

    test('adds no logging interceptor, only the origin guard', () {
      final Interceptors interceptors = _client().dio.interceptors;
      expect(interceptors.whereType<LogInterceptor>(), isEmpty);
      expect(interceptors.whereType<OriginGuardInterceptor>(), hasLength(1));
    });
  });

  group('base url handling', () {
    test('resolves an absolute path against the configured base', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.get<Object?>('/api/method/ping');
      expect(
        c.adapter.requests.single.uri.toString(),
        'https://erp.example.com/api/method/ping',
      );
    });

    test('preserves a base sub-path', () async {
      final ({Dio dio, RecordingAdapter adapter}) c =
          _client(url: 'https://erp.example.com/erp');
      await c.dio.get<Object?>('/api/method/ping');
      expect(
        c.adapter.requests.single.uri.toString(),
        'https://erp.example.com/erp/api/method/ping',
      );
    });
  });

  group('headers', () {
    test('sends Accept: application/json', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.get<Object?>('/api/method/ping');
      expect(
        c.adapter.requests.single.headers[Headers.acceptHeader],
        Headers.jsonContentType,
      );
    });

    test('sends no cookie, authorization or credential header', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.get<Object?>('/api/method/ping');
      final List<String> keys = c.adapter.requests.single.headers.keys
          .map((String key) => key.toLowerCase())
          .toList();
      expect(keys, isNot(contains('cookie')));
      expect(keys, isNot(contains('authorization')));
      expect(keys, isNot(contains('proxy-authorization')));
    });
  });
  group('request body', () {
    test('a Map is serialised as JSON', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client();
      await c.dio.post<Object?>(
        '/api/method/sale',
        data: <String, Object?>{'customer': 'Walk-in'},
      );
      expect(
        c.adapter.requestBodies.single,
        contains('"customer":"Walk-in"'),
      );
    });
  });

  group('response body', () {
    test('a JSON object is decoded', () async {
      final ({Dio dio, RecordingAdapter adapter}) c =
          _client(body: '{"message":{"name":"POS-0001"}}');
      final Response<Object?> response =
          await c.dio.get<Object?>('/api/resource/Sales%20Order');
      expect(response.data, isA<Map<String, Object?>>());
      expect(
        (response.data! as Map<String, Object?>)['message'],
        <String, Object?>{'name': 'POS-0001'},
      );
    });

    test('a JSON array is decoded', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client(body: '[]');
      final Response<Object?> response = await c.dio.get<Object?>('/api/x');
      expect(response.data, isA<List<Object?>>());
    });
  });

  group('error surface', () {
    test('a 5xx raises instead of returning data', () async {
      final ({Dio dio, RecordingAdapter adapter}) c =
          _client(status: 500, body: '{"exc_type":"ValidationError"}');
      await expectLater(
        c.dio.get<Object?>('/api/method/x'),
        throwsA(
          isA<DioException>().having(
            (DioException error) => error.response?.statusCode,
            'statusCode',
            500,
          ),
        ),
      );
    });
  });

  group('redirects', () {
    Map<String, List<String>> crossOrigin() => <String, List<String>>{
          'location': <String>['https://evil.example/steal'],
        };

    test('a cross-origin 302 raises and is dispatched exactly once', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client(
        status: 302,
        body: '',
        headers: crossOrigin(),
      );

      await expectLater(
        c.dio.get<Object?>('/api/method/ping'),
        throwsA(
          isA<DioException>()
              .having((DioException e) => e.response?.statusCode, 'status', 302)
              .having(
                (DioException e) => e.type,
                'type',
                DioExceptionType.badResponse,
              ),
        ),
      );
      expect(c.adapter.requests, hasLength(1));
    });

    test('a 302 body is never returned as application data', () async {
      final ({Dio dio, RecordingAdapter adapter}) c = _client(
        status: 302,
        body: '{"message":{"name":"POS-0001"}}',
        headers: crossOrigin(),
      );

      Object? data;
      try {
        data = (await c.dio.get<Object?>('/api/method/ping')).data;
      } on DioException {
        data = null;
      }
      expect(data, isNull);
      expect(c.adapter.requests.single.uri.host, 'erp.example.com');
    });
  });

  group('AppConfig integration', () {
    test('an http base is usable only when AppConfig allowed it', () {
      final AppConfig insecure = AppConfig.resolve(
        rawBaseUrl: 'http://127.0.0.1:8080',
        allowInsecure: true,
      );
      expect(
        createDioClient(config: insecure).options.baseUrl,
        'http://127.0.0.1:8080',
      );
      expect(
        () => AppConfig.resolve(rawBaseUrl: 'http://127.0.0.1:8080'),
        throwsA(isA<AppConfigError>()),
      );
    });
  });
}
