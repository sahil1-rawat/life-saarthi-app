import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_budget.dart';
import '../models/finance_enums.dart';

class FinanceBudgetRepository {
  FinanceBudgetRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _database = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _database;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;
  static const _table = FinanceSchema.budgetsTable;

  Future<List<FinanceBudget>> getBudgets(DateTime month) async {
    final key = _monthKey(month);
    return _run((db) => _readMonth(db, key));
  }

  /// Reads both the limits and spending from one local database snapshot.
  Future<List<FinanceBudgetProgress>> getProgress(DateTime month) async {
    final key = _monthKey(month);
    final bounds = FinanceDateUtils.localMonthBounds(month);
    final dates = FinanceSchema.transactionDateBounds(
      fromInclusive: bounds.fromInclusive,
      beforeExclusive: bounds.beforeExclusive,
    );
    return _run(
      (db) => db.transaction((txn) async {
        final budgets = await _readMonth(txn, key);
        if (budgets.isEmpty) return const <FinanceBudgetProgress>[];
        final hasOverall = budgets.any((budget) => budget.isOverall);
        var overall = BigInt.zero;
        final expenses = <String, BigInt>{
          for (final budget in budgets) ?budget.categoryId: BigInt.zero,
        };
        final cursor = await txn.queryCursor(
          FinanceSchema.transactionsTable,
          columns: ['transaction_type', 'category_id', 'amount_paise'],
          where: [
            'transaction_type IN (?, ?)',
            FinanceSchema.liveTransactions,
            ...dates.conditions,
          ].join(' AND '),
          whereArgs: [
            FinanceTransactionType.expense.name,
            FinanceTransactionType.expenseRefund.name,
            ...dates.arguments,
          ],
          bufferSize: 128,
        );
        try {
          while (await cursor.moveNext()) {
            final row = cursor.current;
            final amount = BigInt.from(row['amount_paise'] as int);
            // Event-period netting (proposal section 18): refunds in the
            // budget month reduce eligible spending; they are never income.
            final signed =
                row['transaction_type'] ==
                    FinanceTransactionType.expenseRefund.name
                ? -amount
                : amount;
            if (hasOverall) overall += signed;
            final category = row['category_id'] as String;
            if (expenses[category] case final subtotal?) {
              expenses[category] = subtotal + signed;
            }
          }
        } finally {
          await cursor.close();
        }
        // A refund larger than the month's spending zeros the consumption
        // rather than reporting negative spending; the excess stays visible
        // in history, reports and balances (section 18).
        final progress = <FinanceBudgetProgress>[];
        for (final budget in budgets) {
          final spent = budget.isOverall
              ? overall
              : expenses[budget.categoryId]!;
          progress.add(
            FinanceBudgetProgress(
              budget: budget,
              spentPaise: spent.isNegative ? BigInt.zero : spent,
            ),
          );
        }
        return List.unmodifiable(progress);
      }),
    );
  }

  static Future<List<FinanceBudget>> _readMonth(
    DatabaseExecutor db,
    String key,
  ) async {
    final rows = await db.query(
      _table,
      where: 'month_start = ?',
      whereArgs: [key],
      orderBy: 'id',
    );
    return List.unmodifiable(rows.map(FinanceBudget.fromMap));
  }

  Future<FinanceBudget> createBudget({
    required String id,
    required DateTime month,
    required int limitPaise,
    String? categoryId,
  }) async {
    if (id.trim().isEmpty) throw ArgumentError('A budget ID is required.');
    _validateLimit(limitPaise);
    final key = _monthKey(month);
    return _run(
      (db) => db.transaction((txn) async {
        final existing = await _byId(txn, id);
        if (existing != null) {
          final original = FinanceBudget.fromMap(existing);
          if (_monthKey(original.month) == key &&
              original.categoryId == categoryId &&
              original.limitPaise == limitPaise &&
              !original.isArchived) {
            return original;
          }
          throw const FinanceBudgetError(FinanceBudgetIssue.duplicateId);
        }

        final now = _clock();
        _requireCurrentMonth(key, now);
        final slot = await txn.query(
          _table,
          columns: ['id'],
          where: categoryId == null
              ? 'month_start = ? AND category_id IS NULL'
              : 'month_start = ? AND category_id = ?',
          whereArgs: [key, ?categoryId],
          limit: 1,
        );
        if (slot.isNotEmpty) {
          throw const FinanceBudgetError(FinanceBudgetIssue.duplicateSlot);
        }
        if (categoryId != null) await _requireCategory(txn, categoryId);
        final timestamp = FinanceDateUtils.encodeTimestamp(now);
        final values = <String, Object?>{
          'id': id,
          'month_start': key,
          'category_id': categoryId,
          'limit_paise': limitPaise,
          'is_archived': 0,
          'created_at_ms': timestamp,
          'updated_at_ms': timestamp,
        };
        await txn.insert(_table, values);
        return FinanceBudget.fromMap(values);
      }),
    );
  }

  Future<FinanceBudget> updateLimit(
    String id, {
    required int limitPaise,
    required DateTime expectedUpdatedAt,
  }) async {
    _validateLimit(limitPaise);
    return _mutate(id, expectedUpdatedAt, (_, original) async {
      if (original.isArchived) {
        throw const FinanceBudgetError(FinanceBudgetIssue.archived);
      }
      return original.limitPaise == limitPaise
          ? {}
          : {'limit_paise': limitPaise};
    });
  }

  Future<FinanceBudget> setArchived(
    String id, {
    required bool archived,
    required DateTime expectedUpdatedAt,
  }) => _mutate(id, expectedUpdatedAt, (txn, original) async {
    if (archived == original.isArchived) return {};
    if (original.categoryId case final category? when !archived) {
      await _requireCategory(txn, category);
    }
    return {'is_archived': archived ? 1 : 0};
  });

  Future<FinanceBudget> _mutate(
    String id,
    DateTime expectedUpdatedAt,
    Future<Map<String, Object?>> Function(Transaction, FinanceBudget) changes,
  ) => _run(
    (db) => db.transaction((txn) async {
      final row = await _byId(txn, id);
      if (row == null) {
        throw const FinanceBudgetError(FinanceBudgetIssue.missing);
      }
      final original = FinanceBudget.fromMap(row);
      final version = original.updatedAt.millisecondsSinceEpoch;
      if (expectedUpdatedAt.millisecondsSinceEpoch != version) {
        throw const FinanceBudgetError(FinanceBudgetIssue.stale);
      }
      final now = _clock();
      _requireCurrentMonth(_monthKey(original.month), now);
      final update = await changes(txn, original);
      if (update.isEmpty) return original;
      final timestamp = FinanceDateUtils.encodeTimestamp(now);
      update['updated_at_ms'] = timestamp > version ? timestamp : version + 1;
      final changed = await txn.update(
        _table,
        update,
        where: 'id = ? AND updated_at_ms = ?',
        whereArgs: [id, version],
      );
      if (changed != 1) {
        throw const FinanceBudgetError(FinanceBudgetIssue.stale);
      }
      return FinanceBudget.fromMap({...row, ...update});
    }),
  );

  static Future<Map<String, Object?>?> _byId(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.firstOrNull;
  }

  static Future<void> _requireCategory(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      FinanceSchema.categoriesTable,
      columns: ['id'],
      where: 'id = ? AND category_type = ? AND is_archived = 0',
      whereArgs: [id, FinanceCategoryType.expense.name],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const FinanceBudgetError(FinanceBudgetIssue.ineligibleCategory);
    }
  }

  static String _monthKey(DateTime date) =>
      FinanceDateUtils.encodeDate(FinanceDateUtils.monthStart(date));

  static void _requireCurrentMonth(String key, DateTime now) {
    if (key != _monthKey(now.toLocal())) {
      throw const FinanceBudgetError(FinanceBudgetIssue.readOnlyMonth);
    }
  }

  static void _validateLimit(int paise) {
    if (paise < 1 || paise > MoneyUtils.maxAbsPaise) {
      throw const FinanceBudgetError(FinanceBudgetIssue.invalidLimit);
    }
  }

  Future<T> _run<T>(Future<T> Function(Database) operation) async {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('The Finance budget session has ended.');
    }
    return _database.runOperation(operation);
  }
}
