import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';

void main() {
  group('Money construction', () {
    test('zero is equal to Money.minor(0)', () {
      expect(Money.zero, const Money.minor(0));
      expect(Money.zero.isZero, isTrue);
    });

    test('major units scale to minor units', () {
      // IDR has one minor unit per rupiah, so major and minor coincide.
      expect(const Money.major(15000), const Money.minor(15000));
    });

    test('stores the exact integer amount', () {
      expect(const Money.minor(285000).minorUnits, 285000);
    });

    test('is immutable and const-constructible', () {
      const a = Money.minor(1000);
      const b = Money.minor(1000);
      expect(identical(a, b), isTrue);
    });
  });

  group('Money arithmetic', () {
    test('addition sums minor units', () {
      expect(
        const Money.minor(15000) + const Money.minor(5000),
        const Money.minor(20000),
      );
    });

    test('subtraction yields the difference', () {
      expect(
        const Money.minor(20000) - const Money.minor(5000),
        const Money.minor(15000),
      );
    });

    test('subtraction can produce a negative amount', () {
      final result = const Money.minor(5000) - const Money.minor(20000);
      expect(result.isNegative, isTrue);
      expect(result, const Money.minor(-15000));
    });

    test('multiplication by quantity', () {
      expect(
        const Money.minor(28000).multiplyBy(3),
        const Money.minor(84000),
      );
    });

    test('multiplication by zero yields zero', () {
      expect(const Money.minor(28000).multiplyBy(0), Money.zero);
    });

    test('unary negation flips sign', () {
      expect(-const Money.minor(15000), const Money.minor(-15000));
    });

    test('sum folds an empty iterable to zero', () {
      expect(Money.sum(<Money>[]), Money.zero);
    });

    test('sum totals a list of amounts', () {
      final total = Money.sum(const [
        Money.minor(28000),
        Money.minor(38000),
        Money.minor(9500),
      ]);
      expect(total, const Money.minor(75500));
    });

    test('no floating point drift across repeated addition', () {
      // 0.1 + 0.2 style drift is impossible by construction; this asserts
      // the contract that repeatedly adding a fractional-looking amount
      // stays exact.
      var total = Money.zero;
      for (var i = 0; i < 10; i++) {
        total = total + const Money.minor(333);
      }
      expect(total, const Money.minor(3330));
      expect(total.minorUnits, 3330);
    });
  });

  group('Money comparison', () {
    test('equality compares amounts', () {
      expect(const Money.minor(1000), const Money.minor(1000));
      expect(const Money.minor(1000), isNot(const Money.minor(1001)));
    });

    test('hashCode agrees with equality', () {
      expect(
        const Money.minor(1000).hashCode,
        const Money.minor(1000).hashCode,
      );
    });

    test('ordering operators', () {
      const small = Money.minor(1000);
      const large = Money.minor(2000);
      expect(small < large, isTrue);
      expect(large > small, isTrue);
      expect(small <= small, isTrue);
      expect(small >= small, isTrue);
    });

    test('compareTo sorts ascending', () {
      final amounts = [
        const Money.minor(3000),
        const Money.minor(1000),
        const Money.minor(2000),
      ]..sort();
      expect(amounts, const [
        Money.minor(1000),
        Money.minor(2000),
        Money.minor(3000),
      ]);
    });

    test('max and min pick the correct amount', () {
      expect(Money.max(const Money.minor(1000), const Money.minor(2000)),
          const Money.minor(2000));
      expect(Money.min( const Money.minor(1000), const Money.minor(2000)),
          const Money.minor(1000));
    });
  });

  group('Money sign helpers', () {
    test('isPositive and isNegative', () {
      expect(const Money.minor(1).isPositive, isTrue);
      expect(const Money.minor(-1).isNegative, isTrue);
      expect(Money.zero.isPositive, isFalse);
      expect(Money.zero.isNegative, isFalse);
    });

    test('withSign applies the requested sign', () {
      expect(const Money.minor(5000).withSign(negative: true),
          const Money.minor(-5000));
      expect(const Money.minor(-5000).withSign(negative: false),
          const Money.minor(5000));
    });
  });

  group('Money formatting', () {
    test('formats plain amounts with the rupiah symbol', () {
      expect(const Money.minor(0).format(), 'Rp 0');
      expect(const Money.minor(500).format(), 'Rp 500');
      expect(const Money.minor(15000).format(), 'Rp 15.000');
      expect(const Money.minor(875000).format(), 'Rp 875.000');
    });

    test('groups thousands at every boundary', () {
      expect(const Money.minor(999).format(), 'Rp 999');
      expect(const Money.minor(1000).format(), 'Rp 1.000');
      expect(const Money.minor(1000000).format(), 'Rp 1.000.000');
      expect(const Money.minor(1234567).format(), 'Rp 1.234.567');
    });

    test('formats negatives with a leading sign', () {
      expect(const Money.minor(-15000).format(), '-Rp 15.000');
    });

    test('can omit the symbol', () {
      expect(const Money.minor(15000).format(withSymbol: false), '15.000');
    });

    test('supports an alternative symbol', () {
      expect(const Money.minor(15000).format(symbol: '\$'), '\$ 15.000');
    });

    test('toString includes the formatted amount', () {
      expect(const Money.minor(15000).toString(), 'Money(Rp 15.000)');
    });
  });
}
