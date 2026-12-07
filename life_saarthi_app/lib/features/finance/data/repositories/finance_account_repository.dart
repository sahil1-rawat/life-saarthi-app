import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../database/finance_schema.dart';
import '../models/finance_account.dart';

enum FinanceAccountFilter { active, archived, all }

class FinanceAccountRepository {
  FinanceAccountRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
  }) : _databaseService = databaseService,
       _clock = clock ?? DateTime.now;

  final DatabaseService _databaseService;

  final DateTime Function() _clock;

  static const String _table = FinanceSchema.accountsTable;

  // ==========================================
  // CREATE ACCOUNT
  // ==========================================

  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    if (account.isArchived) {
      throw ArgumentError('A new account cannot be archived.');
    }

    final db = await _databaseService.database;

    return db.transaction((txn) async {
      final existing = await _findAccount(txn, account.id);

      if (existing != null) {
        throw StateError('An account with this ID already exists.');
      }

      final now = _now();

      final values = account.toMap()
        ..['created_at_ms'] = now.millisecondsSinceEpoch
        ..['updated_at_ms'] = now.millisecondsSinceEpoch;

      await txn.insert(
        _table,
        values,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      return FinanceAccount.fromMap(values);
    });
  }

  // ==========================================
  // GET ACCOUNTS
  // ==========================================

  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    final db = await _databaseService.database;

    final String? where;
    final List<Object?>? whereArgs;

    switch (filter) {
      case FinanceAccountFilter.active:
        where = 'is_archived = ?';
        whereArgs = [0];

      case FinanceAccountFilter.archived:
        where = 'is_archived = ?';
        whereArgs = [1];

      case FinanceAccountFilter.all:
        where = null;
        whereArgs = null;
    }

    final rows = await db.query(
      _table,
      where: where,
      whereArgs: whereArgs,
      orderBy: '''
        is_archived ASC,
        name COLLATE NOCASE ASC,
        id ASC
      ''',
    );

    return List<FinanceAccount>.unmodifiable(rows.map(FinanceAccount.fromMap));
  }

  // ==========================================
  // GET ACCOUNT BY ID
  // ==========================================

  Future<FinanceAccount?> getAccountById(String id) async {
    _validateId(id);

    final db = await _databaseService.database;

    return _findAccount(db, id);
  }

  // ==========================================
  // UPDATE ACCOUNT
  // ==========================================

  Future<FinanceAccount> updateAccount(FinanceAccount account) async {
    final db = await _databaseService.database;

    return db.transaction((txn) async {
      final existing = await _requireAccount(txn, account.id);

      if (existing.isArchived) {
        throw StateError('Restore the archived account before editing it.');
      }

      if (account.isArchived != existing.isArchived) {
        throw StateError('Use archiveAccount or restoreAccount.');
      }

      if (account.currency != existing.currency) {
        throw StateError('Account currency cannot be changed.');
      }

      // Detect an account edited from an outdated snapshot.
      if (account.updatedAt.millisecondsSinceEpoch !=
          existing.updatedAt.millisecondsSinceEpoch) {
        throw StateError('Account has changed. Reload it before editing.');
      }

      final openingBalanceChanged =
          account.openingBalancePaise != existing.openingBalancePaise;

      final openingDateChanged =
          account.openingBalanceDate != existing.openingBalanceDate;

      if (openingBalanceChanged || openingDateChanged) {
        final hasTransactions = await _hasTransactions(txn, existing.id);

        if (hasTransactions) {
          throw StateError(
            'Opening balance and date cannot be changed '
            'after transactions exist.',
          );
        }
      }

      final unchanged =
          account.name == existing.name &&
          account.type == existing.type &&
          !openingBalanceChanged &&
          !openingDateChanged &&
          account.bankName == existing.bankName &&
          account.lastFourDigits == existing.lastFourDigits;

      if (unchanged) {
        return existing;
      }

      // Use the persisted identity and creation timestamp.
      final updated = existing.copyWith(
        name: account.name,
        type: account.type,
        openingBalancePaise: account.openingBalancePaise,
        openingBalanceDate: account.openingBalanceDate,
        bankName: account.bankName,
        lastFourDigits: account.lastFourDigits,
        updatedAt: _nextUpdatedAt(existing.updatedAt),
      );

      await _persistUpdate(txn, updated);

      return updated;
    });
  }

  // ==========================================
  // ARCHIVE AND RESTORE
  // ==========================================

  Future<FinanceAccount> archiveAccount(String id) {
    return _setArchived(id, true);
  }

  Future<FinanceAccount> restoreAccount(String id) {
    return _setArchived(id, false);
  }

  Future<FinanceAccount> _setArchived(String id, bool archived) async {
    _validateId(id);

    final db = await _databaseService.database;

    return db.transaction((txn) async {
      final existing = await _requireAccount(txn, id);

      // Idempotent operation.
      if (existing.isArchived == archived) {
        return existing;
      }

      final updated = existing.copyWith(
        isArchived: archived,
        updatedAt: _nextUpdatedAt(existing.updatedAt),
      );

      await _persistUpdate(txn, updated);

      return updated;
    });
  }

  // ==========================================
  // CHECK ACCOUNT TRANSACTION HISTORY
  // ==========================================

  Future<bool> hasTransactions(String id) async {
    _validateId(id);

    final db = await _databaseService.database;

    return db.transaction((txn) async {
      await _requireAccount(txn, id);

      return _hasTransactions(txn, id);
    });
  }

  Future<bool> _hasTransactions(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      FinanceSchema.transactionsTable,
      columns: ['id'],
      where: '''
        account_id = ?
        OR destination_account_id = ?
      ''',
      whereArgs: [id, id],
      limit: 1,
    );

    return rows.isNotEmpty;
  }

  // ==========================================
  // INTERNAL DATABASE HELPERS
  // ==========================================

  Future<FinanceAccount?> _findAccount(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return FinanceAccount.fromMap(rows.single);
  }

  Future<FinanceAccount> _requireAccount(DatabaseExecutor db, String id) async {
    _validateId(id);

    final account = await _findAccount(db, id);

    if (account == null) {
      throw StateError('Finance account does not exist.');
    }

    return account;
  }

  Future<void> _persistUpdate(
    DatabaseExecutor db,
    FinanceAccount account,
  ) async {
    final values = account.toMap()
      ..remove('id')
      ..remove('created_at_ms')
      ..remove('currency');

    final affectedRows = await db.update(
      _table,
      values,
      where: 'id = ?',
      whereArgs: [account.id],
      conflictAlgorithm: ConflictAlgorithm.abort,
    );

    if (affectedRows != 1) {
      throw StateError('Account update failed.');
    }
  }

  // ==========================================
  // VALIDATION AND TIMESTAMPS
  // ==========================================

  static void _validateId(String id) {
    if (id.trim().isEmpty) {
      throw ArgumentError('Account ID cannot be empty.');
    }
  }

  DateTime _now() {
    return DateTime.fromMillisecondsSinceEpoch(
      _clock().millisecondsSinceEpoch,
      isUtc: true,
    );
  }

  DateTime _nextUpdatedAt(DateTime previous) {
    final now = _now();

    if (now.isAfter(previous)) {
      return now;
    }

    // Ensure a new revision timestamp even when two writes
    // occur within the same millisecond or the clock moves back.
    return previous.add(const Duration(milliseconds: 1));
  }
}
