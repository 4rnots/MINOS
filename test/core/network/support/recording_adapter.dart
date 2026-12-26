import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A [HttpClientAdapter] that records what Dio actually sent and replies with a
/// canned JSON body.
///
/// This exercises the real Dio client stack with no socket involved, so a unit
/// test can never reach ERPNext.
class RecordingAdapter implements HttpClientAdapter {
  RecordingAdapter({
    this.statusCode = 200,
    this.body = '{}',
    Map<String, List<String>>? headers,
  }) : headers = headers ??
            <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            };

  final int statusCode;
  final String body;

  /// Response headers; JSON content type unless overridden.
  final Map<String, List<String>> headers;

  /// Every request Dio dispatched, in order.
  final List<RequestOptions> requests = <RequestOptions>[];

  /// UTF-8 decoded request payloads, for assertions on serialisation.
  final List<String> requestBodies = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    if (requestStream != null) {
      final List<int> bytes = <int>[];
      await for (final Uint8List chunk in requestStream) {
        bytes.addAll(chunk);
      }
      requestBodies.add(utf8.decode(bytes));
    }

    return ResponseBody.fromString(body, statusCode, headers: headers);
  }

  @override
  void close({bool force = false}) {}
}
