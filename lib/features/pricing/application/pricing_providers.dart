import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_pricing_service.dart';
import '../domain/pricing_service.dart';

/// Source of unit prices for a given price list.
///
/// The catalogue layer resolves prices through this provider and passes the
/// resulting `Money` into the cart, which is what keeps cart mutations
/// synchronous.
final pricingServiceProvider = Provider<PricingService>(
  (ref) => const MockPricingService(),
);
