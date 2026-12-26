import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/pos_context/data/mock_pos_context_repository.dart';
import 'package:minos/features/pos_context/data/pos_context_repository.dart';
import 'package:minos/features/pos_context/domain/pos_context.dart';
import 'package:minos/features/pricing/data/mock_pricing_service.dart';
import 'package:minos/features/products/data/mock_product_repository.dart';

void main() {
  const PosContext branchA = MockPosContextRepository.jakartaSelatan;
  const PosContext branchB = MockPosContextRepository.jakartaPusat;

  group('PosContext model', () {
    test('carries the six required identifiers', () {
      expect(branchA.companyId, MockPosContextRepository.companyId);
      expect(branchA.posProfileId, 'POS-JKT-01');
      expect(branchA.warehouseId, 'WH-JKT-01');
      expect(branchA.priceListId, 'PL-RETAIL');
      expect(branchA.currency, 'IDR');
      expect(branchA.branchName, 'Jakarta Selatan');
    });

    test('equality compares every field', () {
      expect(
        branchA,
        const PosContext(
          companyId: MockPosContextRepository.companyId,
          posProfileId: 'POS-JKT-01',
          warehouseId: 'WH-JKT-01',
          priceListId: 'PL-RETAIL',
          currency: 'IDR',
          branchName: 'Jakarta Selatan',
        ),
      );
    });

    test('contexts differing only in warehouse are not equal', () {
      const other = PosContext(
        companyId: MockPosContextRepository.companyId,
        posProfileId: 'POS-JKT-01',
        warehouseId: 'WH-DIFFERENT',
        priceListId: 'PL-RETAIL',
        currency: 'IDR',
        branchName: 'Jakarta Selatan',
      );
      expect(other, isNot(branchA));
    });

    test('hashCode agrees with equality', () {
      expect(branchA.hashCode, branchA.hashCode);
      expect(branchA.hashCode, isNot(branchB.hashCode));
    });

    test('isSameCompany reflects shared company', () {
      expect(branchA.isSameCompany(branchB), isTrue);
    });
  });

  group('MockPosContextRepository', () {
    late PosContextRepository repository;

    setUp(() {
      repository = const MockPosContextRepository();
    });

    test('provides at least two branches', () async {
      final contexts = await repository.fetchAvailableContexts();
      expect(contexts.length, greaterThanOrEqualTo(2));
    });

    test('both branches belong to the same company', () async {
      final contexts = await repository.fetchAvailableContexts();
      final companies = contexts.map((c) => c.companyId).toSet();
      expect(companies.length, 1);
    });

    test('branches differ in profile, warehouse and price list', () async {
      final contexts = await repository.fetchAvailableContexts();
      expect(contexts.map((c) => c.posProfileId).toSet().length,
          contexts.length);
      expect(contexts.map((c) => c.warehouseId).toSet().length,
          contexts.length);
      expect(contexts.map((c) => c.priceListId).toSet().length,
          contexts.length);
    });

    test('every context is fully populated', () async {
      for (final context in await repository.fetchAvailableContexts()) {
        expect(context.companyId, isNotEmpty);
        expect(context.posProfileId, isNotEmpty);
        expect(context.warehouseId, isNotEmpty);
        expect(context.priceListId, isNotEmpty);
        expect(context.currency, isNotEmpty);
        expect(context.branchName, isNotEmpty);
      }
    });

    test('exposes a default context', () async {
      final context = await repository.fetchDefaultContext();
      expect(context, branchA);
    });

    test('available contexts cannot be mutated by callers', () async {
      final contexts = await repository.fetchAvailableContexts();
      expect(() => contexts.add(contexts.first), throwsUnsupportedError);
    });
  });

  group('same product, different price across price lists', () {
    const pricing = MockPricingService();
    const productId = 'ITEM-BEER-001';

    test('branch contexts resolve different prices for one product', () async {
      final priceA = await pricing.priceFor(
        productId: productId,
        priceListId: branchA.priceListId,
      );
      final priceB = await pricing.priceFor(
        productId: productId,
        priceListId: branchB.priceListId,
      );

      expect(priceA, isNotNull);
      expect(priceB, isNotNull);
      expect(priceA, isNot(priceB));
      expect(priceA, const Money.minor(28000));
      expect(priceB, const Money.minor(30000));
    });

    test('a third list yields yet another price for the same product',
        () async {
      final member = await pricing.priceFor(
        productId: productId,
        priceListId: MockPricingService.memberList.id,
      );
      expect(member, const Money.minor(25000));
    });

    test('batch pricing is scoped to the requested list', () async {
      final pricesA = await pricing.pricesForProducts(
        productIds: const [productId],
        priceListId: branchA.priceListId,
      );
      final pricesB = await pricing.pricesForProducts(
        productIds: const [productId],
        priceListId: branchB.priceListId,
      );

      expect(pricesA[productId], const Money.minor(28000));
      expect(pricesB[productId], const Money.minor(30000));
    });
  });

  group('same product, different availability across warehouses', () {
    const products = MockProductRepository();

    test('branch warehouses report different quantities', () async {
      final stockA = await products.fetchAvailability(
        warehouseId: branchA.warehouseId,
      );
      final stockB = await products.fetchAvailability(
        warehouseId: branchB.warehouseId,
      );

      const productId = 'ITEM-BEER-001';
      expect(stockA[productId]!.quantityOnHand, 48);
      expect(stockB[productId]!.quantityOnHand, 12);
      expect(
        stockA[productId]!.quantityOnHand,
        isNot(stockB[productId]!.quantityOnHand),
      );
    });

    test('a product can be out of stock in one branch only', () async {
      const productId = 'ITEM-WINE-002';
      final stockA = await products.fetchAvailability(
        warehouseId: branchA.warehouseId,
      );
      final stockB = await products.fetchAvailability(
        warehouseId: branchB.warehouseId,
      );

      expect(stockA[productId]!.isInStock, isFalse);
      expect(stockB[productId]!.isInStock, isTrue);
    });

    test('the reverse holds for a different product', () async {
      const productId = 'ITEM-BEER-003';
      final stockA = await products.fetchAvailability(
        warehouseId: branchA.warehouseId,
      );
      final stockB = await products.fetchAvailability(
        warehouseId: branchB.warehouseId,
      );

      expect(stockA[productId]!.isInStock, isTrue);
      expect(stockB[productId]!.isInStock, isFalse);
    });
  });

  group('resolution requires the correct POS context', () {
    const products = MockProductRepository();
    const pricing = MockPricingService();

    test('stock lookup fails loudly for a warehouse outside the context',
        () async {
      expect(
        () => products.fetchAvailability(warehouseId: 'WH-UNKNOWN'),
        throwsArgumentError,
      );
    });

    test('pricing for an unknown price list yields no price', () async {
      final price = await pricing.priceFor(
        productId: 'ITEM-BEER-001',
        priceListId: 'PL-UNKNOWN',
      );
      expect(price, isNull);
    });

    test('each context produces a self-consistent price and stock pair',
        () async {
      for (final context in MockPosContextRepository.contexts) {
        final price = await pricing.priceFor(
          productId: 'ITEM-BEER-001',
          priceListId: context.priceListId,
        );
        final stock = await products.fetchAvailability(
          warehouseId: context.warehouseId,
        );

        expect(price, isNotNull, reason: 'no price for ${context.branchName}');
        expect(stock['ITEM-BEER-001'], isNotNull,
            reason: 'no stock for ${context.branchName}');
      }
    });

    test('branch A data does not leak into branch B lookups', () async {
      final stockB = await products.fetchAvailability(
        warehouseId: branchB.warehouseId,
      );
      final stockA = await products.fetchAvailability(
        warehouseId: branchA.warehouseId,
      );

      expect(
        stockB['ITEM-BEER-001']!.quantityOnHand,
        isNot(stockA['ITEM-BEER-001']!.quantityOnHand),
      );
    });
  });

  group('Product carries no branch-specific data', () {
    test('Product declares only identity fields', () {
      final source = File(
        'lib/features/products/domain/product.dart',
      ).readAsStringSync();

      // Field declarations only; doc comments explaining why price and stock
      // are absent must not count as fields.
      final declared = RegExp(r'^  final \w+ (\w+);', multiLine: true)
          .allMatches(source)
          .map((match) => match.group(1)!)
          .toSet();

      expect(declared, {
        'id',
        'sku',
        'name',
        'categoryId',
        'isAlcoholic',
        'isActive',
      });
    });

    test('no domain file imports Flutter or Riverpod', () {
      final domainFiles = Directory('lib/features')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.contains('/domain/'))
          .where((file) => file.path.endsWith('.dart'))
          .toList();

      expect(domainFiles, isNotEmpty, reason: 'no domain files discovered');

      for (final file in domainFiles) {
        final source = file.readAsStringSync();
        expect(
          source.contains('package:flutter'),
          isFalse,
          reason: '${file.path} imports Flutter',
        );
        expect(
          source.contains('flutter_riverpod'),
          isFalse,
          reason: '${file.path} imports Riverpod',
        );
      }
    });

    test('PosContext holds identifiers only, not configuration values', () {
      final source = File(
        'lib/features/pos_context/domain/pos_context.dart',
      ).readAsStringSync();

      final declared = RegExp(r'^  final \w+ (\w+);', multiLine: true)
          .allMatches(source)
          .map((match) => match.group(1)!)
          .toSet();

      expect(declared, {
        'companyId',
        'posProfileId',
        'warehouseId',
        'priceListId',
        'currency',
        'branchName',
      });
    });
  });
}
