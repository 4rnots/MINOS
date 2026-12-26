import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/pos_context/data/mock_pos_context_repository.dart';
import 'package:minos/features/products/domain/product.dart';
import 'package:minos/features/sales/domain/cart.dart';
import 'package:minos/features/sales/domain/checkout_validation.dart';

const beer = Product(
  id: 'ITEM-BEER-001',
  sku: 'BEER-001',
  name: 'Beer 330ml',
  categoryId: 'CAT-BEER',
  isAlcoholic: true,
);

const wine = Product(
  id: 'ITEM-WINE-002',
  sku: 'WINE-002',
  name: 'Wine 750ml',
  categoryId: 'CAT-WINE',
  isAlcoholic: true,
);

const beerPrice = Money.minor(28000);
const winePrice = Money.minor(310000);

Cart cartWithLines() => Cart.empty(
      context: MockPosContextRepository.jakartaSelatan,
    )
        .addProduct(product: beer, unitPrice: beerPrice)
        .addProduct(product: wine, unitPrice: winePrice);

void main() {
  group('prices unchanged', () {
    test('reports no review needed when every price still matches', () {
      final cart = cartWithLines();

      final result = CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {beer.id: beerPrice, wine.id: winePrice},
      );

      expect(result, isA<PricesUnchanged>());
      expect(result.requiresCashierReview, isFalse);
    });
  });

  group('prices changed', () {
    test('detects a higher published price', () {
      final cart = cartWithLines();

      final result = CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {beer.id: const Money.minor(30000), wine.id: winePrice},
      );

      expect(result, isA<PriceChangesDetected>());
      expect(result.requiresCashierReview, isTrue);

      final changes = (result as PriceChangesDetected).changes;
      expect(changes, hasLength(1));
      expect(changes.single.productId, beer.id);
      expect(changes.single.capturedUnitPrice, beerPrice);
      expect(changes.single.currentUnitPrice, const Money.minor(30000));
      expect(changes.single.unitPriceDifference, const Money.minor(2000));
      expect(changes.single.quantity, 1);
    });

    test('detects a lower published price without applying it', () {
      final cart = cartWithLines();

      final result = CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {beer.id: const Money.minor(25000), wine.id: winePrice},
      );

      expect(result, isA<PriceChangesDetected>());
      final change = (result as PriceChangesDetected).changes.single;
      expect(change.unitPriceDifference, const Money.minor(-3000));
    });

    test('revalidation never mutates the cart', () {
      final cart = cartWithLines();
      final before = cart;

      CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {beer.id: const Money.minor(30000), wine.id: winePrice},
      );

      expect(cart, equals(before));
      expect(
        cart.lineFor(beer.id)?.unitPrice,
        beerPrice,
        reason: 'a newer price must never silently replace a captured one',
      );
      expect(cart.subtotal, beerPrice + winePrice);
    });

    test('reports every differing line', () {
      final cart = cartWithLines();

      final result = CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {
          beer.id: const Money.minor(30000),
          wine.id: const Money.minor(320000),
        },
      );

      final changes = (result as PriceChangesDetected).changes;
      expect(changes.map((change) => change.productId), [beer.id, wine.id]);
    });
  });

  group('withdrawn products', () {
    test('a product missing from the price list is reported as withdrawn', () {
      final cart = cartWithLines();

      final result = CheckoutPriceValidation.compare(
        cart: cart,
        currentPrices: {beer.id: beerPrice},
      );

      final change = (result as PriceChangesDetected).changes.single;
      expect(change.productId, wine.id);
      expect(change.isWithdrawn, isTrue);
      expect(change.currentUnitPrice, isNull);
      expect(change.unitPriceDifference, isNull);
      expect(result.requiresCashierReview, isTrue);
    });
  });

  group('unavailable revalidation', () {
    test('an unverified price always requires review', () {
      const result = PriceRevalidationUnavailable('ERPNext sandbox unreachable');

      expect(result.requiresCashierReview, isTrue);
      expect(result.reason, contains('sandbox'));
    });
  });
}
