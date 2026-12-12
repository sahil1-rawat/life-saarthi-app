import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_account.dart';
import '../models/finance_category.dart';
import '../models/finance_category_eligibility.dart';
import '../models/finance_enums.dart';
import '../models/finance_transaction.dart';
import '../models/finance_transaction_error.dart';

class FinanceTransactionRepository {
  FinanceTransactionRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  static const _table = FinanceSchema.transactionsTable;
  final DatabaseService _databaseService;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  /// Reuse the supplied ID when retrying the same create command.
  Future<FinanceTransaction> createTransaction(FinanceTransaction draft) async {
    _requireOrdinary(draft.type);
    return _runOperation(
      (db) => db.transaction((txn) async {
        if (await _findRow(txn, _table, draft.id) != null) {
          throw const FinanceTransactionError(
            FinanceTransactionIssue.duplicate,
          );
        }
        final account = await _requireEligibleReferences(txn, draft);
        _requireOpeningDate(draft, account);
        final now = FinanceDateUtils.encodeTimestamp(_clock());
        final values = draft.toMap()
          ..['created_at_ms'] = now
          ..['updated_at_ms'] = now;
        final saved = FinanceTransaction.fromMap(values);
        await txn.insert(
          _table,
          values,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
        return saved;
      }),
    );
  }

  /// The draft carries the original version returned by a prior read.
  Future<FinanceTransaction> updateTransaction(FinanceTransaction draft) async {
    _requireOrdinary(draft.type);
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findRow(txn, _table, draft.id);
        if (row == null) {
          throw const FinanceTransactionError(FinanceTransactionIssue.missing);
        }
        final original = FinanceTransaction.fromMap(row);
        _requireOrdinary(original.type);
        final version = original.updatedAt.millisecondsSinceEpoch;
        if (draft.updatedAt.millisecondsSinceEpoch != version) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        if (draft.type != original.type) {
          throw const FinanceTransactionError(
            FinanceTransactionIssue.immutableType,
          );
        }

        final reassigned = draft.accountId != original.accountId;
        final redated =
            draft.transactionDate.millisecondsSinceEpoch !=
            original.transactionDate.millisecondsSinceEpoch;
        final financialChange =
            reassigned ||
            redated ||
            draft.categoryId != original.categoryId ||
            draft.amountPaise != original.amountPaise;
        if (!financialChange && draft.note == original.note) return original;

        if (financialChange) {
          final originalAccount = await _requireEligibleReferences(
            txn,
            original,
          );
          final dependent = await txn.query(
            _table,
            columns: ['id'],
            where: 'reference_transaction_id = ?',
            whereArgs: [original.id],
            limit: 1,
          );
          if (dependent.isNotEmpty) {
            throw const FinanceTransactionError(
              FinanceTransactionIssue.referenced,
            );
          }
          final target = reassigned || draft.categoryId != original.categoryId
              ? await _requireEligibleReferences(txn, draft)
              : originalAccount;
          if (reassigned || redated) _requireOpeningDate(draft, target);
        }

        final now = FinanceDateUtils.encodeTimestamp(_clock());
        final changes = <String, Object?>{
          if (financialChange) ...{
            'account_id': draft.accountId,
            'category_id': draft.categoryId,
            'amount_paise': draft.amountPaise,
            'transaction_date_ms': draft.transactionDate.millisecondsSinceEpoch,
          },
          'note': draft.note,
          'updated_at_ms': now > version ? now : version + 1,
        };
        final saved = FinanceTransaction.fromMap({...row, ...changes});
        final changed = await txn.update(
          _table,
          changes,
          where: 'id = ? AND updated_at_ms = ?',
          whereArgs: [original.id, version],
        );
        if (changed != 1) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        return saved;
      }),
    );
  }

  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('The Finance transaction session has ended.');
    }
    return _databaseService.runOperation(operation);
  }

  static Future<Map<String, Object?>?> _findRow(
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
    return rows.singleOrNull;
  }

  static bool _isOrdinary(FinanceTransactionType type) =>
      type == FinanceTransactionType.income ||
      type == FinanceTransactionType.expense;

  static void _requireOrdinary(FinanceTransactionType type) {
    if (!_isOrdinary(type)) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
  }

  static Future<FinanceAccount> _requireEligibleReferences(
    Transaction txn,
    FinanceTransaction draft,
  ) async {
    final accountRow = await _findRow(
      txn,
      FinanceSchema.accountsTable,
      draft.accountId,
    );
    if (accountRow == null) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.accountMissing,
      );
    }
    final account = FinanceAccount.fromMap(accountRow);
    if (account.isArchived) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.accountArchived,
      );
    }
    final categoryRow = await _findRow(
      txn,
      FinanceSchema.categoriesTable,
      draft.categoryId!,
    );
    final status = evaluateOrdinaryTransactionCategory(
      transactionType: draft.type,
      category: categoryRow == null
          ? null
          : FinanceCategory.fromMap(categoryRow),
    );
    switch (status) {
      case FinanceCategoryEligibility.eligible:
        return account;
      case FinanceCategoryEligibility.missing:
        throw const FinanceTransactionError(
          FinanceTransactionIssue.categoryMissing,
        );
      case FinanceCategoryEligibility.archived:
        throw const FinanceTransactionError(
          FinanceTransactionIssue.categoryArchived,
        );
      case FinanceCategoryEligibility.typeMismatch:
        throw const FinanceTransactionError(
          FinanceTransactionIssue.categoryTypeMismatch,
        );
      case FinanceCategoryEligibility.notApplicable:
        throw const FinanceTransactionError(
          FinanceTransactionIssue.unsupportedType,
        );
    }
  }

  static void _requireOpeningDate(
    FinanceTransaction draft,
    FinanceAccount account,
  ) {
    if (FinanceDateUtils.localDate(
      draft.transactionDate,
    ).isBefore(account.openingBalanceDate)) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.beforeOpeningDate,
      );
    }
  }
}
