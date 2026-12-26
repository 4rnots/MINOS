import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_pos_context_repository.dart';
import '../data/pos_context_repository.dart';
import '../domain/pos_context.dart';

/// Source of POS context configuration.
///
/// Prototype wiring uses the mock repository. Replacing this override is the
/// single seam where an ERPNext-backed `POS Profile` source will be plugged in.
final posContextRepositoryProvider = Provider<PosContextRepository>(
  (ref) => const MockPosContextRepository(),
);

/// The contexts this terminal is allowed to operate in.
final availablePosContextsProvider = FutureProvider<List<PosContext>>(
  (ref) => ref.watch(posContextRepositoryProvider).fetchAvailableContexts(),
);

/// The POS context the terminal is currently trading under.
///
/// Intentionally has **no default**. Selling under a guessed branch would
/// mis-price goods and draw stock from the wrong warehouse, so bootstrap must
/// override this once the cashier's branch is known. Keeping the value out of
/// source also keeps branch configuration out of the codebase.
///
/// Tests and `main()` override it:
///
/// ```dart
/// ProviderScope(
///   overrides: [
///     activePosContextProvider.overrideWithValue(context),
///   ],
///   child: const MinosApp(),
/// )
/// ```
final activePosContextProvider = Provider<PosContext>(
  (ref) => throw StateError(
    'activePosContextProvider has no default. Override it at bootstrap with '
    'the POS context the terminal is trading under.',
  ),
);
