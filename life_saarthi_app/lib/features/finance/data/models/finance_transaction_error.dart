enum FinanceTransactionIssue {
  duplicate,
  missing,
  stale,
  deleted,
  immutableType,
  unsupportedType,
  accountMissing,
  accountArchived,
  categoryMissing,
  categoryArchived,
  categoryTypeMismatch,
  beforeOpeningDate,
  futureDate,
  referenced,
  balanceUnavailable,
  balanceOutOfRange,

  /// The referenced original entry is not eligible for this correction
  /// (wrong direction, or a transfer/adjustment/correction original).
  ineligibleOriginal,

  /// The correction must stay on the original entry's account.
  accountMismatch,

  /// Cumulative refunds/reversals would exceed the original amount.
  correctionLimitExceeded,
}

class FinanceTransactionError implements Exception {
  const FinanceTransactionError(this.issue);

  final FinanceTransactionIssue issue;

  @override
  String toString() => 'Finance transaction operation failed: ${issue.name}';
}
