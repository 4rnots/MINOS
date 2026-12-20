/// Immutable monetary value for IDR amounts.
///
/// Amounts are stored as integer minor units. IDR has no sub-unit in
/// practical retail use, but keeping integer minor units means the same
/// type can represent currencies with cents later without a rewrite, and
/// guarantees that no arithmetic ever passes through a `double`.
///
/// This type is intentionally dependency-free: it does not import Flutter
/// or `intl`. Formatting is kept minimal and locale-agnostic so the value
/// layer stays reusable from background isolates and server-side code.
///
/// Important: `Money` is a *value*, not a pricing policy. Determining what
/// something costs is the responsibility of a pricing service. `Money` only
/// knows how to add, subtract, scale, and compare amounts it is given.
class Money implements Comparable<Money> {
  /// Number of minor units in one major unit (1 IDR = 1 minor unit).
  static const int minorUnitsPerMajorUnit = 1;

  /// Canonical zero amount, equivalent to IDR 0.
  static const Money zero = Money._(0);

  /// Creates a [Money] from an exact number of minor units.
  const Money._(this.minorUnits);

  /// Creates a [Money] from whole minor units.
  ///
  /// For IDR, one minor unit equals one rupiah, so `Money.minor(15000)` is
  /// Rp 15.000.
  const Money.minor(int minorUnits) : this._(minorUnits);

  /// Creates a [Money] from whole major units (rupiah for IDR).
  const Money.major(int majorUnits)
      : this._(majorUnits * minorUnitsPerMajorUnit);

  /// The underlying amount, in minor units.
  ///
  /// Always an integer. There is no public way to construct a `Money` from a
  /// `double`, which is deliberate: floating-point currency is a defect we
  /// are removing from the design rather than tolerating.
  final int minorUnits;

  bool get isZero => minorUnits == 0;

  bool get isNegative => minorUnits < 0;

  bool get isPositive => minorUnits > 0;

  /// Returns the sum of this amount and [other].
  Money operator +(Money other) => Money._(minorUnits + other.minorUnits);

  /// Returns the difference between this amount and [other].
  Money operator -(Money other) => Money._(minorUnits - other.minorUnits);

  /// Returns this amount scaled by an integer [quantity].
  ///
  /// Multiplication is restricted to integers because an order line is a
  /// whole number of units. Fractional scaling (discounts, tax rates) will
  /// be introduced deliberately when those concepts land, with an explicit
  /// rounding policy, rather than being smuggled in here.
  Money multiplyBy(int quantity) => Money._(minorUnits * quantity);

  /// Returns the negation of this amount.
  Money operator -() => Money._(-minorUnits);

  /// Returns a copy of this amount with the sign flipped if [negative] is
  /// true, preserving its magnitude otherwise. Useful for credit lines.
  Money withSign({required bool negative}) =>
      negative ? -this : Money._(minorUnits.abs());

  /// Largest of [a] and [b].
  static Money max(Money a, Money b) => a >= b ? a : b;

  /// Smallest of [a] and [b].
  static Money min(Money a, Money b) => a <= b ? a : b;

  /// Sums [amounts], returning [zero] for an empty iterable.
  static Money sum(Iterable<Money> amounts) =>
      amounts.fold(zero, (total, amount) => total + amount);

  /// Formats the amount for display, e.g. `Rp 15.000`.
  ///
  /// Thousands separators are inserted with a period, matching common
  /// Indonesian convention. Display formatting belongs to presentation and
  /// will eventually be driven by locale configuration; this simple form
  /// exists so tests and logs can render amounts readably today.
  String format({String symbol = 'Rp', bool withSymbol = true}) {
    final digits = minorUnits.abs().toString();
    final buffer = StringBuffer();

    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      buffer.write(digits[i]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write('.');
      }
    }

    final sign = minorUnits < 0 ? '-' : '';
    return withSymbol ? '$sign$symbol $buffer' : '$sign$buffer';
  }

  @override
  int compareTo(Money other) => minorUnits.compareTo(other.minorUnits);

  bool operator <(Money other) => minorUnits < other.minorUnits;

  bool operator <=(Money other) => minorUnits <= other.minorUnits;

  bool operator >(Money other) => minorUnits > other.minorUnits;

  bool operator >=(Money other) => minorUnits >= other.minorUnits;

  @override
  bool operator ==(Object other) =>
      other is Money && other.minorUnits == minorUnits;

  @override
  int get hashCode => minorUnits.hashCode;

  @override
  String toString() => 'Money(${format()})';
}
