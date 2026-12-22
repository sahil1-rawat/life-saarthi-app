import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_account.dart';
import '../models/finance_category.dart';
import '../models/finance_category_eligibility.dart';
import '../models/finance_enums.dart';
import '../models/finance_transaction.dart';
import '../models/finance_transaction_error.dart';

class FinanceTransactionCursor {
  const FinanceTransactionCursor._(this._dateMs, this._id);

  final int _dateMs;
  final String _id;
}

class FinanceTransactionPage {
  const FinanceTransactionPage._(this.entries, this.next);

  final List<FinanceTransaction> entries;
  final FinanceTransactionCursor? next;
}

// A null total exceeds MoneyUtils' supported display range.
typedef FinanceTransactionTotals = ({int? incomePaise, int? expensePaise});

class FinanceTransactionRepository {
  FinanceTransactionRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  static const _table = FinanceSchema.transactionsTable;
  static const _ordinaryTypes = "transaction_type IN ('income', 'expense')";
  // History and summaries include corrections (proposal section 18): a
  // refund offsets eligible expenses and a reversal offsets eligible income
  // in the correction's own event period; neither is ever ordinary income or
  // expense. Balance adjustments stay excluded from every read path
  // (fail-closed, unchanged).
  static const _historyTypes =
      "transaction_type IN ('income', 'expense', 'expenseRefund', 'incomeReversal')";
  static const _ledgerHistoryTypes =
      "transaction_type IN ('income', 'expense', 'transfer', 'expenseRefund', 'incomeReversal')";
  final DatabaseService _databaseService;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  /// Generates the ID once. Reuse the returned draft to retry a create.
  FinanceTransaction newTransactionDraft({
    required String accountId,
    required String categoryId,
    required FinanceTransactionType type,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) {
    _requireOrdinary(type);
    final now = _clock();
    return FinanceTransaction(
      id: const Uuid().v4(),
      accountId: accountId,
      categoryId: categoryId,
      type: type,
      amountPaise: amountPaise,
      transactionDate: transactionDate,
      createdAt: now,
      updatedAt: now,
      note: note,
    );
  }

  FinanceTransaction newTransferDraft({
    required String fromAccountId,
    required String toAccountId,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) {
    final now = _clock();
    return FinanceTransaction(
      id: const Uuid().v4(),
      accountId: fromAccountId,
      destinationAccountId: toAccountId,
      type: FinanceTransactionType.transfer,
      amountPaise: amountPaise,
      transactionDate: transactionDate,
      createdAt: now,
      updatedAt: now,
      note: note,
    );
  }

  /// Generates the ID once. Reuse the returned draft to retry a create.
  FinanceTransaction newRefundDraft({
    required String accountId,
    required String categoryId,
    required String referenceTransactionId,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) {
    final now = _clock();
    return FinanceTransaction(
      id: const Uuid().v4(),
      accountId: accountId,
      categoryId: categoryId,
      referenceTransactionId: referenceTransactionId,
      type: FinanceTransactionType.expenseRefund,
      amountPaise: amountPaise,
      transactionDate: transactionDate,
      createdAt: now,
      updatedAt: now,
      note: note,
    );
  }

  /// Generates the ID once. Reuse the returned draft to retry a create.
  FinanceTransaction newReversalDraft({
    required String accountId,
    required String categoryId,
    required String referenceTransactionId,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) {
    final now = _clock();
    return FinanceTransaction(
      id: const Uuid().v4(),
      accountId: accountId,
      categoryId: categoryId,
      referenceTransactionId: referenceTransactionId,
      type: FinanceTransactionType.incomeReversal,
      amountPaise: amountPaise,
      transactionDate: transactionDate,
      createdAt: now,
      updatedAt: now,
      note: note,
    );
  }

  /// A repeated command with the same stored payload returns the committed row.
  /// The UUID belongs to the draft and is retained across uncertain retries.
  Future<FinanceTransaction> createTransfer(FinanceTransaction draft) async {
    _requireTransfer(draft);
    _requireLive(draft);
    return _runOperation(
      (db) => db.transaction((txn) => insertTransferInTransaction(txn, draft)),
    );
  }

  /// Insert a transfer inside the caller's transaction so a review
  /// recording can commit atomically with linked inbox state. Contains the
  /// former `createTransfer` transaction body verbatim: the transfer type
  /// is pinned here (the extraction boundary validates its own contract,
  /// matching [insertCorrectionInTransaction]), the duplicate-id guard with
  /// identical-retry resolution, transfer-account eligibility including
  /// the opening-date rule, and the abort-on-conflict insert.
  /// Never opens a nested transaction (sqflite's lock is non-reentrant);
  /// exceptions propagate to the caller's transaction, which rolls them
  /// back.
  Future<FinanceTransaction> insertTransferInTransaction(
    Transaction txn,
    FinanceTransaction draft,
  ) async {
    _requireTransfer(draft);
    final existing = await _findRow(txn, _table, draft.id);
    if (existing != null) {
      final saved = FinanceTransaction.fromMap(existing);
      _requireLive(saved);
      if (saved.isTransfer &&
          saved.accountId == draft.accountId &&
          saved.destinationAccountId == draft.destinationAccountId &&
          saved.amountPaise == draft.amountPaise &&
          saved.transactionDate.millisecondsSinceEpoch ==
              draft.transactionDate.millisecondsSinceEpoch &&
          saved.note == draft.note) {
        return saved;
      }
      throw const FinanceTransactionError(FinanceTransactionIssue.duplicate);
    }
    await _requireTransferAccounts(txn, draft, checkOpeningDate: true);
    final now = _writeTimestamp(draft, validateCompletedDate: true);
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
  }

  static void _requireTransfer(FinanceTransaction draft) {
    if (!draft.isTransfer) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
  }

  Future<FinanceTransaction?> getTransferById(String id) async {
    _requireNonblankId(id, 'id');
    return _runOperation((db) async {
      final row = await _findRow(db, _table, id);
      if (row == null ||
          row['deleted_at_ms'] != null ||
          row['transaction_type'] != 'transfer') {
        return null;
      }
      return FinanceTransaction.fromMap(row);
    });
  }

  Future<FinanceTransaction> updateTransfer(FinanceTransaction draft) async {
    _requireTransfer(draft);
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findRow(txn, _table, draft.id);
        if (row == null) {
          throw const FinanceTransactionError(FinanceTransactionIssue.missing);
        }
        final original = FinanceTransaction.fromMap(row);
        _requireLive(original);
        if (!original.isTransfer) {
          throw const FinanceTransactionError(
            FinanceTransactionIssue.immutableType,
          );
        }
        final version = original.updatedAt.millisecondsSinceEpoch;
        if (draft.updatedAt.millisecondsSinceEpoch != version) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        final moved =
            draft.accountId != original.accountId ||
            draft.destinationAccountId != original.destinationAccountId;
        final dateMs = draft.transactionDate.millisecondsSinceEpoch;
        final redated =
            dateMs != original.transactionDate.millisecondsSinceEpoch;
        final financial =
            moved || redated || draft.amountPaise != original.amountPaise;
        if (!financial && draft.note == original.note) return original;
        if (financial) {
          if (await _hasHistoricalDependents(txn, draft.id)) {
            throw const FinanceTransactionError(
              FinanceTransactionIssue.referenced,
            );
          }
          await _requireTransferAccounts(
            txn,
            draft,
            original: original,
            checkOpeningDate: moved || redated,
          );
        }
        final now = _writeTimestamp(draft, validateCompletedDate: financial);
        final changes = <String, Object?>{
          if (financial) ...{
            'account_id': draft.accountId,
            'destination_account_id': draft.destinationAccountId,
            'amount_paise': draft.amountPaise,
            'transaction_date_ms': dateMs,
          },
          'note': draft.note,
          'updated_at_ms': now > version ? now : version + 1,
        };
        final saved = FinanceTransaction.fromMap({...row, ...changes});
        final count = await txn.update(
          _table,
          changes,
          where: 'id = ? AND updated_at_ms = ?',
          whereArgs: [draft.id, version],
        );
        if (count != 1) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        return saved;
      }),
    );
  }

  int _writeTimestamp(
    FinanceTransaction draft, {
    required bool validateCompletedDate,
  }) {
    final now = _clock();
    if (validateCompletedDate &&
        FinanceDateUtils.isAfterLocalToday(
          draft.transactionDate.toLocal(),
          now,
        )) {
      throw const FinanceTransactionError(FinanceTransactionIssue.futureDate);
    }
    return FinanceDateUtils.encodeTimestamp(now);
  }

  static Future<void> _requireTransferAccounts(
    Transaction txn,
    FinanceTransaction draft, {
    required bool checkOpeningDate,
    bool allowArchived = false,
    FinanceTransaction? original,
  }) async {
    final proposed = {draft.accountId, draft.destinationAccountId!};
    final ids = {
      if (original != null) ...[
        original.accountId,
        original.destinationAccountId!,
      ],
      ...proposed,
    };
    for (final id in ids) {
      final account = await _requireActiveAccount(
        txn,
        id,
        allowArchived: allowArchived,
      );
      if (checkOpeningDate && proposed.contains(id)) {
        _requireOpeningDate(draft, account);
      }
    }
  }

  /// Reuse the supplied ID when retrying the same create command.
  Future<FinanceTransaction> createTransaction(FinanceTransaction draft) async {
    _requireOrdinary(draft.type);
    _requireLive(draft);
    return _runOperation(
      (db) => db.transaction((txn) => insertInTransaction(txn, draft)),
    );
  }

  /// Insert inside the caller's transaction so a recording can commit
  /// atomically with linked inbox state. Every existing validation runs
  /// here, unchanged: duplicate-id guard, account eligibility,
  /// opening-date rule, future-date validation, paise bounds and schema
  /// CHECK constraints. Never opens a nested transaction - sqflite's
  /// database lock is non-reentrant - and lets exceptions propagate to
  /// the caller's transaction, which rolls them back. Follows the
  /// established [readLedgerBalance] precedent.
  Future<FinanceTransaction> insertInTransaction(
    Transaction txn,
    FinanceTransaction draft,
  ) async {
    if (await _findRow(txn, _table, draft.id) != null) {
      throw const FinanceTransactionError(FinanceTransactionIssue.duplicate);
    }
    final account = await _requireEligibleReferences(txn, draft);
    _requireOpeningDate(draft, account);
    final now = _writeTimestamp(draft, validateCompletedDate: true);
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
  }

  /// Creates an expense refund against an eligible ordinary expense
  /// original. The refund keeps the original's account and category and
  /// may never push cumulative corrections beyond the original amount.
  Future<FinanceTransaction> createRefund(FinanceTransaction draft) async {
    _requireCorrectionType(FinanceTransactionType.expenseRefund, draft);
    _requireLive(draft);
    return _runOperation(
      (db) =>
          db.transaction((txn) => insertCorrectionInTransaction(txn, draft)),
    );
  }

  /// Creates an income reversal against an eligible ordinary income
  /// original, with the same account, category and cumulative-headroom
  /// rules as refunds.
  Future<FinanceTransaction> createReversal(FinanceTransaction draft) async {
    _requireCorrectionType(FinanceTransactionType.incomeReversal, draft);
    _requireLive(draft);
    return _runOperation(
      (db) =>
          db.transaction((txn) => insertCorrectionInTransaction(txn, draft)),
    );
  }

  /// Insert a refund or reversal inside the caller's transaction so a
  /// recording can commit atomically with linked inbox state. Every rule
  /// runs here, reusing the shared transaction-aware validation helpers:
  /// the correction type is pinned, an identical retried command resolves
  /// to the committed row (the createTransfer precedent), the original
  /// entry must exist, be live, and be the required ordinary direction
  /// (transfers, adjustments and other corrections are ineligible
  /// originals — refunding a transfer stays review-only), the correction
  /// must stay on the original's active account and category, cumulative
  /// corrections may never exceed the original amount, and the
  /// opening-date and future-date rules apply. Never opens a nested
  /// transaction; exceptions propagate to the caller's transaction, which
  /// rolls them back.
  Future<FinanceTransaction> insertCorrectionInTransaction(
    Transaction txn,
    FinanceTransaction draft,
  ) async {
    final isRefund = draft.type == FinanceTransactionType.expenseRefund;
    if (!isRefund && draft.type != FinanceTransactionType.incomeReversal) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
    final existing = await _findRow(txn, _table, draft.id);
    if (existing != null) {
      final saved = FinanceTransaction.fromMap(existing);
      _requireLive(saved);
      if (saved.type == draft.type &&
          saved.accountId == draft.accountId &&
          saved.categoryId == draft.categoryId &&
          saved.referenceTransactionId == draft.referenceTransactionId &&
          saved.amountPaise == draft.amountPaise &&
          saved.transactionDate.millisecondsSinceEpoch ==
              draft.transactionDate.millisecondsSinceEpoch &&
          saved.note == draft.note) {
        return saved;
      }
      throw const FinanceTransactionError(FinanceTransactionIssue.duplicate);
    }
    final referenceId = draft.referenceTransactionId;
    if (referenceId == null || referenceId == draft.id) {
      throw const FinanceTransactionError(FinanceTransactionIssue.missing);
    }
    final originalRow = await _findRow(txn, _table, referenceId);
    if (originalRow == null) {
      throw const FinanceTransactionError(FinanceTransactionIssue.missing);
    }
    final original = FinanceTransaction.fromMap(originalRow);
    if (original.isDeleted) {
      throw const FinanceTransactionError(FinanceTransactionIssue.deleted);
    }
    // Direction integrity: a refund offsets an expense, a reversal
    // offsets income. Any other original type (including another
    // correction) is ineligible, which also makes correction chains and
    // circular references impossible by construction.
    final originalType = isRefund
        ? FinanceTransactionType.expense
        : FinanceTransactionType.income;
    if (original.type != originalType) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.ineligibleOriginal,
      );
    }
    if (draft.accountId != original.accountId) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.accountMismatch,
      );
    }
    final account = await _requireActiveAccount(txn, draft.accountId);
    if (draft.categoryId != original.categoryId) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.categoryTypeMismatch,
      );
    }
    await _requireEligibleReferences(txn, draft, categoryType: originalType);
    _requireOpeningDate(draft, account);
    await _requireCorrectionHeadroom(txn, draft, original);
    final now = _writeTimestamp(draft, validateCompletedDate: true);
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
  }

  /// Cumulative refunds/reversals may never exceed the original amount.
  /// Only live corrections consume headroom: a trashed correction frees its
  /// amount (otherwise a fully-used refund could never be replaced), and
  /// restoring a correction re-checks headroom with the trashed rows
  /// excluded, so live corrections can never exceed the original amount
  /// across trash/restore sequences. SQLite serializes writers, so this
  /// check-then-insert stays atomic inside the caller's transaction.
  static Future<void> _requireCorrectionHeadroom(
    Transaction txn,
    FinanceTransaction draft,
    FinanceTransaction original,
  ) async {
    final used = BigInt.from(
      await _sumCorrectionPaise(txn, original.id, draft.type),
    );
    final limit = BigInt.from(original.amountPaise);
    if (used + BigInt.from(draft.amountPaise) > limit) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.correctionLimitExceeded,
      );
    }
  }

  /// Restoring a correction re-validates every creation rule against the
  /// current ledger state (fail-closed): the original must still exist, be
  /// live, and carry the required ordinary direction; account and category
  /// eligibility follow the other restore paths (archived-tolerant); the
  /// opening-date rule applies; and the cumulative headroom is re-checked
  /// with trashed rows excluded, so live corrections can never exceed the
  /// original amount across trash/restore sequences.
  static Future<void> _requireCorrectionRestorable(
    Transaction txn,
    FinanceTransaction correction,
  ) async {
    final referenceId = correction.referenceTransactionId;
    if (referenceId == null) {
      throw const FinanceTransactionError(FinanceTransactionIssue.missing);
    }
    final originalRow = await _findRow(txn, _table, referenceId);
    if (originalRow == null) {
      throw const FinanceTransactionError(FinanceTransactionIssue.missing);
    }
    final original = FinanceTransaction.fromMap(originalRow);
    _requireLive(original);
    final requiredType = correction.type == FinanceTransactionType.expenseRefund
        ? FinanceTransactionType.expense
        : FinanceTransactionType.income;
    if (original.type != requiredType) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.ineligibleOriginal,
      );
    }
    final account = await _requireEligibleReferences(
      txn,
      correction,
      allowArchived: true,
      categoryType: requiredType,
    );
    _requireOpeningDate(correction, account);
    await _requireCorrectionHeadroom(txn, correction, original);
  }

  static void _requireCorrectionType(
    FinanceTransactionType expected,
    FinanceTransaction draft,
  ) {
    if (draft.type != expected) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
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
        _requireLive(original);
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
          if (await _hasHistoricalDependents(txn, original.id)) {
            throw const FinanceTransactionError(
              FinanceTransactionIssue.referenced,
            );
          }
          final target = reassigned || draft.categoryId != original.categoryId
              ? await _requireEligibleReferences(txn, draft)
              : originalAccount;
          if (reassigned || redated) _requireOpeningDate(draft, target);
        }

        final now = _writeTimestamp(
          draft,
          validateCompletedDate: financialChange,
        );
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

  /// Returns an ordinary transaction by exact ID, including archived references.
  Future<FinanceTransaction?> getTransactionById(String id) async {
    _requireNonblankId(id, 'id');
    return _runOperation((db) async {
      final rows = await db.query(
        _table,
        where:
            'id = ? AND $_ordinaryTypes AND ${FinanceSchema.liveTransactions}',
        whereArgs: [id],
        limit: 1,
      );
      final row = rows.singleOrNull;
      return row == null ? null : FinanceTransaction.fromMap(row);
    });
  }

  Future<FinanceTransaction> deleteTransaction(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _setDeleted(id, expectedUpdatedAt, deleted: true);

  Future<FinanceTransaction> restoreTransaction(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _setDeleted(id, expectedUpdatedAt, deleted: false);

  Future<FinanceTransaction> _setDeleted(
    String id,
    DateTime expectedUpdatedAt, {
    required bool deleted,
  }) async {
    _requireNonblankId(id, 'id');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findRow(txn, _table, id);
        if (row == null) {
          throw const FinanceTransactionError(FinanceTransactionIssue.missing);
        }
        final original = FinanceTransaction.fromMap(row);
        // Transfers and corrections are deletable; balance adjustments
        // remain unsupported (fail-closed, unchanged).
        if (!original.isTransfer && !original.isReversal) {
          _requireOrdinary(original.type);
        }
        final version = original.updatedAt.millisecondsSinceEpoch;
        if (expectedUpdatedAt.millisecondsSinceEpoch != version) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        if (original.isDeleted == deleted) return original;
        if (deleted) {
          if (await _hasHistoricalDependents(txn, id)) {
            throw const FinanceTransactionError(
              FinanceTransactionIssue.referenced,
            );
          }
        } else if (original.isTransfer) {
          await _requireTransferAccounts(
            txn,
            original,
            checkOpeningDate: true,
            allowArchived: true,
          );
        } else if (original.isReversal) {
          await _requireCorrectionRestorable(txn, original);
        } else {
          final account = await _requireEligibleReferences(
            txn,
            original,
            allowArchived: true,
          );
          _requireOpeningDate(original, account);
        }
        final now = _writeTimestamp(original, validateCompletedDate: !deleted);
        final changes = <String, Object?>{
          'deleted_at_ms': deleted ? now : null,
          'updated_at_ms': now > version ? now : version + 1,
        };
        final updated = await txn.update(
          _table,
          changes,
          where: 'id = ? AND updated_at_ms = ?',
          whereArgs: [id, version],
        );
        if (updated != 1) {
          throw const FinanceTransactionError(FinanceTransactionIssue.stale);
        }
        return FinanceTransaction.fromMap({...row, ...changes});
      }),
    );
  }

  static void _requireLive(FinanceTransaction transaction) {
    if (transaction.isDeleted) {
      throw const FinanceTransactionError(FinanceTransactionIssue.deleted);
    }
  }

  Future<FinanceTransactionPage> getDeletedHistory({
    FinanceTransactionCursor? after,
    int limit = 50,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 100, 'limit');
    return _runOperation((db) async {
      final rows = await db.query(
        _table,
        where:
            // Deleted corrections stay restorable and visible (proposal
            // section 18); balance adjustments remain out (unchanged).
            'deleted_at_ms IS NOT NULL AND $_ledgerHistoryTypes'
            '${after == null ? '' : ' AND deleted_at_ms <= ? AND (deleted_at_ms < ? OR id < ?)'}',
        whereArgs: after == null
            ? null
            : [after._dateMs, after._dateMs, after._id],
        orderBy: 'deleted_at_ms DESC, id DESC',
        limit: limit + 1,
      );
      final entries = List<FinanceTransaction>.unmodifiable(
        rows.take(limit).map(FinanceTransaction.fromMap),
      );
      final next = rows.length > limit
          ? FinanceTransactionCursor._(
              entries.last.deletedAt!.millisecondsSinceEpoch,
              entries.last.id,
            )
          : null;
      return FinanceTransactionPage._(entries, next);
    });
  }

  /// Checks whether existing rows restrict the transaction to note edits.
  Future<bool> hasHistoricalDependents(String id) async {
    _requireNonblankId(id, 'id');
    return _runOperation((db) => _hasHistoricalDependents(db, id));
  }

  /// Read-only correction headroom (AT-06 sub-step 5): the total of LIVE
  /// corrections referencing [originalId] of [correctionType]. A trashed
  /// correction frees its amount (the same liveness rule the write path
  /// enforces), so this figure plus a new correction can never exceed the
  /// original amount. Presentation-only: the authoritative enforcement
  /// remains the in-transaction check in the creation/restore paths.
  Future<int> getCorrectionAppliedPaise(
    String originalId,
    FinanceTransactionType correctionType,
  ) async {
    _requireNonblankId(originalId, 'originalId');
    if (correctionType != FinanceTransactionType.expenseRefund &&
        correctionType != FinanceTransactionType.incomeReversal) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
    return _runOperation(
      (db) => _sumCorrectionPaise(db, originalId, correctionType),
    );
  }

  static Future<int> _sumCorrectionPaise(
    DatabaseExecutor db,
    String originalId,
    FinanceTransactionType correctionType,
  ) async {
    final rows = await db.query(
      _table,
      columns: ['COALESCE(SUM(amount_paise), 0) AS total_paise'],
      where:
          'reference_transaction_id = ? AND transaction_type = ? '
          'AND deleted_at_ms IS NULL',
      whereArgs: [originalId, correctionType.name],
    );
    return rows.single['total_paise'] as int;
  }

  static Future<bool> _hasHistoricalDependents(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(
      _table,
      columns: ['id'],
      where: 'reference_transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Reads the next page using the same filters and an optional prior cursor.
  ///
  /// A page has no snapshot dependency on earlier requests. An intervening edit
  /// can move a row across the cursor, so refresh from the first page when the
  /// caller knows the data changed. For local-day ranges, convert each calendar
  /// boundary independently to UTC, including across daylight-saving changes.
  Future<FinanceTransactionPage> getHistory({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
    FinanceTransactionCursor? after,
    int limit = 50,
    bool includeTransfers = false,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 100, 'limit');
    final predicates = _historyPredicates(
      accountId: accountId,
      categoryId: categoryId,
      type: type,
      fromInclusive: fromInclusive,
      beforeExclusive: beforeExclusive,
      search: search,
      includeTransfers: includeTransfers,
    );
    final conditions = [
      ...predicates.conditions,
      if (after != null)
        'transaction_date_ms <= ? AND (transaction_date_ms < ? OR id < ?)',
    ];
    final arguments = <Object>[
      ...predicates.arguments,
      if (after != null) ...[after._dateMs, after._dateMs, after._id],
    ];
    return _runOperation((db) async {
      final rows = await db.query(
        _table,
        where: conditions.join(' AND '),
        whereArgs: arguments,
        orderBy: 'transaction_date_ms DESC, id DESC',
        limit: limit + 1,
      );
      final entries = List<FinanceTransaction>.unmodifiable(
        rows.take(limit).map(FinanceTransaction.fromMap),
      );
      final next = rows.length > limit
          ? FinanceTransactionCursor._(
              entries.last.transactionDate.millisecondsSinceEpoch,
              entries.last.id,
            )
          : null;
      return FinanceTransactionPage._(entries, next);
    });
  }

  static ({List<String> conditions, List<Object> arguments})
  _historyPredicates({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
    bool includeTransfers = false,
  }) {
    if (accountId != null) _requireNonblankId(accountId, 'accountId');
    if (categoryId != null) _requireNonblankId(categoryId, 'categoryId');
    if (type != null && !_isQueryableHistoryType(type, includeTransfers)) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
    final dates = FinanceSchema.transactionDateBounds(
      fromInclusive: fromInclusive,
      beforeExclusive: beforeExclusive,
    );
    final term = search?.trim() ?? '';
    final destinationSearch = includeTransfers
        ? 'EXISTS (SELECT 1 FROM ${FinanceSchema.accountsTable} AS destination '
              'WHERE destination.id = $_table.destination_account_id AND instr(lower(destination.name), lower(?)) > 0) OR '
        : '';
    final conditions = [
      FinanceSchema.liveTransactions,
      if (type == null)
        includeTransfers ? _ledgerHistoryTypes : _historyTypes
      else
        'transaction_type = ?',
      if (accountId != null)
        includeTransfers
            ? '(account_id = ? OR destination_account_id = ?)'
            : 'account_id = ?',
      if (categoryId != null) 'category_id = ?',
      ...dates.conditions,
      if (term.isNotEmpty)
        '(instr(lower(coalesce(note, \'\')), lower(?)) > 0 OR '
            'EXISTS (SELECT 1 FROM ${FinanceSchema.accountsTable} AS a '
            'WHERE a.id = $_table.account_id AND instr(lower(a.name), lower(?)) > 0) OR '
            '$destinationSearch'
            'EXISTS (SELECT 1 FROM ${FinanceSchema.categoriesTable} AS c '
            'WHERE c.id = $_table.category_id AND instr(lower(c.name), lower(?)) > 0))',
    ];
    final arguments = <Object>[
      if (type != null) type.name,
      ?accountId,
      if (includeTransfers) ?accountId,
      ?categoryId,
      ...dates.arguments,
      if (term.isNotEmpty) ...[term, term, if (includeTransfers) term, term],
    ];
    return (conditions: conditions, arguments: arguments);
  }

  /// Totals across all matching history rows, independent of the page
  /// cursor. Corrections net in the correction's own event period (proposal
  /// section 18): refunds reduce the period's expenses and reversals reduce
  /// the period's income; neither becomes ordinary income or expense. A
  /// negative net is possible when refunds or reversals exceed the period's
  /// gross totals; the totals stay within [MoneyUtils.maxAbsPaise] in
  /// magnitude or surface as null.
  Future<FinanceTransactionTotals> getSummary({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
  }) async {
    final predicates = _historyPredicates(
      accountId: accountId,
      categoryId: categoryId,
      type: type,
      fromInclusive: fromInclusive,
      beforeExclusive: beforeExclusive,
      search: search,
    );
    return _runOperation(
      (db) => db.transaction((txn) async {
        var income = BigInt.zero;
        var expense = BigInt.zero;
        final cursor = await txn.queryCursor(
          _table,
          columns: ['transaction_type', 'amount_paise'],
          where: predicates.conditions.join(' AND '),
          whereArgs: predicates.arguments,
          bufferSize: 128,
        );
        try {
          while (await cursor.moveNext()) {
            final row = cursor.current;
            final amount = BigInt.from(row['amount_paise'] as int);
            switch (row['transaction_type'] as String) {
              case 'income':
                income += amount;
              case 'expense':
                expense += amount;
              // Event-period netting (proposal section 18): a refund reduces
              // eligible expenses and a reversal reduces eligible income in
              // the correction's own period. Neither type is ever counted as
              // ordinary income or expense.
              case 'expenseRefund':
                expense -= amount;
              case 'incomeReversal':
                income -= amount;
              default:
                // The predicate set and this accumulator must stay in sync;
                // a future type must never be silently dropped.
                throw const FinanceTransactionError(
                  FinanceTransactionIssue.unsupportedType,
                );
            }
          }
        } finally {
          await cursor.close();
        }
        final limit = BigInt.from(MoneyUtils.maxAbsPaise);
        return (
          incomePaise: income.abs() <= limit ? income.toInt() : null,
          expensePaise: expense.abs() <= limit ? expense.toInt() : null,
        );
      }),
    );
  }

  /// Derives the ledger balance, including transfers, from one SQLite snapshot.
  Future<int> getAccountBalancePaise(String accountId) async {
    _requireNonblankId(accountId, 'accountId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final account = await _findRow(
          txn,
          FinanceSchema.accountsTable,
          accountId,
        );
        if (account == null) {
          throw const FinanceTransactionError(
            FinanceTransactionIssue.accountMissing,
          );
        }
        return readLedgerBalance(txn, accountId, account);
      }),
    );
  }

  /// Read inside the caller's transaction so a cash count and ledger snapshot agree.
  static Future<int> readLedgerBalance(
    Transaction txn,
    String accountId,
    Map<String, Object?> account, {
    int? beforeExclusiveMs,
  }) async {
    final cutoff = beforeExclusiveMs == null
        ? ''
        : ' AND transaction_date_ms < ?';
    var total = BigInt.from(account['opening_balance_paise'] as int);
    // Keep direction explicit while each branch uses its endpoint index.
    final cursor = await txn.rawQueryCursor(
      'SELECT transaction_type, amount_paise, 1 AS incoming FROM $_table '
      'WHERE destination_account_id = ? AND ${FinanceSchema.liveTransactions}$cutoff '
      'UNION ALL '
      'SELECT transaction_type, amount_paise, 0 AS incoming FROM $_table '
      'WHERE account_id = ? AND ${FinanceSchema.liveTransactions}$cutoff',
      [accountId, ?beforeExclusiveMs, accountId, ?beforeExclusiveMs],
      // Reduce SQLite channel round trips while keeping each batch bounded.
      bufferSize: 1024,
    );
    try {
      while (await cursor.moveNext()) {
        final row = cursor.current;
        final amount = BigInt.from(row['amount_paise'] as int);
        switch (row['transaction_type']) {
          case 'income':
            total += amount;
          case 'expense':
            total -= amount;
          case 'transfer':
            total += row['incoming'] == 1 ? amount : -amount;
          // A refund returns money to the account (the original expense
          // already reduced it); a reversal takes income back. Both remain
          // correction types and are never ordinary income or expense
          // (proposal section 18).
          case 'expenseRefund':
            total += amount;
          case 'incomeReversal':
            total -= amount;
          // Balance adjustments stay fail-closed: they remain a manual
          // ledger state with no derived-balance semantics.
          default:
            throw const FinanceTransactionError(
              FinanceTransactionIssue.balanceUnavailable,
            );
        }
      }
    } finally {
      await cursor.close();
    }
    if (total.abs() > BigInt.from(MoneyUtils.maxAbsPaise)) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.balanceOutOfRange,
      );
    }
    return total.toInt();
  }

  static void _requireNonblankId(String id, String parameter) {
    if (id.trim().isEmpty) throw ArgumentError('$parameter must not be blank.');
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

  /// History and summary queries accept the correction-aware types;
  /// transfers only in the transfer-aware view. Balance adjustments stay
  /// rejected (fail-closed, unchanged).
  static bool _isQueryableHistoryType(
    FinanceTransactionType type,
    bool includeTransfers,
  ) =>
      _isOrdinary(type) ||
      type == FinanceTransactionType.expenseRefund ||
      type == FinanceTransactionType.incomeReversal ||
      (includeTransfers && type == FinanceTransactionType.transfer);

  static void _requireOrdinary(FinanceTransactionType type) {
    if (!_isOrdinary(type)) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.unsupportedType,
      );
    }
  }

  static Future<FinanceAccount> _requireActiveAccount(
    Transaction txn,
    String id, {
    bool allowArchived = false,
  }) async {
    final accountRow = await _findRow(txn, FinanceSchema.accountsTable, id);
    if (accountRow == null) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.accountMissing,
      );
    }
    final account = FinanceAccount.fromMap(accountRow);
    if (account.isArchived && !allowArchived) {
      throw const FinanceTransactionError(
        FinanceTransactionIssue.accountArchived,
      );
    }
    return account;
  }

  static Future<FinanceAccount> _requireEligibleReferences(
    Transaction txn,
    FinanceTransaction draft, {
    bool allowArchived = false,
    FinanceTransactionType? categoryType,
  }) async {
    final account = await _requireActiveAccount(
      txn,
      draft.accountId,
      allowArchived: allowArchived,
    );
    final categoryRow = await _findRow(
      txn,
      FinanceSchema.categoriesTable,
      draft.categoryId!,
    );
    final status = evaluateOrdinaryTransactionCategory(
      // Corrections evaluate against the original entry's ordinary type;
      // the default keeps every existing caller's behavior unchanged.
      transactionType: categoryType ?? draft.type,
      allowArchived: allowArchived,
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
