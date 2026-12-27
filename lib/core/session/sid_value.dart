/// Whether a `sid` value can be carried in an HTTP cookie, decided without any
/// knowledge of HTTP framing.
///
/// This is a pure string rule on purpose, and it lives in `core/session` rather
/// than in `core/network/auth`: [SessionTokens] must be constructible from a
/// value object that does not reach into the network layer, and the cookie
/// *parser* is free to depend on this file instead of the other way round.
///
/// ## The permitted set
///
/// RFC 6265's `cookie-octet`: printable US-ASCII `0x21`–`0x7E`, minus the four
/// characters that would end or split a `Cookie` header — `"`, `,`, `;` and
/// `\`.
///
/// Everything else is refused: space, tab, `CR`/`LF`, `DEL`, the octal and
/// hex escapes, **and every non-ASCII character**. A cookie is an ASCII byte
/// string on the wire, so a value that reached Dart as `é` or `セッション` could
/// only be re-sent after an encoding this client has never agreed with — and a
/// lone surrogate is not encodable at all. Refusing is the only answer this
/// client can defend.
///
/// A Frappe `sid` is a short hash; anything far longer is not one, and the bound
/// keeps a hostile header from being echoed into a request.
abstract final class SidValue {
  /// A Frappe `sid` is a 32-char session hash. The bound is generous enough for
  /// other deployments but small enough to refuse an echo of a whole header.
  static const int maxLength = 256;

  /// Characters that would terminate or split the `Cookie` header if a value
  /// carrying them were interpolated into it.
  static const Set<int> _forbiddenCodeUnits = <int>{
    0x22, // "
    0x2C, // ,
    0x3B, // ;
    0x5C, // \
  };

  /// Whether [value] is a plausible `sid`.
  static bool isPlausible(String value) {
    if (value.isEmpty || value.length > maxLength) {
      return false;
    }
    for (final int unit in value.codeUnits) {
      if (unit < 0x21 || unit > 0x7E) {
        return false;
      }
      if (_forbiddenCodeUnits.contains(unit)) {
        return false;
      }
    }
    return true;
  }
}
