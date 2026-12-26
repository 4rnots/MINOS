import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_product_repository.dart';
import '../data/product_repository.dart';

/// Source of products and stock availability.
///
/// Prototype wiring uses the mock catalogue. Swapping this override for an
/// ERPNext-backed implementation is the seam that replaces mock data without
/// touching the catalogue UI or the cart.
final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => const MockProductRepository(),
);
