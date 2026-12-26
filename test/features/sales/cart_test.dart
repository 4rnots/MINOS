import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/pos_context/data/mock_pos_context_repository.dart';
import 'package:minos/features/pos_context/domain/pos_context.dart';
import 'package:minos/features/products/domain/product.dart';
import 'package:minos/features/sales/domain/cart.dart';
import 'package:minos/features/sales/domain/cart_line.dart';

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

const water = Product(
  id: 'ITEM-SOFT-003',
  sku: 'SOFT-003',
  name: 'Mineral Water 600ml',
  categoryId: 'CAT-SOFT',
);

const beerPrice = Money.minor(28000);
const winePrice = Money.minor(310000);
const waterPrice = Money.minor(5000);

const PosContext jakartaSelatan = MockPosContextRepository.jakartaSelatan;
const PosContext jakartaPusat = MockPosContextRepository.jakartaPusat;

Cart emptyCart({PosContext context = jakartaSelatan}) =>
    Cart.empty(context: context);

void main() {
  group('empty cart', () {
    test('has no lines, no items and a zero subtotal', () {
      final cart = emptyCart();

      expect(cart.isEmpty, isTrue);
      expect(cart.isNotEmpty, isFalse);
      expect(cart.lines, isEmpty);
      expect(cart.itemCount, 0);
      expect(cart.subtotal, Money.zero);
      expect(cart.total, Money.zero);
    });

    test('retains the POS context it was opened in', () {
      final cart = emptyCart(context: jakartaPusat);

      expect(cart.context, jakartaPusat);
      expect(cart.context.warehouseId, 'WH-JKT-02');
      expect(cart.context.priceListId, 'PL-BRANCH-B');
    });
  });

  group('addProduct', () {
    test('adds a new product with quantity 1 and the captured price', () {
      final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      expect(cart.lines, hasLength(1));
      expect(cart.lineFor(beer.id)?.quantity, 1);
      expect(cart.lineFor(beer.id)?.unitPrice, beerPrice);
      expect(cart.subtotal, beerPrice);
    });

    test('returns a new cart and leaves the receiver untouched', () {
      final original = emptyCart();
      final updated = original.addProduct(product: beer, unitPrice: beerPrice);

      expect(original.isEmpty, isTrue);
      expect(updated.isNotEmpty, isTrue);
      expect(identical(original, updated), isFalse);
    });

    test('adding an existing product at the same price increments quantity', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: beer, unitPrice: beerPrice);

      expect(cart.lines, hasLength(1), reason: 'no duplicate lines');
      expect(cart.lineFor(beer.id)?.quantity, 3);
      expect(cart.itemCount, 3);
      expect(cart.subtotal, beerPrice.multiplyBy(3));
    });

    test('re-adding keeps the original line order', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: water, unitPrice: waterPrice)
          .addProduct(product: beer, unitPrice: beerPrice);

      expect(cart.lines.map((line) => line.productId), [beer.id, water.id]);
    });

    test(
      'adding an existing product at a different price is refused and changes '
      'nothing',
      () {
        final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

        expect(
          () => cart.addProduct(product: beer, unitPrice: const Money.minor(30000)),
          throwsA(isA<CartPriceConflictException>()),
        );

        expect(
          cart.lineFor(beer.id)?.unitPrice,
          beerPrice,
          reason: 'the captured price must not be overwritten',
        );
        expect(cart.lineFor(beer.id)?.quantity, 1);
      },
    );

    test('the conflict reports both the captured and offered price', () {
      final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      try {
        cart.addProduct(product: beer, unitPrice: const Money.minor(30000));
        fail('expected CartPriceConflictException');
      } on CartPriceConflictException catch (error) {
        expect(error.productId, beer.id);
        expect(error.capturedUnitPrice, beerPrice);
        expect(error.offeredUnitPrice, const Money.minor(30000));
      }
    });
  });

  group('quantity changes', () {
    test('incrementQuantity raises the quantity', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .incrementQuantity(beer.id, by: 4);

      expect(cart.lineFor(beer.id)?.quantity, 5);
      expect(cart.lineFor(beer.id)?.unitPrice, beerPrice);
    });

    test('incrementQuantity defaults to one', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .incrementQuantity(beer.id);

      expect(cart.lineFor(beer.id)?.quantity, 2);
    });

    test('incrementQuantity on a missing product throws', () {
      expect(
        () => emptyCart().incrementQuantity(beer.id),
        throwsA(isA<CartLineNotFoundException>()),
      );
    });

    test('incrementQuantity rejects a non-positive step', () {
      final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => cart.incrementQuantity(beer.id, by: 0),
        throwsA(isA<InvalidCartQuantityException>()),
      );
      expect(
        () => cart.incrementQuantity(beer.id, by: -3),
        throwsA(isA<InvalidCartQuantityException>()),
      );
    });

    test('decrementQuantity lowers the quantity', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .incrementQuantity(beer.id, by: 4)
          .decrementQuantity(beer.id, by: 2);

      expect(cart.lineFor(beer.id)?.quantity, 3);
    });

    test('decrementQuantity to zero removes the line entirely', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .decrementQuantity(beer.id);

      expect(cart.isEmpty, isTrue);
      expect(cart.lineFor(beer.id), isNull);
      expect(cart.subtotal, Money.zero);
    });

    test('decrementing past zero removes the line without going negative', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .incrementQuantity(beer.id, by: 1)
          .decrementQuantity(beer.id, by: 5);

      expect(cart.isEmpty, isTrue);
      expect(cart.lines.where((line) => line.quantity <= 0), isEmpty);
    });

    test('decrementQuantity on a missing product throws', () {
      expect(
        () => emptyCart().decrementQuantity(beer.id),
        throwsA(isA<CartLineNotFoundException>()),
      );
    });

    test('decrementQuantity rejects a non-positive step', () {
      final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => cart.decrementQuantity(beer.id, by: 0),
        throwsA(isA<InvalidCartQuantityException>()),
      );
    });

    test('removing one line leaves the others intact', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: wine, unitPrice: winePrice)
          .decrementQuantity(beer.id);

      expect(cart.lines, hasLength(1));
      expect(cart.lineFor(wine.id)?.quantity, 1);
      expect(cart.subtotal, winePrice);
    });
  });

  group('removal and clearing', () {
    test('removeProduct drops the line', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: water, unitPrice: waterPrice)
          .removeProduct(beer.id);

      expect(cart.lineFor(beer.id), isNull);
      expect(cart.lines, hasLength(1));
      expect(cart.subtotal, waterPrice);
    });

    test('removeProduct on a missing product throws rather than no-oping', () {
      expect(
        () => emptyCart().removeProduct(beer.id),
        throwsA(isA<CartLineNotFoundException>()),
      );
    });

    test('clear empties the cart and keeps the POS context', () {
      final cart = emptyCart(context: jakartaPusat)
          .addProduct(product: beer, unitPrice: beerPrice)
          .clear();

      expect(cart.isEmpty, isTrue);
      expect(cart.context, jakartaPusat);
      expect(cart.subtotal, Money.zero);
    });
  });

  group('subtotal arithmetic', () {
    test('sums line totals with integer Money arithmetic', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .incrementQuantity(beer.id, by: 2)
          .addProduct(product: wine, unitPrice: winePrice)
          .addProduct(product: water, unitPrice: waterPrice)
          .incrementQuantity(water.id, by: 3);

      // 3 x 28,000 + 1 x 310,000 + 4 x 5,000 = 84,000 + 310,000 + 20,000
      expect(cart.subtotal, const Money.minor(414000));
      expect(cart.itemCount, 8);
    });

    test('total currently equals subtotal because no discount or tax exists', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: wine, unitPrice: winePrice);

      expect(cart.total, cart.subtotal);
      expect(cart.total, const Money.minor(338000));
    });

    test('subtotal is exact over many small quantities', () {
      var cart = emptyCart();
      for (var i = 0; i < 37; i++) {
        cart = cart.addProduct(product: water, unitPrice: waterPrice);
      }

      expect(cart.lineFor(water.id)?.quantity, 37);
      expect(cart.subtotal, const Money.minor(185000));
    });
  });

  group('price capture', () {
    test('a later price-list refresh does not alter an existing line', () {
      var cataloguePrice = beerPrice;

      final inProgress = emptyCart()
          .addProduct(product: beer, unitPrice: cataloguePrice);

      // The price list is refreshed while the sale is open.
      cataloguePrice = const Money.minor(30000);

      expect(
        inProgress.lineFor(beer.id)?.unitPrice,
        beerPrice,
        reason: 'the captured price is a snapshot, not a live lookup',
      );

      // A sale started after the refresh uses the new price.
      final nextSale = emptyCart()
          .addProduct(product: beer, unitPrice: cataloguePrice);

      expect(nextSale.lineFor(beer.id)?.unitPrice, const Money.minor(30000));
    });

    test('every line keeps its own captured price', () {
      final cart = emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: wine, unitPrice: winePrice);

      expect(cart.lineFor(beer.id)?.unitPrice, beerPrice);
      expect(cart.lineFor(wine.id)?.unitPrice, winePrice);
      expect(cart.subtotal, beerPrice + winePrice);
    });
  });

  group('POS context binding', () {
    test('a non-empty cart refuses to change context', () {
      final cart = emptyCart(context: jakartaSelatan)
          .addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => cart.withContext(jakartaPusat),
        throwsA(isA<CartContextException>()),
      );
    });

    test('an emptied cart accepts a new context', () {
      final cart = emptyCart(context: jakartaSelatan)
          .addProduct(product: beer, unitPrice: beerPrice)
          .clear()
          .withContext(jakartaPusat);

      expect(cart.isEmpty, isTrue);
      expect(cart.context, jakartaPusat);
      expect(cart.context.warehouseId, 'WH-JKT-02');
    });

    test('canChangeContext reflects emptiness', () {
      final filled = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      expect(emptyCart().canChangeContext, isTrue);
      expect(filled.canChangeContext, isFalse);
    });

    test('requireContext accepts the matching context', () {
      final cart = emptyCart(context: jakartaSelatan)
          .addProduct(product: beer, unitPrice: beerPrice);

      expect(() => cart.requireContext(jakartaSelatan), returnsNormally);
    });

    test('a cart cannot be reused under another branch', () {
      final cart = emptyCart(context: jakartaSelatan)
          .addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => cart.requireContext(jakartaPusat),
        throwsA(
          isA<CartContextException>().having(
            (error) => error.explanation,
            'explanation',
            allOf(contains('POS-JKT-01'), contains('POS-JKT-02')),
          ),
        ),
      );
    });

    test('contexts sharing a company but differing in profile are not equal', () {
      expect(jakartaSelatan.companyId, jakartaPusat.companyId);
      expect(jakartaSelatan, isNot(equals(jakartaPusat)));
      expect(jakartaSelatan.warehouseId, isNot(jakartaPusat.warehouseId));
      expect(jakartaSelatan.priceListId, isNot(jakartaPusat.priceListId));
    });
  });

  group('cart integrity', () {
    test('lines cannot be mutated through the exposed list', () {
      final cart = emptyCart().addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => cart.lines.add(
          CartLine(product: water, quantity: 1, unitPrice: waterPrice),
        ),
        throwsUnsupportedError,
      );
    });

    test('two lines for the same product cannot be constructed', () {
      final line = CartLine(product: beer, quantity: 1, unitPrice: beerPrice);

      expect(
        () => Cart(context: jakartaSelatan, lines: [line, line]),
        throwsArgumentError,
      );
    });

    test('carts with equal content are equal', () {
      Cart build() => emptyCart()
          .addProduct(product: beer, unitPrice: beerPrice)
          .addProduct(product: wine, unitPrice: winePrice);

      expect(build(), equals(build()));
      expect(build().hashCode, equals(build().hashCode));
    });

    test('carts under different contexts are not equal', () {
      final a = emptyCart(context: jakartaSelatan);
      final b = emptyCart(context: jakartaPusat);

      expect(a, isNot(equals(b)));
    });
  });
}
