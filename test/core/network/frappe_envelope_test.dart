import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/frappe_envelope.dart';

void main() {
  group('success envelopes', () {
    test('parses a message object', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        'message': <String, Object?>{'name': 'ITEM-001'},
      });

      expect(envelope.isError, isFalse);
      expect(envelope.messageAsMap, <String, Object?>{'name': 'ITEM-001'});
      expect(envelope.messageAsString, isNull);
    });

    test('parses a message string', () {
      final FrappeEnvelope envelope =
          FrappeEnvelope.parse(<String, Object?>{'message': 'ok'});

      expect(envelope.messageAsString, 'ok');
      expect(envelope.messageAsMap, isNull);
    });

    test('tolerates a missing message, which Frappe omits for some endpoints',
        () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{});

      expect(envelope.message, isNull);
      expect(envelope.isError, isFalse);
      expect(envelope.errorMessages, isEmpty);
    });
  });

  group('non-object bodies are rejected', () {
    for (final Object? body in <Object?>[
      null,
      <Object?>[],
      'plain text',
      42,
    ]) {
      test('rejects ${body.runtimeType}', () {
        expect(
          () => FrappeEnvelope.parse(body),
          throwsA(isA<FrappeEnvelopeFormatException>()),
        );
      });
    }

    test('the exception carries no body content', () {
      try {
        FrappeEnvelope.parse('SECRET-BODY');
        fail('expected FrappeEnvelopeFormatException');
      } on FrappeEnvelopeFormatException catch (error) {
        expect(error.toString(), isNot(contains('SECRET-BODY')));
      }
    });
  });

  group('error envelopes', () {
    test('extracts user-facing messages from _server_messages', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        'exc_type': 'frappe.exceptions.ValidationError',
        '_server_messages':
            '[{"message": "Serial number is required"}, {"message": "Try again"}]',
      });

      expect(envelope.isError, isTrue);
      expect(envelope.errorType, 'frappe.exceptions.ValidationError');
      expect(envelope.errorMessages, <String>[
        'Serial number is required',
        'Try again',
      ]);
    });

    test('tolerates a plain list for _server_messages', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        '_server_messages': <Object?>['Direct message'],
      });

      expect(envelope.errorMessages, <String>['Direct message']);
    });

    test('malformed _server_messages yields no messages instead of throwing',
        () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        'exc_type': 'frappe.exceptions.ValidationError',
        '_server_messages': 'not json at all',
      });

      expect(envelope.errorMessages, isEmpty);
      expect(envelope.isError, isTrue);
    });

    test('blank messages are dropped', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        '_server_messages': '[{"message": "   "}, {"message": ""}]',
      });

      expect(envelope.errorMessages, isEmpty);
    });

    test('long messages are bounded', () {
      final String long = 'a' * 400;
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        '_server_messages': '[{"message": "$long"}]',
      });

      expect(envelope.errorMessages.single.length, 301);
      expect(envelope.errorMessages.single, endsWith('…'));
    });
  });

  group('tracebacks never leak', () {
    final Map<String, Object?> errorBody = <String, Object?>{
      'exc_type': 'frappe.exceptions.ValidationError',
      '_server_messages': '[{"message": "Serial number is required"}]',
      'exception': 'Traceback (most recent call last): SECRET-TRACE',
      'exc': 'SECRET-TRACE-2',
    };

    test('exception and exc are not exposed', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(errorBody);

      expect(envelope.toString(), isNot(contains('SECRET-TRACE')));
      expect(envelope.errorMessages.join(), isNot(contains('SECRET-TRACE')));
      expect(envelope.errorMessages, <String>['Serial number is required']);
    });

    test('toString omits the payload as well', () {
      final FrappeEnvelope envelope = FrappeEnvelope.parse(<String, Object?>{
        'message': <String, Object?>{'card': 'SECRET-CARD'},
      });

      expect(envelope.toString(), isNot(contains('SECRET-CARD')));
      expect(envelope.toString(), contains('isError: false'));
    });
  });
}
