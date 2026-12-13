import 'finance_category.dart';
import 'finance_enums.dart';

enum FinanceCategoryEligibility {
  eligible,
  missing,
  archived,
  typeMismatch,
  notApplicable,
}

/// Checks a category snapshot for an ordinary income or expense transaction.
/// A transaction writer must load the category and check it inside the same
/// SQLite transaction as the write. Special transaction types have other rules.
FinanceCategoryEligibility evaluateOrdinaryTransactionCategory({
  required FinanceTransactionType transactionType,
  required FinanceCategory? category,
  bool allowArchived = false,
}) {
  final requiredType = switch (transactionType) {
    FinanceTransactionType.income => FinanceCategoryType.income,
    FinanceTransactionType.expense => FinanceCategoryType.expense,
    FinanceTransactionType.transfer ||
    FinanceTransactionType.balanceAdjustment ||
    FinanceTransactionType.expenseRefund ||
    FinanceTransactionType.incomeReversal => null,
  };
  if (requiredType == null) {
    return FinanceCategoryEligibility.notApplicable;
  }
  if (category == null) {
    return FinanceCategoryEligibility.missing;
  }
  if (category.isArchived && !allowArchived) {
    return FinanceCategoryEligibility.archived;
  }
  return category.type == requiredType
      ? FinanceCategoryEligibility.eligible
      : FinanceCategoryEligibility.typeMismatch;
}
