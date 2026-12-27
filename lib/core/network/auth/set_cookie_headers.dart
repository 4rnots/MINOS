import 'package:dio/dio.dart';

/// All `Set-Cookie` header values in [headers], or `null` when there are none.
///
/// Dio normalises most header names but a lookup that trusts one casing is a
/// bug waiting for a proxy: this scans keys case-insensitively and preserves
/// each value separately, because `Expires` attributes contain commas and must
/// never be joined or split here. Parsing happens in `SessionCookieParser`.
///
/// Lives in one place so the interceptor and the login API cannot drift into
/// two slightly different ideas of what the server sent.
List<String>? setCookieValues(Headers headers) {
  List<String>? found;
  for (final MapEntry<String, List<String>> entry in headers.map.entries) {
    if (entry.key.toLowerCase() != 'set-cookie') {
      continue;
    }
    found ??= <String>[];
    found.addAll(entry.value);
  }
  return found;
}
