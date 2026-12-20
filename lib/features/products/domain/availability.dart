/// Stock availability for a product at a given store.
///
/// Availability is kept separate from [Product] and from pricing because it
/// changes independently and at a different cadence: prices are set
/// periodically, stock moves continuously. In ERPNext this corresponds to
/// `Bin` / `Stock Ledger Entry` data per warehouse.
///
/// Availability is expressed in whole units for the prototype. Weighted
/// items, batch tracking, and serial numbers are out of scope for now and
/// would require a richer model, so this type does not pretend to support
/// them.
class Availability {
  const Availability({
    required this.productId,
    required this.quantityOnHand,
  });

  /// Identifier of the [Product] this availability refers to.
  final String productId;

  /// Units currently available for sale.
  ///
  /// May be zero. Negative values represent oversold stock, which can occur
  /// in ERPNext when items are sold before receiving against a warehouse.
  final int quantityOnHand;

  /// Whether at least one unit is available.
  bool get isInStock => quantityOnHand > 0;

  /// Whether the requested [quantity] can be fulfilled.
  bool canFulfil(int quantity) => quantityOnHand >= quantity;

  /// Returns a copy with fewer units after a sale.
  Availability release(int quantity) =>
      Availability(productId: productId, quantityOnHand: quantityOnHand - quantity);

  /// Returns a copy with additional units, e.g. after a stock receipt.
  Availability restock(int quantity) =>
      Availability(productId: productId, quantityOnHand: quantityOnHand + quantity);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Availability &&
          other.productId == productId &&
          other.quantityOnHand == quantityOnHand;

  @override
  int get hashCode => Object.hash(productId, quantityOnHand);

  @override
  String toString() => 'Availability($productId, $quantityOnHand)';
}
