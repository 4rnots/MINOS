import '../../../core/money.dart';

/// The kind of price list, mirroring ERPNext's selling/buying distinction.
///
/// A POS terminal only ever consumes selling prices, but modelling the
/// distinction now avoids a data migration if MINOS later needs purchasing
/// prices for receipting or margin reporting.
enum PriceListType {
  /// Prices charged to customers.
  selling,

  /// Prices paid to suppliers.
  buying,
}

/// A named price list, such as "Retail", "Member", or a store-specific list.
///
/// Mirrors the ERPNext `Price List` record. Which list applies to a given
/// sale is a decision made by a pricing service, not by this type.
class PriceList {
  const PriceList({
    required this.id,
    required this.name,
    this.currency = 'IDR',
    this.type = PriceListType.selling,
    this.isDefault = false,
  });

  /// Stable identifier, intended to map to the ERPNext `Price List` name.
  final String id;

  /// Display label.
  final String name;

  /// ISO 4217 currency code.
  final String currency;

  /// Whether this list holds selling or buying prices.
  final PriceListType type;

  /// Whether this list is the fallback when no other list resolves.
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is PriceList && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'PriceList($id, $name)';
}

/// A single price for one product on one price list.
///
/// Mirrors an ERPNext `Item Price` row: it joins a product identity to a
/// price list and an amount. The same product can appear many times, once
/// per price list, which is exactly why price cannot live on [Product].
///
/// Validity windows and per-warehouse rates exist in ERPNext but are not
/// modelled here yet. When they are added, they belong on this type rather
/// than leaking into the product or cart models.
class ProductPrice {
  const ProductPrice({
    required this.productId,
    required this.priceListId,
    required this.amount,
  });

  /// Identifier of the [Product] being priced.
  final String productId;

  /// Identifier of the [PriceList] this price belongs to.
  final String priceListId;

  /// The price amount.
  final Money amount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductPrice &&
          other.productId == productId &&
          other.priceListId == priceListId &&
          other.amount == amount;

  @override
  int get hashCode => Object.hash(productId, priceListId, amount);

  @override
  String toString() =>
      'ProductPrice($productId @ $priceListId = ${amount.format()})';
}
