import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_account.dart';
import '../models/finance_account_update_error.dart';
import '../models/finance_account_validation_error.dart';

enum FinanceAccountFilter { active, archived, all }

class FinanceAccountRepository {
  FinanceAccountRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _databaseService;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  bool get isSessionClosing => _isSessionClosing?.call() ?? false;

  static const String _table = FinanceSchema.accountsTable;
  static final _whitespace = RegExp(r'\s+', unicode: true);

  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    if (account.isArchived) {
      throw ArgumentError('A new account cannot be archived.');
    }

    return _runOperation(
      (db) => db.transaction((txn) async {
        final existing = await _findAccount(txn, account.id);

        if (existing != null) {
          throw StateError('An account with this ID already exists.');
        }

        // The sqflite write transaction reserves the writer before this check.
        await _requireUniqueNameAndType(txn, account);
        final now = _clock();
        _validateOpeningDate(account, now);

        final values = account.toMap()
          ..['created_at_ms'] = now.millisecondsSinceEpoch
          ..['updated_at_ms'] = now.millisecondsSinceEpoch;

        await txn.insert(
          _table,
          values,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );

        return FinanceAccount.fromMap(values);
      }),
    );
  }

  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) {
    return _runOperation((db) async {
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

      return List<FinanceAccount>.unmodifiable(
        rows.map(FinanceAccount.fromMap),
      );
    });
  }

  Future<FinanceAccount?> getAccountById(String id) async {
    _validateId(id);

    return _runOperation((db) => _findAccount(db, id));
  }

  Future<FinanceAccount> updateAccount(FinanceAccount account) {
    return _runOperation(
      (db) => db.transaction((txn) async {
        final existing = await _requireAccount(txn, account.id);

        if (existing.isArchived) {
          throw FinanceAccountUpdateError(FinanceAccountUpdateIssue.archived);
        }

        if (account.isArchived != existing.isArchived) {
          throw StateError('Use archiveAccount or restoreAccount.');
        }

        if (account.currency != existing.currency) {
          throw StateError('Account currency cannot be changed.');
        }

        if (account.updatedAt.millisecondsSinceEpoch !=
            existing.updatedAt.millisecondsSinceEpoch) {
          throw FinanceAccountUpdateError(FinanceAccountUpdateIssue.stale);
        }

        final openingBalanceChanged =
            account.openingBalancePaise != existing.openingBalancePaise;

        final openingDateChanged =
            account.openingBalanceDate != existing.openingBalanceDate;

        if (openingBalanceChanged || openingDateChanged) {
          final hasTransactions = await _hasTransactions(txn, existing.id);

          if (hasTransactions) {
            throw FinanceAccountUpdateError(
              FinanceAccountUpdateIssue.openingProtected,
            );
          }
        }

        if (openingDateChanged) {
          _validateOpeningDate(account, _clock());
        }

        // Legacy duplicate keys can remain until the user changes their identity.
        if (account.type != existing.type ||
            _normalizedName(account.name) != _normalizedName(existing.name)) {
          await _requireUniqueNameAndType(txn, account);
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
      }),
    );
  }

  Future<FinanceAccount> archiveAccount(String id) {
    return _setArchived(id, true);
  }

  Future<FinanceAccount> restoreAccount(String id) {
    return _setArchived(id, false);
  }

  Future<FinanceAccount> _setArchived(String id, bool archived) async {
    _validateId(id);

    return _runOperation(
      (db) => db.transaction((txn) async {
        final existing = await _requireAccount(txn, id);

        if (existing.isArchived == archived) {
          return existing;
        }

        if (!archived) {
          await _requireUniqueNameAndType(txn, existing, activeOnly: true);
        }

        final updated = existing.copyWith(
          isArchived: archived,
          updatedAt: _nextUpdatedAt(existing.updatedAt),
        );

        await _persistUpdate(txn, updated);

        return updated;
      }),
    );
  }

  Future<bool> hasTransactions(String id) async {
    _validateId(id);

    return _runOperation(
      (db) => db.transaction((txn) async {
        await _requireAccount(txn, id);

        return _hasTransactions(txn, id);
      }),
    );
  }

  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) async {
    if (isSessionClosing) {
      throw StateError('The Finance account session has ended.');
    }
    // Admit the operation before yielding. DatabaseService drains accepted work.
    return _databaseService.runOperation(operation);
  }

  static String _normalizedName(String name) =>
      name.trim().replaceAll(_whitespace, ' ').toLowerCase();

  Future<void> _requireUniqueNameAndType(
    Transaction txn,
    FinanceAccount account, {
    bool activeOnly = false,
  }) async {
    final normalized = _normalizedName(account.name);
    final candidates = await txn.query(
      _table,
      columns: ['name', 'is_archived'],
      where: activeOnly
          ? 'account_type = ? AND id <> ? AND is_archived = 0'
          : 'account_type = ? AND id <> ?',
      whereArgs: [account.type.name, account.id],
      orderBy: 'is_archived ASC',
    );
    for (final row in candidates) {
      if (_normalizedName(row['name'] as String) == normalized) {
        throw row['is_archived'] == 1
            ? FinanceAccountValidationError.archivedDuplicateNameAndType
            : FinanceAccountValidationError.duplicateNameAndType;
      }
    }
  }

  static void _validateOpeningDate(FinanceAccount account, DateTime now) {
    if (FinanceDateUtils.isAfterLocalToday(account.openingBalanceDate, now)) {
      throw FinanceAccountValidationError.futureOpeningBalanceDate;
    }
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
      throw FinanceAccountUpdateError(FinanceAccountUpdateIssue.missing);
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

    return previous.add(const Duration(milliseconds: 1));
  }
}
