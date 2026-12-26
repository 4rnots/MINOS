import '../domain/availability.dart';
import '../domain/category.dart';
import '../domain/product.dart';

/// Read access to product catalogue data.
///
/// This is the seam between MINOS and its data source. The prototype wires
/// in an in-memory mock; a later implementation will read from Drift for
/// offline operation and synchronise with ERPNext. UI and application layers
/// depend only on this interface, so swapping the implementation does not
/// touch a single widget.
///
/// Deliberately excluded from this interface:
///
/// - **Prices.** Resolved by `PricingService`, which has a different cache
///   and invalidation story (price lists are store- and customer-specific).
/// - **Stock mutation.** Availability is read here but never written; stock
///   changes are the result of sales being posted to ERPNext.
abstract class ProductRepository {
  /// Returns all products that may be shown on the cashier interface,
  /// including inactive ones so the UI can decide how to present them.
  Future<List<Product>> fetchProducts();

  /// Returns all product categories.
  Future<List<Category>> fetchCategories();

  /// Returns availability for every product in the catalogue, drawn from
  /// the given [warehouseId].
  ///
  /// The warehouse is a required argument rather than an implicit default
  /// because stock is per-branch: the same product has different quantities
  /// in different stores, and guessing a warehouse would silently report
  /// another branch's numbers. Callers pass `PosContext.warehouseId`.
  ///
  /// Batch lookup is the default because the cashier grid renders stock
  /// badges for the whole catalogue at once.
  ///
  /// Throws [ArgumentError] when [warehouseId] is not a known warehouse,
  /// so a misconfigured context fails visibly instead of appearing to have
  /// no stock.
  Future<Map<String, Availability>> fetchAvailability({
    required String warehouseId,
  });
}
