import '../../../core/money.dart';
import '../domain/price_list.dart';

/// Resolves the selling price of a product for a specific sale context.
///
/// This is an interface, not an implementation. The prototype provides a
/// mock implementation backed by in-memory data; a future implementation
/// will resolve prices from ERPNext `Item Price` records via Frappe APIs.
/// Nothing in the cart, checkout, or UI layers may depend on which one is
/// wired up.
///
/// Prices are resolved per product and price list, never derived from a
/// field stored on the product. This keeps store-specific pricing, member
/// pricing, and time-bounded price lists as configuration changes rather
/// than code changes.
abstract class PricingService {
  /// Returns the price of [productId] on the given [priceListId].
  ///
  /// Returns `null` when the product has no price on that list, which callers
  /// must treat as "not sellable here" rather than substituting a fallback
  /// silently.
  Future<Money?> priceFor({
    required String productId,
    required String priceListId,
  });

  /// Returns prices for many products on one list, keyed by product id.
  ///
  /// Products without a price are omitted from the result. Batch lookup
  /// exists because the cashier grid prices an entire catalogue at once and
  /// a per-product round trip would not scale against a remote backend.
  Future<Map<String, Money>> pricesForProducts({
    required Iterable<String> productIds,
    required String priceListId,
  });

  /// Returns the price list that should be used when none is specified.
  ///
  /// For the prototype this is a mock default. Against ERPNext it will be
  /// derived from the active POS Profile rather than guessed.
  Future<PriceList> defaultPriceList();
}
