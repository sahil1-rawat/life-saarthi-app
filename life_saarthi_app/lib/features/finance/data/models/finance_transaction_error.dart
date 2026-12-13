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
}

class FinanceTransactionError implements Exception {
  const FinanceTransactionError(this.issue);

  final FinanceTransactionIssue issue;

  @override
  String toString() => 'Finance transaction operation failed: ${issue.name}';
}
