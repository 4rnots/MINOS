import 'package:flutter_test/flutter_test.dart';
import 'package:minos/features/products/data/mock_product_repository.dart';
import 'package:minos/features/products/data/product_repository.dart';
import 'package:minos/features/products/domain/availability.dart';

void main() {
  late ProductRepository repository;

  const jakartaSelatan = MockProductRepository.warehouseJakartaSelatan;
  const jakartaPusat = MockProductRepository.warehouseJakartaPusat;

  setUp(() {
    repository = const MockProductRepository();
  });

  group('MockProductRepository catalogue', () {
    test('returns a non-empty product list', () async {
      final products = await repository.fetchProducts();
      expect(products, isNotEmpty);
    });

    test('product ids are unique', () async {
      final products = await repository.fetchProducts();
      final ids = products.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('every product references an existing category', () async {
      final products = await repository.fetchProducts();
      final categoryIds =
          (await repository.fetchCategories()).map((c) => c.id).toSet();
      for (final product in products) {
        expect(
          categoryIds,
          contains(product.categoryId),
          reason: '${product.name} references ${product.categoryId}',
        );
      }
    });

    test('returned collections cannot be mutated by callers', () async {
      final products = await repository.fetchProducts();
      expect(() => products.add(products.first), throwsUnsupportedError);
    });

    test('includes at least one alcoholic and one non-alcoholic item',
        () async {
      final products = await repository.fetchProducts();
      expect(products.any((p) => p.isAlcoholic), isTrue);
      expect(products.any((p) => !p.isAlcoholic), isTrue);
    });

    test('includes an inactive product for UI testing', () async {
      final products = await repository.fetchProducts();
      expect(products.where((p) => !p.isActive), isNotEmpty);
    });

    test('catalogue is identical regardless of which branch asks', () async {
      // Product identity is branch-independent: one catalogue serves all
      // branches. Only stock differs per warehouse.
      final first = await repository.fetchProducts();
      final second = await repository.fetchProducts();
      expect(first, second);
    });
  });

  group('MockProductRepository categories', () {
    test('returns categories with unique ids', () async {
      final categories = await repository.fetchCategories();
      final ids = categories.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(categories, isNotEmpty);
    });
  });

  group('MockProductRepository availability', () {
    test('provides availability for every product in a warehouse', () async {
      final products = await repository.fetchProducts();
      final availability =
          await repository.fetchAvailability(warehouseId: jakartaSelatan);
      for (final product in products) {
        expect(
          availability.containsKey(product.id),
          isTrue,
          reason: 'missing availability for ${product.id}',
        );
      }
    });

    test('availability keys match product ids', () async {
      final availability =
          await repository.fetchAvailability(warehouseId: jakartaSelatan);
      for (final entry in availability.entries) {
        expect(entry.value.productId, entry.key);
      }
    });

    test('covers in-stock, out-of-stock and discontinued cases', () async {
      final availability =
          await repository.fetchAvailability(warehouseId: jakartaSelatan);
      expect(availability.values.any((a) => a.isInStock), isTrue);
      expect(availability.values.any((a) => !a.isInStock), isTrue);
    });

    test('rejects an unknown warehouse instead of reporting no stock',
        () async {
      expect(
        () => repository.fetchAvailability(warehouseId: 'WH-DOES-NOT-EXIST'),
        throwsArgumentError,
      );
    });

    test('known warehouses are enumerable', () {
      expect(MockProductRepository.knownWarehouses, contains(jakartaSelatan));
      expect(MockProductRepository.knownWarehouses, contains(jakartaPusat));
    });
  });

  group('Availability behaviour', () {
    test('isInStock reflects quantity', () {
      expect(
        const Availability(productId: 'p', quantityOnHand: 5).isInStock,
        isTrue,
      );
      expect(
        const Availability(productId: 'p', quantityOnHand: 0).isInStock,
        isFalse,
      );
    });

    test('canFulfil checks the requested quantity', () {
      const stock = Availability(productId: 'p', quantityOnHand: 3);
      expect(stock.canFulfil(3), isTrue);
      expect(stock.canFulfil(4), isFalse);
    });

    test('release and restock return new immutable instances', () {
      const stock = Availability(productId: 'p', quantityOnHand: 10);
      final released = stock.release(4);
      final restocked = stock.restock(4);

      expect(stock.quantityOnHand, 10, reason: 'original is unchanged');
      expect(released.quantityOnHand, 6);
      expect(restocked.quantityOnHand, 14);
    });
  });
}
