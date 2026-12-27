import '../../session/sid_value.dart';

/// Reads the `sid` cookie out of `Set-Cookie` response headers.
///
/// Pure and static on purpose: this is where security-relevant parsing lives,
/// so it must be testable without a socket, a server, or a credential.
///
/// ## Why this is not a `split(',')`
///
/// `Set-Cookie` may legally arrive as several headers (Dio hands us a
/// `List<String>`), but intermediaries sometimes fold them into one string, and
/// a cookie's `Expires` attribute contains its own comma:
///
/// ```text
/// sid=abc; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Max-Age=0
/// ```
///
/// Splitting on every comma would cut that date in half and fabricate an
/// attribute boundary that does not exist. Instead this parser looks for the
/// `sid` cookie-pair itself and then treats the following text as attributes up
/// to the next *real* cookie-pair, which is a comma followed by `name=`
/// ([_nextPair]). A date comma is followed by `01 Jan ...`, not by `name=`, so
/// it is never mistaken for a boundary.
///
/// ## Duplicates are ambiguous, not a choice
///
/// A response may carry more than one `sid`: twice inside one folded header, or
/// once in each of two headers. The parser therefore reports **every**
/// occurrence ([scan]) rather than picking one. [extractSid] returns a value
/// only when there is exactly one occurrence and it is not a deletion; when the
/// server's intent cannot be determined, nothing is adopted. This is the
/// fail-closed direction: a login that cannot prove which cookie is live leaves
/// the terminal signed out instead of guessing.
///
/// ## No trimming
///
/// The value is captured exactly as sent. `sid=abc ` yields `'abc '`, not
/// `'abc'`, because silently trimming would launder a malformed header into an
/// acceptable one — and a value with whitespace in it is precisely what
/// [SessionTokens] exists to refuse. Value safety is enforced there once, and
/// it is the single rule to audit.
final class SessionCookieParser {
  const SessionCookieParser._();

  /// The only cookie this client keeps. Frappe also sets `user_id`,
  /// `full_name`, `user_image` and `system_user`, all non-HttpOnly and
  /// useless to a POS terminal; ignoring them is data minimisation.
  static const String cookieName = 'sid';

  /// A Frappe `sid` is a short hash. Anything far longer is not one, and a
  /// bound keeps a hostile header from being echoed into a request.
  ///
  /// Kept here as a re-export for callers that already bound by it; the rule
  /// itself lives in [SidValue.maxLength].
  static const int maxSidLength = SidValue.maxLength;

  /// One `sid` cookie-pair. The value is captured verbatim: no whitespace is
  /// consumed after `=`, so leading and trailing spaces survive for
  /// [SessionTokens] to reject.
  static final RegExp _sidPair = RegExp(
    '(?:^|[,;])\\s*$cookieName=([^;,]*)',
    caseSensitive: false,
  );

  /// A comma that starts a new cookie-pair, i.e. is followed by `name=`.
  static final RegExp _nextPair = RegExp(
    r",\s*(?=[!#$%&'*+\-.^_`|~0-9A-Za-z]+=)",
  );

  static final RegExp _maxAge = RegExp(
    r'(?:^|;)\s*max-age\s*=\s*(-?\d+)',
    caseSensitive: false,
  );

  /// Every `sid` occurrence in [setCookieHeaders], in header order.
  static SidCookieScan scan(List<String>? setCookieHeaders) {
    final List<String> values = <String>[];
    int deletions = 0;
    if (setCookieHeaders == null) {
      return SidCookieScan._(values: values, deletions: 0);
    }
    for (final String header in setCookieHeaders) {
      for (final RegExpMatch match in _sidPair.allMatches(header)) {
        final String value = match.group(1)!;
        values.add(value);
        if (_isDeletion(value, header.substring(match.end))) {
          deletions++;
        }
      }
    }
    return SidCookieScan._(values: values, deletions: deletions);
  }

  /// The one `sid` value this response unambiguously sets, or `null`.
  ///
  /// `null` covers every reason not to adopt a session: no `sid` at all, a
  /// deletion, an empty value, or more than one `sid` occurrence.
  ///
  /// The value is **not** validated here; [SessionTokens] is the single place
  /// that refuses an unsafe value.
  static String? extractSid(List<String>? setCookieHeaders) =>
      scan(setCookieHeaders).singleLiveValue;

  /// Whether the server explicitly told this client to drop its `sid`.
  ///
  /// Any occurrence asking for a deletion counts, even alongside a live one:
  /// when the intent conflicts, erring towards dropping the credential is the
  /// safe direction.
  ///
  /// ## What counts as a deletion
  ///
  /// Exactly two signals are recognised, and only these two:
  ///
  /// * an **empty `sid` value** — `sid=; Path=/`; and
  /// * **`Max-Age` of zero or less** — `sid=abc123; Max-Age=0`.
  ///
  /// An `Expires` attribute is **not** independently parsed. A header that
  /// deletes only by sending a past `Expires`, with a non-empty value and no
  /// `Max-Age`, is read as a live cookie. That is a deliberate limit, not an
  /// oversight: honouring `Expires` means turning `Wed, 21 Oct 2015 07:28:00
  /// GMT` into a `DateTime` and comparing it to a clock, which would make this
  /// function impure and non-deterministic — and would drag `dart:io`'s
  /// `HttpDate` into a class that is otherwise testable without a clock.
  ///
  /// The limit is safe in practice because Frappe's `clear_cookies` sends the
  /// whole set at once — an empty value, a past `Expires` **and** a
  /// `Max-Age=0` added by Werkzeug — so one of the two recognised signals is
  /// always present. A server that deleted via `Expires` alone would be
  /// misread; this client would keep presenting a cookie the server had
  /// already stopped accepting, which the next `401`/`403` would reveal rather
  /// than silently allow.
  ///
  /// This proves only that the server no longer wants the cookie presented. It
  /// does **not** prove the session expired, nor that any business call was
  /// rejected.
  static bool isSidDeletion(List<String>? setCookieHeaders) =>
      scan(setCookieHeaders).deletionRequested;

  /// Whether [value] can be carried in a `Cookie` header without escaping it.
  ///
  /// Delegates to [SidValue.isPlausible], which owns the permitted set. The
  /// rule is a string rule, not an HTTP one, so it lives in `core/session`
  /// alongside the credential it protects — this parser imports it rather than
  /// the other way round, which keeps `core/session` free of any network
  /// dependency.
  ///
  /// This is a convenience entry point for the parser's own tests and for the
  /// interceptor; [SessionTokens] remains the single validation boundary that
  /// decides whether a credential may exist at all.
  static bool isPlausibleSid(String value) => SidValue.isPlausible(value);

  /// The two deletion signals, and nothing else: an empty value, or a
  /// `Max-Age` of zero or less. `Expires` is deliberately never parsed — see
  /// [isSidDeletion] for why, and for what that costs.
  static bool _isDeletion(String value, String remainder) {
    if (value.isEmpty) {
      return true;
    }
    final RegExpMatch? boundary = _nextPair.firstMatch(remainder);
    final String attributes = boundary == null
        ? remainder
        : remainder.substring(0, boundary.start);
    final RegExpMatch? maxAge = _maxAge.firstMatch(attributes);
    if (maxAge == null) {
      return false;
    }
    final int? seconds = int.tryParse(maxAge.group(1)!);
    return seconds != null && seconds <= 0;
  }
}

/// Every `sid` the server sent, and how many of those occurrences asked for a
/// deletion.
///
/// Values are kept verbatim so a caller can tell "one clean value" from "two
/// conflicting ones" without this class having to pick a winner. It never
/// prints a value.
final class SidCookieScan {
  SidCookieScan._({required List<String> values, required int deletions})
    : values = List<String>.unmodifiable(values),
      deletionOccurrences = deletions;

  /// Each `sid` value exactly as sent, in header order.
  final List<String> values;

  /// How many occurrences carried an empty value or `Max-Age` `<= 0`.
  final int deletionOccurrences;

  /// More than one `sid` was present; there is no basis to choose between them.
  bool get isAmbiguous => values.length > 1;

  /// At least one occurrence asked for the cookie to be dropped.
  bool get deletionRequested => deletionOccurrences > 0;

  /// The value to adopt, or `null` when adoption is not justified: exactly one
  /// occurrence, not a deletion, and not empty.
  ///
  /// A whitespace-only value is returned here rather than treated as empty, so
  /// that the single validation boundary — [SessionTokens] — is what rejects
  /// it.
  String? get singleLiveValue {
    if (values.length != 1 || deletionRequested) {
      return null;
    }
    final String value = values.single;
    return value.isEmpty ? null : value;
  }

  @override
  String toString() =>
      'SidCookieScan(occurrences: ${values.length}, '
      'deletionRequested: $deletionRequested)';
}
