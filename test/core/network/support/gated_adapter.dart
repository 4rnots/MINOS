import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// An adapter whose response is withheld until the test releases it.
///
/// Needed for the lifecycle races: a response has to be able to arrive *after*
/// the session state changed underneath the request that is waiting for it.
/// [RecordingAdapter] answers immediately, which cannot express that ordering.
final class GatedAdapter implements HttpClientAdapter {
  GatedAdapter({
    required this.statusCode,
    required this.body,
    Map<String, List<String>>? headers,
  }) : headers = headers ?? <String, List<String>>{};

  final int statusCode;
  final String body;
  final Map<String, List<String>> headers;

  /// Every request that reached the adapter, in order.
  final List<RequestOptions> requests = <RequestOptions>[];

  /// Completes once the first request is in flight and awaiting [release].
  final Completer<void> started = Completer<void>();

  final Completer<void> _released = Completer<void>();

  bool get isReleased => _released.isCompleted;

  /// Lets the held response through.
  void release() {
    if (!_released.isCompleted) {
      _released.complete();
    }
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (!started.isCompleted) {
      started.complete();
    }
    await _released.future;
    return ResponseBody.fromString(body, statusCode, headers: headers);
  }

  @override
  void close({bool force = false}) {}
}
