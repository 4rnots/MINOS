import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/products/domain/product.dart';
import 'package:minos/features/sales/domain/cart_line.dart';

const product = Product(
  id: 'ITEM-BEER-001',
  sku: 'BEER-001',
  name: 'Beer 330ml',
  categoryId: 'CAT-BEER',
);

void main() {
  group('CartLine construction', () {
    test('stores product, quantity and captured unit price', () {
      final line = CartLine(
        product: product,
        quantity: 3,
        unitPrice: const Money.minor(28000),
      );

      expect(line.product, product);
      expect(line.productId, 'ITEM-BEER-001');
      expect(line.quantity, 3);
      expect(line.unitPrice, const Money.minor(28000));
    });

    test('rejects a zero quantity', () {
      expect(
        () => CartLine(
          product: product,
          quantity: 0,
          unitPrice: const Money.minor(28000),
        ),
        throwsA(isA<InvalidCartQuantityException>()),
      );
    });

    test('rejects a negative quantity', () {
      expect(
        () => CartLine(
          product: product,
          quantity: -2,
          unitPrice: const Money.minor(28000),
        ),
        throwsA(isA<InvalidCartQuantityException>()),
      );
    });

    test('rejects a negative unit price as a programming error', () {
      expect(
        () => CartLine(
          product: product,
          quantity: 1,
          unitPrice: const Money.minor(-100),
        ),
        throwsArgumentError,
      );
    });

    test('allows a zero unit price', () {
      final line = CartLine(
        product: product,
        quantity: 1,
        unitPrice: Money.zero,
      );

      expect(line.total, Money.zero);
    });
  });

  group('CartLine arithmetic', () {
    test('total is unit price times quantity in integer arithmetic', () {
      final line = CartLine(
        product: product,
        quantity: 7,
        unitPrice: const Money.minor(28500),
      );

      expect(line.total, const Money.minor(199500));
    });

    test('total of quantity 1 equals the unit price', () {
      final line = CartLine(
        product: product,
        quantity: 1,
        unitPrice: const Money.minor(875000),
      );

      expect(line.total, const Money.minor(875000));
    });
  });

  group('CartLine immutability', () {
    test('copyWith replaces the quantity and keeps the captured price', () {
      final line = CartLine(
        product: product,
        quantity: 2,
        unitPrice: const Money.minor(28000),
      );

      final updated = line.copyWith(quantity: 5);

      expect(updated.quantity, 5);
      expect(updated.unitPrice, const Money.minor(28000));
      expect(line.quantity, 2, reason: 'the original must be untouched');
    });

    test('copyWith can express a deliberate re-pricing', () {
      final line = CartLine(
        product: product,
        quantity: 1,
        unitPrice: const Money.minor(28000),
      );

      final repriced = line.copyWith(unitPrice: const Money.minor(30000));

      expect(repriced.unitPrice, const Money.minor(30000));
      expect(line.unitPrice, const Money.minor(28000));
    });

    test('validates the quantity passed through copyWith', () {
      final line = CartLine(
        product: product,
        quantity: 1,
        unitPrice: const Money.minor(28000),
      );

      expect(
        () => line.copyWith(quantity: 0),
        throwsA(isA<InvalidCartQuantityException>()),
      );
    });
  });

  group('CartLine equality', () {
    test('lines with the same fields are equal and share a hash', () {
      final a = CartLine(
        product: product,
        quantity: 2,
        unitPrice: const Money.minor(28000),
      );
      final b = CartLine(
        product: product,
        quantity: 2,
        unitPrice: const Money.minor(28000),
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('a different captured price makes lines unequal', () {
      final a = CartLine(
        product: product,
        quantity: 1,
        unitPrice: const Money.minor(28000),
      );
      final b = CartLine(
        product: product,
        quantity: 1,
        unitPrice: const Money.minor(30000),
      );

      expect(a, isNot(equals(b)));
    });
  });
}
