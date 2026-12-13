import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_savings_goal.dart';

typedef FinanceSavingsCursor = ({int recordedAtMs, String id});
typedef FinanceSavingsPage = ({
  List<FinanceSavingsEvent> entries,
  FinanceSavingsCursor? next,
});

class FinanceSavingsRepository {
  FinanceSavingsRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _database = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  static const _goals = FinanceSchema.savingsGoalsTable;
  static const _events = FinanceSchema.savingsEventsTable;
  final DatabaseService _database;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  Future<FinanceSavingsGoal> createGoal({
    required String id,
    required String name,
    required int targetPaise,
    DateTime? targetDate,
  }) async {
    if (id.trim().isEmpty) {
      throw ArgumentError('A savings goal ID is required.');
    }
    final fields = _goalFields(name, targetPaise, targetDate);
    return _run(
      (db) => db.transaction((txn) async {
        final existing = await _find(txn, _goals, id);
        if (existing != null) {
          if (_unchanged(existing, fields)) {
            return FinanceSavingsGoal.fromMap(existing);
          }
          throw const FinanceSavingsError(FinanceSavingsIssue.duplicateId);
        }
        final now = _clock();
        _requireTargetDate(targetDate, now);
        final timestamp = FinanceDateUtils.encodeTimestamp(now);
        final values = <String, Object?>{
          'id': id,
          ...fields,
          'is_archived': 0,
          'created_at_ms': timestamp,
          'updated_at_ms': timestamp,
        };
        await txn.insert(_goals, values);
        return FinanceSavingsGoal.fromMap(values);
      }),
    );
  }

  Future<FinanceSavingsGoal> updateGoal(
    String id, {
    required String name,
    required int targetPaise,
    required DateTime? targetDate,
    required DateTime expectedUpdatedAt,
  }) async {
    final fields = _goalFields(name, targetPaise, targetDate);
    return _run(
      (db) => db.transaction((txn) async {
        final row = await _requireGoal(txn, id);
        final original = FinanceSavingsGoal.fromMap(row);
        _requireVersion(original, expectedUpdatedAt);
        _requireActive(original);
        if (_unchanged(row, fields)) return original;
        final now = _clock();
        if (row['target_date'] != fields['target_date']) {
          _requireTargetDate(targetDate, now);
        }
        return _updateGoal(txn, row, original, fields, now);
      }),
    );
  }

  Future<FinanceSavingsGoal> archiveGoal(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _run(
    (db) => db.transaction((txn) async {
      final row = await _requireGoal(txn, id);
      final original = FinanceSavingsGoal.fromMap(row);
      _requireVersion(original, expectedUpdatedAt);
      if (original.isArchived) return original;
      return _updateGoal(txn, row, original, {'is_archived': 1}, _clock());
    }),
  );

  Future<FinanceSavingsEvent> addEvent({
    required String id,
    required String goalId,
    required FinanceSavingsEventType type,
    required int deltaPaise,
    required DateTime expectedUpdatedAt,
  }) async {
    if (id.trim().isEmpty) {
      throw ArgumentError('A savings event ID is required.');
    }
    _requireDelta(type, deltaPaise);
    return _run(
      (db) => db.transaction((txn) async {
        final existing = await _find(txn, _events, id);
        if (existing != null) {
          final event = FinanceSavingsEvent.fromMap(existing);
          if (event.goalId == goalId &&
              event.type == type &&
              event.deltaPaise == deltaPaise) {
            return event;
          }
          throw const FinanceSavingsError(FinanceSavingsIssue.duplicateId);
        }
        final row = await _requireGoal(txn, goalId);
        final goal = FinanceSavingsGoal.fromMap(row);
        _requireVersion(goal, expectedUpdatedAt);
        _requireActive(goal);
        if (deltaPaise < 0) {
          final applied = (await _totals(txn, goalId))[goalId] ?? BigInt.zero;
          if ((applied + BigInt.from(deltaPaise)).isNegative) {
            throw const FinanceSavingsError(
              FinanceSavingsIssue.negativeAllocation,
            );
          }
        }
        final now = _clock();
        final values = <String, Object?>{
          'id': id,
          'goal_id': goalId,
          'event_type': type.name,
          'delta_paise': deltaPaise,
          'recorded_at_ms': FinanceDateUtils.encodeTimestamp(now),
        };
        await txn.insert(_events, values);
        await _updateGoal(txn, row, goal, {}, now);
        return FinanceSavingsEvent.fromMap(values);
      }),
    );
  }

  Future<List<FinanceSavingsProgress>> getGoals() => _run(
    (db) => db.transaction((txn) async {
      final rows = await txn.query(_goals, orderBy: 'name COLLATE NOCASE, id');
      if (rows.isEmpty) return const <FinanceSavingsProgress>[];
      final totals = await _totals(txn);
      return List.unmodifiable([
        for (final row in rows)
          FinanceSavingsProgress(
            goal: FinanceSavingsGoal.fromMap(row),
            allocatedPaise: totals[row['id']] ?? BigInt.zero,
          ),
      ]);
    }),
  );

  Future<FinanceSavingsProgress> getProgress(String goalId) => _run(
    (db) => db.transaction((txn) async {
      final row = await _requireGoal(txn, goalId);
      final totals = await _totals(txn, goalId);
      return FinanceSavingsProgress(
        goal: FinanceSavingsGoal.fromMap(row),
        allocatedPaise: totals[goalId] ?? BigInt.zero,
      );
    }),
  );

  Future<FinanceSavingsPage> getEvents(
    String goalId, {
    FinanceSavingsCursor? after,
    int limit = 50,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 100, 'limit');
    return _run((db) async {
      final rows = await db.query(
        _events,
        where: after == null
            ? 'goal_id = ?'
            : 'goal_id = ? AND recorded_at_ms <= ? AND (recorded_at_ms < ? OR id < ?)',
        whereArgs: [
          goalId,
          if (after != null) ...[
            after.recordedAtMs,
            after.recordedAtMs,
            after.id,
          ],
        ],
        orderBy: 'recorded_at_ms DESC, id DESC',
        limit: limit + 1,
      );
      final items = List<FinanceSavingsEvent>.unmodifiable(
        rows.take(limit).map(FinanceSavingsEvent.fromMap),
      );
      final next = rows.length > limit
          ? (
              recordedAtMs: items.last.recordedAt.millisecondsSinceEpoch,
              id: items.last.id,
            )
          : null;
      return (entries: items, next: next);
    });
  }

  static Future<Map<String, BigInt>> _totals(
    DatabaseExecutor db, [
    String? goalId,
  ]) async {
    final totals = <String, BigInt>{};
    final cursor = await db.queryCursor(
      _events,
      columns: ['goal_id', 'delta_paise'],
      where: goalId == null ? null : 'goal_id = ?',
      whereArgs: goalId == null ? null : [goalId],
      bufferSize: 128,
    );
    try {
      while (await cursor.moveNext()) {
        final row = cursor.current;
        final id = row['goal_id'] as String;
        final delta = BigInt.from(row['delta_paise'] as int);
        totals.update(id, (amount) => amount + delta, ifAbsent: () => delta);
      }
    } finally {
      await cursor.close();
    }
    return totals;
  }

  static Map<String, Object?> _goalFields(
    String name,
    int target,
    DateTime? date,
  ) {
    final normalized = name.trim();
    if (normalized.isEmpty) {
      throw const FinanceSavingsError(FinanceSavingsIssue.invalidName);
    }
    if (target < 1 || target > MoneyUtils.maxAbsPaise) {
      throw const FinanceSavingsError(FinanceSavingsIssue.invalidTarget);
    }
    return {
      'name': normalized,
      'target_paise': target,
      'target_date': date == null ? null : FinanceDateUtils.encodeDate(date),
    };
  }

  static bool _unchanged(
    Map<String, Object?> row,
    Map<String, Object?> fields,
  ) => fields.entries.every((entry) => row[entry.key] == entry.value);

  static void _requireTargetDate(DateTime? date, DateTime now) {
    if (date != null &&
        FinanceDateUtils.dateOnly(
          date,
        ).isBefore(FinanceDateUtils.localDate(now))) {
      throw const FinanceSavingsError(FinanceSavingsIssue.invalidDate);
    }
  }

  static void _requireDelta(FinanceSavingsEventType type, int delta) {
    final correctDirection = switch (type) {
      FinanceSavingsEventType.contribution => delta > 0,
      FinanceSavingsEventType.release => delta < 0,
      FinanceSavingsEventType.correction => delta != 0,
    };
    if (!correctDirection ||
        delta < -MoneyUtils.maxAbsPaise ||
        delta > MoneyUtils.maxAbsPaise) {
      throw const FinanceSavingsError(FinanceSavingsIssue.invalidEvent);
    }
  }

  static void _requireVersion(FinanceSavingsGoal goal, DateTime version) {
    if (goal.updatedAt.millisecondsSinceEpoch !=
        version.millisecondsSinceEpoch) {
      throw const FinanceSavingsError(FinanceSavingsIssue.stale);
    }
  }

  static void _requireActive(FinanceSavingsGoal goal) {
    if (goal.isArchived) {
      throw const FinanceSavingsError(FinanceSavingsIssue.archived);
    }
  }

  static Future<Map<String, Object?>> _requireGoal(
    DatabaseExecutor db,
    String id,
  ) async {
    final row = await _find(db, _goals, id);
    if (row == null) {
      throw const FinanceSavingsError(FinanceSavingsIssue.missing);
    }
    return row;
  }

  static Future<Map<String, Object?>?> _find(
    DatabaseExecutor db,
    String table,
    String id,
  ) async {
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.firstOrNull;
  }

  static Future<FinanceSavingsGoal> _updateGoal(
    Transaction txn,
    Map<String, Object?> row,
    FinanceSavingsGoal original,
    Map<String, Object?> changes,
    DateTime now,
  ) async {
    final version = original.updatedAt.millisecondsSinceEpoch;
    final timestamp = FinanceDateUtils.encodeTimestamp(now);
    final values = {
      ...changes,
      'updated_at_ms': timestamp > version ? timestamp : version + 1,
    };
    final changed = await txn.update(
      _goals,
      values,
      where: 'id = ? AND updated_at_ms = ?',
      whereArgs: [original.id, version],
    );
    if (changed != 1) {
      throw const FinanceSavingsError(FinanceSavingsIssue.stale);
    }
    return FinanceSavingsGoal.fromMap({...row, ...values});
  }

  Future<T> _run<T>(Future<T> Function(Database) operation) async {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('The Finance savings session has ended.');
    }
    return _database.runOperation(operation);
  }
}
