import 'package:flutter_test/flutter_test.dart';
import 'package:minos/core/money.dart';
import 'package:minos/features/pricing/data/mock_pricing_service.dart';
import 'package:minos/features/pricing/domain/price_list.dart';
import 'package:minos/features/pricing/domain/pricing_service.dart';

void main() {
  late PricingService pricing;

  setUp(() {
    pricing = const MockPricingService();
  });

  group('default price list', () {
    test('exposes a default list', () async {
      final list = await pricing.defaultPriceList();
      expect(list.id, MockPricingService.retailList.id);
      expect(list.isDefault, isTrue);
      expect(list.currency, 'IDR');
      expect(list.type, PriceListType.selling);
    });
  });

  group('priceFor', () {
    test('returns the retail price for a priced product', () async {
      final price = await pricing.priceFor(
        productId: 'ITEM-BEER-001',
        priceListId: MockPricingService.retailList.id,
      );
      expect(price, const Money.minor(28000));
    });

    test('returns a different amount on the member list', () async {
      final retail = await pricing.priceFor(
        productId: 'ITEM-BEER-001',
        priceListId: MockPricingService.retailList.id,
      );
      final member = await pricing.priceFor(
        productId: 'ITEM-BEER-001',
        priceListId: MockPricingService.memberList.id,
      );
      expect(retail, isNot(member));
      expect(member! < retail!, isTrue);
    });

    test('returns null when the product has no price on the list', () async {
      final price = await pricing.priceFor(
        productId: 'ITEM-SOFT-003',
        priceListId: MockPricingService.memberList.id,
      );
      expect(price, isNull);
    });

    test('returns null for an unknown product', () async {
      final price = await pricing.priceFor(
        productId: 'ITEM-DOES-NOT-EXIST',
        priceListId: MockPricingService.retailList.id,
      );
      expect(price, isNull);
    });

    test('discontinued product has no price on any list', () async {
      for (final list in MockPricingService.priceLists) {
        final price = await pricing.priceFor(
          productId: 'ITEM-SOFT-004',
          priceListId: list.id,
        );
        expect(price, isNull, reason: 'unexpected price on ${list.id}');
      }
    });
  });

  group('pricesForProducts', () {
    test('returns only products that have a price', () async {
      final prices = await pricing.pricesForProducts(
        productIds: const [
          'ITEM-BEER-001',
          'ITEM-SOFT-003',
          'ITEM-DOES-NOT-EXIST',
        ],
        priceListId: MockPricingService.retailList.id,
      );

      expect(prices.keys, containsAll(['ITEM-BEER-001', 'ITEM-SOFT-003']));
      expect(prices.containsKey('ITEM-DOES-NOT-EXIST'), isFalse);
      expect(prices['ITEM-BEER-001'], const Money.minor(28000));
    });

    test('member list omits products without a member price', () async {
      final prices = await pricing.pricesForProducts(
        productIds: const ['ITEM-BEER-001', 'ITEM-SOFT-003'],
        priceListId: MockPricingService.memberList.id,
      );

      expect(prices.containsKey('ITEM-BEER-001'), isTrue);
      expect(prices.containsKey('ITEM-SOFT-003'), isFalse);
    });

    test('empty input yields empty output', () async {
      final prices = await pricing.pricesForProducts(
        productIds: const [],
        priceListId: MockPricingService.retailList.id,
      );
      expect(prices, isEmpty);
    });

    test('result cannot be mutated by callers', () async {
      final prices = await pricing.pricesForProducts(
        productIds: const ['ITEM-BEER-001'],
        priceListId: MockPricingService.retailList.id,
      );
      expect(
        () => prices['ITEM-BEER-001'] = Money.zero,
        throwsUnsupportedError,
      );
    });
  });
}
