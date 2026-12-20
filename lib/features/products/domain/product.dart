/// A sellable product, described by identity only.
///
/// This type deliberately carries **no price field**. Pricing is a separate
/// concept resolved by a pricing service, because a product's selling price
/// is not a permanent property of the product:
///
/// - ERPNext applies price lists, which vary by currency, selling/buying
///   context, and validity period.
/// - POS profiles can narrow which price list applies at a given terminal.
/// - Store-specific pricing means the same item can cost different amounts
///   in different outlets.
///
/// Baking a price into this class would make those requirements a breaking
/// change later. Keeping identity, pricing, and availability apart means a
/// price list change never touches the product model.
///
/// [id] is the stable key used to join product identity to prices and stock.
class Product {
  const Product({
    required this.id,
    required this.sku,
    required this.name,
    required this.categoryId,
    this.isAlcoholic = false,
    this.isActive = true,
  });

  /// Stable identifier, intended to map to the ERPNext `Item` name.
  ///
  /// This is the join key for [ProductPrice] and [Availability].
  final String id;

  /// Human-facing stock keeping unit / item code.
  final String sku;

  /// Display name shown on the cashier grid and in the cart.
  final String name;

  /// Identifier of the owning [Category].
  final String categoryId;

  /// Whether this item is an alcoholic beverage.
  ///
  /// Flagged explicitly rather than inferred from the category, because
  /// alcohol sales are subject to age verification and other regulatory
  /// controls. Downstream checkout flows must consult this flag rather than
  /// guessing from a category name. The flag records product classification
  /// only; it does not by itself enforce any policy.
  final bool isAlcoholic;

  /// Whether the item may currently be sold.
  ///
  /// Inactive items are retained for historical reporting but must not be
  /// added to new carts.
  final bool isActive;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Product &&
          other.id == id &&
          other.sku == sku &&
          other.name == name &&
          other.categoryId == categoryId &&
          other.isAlcoholic == isAlcoholic &&
          other.isActive == isActive;

  @override
  int get hashCode =>
      Object.hash(id, sku, name, categoryId, isAlcoholic, isActive);

  @override
  String toString() => 'Product($id, $sku, $name)';
}
