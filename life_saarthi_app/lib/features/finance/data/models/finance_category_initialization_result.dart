enum FinanceCategoryInitializationOutcome {
  inserted,
  alreadyInitialized,
  activeNameConflict,
  archivedNameConflict,
  incompatibleId,
}

/// The committed outcome of an explicit default category initialization.
final class FinanceCategoryInitializationResult {
  FinanceCategoryInitializationResult(
    Map<String, FinanceCategoryInitializationOutcome> outcomesById,
  ) : outcomesById = Map.unmodifiable(outcomesById);

  /// One outcome per catalog ID, in catalog order.
  final Map<String, FinanceCategoryInitializationOutcome> outcomesById;
}
