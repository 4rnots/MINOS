/// The operational context a POS terminal is running in.
///
/// MINOS serves several stores under one ERPNext Company. Each store can
/// have its own POS Profile, warehouse, and price list, so almost every
/// data lookup needs to know *which store* is asking. [PosContext] is that
/// answer: it is passed explicitly to the layers that resolve prices and
/// stock, rather than being read from an ambient global.
///
/// This type is deliberately pure Dart with no Flutter, Riverpod, or HTTP
/// dependency, and it holds only identifiers. It does **not** hold branch
/// configuration values such as prices or stock levels: those belong to the
/// data layer and are resolved per context. That separation is what stops
/// branch-specific data from leaking into product identity.
class PosContext {
  const PosContext({
    required this.companyId,
    required this.posProfileId,
    required this.warehouseId,
    required this.priceListId,
    required this.currency,
    required this.branchName,
  });

  /// Identifier of the ERPNext `Company`.
  ///
  /// All branches share one company, so this is the same across contexts
  /// today. It is modelled explicitly rather than assumed, because multi-
  /// company operation is a plausible future requirement and omitting it
  /// would make that a schema change instead of a configuration change.
  final String companyId;

  /// Identifier of the ERPNext `POS Profile` for this terminal.
  ///
  /// The POS Profile is what binds a terminal to its warehouse and price
  /// list in ERPNext. MINOS carries the resolved values individually so the
  /// domain does not need to know how a profile is composed.
  final String posProfileId;

  /// Identifier of the warehouse stock is drawn from for this context.
  ///
  /// Availability lookups must pass this value; there is no ambient default.
  final String warehouseId;

  /// Identifier of the price list used to price sales in this context.
  ///
  /// Pricing lookups must pass this value; there is no ambient default.
  final String priceListId;

  /// ISO 4217 currency code for this context, e.g. `IDR`.
  final String currency;

  /// Human-readable branch label, for display and logging only.
  ///
  /// Explicitly *not* a key for any lookup. Nothing should branch on this
  /// string; use [posProfileId] or [warehouseId] for that.
  final String branchName;

  /// Whether [other] operates in the same company as this context.
  bool isSameCompany(PosContext other) => other.companyId == companyId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PosContext &&
          other.companyId == companyId &&
          other.posProfileId == posProfileId &&
          other.warehouseId == warehouseId &&
          other.priceListId == priceListId &&
          other.currency == currency &&
          other.branchName == branchName;

  @override
  int get hashCode => Object.hash(
        companyId,
        posProfileId,
        warehouseId,
        priceListId,
        currency,
        branchName,
      );

  @override
  String toString() => 'PosContext($branchName, profile=$posProfileId, '
      'warehouse=$warehouseId, priceList=$priceListId)';
}
