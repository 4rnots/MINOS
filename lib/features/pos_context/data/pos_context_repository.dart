import '../domain/pos_context.dart';

/// Provides the POS contexts a terminal is allowed to operate in.
///
/// The prototype returns hand-written mock contexts. A later implementation
/// will read ERPNext `POS Profile` records for the signed-in user, which is
/// why this is an interface and not a hardcoded list in the domain.
abstract class PosContextRepository {
  /// Returns the contexts available on this device.
  ///
  /// Typically one per store the cashier is assigned to. Returns an empty
  /// list when nothing is configured, which callers must treat as a
  /// blocking setup error rather than defaulting to an arbitrary branch.
  Future<List<PosContext>> fetchAvailableContexts();

  /// Returns the context the terminal should start in.
  ///
  /// Returns `null` when no context is configured. Returning a fabricated
  /// default would risk selling at another store's prices, so absence is
  /// signalled rather than papered over.
  Future<PosContext?> fetchDefaultContext();
}
