enum FinanceTransactionIssue {
  duplicate,
  missing,
  stale,
  immutableType,
  unsupportedType,
  accountMissing,
  accountArchived,
  categoryMissing,
  categoryArchived,
  categoryTypeMismatch,
  beforeOpeningDate,
  referenced,
}

class FinanceTransactionError implements Exception {
  const FinanceTransactionError(this.issue);

  final FinanceTransactionIssue issue;

  @override
  String toString() => 'Finance transaction operation failed: ${issue.name}';
}
