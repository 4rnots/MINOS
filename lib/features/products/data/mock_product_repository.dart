import '../domain/availability.dart';
import '../domain/category.dart';
import '../domain/product.dart';
import 'product_repository.dart';

/// In-memory [ProductRepository] backed by hand-written prototype data.
///
/// **This is mock data.** It is not synced with ERPNext, reflects no real
/// store's stock, and must never be treated as a source of truth. It exists
/// so the cashier interface can be developed before sandbox access is
/// granted.
///
/// The catalogue models a beverage retailer: a mix of non-alcoholic items
/// and alcoholic beverages, because alcohol classification is a real
/// checkout concern that the POS must handle rather than something to bolt
/// on later.
///
/// Product identity is branch-independent here: one catalogue serves every
/// branch. Only [fetchAvailability] varies by warehouse, because stock is
/// the one concept in this class that is genuinely per-store. Prices are not
/// in this class at all; they are resolved by `PricingService` per price
/// list.
class MockProductRepository implements ProductRepository {
  const MockProductRepository();

  /// Warehouse for the Jakarta Selatan prototype branch.
  static const String warehouseJakartaSelatan = 'WH-JKT-01';

  /// Warehouse for the Jakarta Pusat prototype branch.
  static const String warehouseJakartaPusat = 'WH-JKT-02';

  static const List<Category> _categories = <Category>[
    Category(id: 'CAT-BEER', name: 'Beer'),
    Category(id: 'CAT-WINE', name: 'Wine'),
    Category(id: 'CAT-SPIRITS', name: 'Spirits'),
    Category(id: 'CAT-SOFT', name: 'Soft Drinks'),
    Category(id: 'CAT-SNACK', name: 'Snacks'),
  ];

  static const List<Product> _products = <Product>[
    Product(
      id: 'ITEM-BEER-001',
      sku: 'BR-001',
      name: 'Bintang Pilsener 330ml',
      categoryId: 'CAT-BEER',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-BEER-002',
      sku: 'BR-002',
      name: 'Heineken Lager 330ml',
      categoryId: 'CAT-BEER',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-BEER-003',
      sku: 'BR-003',
      name: 'Guinness Stout 330ml',
      categoryId: 'CAT-BEER',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-WINE-001',
      sku: 'WN-001',
      name: 'Two Oceans Sauvignon Blanc 750ml',
      categoryId: 'CAT-WINE',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-WINE-002',
      sku: 'WN-002',
      name: 'Hardys Cabernet Merlot 750ml',
      categoryId: 'CAT-WINE',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-SPR-001',
      sku: 'SP-001',
      name: 'Johnnie Walker Black Label 700ml',
      categoryId: 'CAT-SPIRITS',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-SPR-002',
      sku: 'SP-002',
      name: 'Bacardi Superior 750ml',
      categoryId: 'CAT-SPIRITS',
      isAlcoholic: true,
    ),
    Product(
      id: 'ITEM-SOFT-001',
      sku: 'SF-001',
      name: 'Coca-Cola 500ml',
      categoryId: 'CAT-SOFT',
    ),
    Product(
      id: 'ITEM-SOFT-002',
      sku: 'SF-002',
      name: 'Sprite 500ml',
      categoryId: 'CAT-SOFT',
    ),
    Product(
      id: 'ITEM-SOFT-003',
      sku: 'SF-003',
      name: 'Aqua Mineral Water 600ml',
      categoryId: 'CAT-SOFT',
    ),
    Product(
      id: 'ITEM-SNACK-001',
      sku: 'SN-001',
      name: 'Kacang Garuda 250g',
      categoryId: 'CAT-SNACK',
    ),
    Product(
      id: 'ITEM-SNACK-002',
      sku: 'SN-002',
      name: 'Chitato Potato Chips 68g',
      categoryId: 'CAT-SNACK',
    ),
    // A discontinued line, retained so the UI and cart can be tested against
    // an item that must not be sellable.
    Product(
      id: 'ITEM-SOFT-004',
      sku: 'SF-004',
      name: 'Pepsi 390ml (Discontinued)',
      categoryId: 'CAT-SOFT',
      isActive: false,
    ),
  ];

  /// Warehouse id → product id → availability.
  ///
  /// Quantities intentionally differ between warehouses, and some products
  /// are out of stock in one branch but available in the other. That is the
  /// realistic case a POS must handle, and it is what proves availability is
  /// genuinely warehouse-scoped rather than a single global table.
  static final Map<String, Map<String, Availability>> _availabilityByWarehouse =
      <String, Map<String, Availability>>{
    warehouseJakartaSelatan: <String, Availability>{
      'ITEM-BEER-001': const Availability(
        productId: 'ITEM-BEER-001',
        quantityOnHand: 48,
      ),
      'ITEM-BEER-002': const Availability(
        productId: 'ITEM-BEER-002',
        quantityOnHand: 24,
      ),
      'ITEM-BEER-003': const Availability(
        productId: 'ITEM-BEER-003',
        quantityOnHand: 6,
      ),
      'ITEM-WINE-001': const Availability(
        productId: 'ITEM-WINE-001',
        quantityOnHand: 12,
      ),
      // Out of stock at Jakarta Selatan...
      'ITEM-WINE-002': const Availability(
        productId: 'ITEM-WINE-002',
        quantityOnHand: 0,
      ),
      'ITEM-SPR-001': const Availability(
        productId: 'ITEM-SPR-001',
        quantityOnHand: 9,
      ),
      'ITEM-SPR-002': const Availability(
        productId: 'ITEM-SPR-002',
        quantityOnHand: 4,
      ),
      'ITEM-SOFT-001': const Availability(
        productId: 'ITEM-SOFT-001',
        quantityOnHand: 120,
      ),
      'ITEM-SOFT-002': const Availability(
        productId: 'ITEM-SOFT-002',
        quantityOnHand: 96,
      ),
      'ITEM-SOFT-003': const Availability(
        productId: 'ITEM-SOFT-003',
        quantityOnHand: 200,
      ),
      'ITEM-SNACK-001': const Availability(
        productId: 'ITEM-SNACK-001',
        quantityOnHand: 35,
      ),
      'ITEM-SNACK-002': const Availability(
        productId: 'ITEM-SNACK-002',
        quantityOnHand: 60,
      ),
      'ITEM-SOFT-004': const Availability(
        productId: 'ITEM-SOFT-004',
        quantityOnHand: 0,
      ),
    },
    warehouseJakartaPusat: <String, Availability>{
      'ITEM-BEER-001': const Availability(
        productId: 'ITEM-BEER-001',
        quantityOnHand: 12,
      ),
      'ITEM-BEER-002': const Availability(
        productId: 'ITEM-BEER-002',
        quantityOnHand: 60,
      ),
      'ITEM-BEER-003': const Availability(
        productId: 'ITEM-BEER-003',
        quantityOnHand: 0,
      ),
      'ITEM-WINE-001': const Availability(
        productId: 'ITEM-WINE-001',
        quantityOnHand: 30,
      ),
      // ...but in stock at Jakarta Pusat.
      'ITEM-WINE-002': const Availability(
        productId: 'ITEM-WINE-002',
        quantityOnHand: 6,
      ),
      'ITEM-SPR-001': const Availability(
        productId: 'ITEM-SPR-001',
        quantityOnHand: 2,
      ),
      'ITEM-SPR-002': const Availability(
        productId: 'ITEM-SPR-002',
        quantityOnHand: 15,
      ),
      'ITEM-SOFT-001': const Availability(
        productId: 'ITEM-SOFT-001',
        quantityOnHand: 48,
      ),
      'ITEM-SOFT-002': const Availability(
        productId: 'ITEM-SOFT-002',
        quantityOnHand: 72,
      ),
      'ITEM-SOFT-003': const Availability(
        productId: 'ITEM-SOFT-003',
        quantityOnHand: 90,
      ),
      'ITEM-SNACK-001': const Availability(
        productId: 'ITEM-SNACK-001',
        quantityOnHand: 8,
      ),
      'ITEM-SNACK-002': const Availability(
        productId: 'ITEM-SNACK-002',
        quantityOnHand: 25,
      ),
      'ITEM-SOFT-004': const Availability(
        productId: 'ITEM-SOFT-004',
        quantityOnHand: 0,
      ),
    },
  };

  /// Warehouse ids this mock knows about.
  static Iterable<String> get knownWarehouses =>
      _availabilityByWarehouse.keys;

  @override
  Future<List<Product>> fetchProducts() async =>
      List<Product>.unmodifiable(_products);

  @override
  Future<List<Category>> fetchCategories() async =>
      List<Category>.unmodifiable(_categories);

  @override
  Future<Map<String, Availability>> fetchAvailability({
    required String warehouseId,
  }) async {
    final stock = _availabilityByWarehouse[warehouseId];
    if (stock == null) {
      throw ArgumentError.value(
        warehouseId,
        'warehouseId',
        'Unknown warehouse; known warehouses are ${knownWarehouses.join(', ')}',
      );
    }
    return Map<String, Availability>.unmodifiable(stock);
  }
}
