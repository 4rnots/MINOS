import '../domain/pos_context.dart';
import 'pos_context_repository.dart';

/// In-memory [PosContextRepository] describing two prototype branches.
///
/// **This is mock configuration.** It is not read from ERPNext and does not
/// reflect any real store's setup. It lives in the data layer, not the
/// domain, precisely so that branch configuration stays data rather than
/// code branching inside entities.
///
/// Both prototypes share one company (as the real stores do), but differ in
/// POS Profile, warehouse, and price list, which is what makes the
/// branch-awareness of pricing and stock resolution testable.
class MockPosContextRepository implements PosContextRepository {
  const MockPosContextRepository();

  /// Shared ERPNext Company. All branches operate under it.
  static const String companyId = 'COMP-MINOS';

  /// Branch A — the default context for the prototype.
  static const PosContext jakartaSelatan = PosContext(
    companyId: companyId,
    posProfileId: 'POS-JKT-01',
    warehouseId: 'WH-JKT-01',
    priceListId: 'PL-RETAIL',
    currency: 'IDR',
    branchName: 'Jakarta Selatan',
  );

  /// Branch B — different profile, warehouse, and price list.
  static const PosContext jakartaPusat = PosContext(
    companyId: companyId,
    posProfileId: 'POS-JKT-02',
    warehouseId: 'WH-JKT-02',
    priceListId: 'PL-BRANCH-B',
    currency: 'IDR',
    branchName: 'Jakarta Pusat',
  );

  /// The two prototype contexts, sharing one company.
  static const List<PosContext> contexts = <PosContext>[
    jakartaSelatan,
    jakartaPusat,
  ];

  @override
  Future<List<PosContext>> fetchAvailableContexts() async =>
      List<PosContext>.unmodifiable(contexts);

  @override
  Future<PosContext?> fetchDefaultContext() async => jakartaSelatan;
}
