import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/pos_context/application/pos_context_providers.dart';
import 'package:minos/features/pos_context/data/mock_pos_context_repository.dart';
import 'package:minos/features/pos_context/domain/pos_context.dart';
import 'package:minos/features/products/domain/product.dart';
import 'package:minos/features/sales/application/cart_controller.dart';
import 'package:minos/features/sales/domain/cart.dart';

const beer = Product(
  id: 'ITEM-BEER-001',
  sku: 'BEER-001',
  name: 'Beer 330ml',
  categoryId: 'CAT-BEER',
  isAlcoholic: true,
);

const water = Product(
  id: 'ITEM-SOFT-003',
  sku: 'SOFT-003',
  name: 'Mineral Water 600ml',
  categoryId: 'CAT-SOFT',
);

const beerPrice = Money.minor(28000);
const waterPrice = Money.minor(5000);

const PosContext jakartaSelatan = MockPosContextRepository.jakartaSelatan;
const PosContext jakartaPusat = MockPosContextRepository.jakartaPusat;

/// Builds a container whose terminal trades under [context].
///
/// `activePosContextProvider` deliberately has no default, so every test has
/// to state which branch it is selling from — the same requirement the real
/// bootstrap has.
({ProviderContainer container, CartController controller}) buildCart({
  PosContext context = jakartaSelatan,
}) {
  final container = ProviderContainer(
    overrides: [activePosContextProvider.overrideWithValue(context)],
  );
  addTearDown(container.dispose);
  return (
    container: container,
    controller: container.read(cartControllerProvider.notifier),
  );
}

void main() {
  group('initial state', () {
    test('builds an empty cart bound to the active context', () {
      final harness = buildCart(context: jakartaPusat);
      final cart = harness.container.read(cartControllerProvider);

      expect(cart.isEmpty, isTrue);
      expect(cart.context, jakartaPusat);
      expect(cart.subtotal, Money.zero);
    });

    test('the controller refuses to build without an explicit context', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Riverpod 3 wraps an error thrown inside a provider's build in a
      // ProviderException, keeping the original as the cause. Asserting on the
      // wrapper keeps this test honest about what callers actually see.
      expect(
        () => container.read(cartControllerProvider),
        throwsA(
          isA<ProviderException>().having(
            (error) => error.toString(),
            'message',
            contains('activePosContextProvider has no default'),
          ),
        ),
      );
    });
  });

  group('addProduct', () {
    test('applies synchronously using the supplied price', () {
      final harness = buildCart();

      final outcome = harness.controller.addProduct(
        product: beer,
        unitPrice: beerPrice,
      );

      expect(outcome, CartMutationOutcome.applied);

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.lineFor(beer.id)?.quantity, 1);
      expect(cart.lineFor(beer.id)?.unitPrice, beerPrice);
      expect(cart.subtotal, beerPrice);
    });

    test('adding an existing product at the same price increments', () {
      final harness = buildCart();

      harness.controller.addProduct(product: beer, unitPrice: beerPrice);
      final outcome = harness.controller.addProduct(
        product: beer,
        unitPrice: beerPrice,
      );

      expect(outcome, CartMutationOutcome.applied);
      expect(
        harness.container.read(cartControllerProvider).lineFor(beer.id)?.quantity,
        2,
      );
    });

    test('a different price is reported and the captured price survives', () {
      final harness = buildCart();

      harness.controller.addProduct(product: beer, unitPrice: beerPrice);
      final outcome = harness.controller.addProduct(
        product: beer,
        unitPrice: const Money.minor(30000),
      );

      expect(outcome, CartMutationOutcome.priceConflict);

      final cart = harness.container.read(cartControllerProvider);
      expect(
        cart.lineFor(beer.id)?.unitPrice,
        beerPrice,
        reason: 'a newer price must never overwrite a captured one',
      );
      expect(cart.lineFor(beer.id)?.quantity, 1);
      expect(cart.subtotal, beerPrice);
    });
  });

  group('invalid operations are reported, not thrown', () {
    test('incrementing a product that is not in the cart', () {
      final harness = buildCart();

      expect(
        harness.controller.incrementQuantity(beer.id),
        CartMutationOutcome.productNotInCart,
      );
      expect(harness.container.read(cartControllerProvider).isEmpty, isTrue);
    });

    test('decrementing a product that is not in the cart', () {
      final harness = buildCart();

      expect(
        harness.controller.decrementQuantity(beer.id),
        CartMutationOutcome.productNotInCart,
      );
    });

    test('removing a product that is not in the cart', () {
      final harness = buildCart();

      expect(
        harness.controller.removeProduct(beer.id),
        CartMutationOutcome.productNotInCart,
      );
    });

    test('a non-positive increment step', () {
      final harness = buildCart();
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      expect(
        harness.controller.incrementQuantity(beer.id, by: 0),
        CartMutationOutcome.quantityInvalid,
      );
      expect(
        harness.controller.incrementQuantity(beer.id, by: -1),
        CartMutationOutcome.quantityInvalid,
      );
      expect(
        harness.container.read(cartControllerProvider).lineFor(beer.id)?.quantity,
        1,
        reason: 'a rejected mutation must not change state',
      );
    });

    test('a non-positive decrement step', () {
      final harness = buildCart();
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      expect(
        harness.controller.decrementQuantity(beer.id, by: 0),
        CartMutationOutcome.quantityInvalid,
      );
    });
  });

  group('quantity changes and removal', () {
    test('decrementing to zero removes the line', () {
      final harness = buildCart();
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      harness.controller.decrementQuantity(beer.id);

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.isEmpty, isTrue);
      expect(cart.lineFor(beer.id), isNull);
    });

    test('removal drops only the targeted line', () {
      final harness = buildCart();
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);
      harness.controller.addProduct(product: water, unitPrice: waterPrice);

      expect(
        harness.controller.removeProduct(beer.id),
        CartMutationOutcome.applied,
      );

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.lineFor(beer.id), isNull);
      expect(cart.subtotal, waterPrice);
    });

    test('clear empties the cart and keeps the context', () {
      final harness = buildCart(context: jakartaPusat);
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      expect(harness.controller.clear(), CartMutationOutcome.applied);

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.isEmpty, isTrue);
      expect(cart.context, jakartaPusat);
    });
  });

  group('context switching', () {
    test('refuses while the cart holds lines and keeps the old context', () {
      final harness = buildCart(context: jakartaSelatan);
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      final outcome = harness.controller.switchContext(jakartaPusat);

      expect(outcome, CartMutationOutcome.contextChangeRequiresEmptyCart);

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.context, jakartaSelatan);
      expect(cart.isNotEmpty, isTrue, reason: 'the sale must not be discarded');
      expect(cart.subtotal, beerPrice);
    });

    test('succeeds after the cart is cleared', () {
      final harness = buildCart(context: jakartaSelatan);
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      harness.controller.clear();
      final outcome = harness.controller.switchContext(jakartaPusat);

      expect(outcome, CartMutationOutcome.applied);

      final cart = harness.container.read(cartControllerProvider);
      expect(cart.context, jakartaPusat);
      expect(cart.isEmpty, isTrue);
    });

    test('requireContext accepts the cart context', () {
      final harness = buildCart(context: jakartaSelatan);

      expect(() => harness.controller.requireContext(jakartaSelatan),
          returnsNormally);
    });

    test('requireContext rejects a foreign context', () {
      final harness = buildCart(context: jakartaSelatan);
      harness.controller.addProduct(product: beer, unitPrice: beerPrice);

      expect(
        () => harness.controller.requireContext(jakartaPusat),
        throwsA(isA<CartContextException>()),
      );
    });
  });
}
