import '../../utils/finance_date_utils.dart';

class FinanceBudget {
  const FinanceBudget({
    required this.id,
    required this.month,
    required this.categoryId,
    required this.limitPaise,
    required this.isArchived,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final DateTime month;
  final String? categoryId;
  final int limitPaise;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOverall => categoryId == null;

  factory FinanceBudget.fromMap(Map<String, Object?> row) => FinanceBudget(
    id: row['id'] as String,
    month: FinanceDateUtils.decodeDate(row['month_start'] as String),
    categoryId: row['category_id'] as String?,
    limitPaise: row['limit_paise'] as int,
    isArchived: row['is_archived'] == 1,
    createdAt: FinanceDateUtils.decodeTimestamp(row['created_at_ms'] as int),
    updatedAt: FinanceDateUtils.decodeTimestamp(row['updated_at_ms'] as int),
  );
}

enum FinanceBudgetIssue {
  invalidLimit,
  readOnlyMonth,
  ineligibleCategory,
  duplicateSlot,
  duplicateId,
  missing,
  stale,
  archived,
}

class FinanceBudgetError implements Exception {
  const FinanceBudgetError(this.issue);

  final FinanceBudgetIssue issue;

  @override
  String toString() => 'Budget operation failed: ${issue.name}';
}

enum FinanceBudgetStatus { withinLimit, nearLimit, limitReached, overspent }

class FinanceBudgetProgress {
  const FinanceBudgetProgress({required this.budget, required this.spentPaise});

  final FinanceBudget budget;
  final BigInt spentPaise;

  BigInt get remainingPaise => BigInt.from(budget.limitPaise) - spentPaise;

  FinanceBudgetStatus get status {
    final limit = BigInt.from(budget.limitPaise);
    if (spentPaise > limit) return FinanceBudgetStatus.overspent;
    if (spentPaise == limit) return FinanceBudgetStatus.limitReached;
    if (spentPaise * BigInt.from(5) >= limit * BigInt.from(4)) {
      return FinanceBudgetStatus.nearLimit;
    }
    return FinanceBudgetStatus.withinLimit;
  }
}
