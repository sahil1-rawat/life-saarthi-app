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
