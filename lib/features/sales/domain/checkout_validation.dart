import '../../../core/money.dart';
import 'cart.dart';

/// A single line whose captured price no longer matches the current price.
class PriceChange {
  const PriceChange({
    required this.productId,
    required this.quantity,
    required this.capturedUnitPrice,
    required this.currentUnitPrice,
  });

  /// Product whose price moved.
  final String productId;

  /// Quantity held on the cart line at the time of comparison.
  final int quantity;

  /// The price captured in the cart when the product was added.
  final Money capturedUnitPrice;

  /// The price currently published for the active price list, or `null` when
  /// the product is no longer priced there at all.
  final Money? currentUnitPrice;

  /// Whether the product has been withdrawn from the price list.
  bool get isWithdrawn => currentUnitPrice == null;

  /// Signed difference between the current and captured unit price.
  ///
  /// `null` when the product is withdrawn, because there is no price to
  /// subtract.
  Money? get unitPriceDifference {
    final current = currentUnitPrice;
    if (current == null) return null;
    return current - capturedUnitPrice;
  }

  @override
  String toString() => 'PriceChange($productId x$quantity: '
      '${capturedUnitPrice.format()} -> '
      '${currentUnitPrice?.format() ?? 'withdrawn'})';
}

/// Outcome of revalidating a cart's captured prices against a fresher price
/// source.
sealed class PriceRevalidationResult {
  const PriceRevalidationResult();

  /// Whether a human must look at this before the sale proceeds.
  bool get requiresCashierReview;
}

/// Every captured price is still the published price.
final class PricesUnchanged extends PriceRevalidationResult {
  const PricesUnchanged();

  @override
  bool get requiresCashierReview => false;
}

/// At least one captured price differs from the published price.
///
/// The cart is **not** modified. Presenting the change and deciding what to do
/// is the cashier's job; see [Cart] for why captured prices are never
/// overwritten silently.
final class PriceChangesDetected extends PriceRevalidationResult {
  PriceChangesDetected(List<PriceChange> changes)
      : changes = List<PriceChange>.unmodifiable(changes);

  /// Every detected difference, in cart line order.
  final List<PriceChange> changes;

  @override
  bool get requiresCashierReview => changes.isNotEmpty;
}

/// Pricing could not be revalidated, so nothing is known about the prices.
final class PriceRevalidationUnavailable extends PriceRevalidationResult {
  const PriceRevalidationUnavailable(this.reason);

  /// Why revalidation was not possible.
  final String reason;

  /// Always true: an unverified price is not a confirmed price.
  @override
  bool get requiresCashierReview => true;
}

/// Compares a cart's captured prices against a fresher snapshot.
///
/// ## Authority
///
/// This is **advisory only**. ERPNext — via its POS Next / POS Invoice
/// documents — remains the authority on price, discount, tax and stock at the
/// moment of document submission. A successful comparison here does not mean
/// the backend will accept the sale, and a difference here does not mean the
/// sale must be refused.
///
/// The prototype has no backend, so this boundary exists to make the eventual
/// integration explicit and to guarantee that a detected difference is
/// *surfaced* rather than applied. It performs no I/O and defines no remote
/// procedure; wiring it to Frappe is deliberately deferred until sandbox
/// access exists.
abstract final class CheckoutPriceValidation {
  /// Compares [cart] against [currentPrices], a map of product id to the price
  /// currently published for the cart's price list.
  ///
  /// A product absent from [currentPrices] is reported as withdrawn rather
  /// than skipped: "no price" is a finding, not an absence of a finding.
  static PriceRevalidationResult compare({
    required Cart cart,
    required Map<String, Money> currentPrices,
  }) {
    final changes = <PriceChange>[];

    for (final line in cart.lines) {
      final current = currentPrices[line.productId];
      if (current == null) {
        changes.add(
          PriceChange(
            productId: line.productId,
            quantity: line.quantity,
            capturedUnitPrice: line.unitPrice,
            currentUnitPrice: null,
          ),
        );
        continue;
      }
      if (current != line.unitPrice) {
        changes.add(
          PriceChange(
            productId: line.productId,
            quantity: line.quantity,
            capturedUnitPrice: line.unitPrice,
            currentUnitPrice: current,
          ),
        );
      }
    }

    if (changes.isEmpty) return const PricesUnchanged();
    return PriceChangesDetected(changes);
  }
}
