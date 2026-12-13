import '../../utils/finance_date_utils.dart';

class FinanceSavingsGoal {
  const FinanceSavingsGoal({
    required this.id,
    required this.name,
    required this.targetPaise,
    required this.targetDate,
    required this.isArchived,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int targetPaise;
  final DateTime? targetDate;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory FinanceSavingsGoal.fromMap(Map<String, Object?> row) {
    final date = row['target_date'] as String?;
    return FinanceSavingsGoal(
      id: row['id'] as String,
      name: row['name'] as String,
      targetPaise: row['target_paise'] as int,
      targetDate: date == null ? null : FinanceDateUtils.decodeDate(date),
      isArchived: row['is_archived'] == 1,
      createdAt: FinanceDateUtils.decodeTimestamp(row['created_at_ms'] as int),
      updatedAt: FinanceDateUtils.decodeTimestamp(row['updated_at_ms'] as int),
    );
  }
}

enum FinanceSavingsEventType { contribution, release, correction }

class FinanceSavingsEvent {
  const FinanceSavingsEvent({
    required this.id,
    required this.goalId,
    required this.type,
    required this.deltaPaise,
    required this.recordedAt,
  });

  final String id;
  final String goalId;
  final FinanceSavingsEventType type;
  final int deltaPaise;
  final DateTime recordedAt;

  factory FinanceSavingsEvent.fromMap(
    Map<String, Object?> row,
  ) => FinanceSavingsEvent(
    id: row['id'] as String,
    goalId: row['goal_id'] as String,
    type: FinanceSavingsEventType.values.byName(row['event_type'] as String),
    deltaPaise: row['delta_paise'] as int,
    recordedAt: FinanceDateUtils.decodeTimestamp(row['recorded_at_ms'] as int),
  );
}

class FinanceSavingsProgress {
  const FinanceSavingsProgress({
    required this.goal,
    required this.allocatedPaise,
  });

  final FinanceSavingsGoal goal;
  final BigInt allocatedPaise;

  BigInt get remainingPaise {
    final remaining = BigInt.from(goal.targetPaise) - allocatedPaise;
    return remaining.isNegative ? BigInt.zero : remaining;
  }
}

enum FinanceSavingsIssue {
  invalidName,
  invalidTarget,
  invalidDate,
  invalidEvent,
  duplicateId,
  missing,
  stale,
  archived,
  negativeAllocation,
}

class FinanceSavingsError implements Exception {
  const FinanceSavingsError(this.issue);

  final FinanceSavingsIssue issue;

  @override
  String toString() => 'Savings operation failed: ${issue.name}';
}
