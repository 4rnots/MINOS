import 'dart:convert';

/// Thrown when a response body is not a JSON object and therefore cannot be a
/// Frappe envelope. Carries no body content, so it is safe to log.
class FrappeEnvelopeFormatException implements Exception {
  const FrappeEnvelopeFormatException(this.message);

  final String message;

  @override
  String toString() => 'FrappeEnvelopeFormatException: $message';
}

/// A Frappe/ERPNext response envelope, reduced to what MINOS needs.
///
/// Frappe wraps successful calls as `{"message": ...}` and reports errors with
/// `exc_type`, `_server_messages` and a full Python traceback in `exception`
/// and `exc`.
///
/// Only three fields are read: `message`, `exc_type`, `_server_messages`.
/// `exception` and `exc` are **never** parsed or stored — they are tracebacks,
/// and a traceback in a log or on a cashier screen is a defect, not a feature.
///
/// This type exists so features never see a raw `Map` from the wire. It is a
/// boundary object: map it into domain types at the edge, not deeper.
final class FrappeEnvelope {
  const FrappeEnvelope._({
    this.message,
    this.fullName,
    this.errorType,
    this.errorMessages = const <String>[],
  });

  /// Parses an already-decoded JSON body.
  ///
  /// Throws [FrappeEnvelopeFormatException] when [decoded] is not a JSON
  /// object. Missing fields are tolerated and become `null` or empty: Frappe
  /// omits `message` entirely for some endpoints.
  factory FrappeEnvelope.parse(Object? decoded) {
    if (decoded is! Map) {
      throw const FrappeEnvelopeFormatException(
        'Response body is not a JSON object.',
      );
    }

    final Object? rawType = decoded['exc_type'];
    final String? errorType =
        rawType is String && rawType.trim().isNotEmpty ? rawType.trim() : null;

    return FrappeEnvelope._(
      message: decoded['message'],
      fullName: _asText(decoded['full_name']),
      errorType: errorType,
      errorMessages: _parseServerMessages(decoded['_server_messages']),
    );
  }

  /// Upper bound applied to each server message. Frappe messages are shown to
  /// cashiers and copied into logs; unbounded text is a liability.
  static const int maxMessageLength = 300;

  /// The success payload. Untyped on purpose: callers map it to domain types.
  final Object? message;

  /// The authenticated user's display name, or `null`.
  ///
  /// Frappe's login response sends `full_name` as a **sibling** of `message`,
  /// not inside it — verified on sandbox 15.53.0, whose login response carries
  /// `message`, `full_name` and `home_page` and no `user_id`. It is the only
  /// server-confirmed human name the client receives, so it is read here rather
  /// than guessed from the submitted username.
  ///
  /// Trimmed and length-bounded like a server message; blank becomes `null`, so
  /// a caller must treat `null` as "no identity", never as "use the username".
  final String? fullName;

  /// Frappe exception class, e.g. `frappe.exceptions.ValidationError`.
  final String? errorType;

  /// User-facing messages from `_server_messages`, already trimmed and bounded.
  final List<String> errorMessages;

  bool get isError => errorType != null || errorMessages.isNotEmpty;

  /// [message] as a map, or `null` when it is not one.
  Map<String, Object?>? get messageAsMap {
    final Object? value = message;
    if (value is Map<String, Object?>) {
      return value;
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): entry.value,
      };
    }
    return null;
  }

  /// [fullName] when the server sent one; never derived from [message].
  String? get fullNameAsString => fullName;

  /// [message] as a string, or `null` when it is not one.
  String? get messageAsString {
    final Object? value = message;
    return value is String ? value : null;
  }

  /// Never includes the payload or server messages: this is used in logs.
  @override
  String toString() =>
      'FrappeEnvelope(isError: $isError, errorType: $errorType, '
      'errorMessages: ${errorMessages.length})';
}

/// Reads `_server_messages`, which Frappe sends as a JSON *string* containing
/// a list of JSON-encoded objects such as `[{"message": "..."}]`.
///
/// Parsing is best-effort: a malformed field yields no messages rather than an
/// exception, because a broken error payload must not mask the original HTTP
/// failure. A plain list is also tolerated.
List<String> _parseServerMessages(Object? raw) {
  final Object? resolved = raw is String ? _tryDecode(raw) : raw;
  if (resolved is! List) {
    return const <String>[];
  }

  final List<String> messages = <String>[];
  for (final Object? entry in resolved) {
    final Object? item = entry is String ? (_tryDecode(entry) ?? entry) : entry;
    final String? text = item is Map
        ? _asText(item['message'])
        : (item is String ? _asText(item) : null);
    if (text != null) {
      messages.add(text);
    }
  }
  return List<String>.unmodifiable(messages);
}

String? _asText(Object? value) {
  if (value is! String) {
    return null;
  }
  final String trimmed = value.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  return trimmed.length <= FrappeEnvelope.maxMessageLength
      ? trimmed
      : '${trimmed.substring(0, FrappeEnvelope.maxMessageLength)}…';
}

Object? _tryDecode(String source) {
  try {
    return jsonDecode(source);
  } on FormatException {
    return null;
  }
}
