import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../pos_context/application/pos_context_providers.dart';
import '../../pos_context/domain/pos_context.dart';
import '../../products/domain/product.dart';
import '../domain/cart.dart';
import '../domain/cart_line.dart';

/// Result of a cart mutation requested through [CartController].
///
/// Mutations fail without changing state, so the caller always has a specific
/// reason to act on rather than having to inspect the cart afterwards.
enum CartMutationOutcome {
  /// The cart was updated.
  applied,

  /// The cart holds no line for that product.
  productNotInCart,

  /// The requested quantity is not a positive integer.
  quantityInvalid,

  /// The product is already in the cart at a different captured price. The
  /// cart was left untouched; the difference must be shown to the cashier.
  priceConflict,

  /// The POS context cannot change while the cart holds lines.
  contextChangeRequiresEmptyCart,
}

/// Holds the in-progress sale.
///
/// Mutations are synchronous because the caller supplies an already-resolved
/// [Money] unit price. There is deliberately no asynchronous pricing lookup
/// inside a mutation: a cart that awaits the network mid-scan cannot serve a
/// busy register, and it would make every quantity tap a loading state.
final cartControllerProvider = NotifierProvider<CartController, Cart>(
  CartController.new,
);

/// Application-layer owner of the [Cart].
///
/// The controller is a thin translation layer: all invariant enforcement lives
/// in the domain, and domain exceptions are converted into
/// [CartMutationOutcome] values so presentation code never has to catch.
class CartController extends Notifier<Cart> {
  @override
  Cart build() => Cart.empty(context: ref.read(activePosContextProvider));

  /// Adds [product] to the cart at [unitPrice].
  ///
  /// [unitPrice] must already have been resolved by the catalogue layer for
  /// this cart's price list. Re-adding a product at the same price increments
  /// its quantity; a different price is reported as
  /// [CartMutationOutcome.priceConflict] and changes nothing.
  CartMutationOutcome addProduct({
    required Product product,
    required Money unitPrice,
  }) {
    return _guard(
      () => state = state.addProduct(product: product, unitPrice: unitPrice),
    );
  }

  /// Increases the quantity of an existing line by [by].
  CartMutationOutcome incrementQuantity(String productId, {int by = 1}) {
    return _guard(
      () => state = state.incrementQuantity(productId, by: by),
    );
  }

  /// Decreases the quantity of an existing line by [by], removing it at zero.
  CartMutationOutcome decrementQuantity(String productId, {int by = 1}) {
    return _guard(
      () => state = state.decrementQuantity(productId, by: by),
    );
  }

  /// Removes the line for [productId].
  CartMutationOutcome removeProduct(String productId) {
    return _guard(() => state = state.removeProduct(productId));
  }

  /// Empties the cart, keeping the same POS context.
  CartMutationOutcome clear() {
    state = state.clear();
    return CartMutationOutcome.applied;
  }

  /// Rebinds an **empty** cart to [newContext].
  ///
  /// Returns [CartMutationOutcome.contextChangeRequiresEmptyCart] and leaves
  /// the cart untouched when it still holds lines. Clearing first is an
  /// explicit operator decision: this method never empties a live sale
  /// implicitly, because discarding a scanned basket on a background context
  /// change would lose the cashier's work.
  CartMutationOutcome switchContext(PosContext newContext) {
    return _guard(() => state = state.withContext(newContext));
  }

  /// Throws [CartContextException] unless [other] is the cart's context.
  ///
  /// Checkout must call this so a cart assembled under one warehouse or price
  /// list cannot be submitted under another.
  void requireContext(PosContext other) => state.requireContext(other);

  CartMutationOutcome _guard(void Function() mutation) {
    try {
      mutation();
      return CartMutationOutcome.applied;
    } on CartLineNotFoundException {
      return CartMutationOutcome.productNotInCart;
    } on InvalidCartQuantityException {
      return CartMutationOutcome.quantityInvalid;
    } on CartPriceConflictException {
      return CartMutationOutcome.priceConflict;
    } on CartContextException {
      return CartMutationOutcome.contextChangeRequiresEmptyCart;
    }
  }
}
