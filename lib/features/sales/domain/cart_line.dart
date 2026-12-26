import '../../../core/money.dart';
import '../../products/domain/product.dart';

/// Raised when a cart operation receives a quantity that cannot be valid.
///
/// Quantity is always a positive integer. Zero is not a quantity: it means
/// "remove the line", which callers must express by removing or decrementing.
class InvalidCartQuantityException implements Exception {
  InvalidCartQuantityException(this.quantity, this.explanation);

  /// The rejected quantity.
  final int quantity;

  /// Why the quantity was rejected, in human-readable form.
  final String explanation;

  @override
  String toString() =>
      'InvalidCartQuantityException($quantity): $explanation';
}

/// One product in a cart, together with the quantity and the unit price that
/// was captured at the moment it was added.
///
/// [unitPrice] is a snapshot, not a pointer. A later price-list change, an
/// ERPNext price update, or a refreshed catalogue cannot alter a line that
/// already exists: replacing it requires constructing a new [CartLine].
///
/// A line intentionally holds no stock information and no reference to a
/// pricing service. Both change independently of a completed sale, and
/// embedding them would make the line mutable by reference.
class CartLine {
  CartLine({
    required this.product,
    required this.quantity,
    required this.unitPrice,
  }) {
    if (quantity <= 0) {
      throw InvalidCartQuantityException(
        quantity,
        'Cart line quantity must be positive',
      );
    }
    if (unitPrice.isNegative) {
      throw ArgumentError.value(
        unitPrice,
        'unitPrice',
        'Unit price must not be negative',
      );
    }
  }

  /// The product this line refers to, including the identity needed to render
  /// the line (name, SKU, category, alcohol classification).
  final Product product;

  /// Number of units being sold. Always greater than zero.
  final int quantity;

  /// The unit price captured when the product was added. Never re-resolved.
  final Money unitPrice;

  /// Identity of the referenced product.
  String get productId => product.id;

  /// Line total: captured unit price times quantity, in integer arithmetic.
  Money get total => unitPrice.multiplyBy(quantity);

  /// Returns a copy with the given fields replaced.
  ///
  /// [unitPrice] is exposed so an explicit, deliberate re-pricing can be
  /// expressed. Nothing in the domain calls it implicitly.
  CartLine copyWith({Product? product, int? quantity, Money? unitPrice}) {
    return CartLine(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CartLine &&
          other.product == product &&
          other.quantity == quantity &&
          other.unitPrice == unitPrice;

  @override
  int get hashCode => Object.hash(product, quantity, unitPrice);

  @override
  String toString() =>
      'CartLine(${product.sku} x$quantity @ ${unitPrice.format()})';
}
