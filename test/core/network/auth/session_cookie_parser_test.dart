import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/network/auth/session_cookie_parser.dart';
import 'package:minos/core/session/session_tokens.dart';

void main() {
  group('extractSid', () {
    test('reads a plain sid', () {
      expect(SessionCookieParser.extractSid(<String>['sid=abc123']), 'abc123');
    });

    test('ignores attributes after the value', () {
      const String header =
          'sid=abc123; Path=/; HttpOnly; SameSite=Lax; '
          'Expires=Wed, 21 Oct 2015 07:28:00 GMT';
      expect(SessionCookieParser.extractSid(<String>[header]), 'abc123');
    });

    test('does not split a combined header on the comma inside Expires', () {
      const String header =
          'sid=abc123; Expires=Wed, 21 Oct 2015 07:28:00 GMT, other=1';
      expect(SessionCookieParser.extractSid(<String>[header]), 'abc123');
      expect(SessionCookieParser.isSidDeletion(<String>[header]), isFalse);
    });

    test('finds sid after another cookie in a combined header', () {
      const String header = 'user_id=cashier@example.com, sid=abc123';
      expect(SessionCookieParser.extractSid(<String>[header]), 'abc123');
    });

    test('reads sid from a later header entry', () {
      expect(
        SessionCookieParser.extractSid(<String>['a=1', 'sid=xyz789']),
        'xyz789',
      );
    });

    test('matches the cookie name case-insensitively', () {
      expect(SessionCookieParser.extractSid(<String>['SID=abc123']), 'abc123');
    });

    test('does not mistake sessionid for sid', () {
      expect(SessionCookieParser.extractSid(<String>['sessionid=abc123']), isNull);
    });

    test('returns null when there is no sid', () {
      expect(SessionCookieParser.extractSid(<String>['other=1; Path=/']), isNull);
      expect(SessionCookieParser.extractSid(<String>[]), isNull);
      expect(SessionCookieParser.extractSid(null), isNull);
    });

    test('returns null for a deleted sid', () {
      expect(SessionCookieParser.extractSid(<String>['sid=; Path=/']), isNull);
    });

    test('does not validate plausibility (that is SessionTokens work)', () {
      expect(SessionCookieParser.extractSid(<String>['sid=ab c']), 'ab c');
    });
  });

  group('whitespace is preserved, never trimmed', () {
    test('a trailing space survives so the single validation boundary sees it',
        () {
      expect(SessionCookieParser.extractSid(<String>['sid=abc123 ']), 'abc123 ');
      expect(() => SessionTokens(sid: 'abc123 '), throwsArgumentError);
    });

    test('a leading space survives too', () {
      expect(SessionCookieParser.extractSid(<String>['sid= abc123']), ' abc123');
      expect(() => SessionTokens(sid: ' abc123'), throwsArgumentError);
    });

    test('a whitespace-only value is reported as a value, not as a deletion',
        () {
      expect(SessionCookieParser.extractSid(<String>['sid= ']), ' ');
      expect(SessionCookieParser.isSidDeletion(<String>['sid= ']), isFalse);
      expect(() => SessionTokens(sid: ' '), throwsArgumentError);
    });

    test('a trimmed value must not equal a padded one', () {
      expect(
        SessionCookieParser.extractSid(<String>['sid=abc123 ']),
        isNot('abc123'),
      );
    });
  });

  group('duplicate sid occurrences are ambiguous', () {
    test('two sids in one folded header', () {
      const String header = 'sid=aaa, sid=bbb';
      final SidCookieScan scan = SessionCookieParser.scan(<String>[header]);

      expect(scan.values, <String>['aaa', 'bbb']);
      expect(scan.isAmbiguous, isTrue);
      expect(SessionCookieParser.extractSid(<String>[header]), isNull);
      expect(SessionCookieParser.isSidDeletion(<String>[header]), isFalse);
    });

    test('two sids across separate headers', () {
      const List<String> headers = <String>['sid=aaa; Path=/', 'sid=bbb; Path=/'];
      final SidCookieScan scan = SessionCookieParser.scan(headers);

      expect(scan.values, <String>['aaa', 'bbb']);
      expect(SessionCookieParser.extractSid(headers), isNull);
    });

    test('identical duplicates are still ambiguous: no arbitrary pick', () {
      const List<String> headers = <String>['sid=abc123', 'sid=abc123'];
      final SidCookieScan scan = SessionCookieParser.scan(headers);

      expect(scan.values, <String>['abc123', 'abc123']);
      expect(scan.isAmbiguous, isTrue);
      expect(SessionCookieParser.extractSid(headers), isNull);
    });

    test('a live sid conflicting with a deletion: adoption refused', () {
      const List<String> headers = <String>[
        'sid=abc123; Path=/',
        'sid=; Max-Age=0',
      ];
      final SidCookieScan scan = SessionCookieParser.scan(headers);

      expect(scan.values.length, 2);
      expect(scan.deletionRequested, isTrue);
      expect(SessionCookieParser.extractSid(headers), isNull);
    });

    test('a conflicting deletion is still honoured, in either order', () {
      const String live = 'sid=abc123; Path=/';
      const String dead = 'sid=; Max-Age=0';

      expect(SessionCookieParser.isSidDeletion(<String>[live, dead]), isTrue);
      expect(SessionCookieParser.isSidDeletion(<String>[dead, live]), isTrue);
    });

    test('two deletions are a deletion, twice over', () {
      const List<String> headers = <String>['sid=; Max-Age=0', 'sid=; Path=/'];
      final SidCookieScan scan = SessionCookieParser.scan(headers);

      expect(scan.deletionOccurrences, 2);
      expect(SessionCookieParser.isSidDeletion(headers), isTrue);
      expect(SessionCookieParser.extractSid(headers), isNull);
    });

    test('scan reports occurrences without printing a value', () {
      final SidCookieScan scan =
          SessionCookieParser.scan(<String>['sid=super-secret-value']);
      expect(scan.toString(), contains('occurrences: 1'));
      expect(scan.toString(), isNot(contains('super-secret-value')));
    });
  });

  group('isSidDeletion', () {
    test('true for an empty value', () {
      expect(SessionCookieParser.isSidDeletion(<String>['sid=; Path=/']), isTrue);
    });

    test('true for a Werkzeug style delete: empty value plus Max-Age=0', () {
      // The past `Expires` here is *not* what this detects — the empty value
      // and `Max-Age=0` are. Expires is never parsed; see `isSidDeletion`.
      const String header =
          'sid=; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Max-Age=0; Path=/';
      expect(SessionCookieParser.extractSid(<String>[header]), isNull);
      expect(SessionCookieParser.isSidDeletion(<String>[header]), isTrue);
    });

    test('true when Max-Age is zero or negative', () {
      expect(
        SessionCookieParser.isSidDeletion(<String>['sid=abc123; Max-Age=0']),
        isTrue,
      );
      expect(
        SessionCookieParser.isSidDeletion(<String>['sid=abc123; max-age=-1']),
        isTrue,
      );
    });

    test('false for a live cookie, even with a long Expires', () {
      const String header =
          'sid=abc123; Expires=Wed, 21 Oct 2015 07:28:00 GMT; Max-Age=3600';
      expect(SessionCookieParser.isSidDeletion(<String>[header]), isFalse);
    });

    test('does not borrow Max-Age from a different cookie', () {
      const String header = 'sid=abc123, other=1; Max-Age=0';
      expect(SessionCookieParser.isSidDeletion(<String>[header]), isFalse);
      expect(SessionCookieParser.extractSid(<String>[header]), 'abc123');
    });

    test('false when there is no sid at all', () {
      expect(SessionCookieParser.isSidDeletion(<String>['other=1']), isFalse);
      expect(SessionCookieParser.isSidDeletion(null), isFalse);
    });
  });

  group('SessionTokens plausibility gate', () {
    test('accepts a normal sid', () {
      expect(SessionTokens(sid: 'abc123').sid, 'abc123');
    });

    test('accepts printable ASCII cookie octets, up to the length bound', () {
      // '~' (0x7E) and '!' (0x21) are the edges of the permitted range.
      expect(SessionCookieParser.isPlausibleSid('~!text'), isTrue);
      expect(SessionCookieParser.isPlausibleSid('a1B2c3D4e5F6'), isTrue);
      expect(
        SessionCookieParser.isPlausibleSid(
          'a' * SessionCookieParser.maxSidLength,
        ),
        isTrue,
        reason: 'exactly the bound is still a usable value',
      );
    });

    test('rejects non-ASCII values', () {
      for (final String bad in <String>[
        'café', // Latin-1 range, still outside US-ASCII
        'é',
        'ñandú',
        'セッション', // multi-byte UTF-8
        '🔐', // astral plane: a surrogate pair in UTF-16
        '\uD800', // lone surrogate: not encodable at all
      ]) {
        expect(
          () => SessionTokens(sid: bad),
          throwsArgumentError,
          reason: 'should reject ${bad.runes}',
        );
      }
    });

    test('rejects empty, whitespace, separators and control characters', () {
      for (final String bad in <String>[
        '',
        'ab c',
        'abc ',
        ' abc',
        'abc;def',
        'abc,def',
        'abc"def',
        r'abc\def',
        'abc\r\nX-Injected: 1',
        'abc\x00def',
        'abc\x7Fdef',
      ]) {
        expect(
          () => SessionTokens(sid: bad),
          throwsArgumentError,
          reason: 'should reject ${bad.codeUnits}',
        );
      }
    });

    test('rejects an over-long value', () {
      expect(
        () => SessionTokens(sid: 'a' * (SessionCookieParser.maxSidLength + 1)),
        throwsArgumentError,
      );
    });

    test('never echoes the rejected value in the error', () {
      try {
        SessionTokens(sid: 'secret-value;evil');
        fail('expected ArgumentError');
      } on ArgumentError catch (error) {
        expect(error.toString(), isNot(contains('secret-value')));
      }
    });
  });
}
