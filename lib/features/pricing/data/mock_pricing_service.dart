import '../../../core/money.dart';
import '../domain/price_list.dart';
import '../domain/pricing_service.dart';

/// In-memory [PricingService] backed by hand-written prototype prices.
///
/// **This is mock pricing.** No ERPNext price list is consulted and these
/// amounts are illustrative. The structure, however, mirrors how real
/// pricing will work: prices live in a table keyed by product *and* price
/// list, so the same product legitimately has more than one price.
///
/// Two lists are provided on purpose:
///
/// - `PL-RETAIL` — the default walk-in price.
/// - `PL-MEMBER` — a discounted list, demonstrating that the cart must
///   obtain prices through this service rather than from the product.
///
/// The member list intentionally omits some products, so the "no price on
/// this list" path is exercised rather than assumed away.
class MockPricingService implements PricingService {
  const MockPricingService();

  static const PriceList retailList = PriceList(
    id: 'PL-RETAIL',
    name: 'Retail',
    isDefault: true,
  );

  static const PriceList memberList = PriceList(
    id: 'PL-MEMBER',
    name: 'Member',
  );

  /// Second branch's selling list.
  ///
  /// Jakarta Pusat carries different prices from Jakarta Selatan for the
  /// same items, which is exactly the case that makes a price-on-product
  /// design untenable.
  static const PriceList branchBList = PriceList(
    id: 'PL-BRANCH-B',
    name: 'Retail — Jakarta Pusat',
  );

  static const List<PriceList> priceLists = <PriceList>[
    retailList,
    memberList,
    branchBList,
  ];

  /// Product id → list id → amount.
  static final Map<String, Map<String, Money>> _prices =
      <String, Map<String, Money>>{
    'ITEM-BEER-001': {
      'PL-RETAIL': const Money.minor(28000),
      'PL-MEMBER': const Money.minor(25000),
      'PL-BRANCH-B': const Money.minor(30000),
    },
    'ITEM-BEER-002': {
      'PL-RETAIL': const Money.minor(38000),
      'PL-MEMBER': const Money.minor(34000),
      'PL-BRANCH-B': const Money.minor(40000),
    },
    'ITEM-BEER-003': {
      'PL-RETAIL': const Money.minor(42000),
      'PL-MEMBER': const Money.minor(38000),
      'PL-BRANCH-B': const Money.minor(45000),
    },
    'ITEM-WINE-001': {
      'PL-RETAIL': const Money.minor(285000),
      'PL-MEMBER': const Money.minor(260000),
      'PL-BRANCH-B': const Money.minor(295000),
    },
    'ITEM-WINE-002': {
      'PL-RETAIL': const Money.minor(310000),
      'PL-MEMBER': const Money.minor(285000),
      'PL-BRANCH-B': const Money.minor(320000),
    },
    'ITEM-SPR-001': {
      'PL-RETAIL': const Money.minor(875000),
      'PL-MEMBER': const Money.minor(820000),
      'PL-BRANCH-B': const Money.minor(890000),
    },
    'ITEM-SPR-002': {
      'PL-RETAIL': const Money.minor(640000),
      'PL-MEMBER': const Money.minor(600000),
      'PL-BRANCH-B': const Money.minor(655000),
    },
    'ITEM-SOFT-001': {
      'PL-RETAIL': const Money.minor(9500),
      'PL-MEMBER': const Money.minor(8500),
      'PL-BRANCH-B': const Money.minor(10000),
    },
    'ITEM-SOFT-002': {
      'PL-RETAIL': const Money.minor(9500),
      'PL-MEMBER': const Money.minor(8500),
      'PL-BRANCH-B': const Money.minor(10000),
    },
    'ITEM-SOFT-003': {
      // No member price: water is priced the same for everyone, so the
      // member list legitimately has no entry for it.
      'PL-RETAIL': const Money.minor(5000),
      'PL-BRANCH-B': const Money.minor(5500),
    },
    'ITEM-SNACK-001': {
      'PL-RETAIL': const Money.minor(18000),
      'PL-MEMBER': const Money.minor(16500),
      'PL-BRANCH-B': const Money.minor(19000),
    },
    'ITEM-SNACK-002': {
      'PL-RETAIL': const Money.minor(15500),
      'PL-MEMBER': const Money.minor(14000),
      'PL-BRANCH-B': const Money.minor(16000),
    },
    // ITEM-SOFT-004 is discontinued and deliberately has no price on any
    // list, so "cannot be sold" is representable.
  };

  @override
  Future<Money?> priceFor({
    required String productId,
    required String priceListId,
  }) async => _prices[productId]?[priceListId];

  @override
  Future<Map<String, Money>> pricesForProducts({
    required Iterable<String> productIds,
    required String priceListId,
  }) async {
    final result = <String, Money>{};
    for (final productId in productIds) {
      final price = _prices[productId]?[priceListId];
      if (price != null) {
        result[productId] = price;
      }
    }
    return Map<String, Money>.unmodifiable(result);
  }

  @override
  Future<PriceList> defaultPriceList() async => retailList;
}
