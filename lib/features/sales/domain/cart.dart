import '../../../core/money.dart';
import '../../pos_context/domain/pos_context.dart';
import '../../products/domain/product.dart';
import 'cart_line.dart';

/// Raised when an operation targets a product that is not in the cart.
class CartLineNotFoundException implements Exception {
  CartLineNotFoundException(this.productId);

  /// Identity of the product that was not found.
  final String productId;

  @override
  String toString() => 'CartLineNotFoundException($productId)';
}

/// Raised when a product is added again at a different unit price than the
/// price already captured for it.
///
/// This is deliberately an error rather than a silent decision. The cart owns
/// a captured price; a caller offering a different price is reporting that the
/// catalogue moved underneath an in-progress sale. Honouring either price
/// silently would be wrong — the cashier has to be told.
class CartPriceConflictException implements Exception {
  CartPriceConflictException({
    required this.productId,
    required this.capturedUnitPrice,
    required this.offeredUnitPrice,
  });

  /// Identity of the conflicting product.
  final String productId;

  /// The price already stored on the existing cart line.
  final Money capturedUnitPrice;

  /// The price the caller attempted to use.
  final Money offeredUnitPrice;

  @override
  String toString() => 'CartPriceConflictException($productId): '
      'captured ${capturedUnitPrice.format()}, '
      'offered ${offeredUnitPrice.format()}';
}

/// Raised when a cart is used with a POS context it was not created under.
class CartContextException implements Exception {
  CartContextException(this.explanation);

  /// Why the context operation was refused.
  final String explanation;

  @override
  String toString() => 'CartContextException: $explanation';
}

/// An immutable basket of [CartLine]s bound to the POS context it was opened
/// in.
///
/// Every mutating method returns a new [Cart]; the receiver is never modified,
/// which makes a sale's state trivially comparable and safe to hold in a
/// state-manager.
///
/// ## What the cart deliberately does not do
///
/// * No discounts. Applying one requires an agreed rounding policy.
/// * No tax. Tax is a document-level calculation owned by the ERP.
/// * No payment allocation. A cart is not a transaction.
///
/// Because of the first two, [total] currently equals [subtotal]. It exists as
/// a separate concept so callers can depend on it now and pick up discount and
/// tax logic later without changing call sites.
class Cart {
  /// Creates a cart bound to [context], optionally seeded with [lines].
  Cart({required this.context, List<CartLine> lines = const <CartLine>[]})
      : _lines = List<CartLine>.unmodifiable(lines) {
    final seen = <String>{};
    for (final line in _lines) {
      if (!seen.add(line.productId)) {
        throw ArgumentError.value(
          line.productId,
          'lines',
          'Cart cannot contain two lines for the same product',
        );
      }
    }
  }

  /// An empty cart operating under [context].
  factory Cart.empty({required PosContext context}) => Cart(context: context);

  /// The branch, POS profile, warehouse and price list this cart belongs to.
  ///
  /// Fixed for the lifetime of the cart. Switching context requires an empty
  /// cart; see [withContext].
  final PosContext context;

  final List<CartLine> _lines;

  /// The lines in the order products were first added.
  ///
  /// Re-adding a product increments its existing line in place, so a repeated
  /// scan does not reorder the basket.
  List<CartLine> get lines => _lines;

  /// Whether the cart holds no lines.
  bool get isEmpty => _lines.isEmpty;

  /// Whether the cart holds at least one line.
  bool get isNotEmpty => _lines.isNotEmpty;

  /// Whether the POS context may still be replaced. See [withContext].
  bool get canChangeContext => isEmpty;

  /// Total number of units across all lines.
  int get itemCount => _lines.fold(0, (sum, line) => sum + line.quantity);

  /// Sum of the line totals, using integer [Money] arithmetic only.
  Money get subtotal =>
      Money.sum(_lines.map((line) => line.total));

  /// The amount payable.
  ///
  /// Equals [subtotal] until discount and tax rules are defined. It is not a
  /// payment calculation and carries no rounding policy.
  Money get total => subtotal;

  /// The line for [productId], or `null` when the product is not in the cart.
  CartLine? lineFor(String productId) {
    final index = _indexOf(productId);
    return index == -1 ? null : _lines[index];
  }

  int _indexOf(String productId) {
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].productId == productId) return i;
    }
    return -1;
  }

  Cart _withLines(List<CartLine> lines) =>
      Cart(context: context, lines: lines);

  /// Adds [product] at [unitPrice].
  ///
  /// Documented behaviour:
  ///
  /// * Product not in the cart — a new line is appended with quantity 1 and
  ///   [unitPrice] captured.
  /// * Product already in the cart at the *same* price — its quantity is
  ///   incremented by one and the captured price is left untouched.
  /// * Product already in the cart at a *different* price — throws
  ///   [CartPriceConflictException]. Nothing is mutated; the caller must
  ///   resolve the difference (typically by showing it to the cashier).
  ///
  /// [unitPrice] must already be resolved by the caller. The cart performs no
  /// pricing lookup, which keeps this method synchronous and pure.
  Cart addProduct({required Product product, required Money unitPrice}) {
    final index = _indexOf(product.id);

    if (index == -1) {
      return _withLines(<CartLine>[
        ..._lines,
        CartLine(product: product, quantity: 1, unitPrice: unitPrice),
      ]);
    }

    final existing = _lines[index];
    if (existing.unitPrice != unitPrice) {
      throw CartPriceConflictException(
        productId: product.id,
        capturedUnitPrice: existing.unitPrice,
        offeredUnitPrice: unitPrice,
      );
    }

    final updated = List<CartLine>.of(_lines);
    updated[index] = existing.copyWith(quantity: existing.quantity + 1);
    return _withLines(updated);
  }

  /// Increases the quantity of [productId] by [by].
  ///
  /// Throws [CartLineNotFoundException] when the product is absent, and
  /// [InvalidCartQuantityException] when [by] is not positive.
  Cart incrementQuantity(String productId, {int by = 1}) {
    if (by <= 0) {
      throw InvalidCartQuantityException(
        by,
        'Increment must be positive',
      );
    }
    final index = _indexOf(productId);
    if (index == -1) throw CartLineNotFoundException(productId);

    final updated = List<CartLine>.of(_lines);
    final line = updated[index];
    updated[index] = line.copyWith(quantity: line.quantity + by);
    return _withLines(updated);
  }

  /// Decreases the quantity of [productId] by [by].
  ///
  /// When the new quantity would reach zero the line is removed entirely, so a
  /// cart never carries a zero-quantity line.
  ///
  /// Throws [CartLineNotFoundException] when the product is absent, and
  /// [InvalidCartQuantityException] when [by] is not positive.
  Cart decrementQuantity(String productId, {int by = 1}) {
    if (by <= 0) {
      throw InvalidCartQuantityException(
        by,
        'Decrement must be positive',
      );
    }
    final index = _indexOf(productId);
    if (index == -1) throw CartLineNotFoundException(productId);

    final line = _lines[index];
    final remaining = line.quantity - by;
    if (remaining <= 0) {
      return removeProduct(productId);
    }

    final updated = List<CartLine>.of(_lines);
    updated[index] = line.copyWith(quantity: remaining);
    return _withLines(updated);
  }

  /// Removes the [productId] line entirely.
  ///
  /// Throws [CartLineNotFoundException] when the product is absent, so a
  /// mistargeted removal is surfaced instead of silently ignoring.
  Cart removeProduct(String productId) {
    final index = _indexOf(productId);
    if (index == -1) throw CartLineNotFoundException(productId);

    final updated = List<CartLine>.of(_lines)..removeAt(index);
    return _withLines(updated);
  }

  /// Returns an empty cart under the same [context].
  Cart clear() => Cart.empty(context: context);

  /// Returns an empty cart under [newContext].
  ///
  /// Throws [CartContextException] when this cart is not empty. A cart cannot
  /// move between branches, warehouses or price lists while it holds lines:
  /// its prices and stock expectations belong to the original context, and
  /// reusing them elsewhere would mis-price the sale.
  ///
  /// Callers must [clear] first, which is an explicit operator decision.
  Cart withContext(PosContext newContext) {
    if (isNotEmpty) {
      throw CartContextException(
        'Cannot change POS context from ${context.posProfileId} to '
        '${newContext.posProfileId} while the cart holds '
        '${_lines.length} line(s). Clear the cart first.',
      );
    }
    return Cart.empty(context: newContext);
  }

  /// Throws [CartContextException] unless [other] is this cart's context.
  ///
  /// Used at boundaries — such as checkout — that must not operate on a cart
  /// whose prices were resolved for a different warehouse or price list.
  void requireContext(PosContext other) {
    if (other != context) {
      throw CartContextException(
        'Cart belongs to ${context.posProfileId} / ${context.warehouseId} / '
        '${context.priceListId}, but was used with '
        '${other.posProfileId} / ${other.warehouseId} / ${other.priceListId}.',
      );
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Cart) return false;
    if (other.context != context) return false;
    if (other._lines.length != _lines.length) return false;
    for (var i = 0; i < _lines.length; i++) {
      if (other._lines[i] != _lines[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(context, Object.hashAll(_lines));

  @override
  String toString() =>
      'Cart(${context.branchName}, ${_lines.length} line(s), '
      'total ${total.format()})';
}
