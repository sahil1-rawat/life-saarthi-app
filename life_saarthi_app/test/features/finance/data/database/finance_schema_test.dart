import 'dart:io';
import 'package:life_saarthi_app/features/finance/data/models/finance_cash.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_cash_repository.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _date = DateTime.utc(2026, 12, 7);

final _timestamp = _date.millisecondsSinceEpoch;

const _accounts = FinanceSchema.accountsTable;
const _categories = FinanceSchema.categoriesTable;
const _transactions = FinanceSchema.transactionsTable;

// ==========================================
// TEST FIXTURES
// ==========================================

Map<String, Object?> createAccount(
  String id, {
  String type = 'savings',
  int balance = 100000,
}) {
  return {
    'id': id,
    'name': id,
    'account_type': type,
    'opening_balance_paise': balance,
    'opening_balance_date': '2026-12-07',
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  };
}

Map<String, Object?> createCategory(String id, {String type = 'expense'}) {
  return {
    'id': id,
    'name': id,
    'category_type': type,
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  };
}

Map<String, Object?> createTransaction(
  String id, {
  String type = 'expense',
  String accountId = 'bank-a',
  String? categoryId = 'cat-expense',
  String? destinationAccountId,
  String? referenceTransactionId,
  String? adjustmentDirection,
  int amount = 5000,
}) {
  return {
    'id': id,
    'account_id': accountId,
    'category_id': categoryId,
    'destination_account_id': destinationAccountId,
    'reference_transaction_id': referenceTransactionId,
    'transaction_type': type,
    'amount_paise': amount,
    'adjustment_direction': adjustmentDirection,
    'transaction_date_ms': _timestamp,
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  };
}

Future<void> seedAccountsAndCategories(sqflite.Database db) async {
  await db.insert(_accounts, createAccount('bank-a'));

  await db.insert(_accounts, createAccount('cash-a', type: 'cash', balance: 0));

  await db.insert(_categories, createCategory('cat-expense'));

  await db.insert(_categories, createCategory('cat-income', type: 'income'));
}

Future<Set<String>> tableNames(sqflite.Database db) async {
  final rows = await db.query(
    'sqlite_master',
    columns: ['name'],
    where: 'type = ?',
    whereArgs: ['table'],
  );

  return rows.map((row) => row['name'] as String).toSet();
}

Future<void> expectDatabaseRejection(Future<int> operation) async {
  await expectLater(operation, throwsA(isA<sqflite.DatabaseException>()));
}

// Test-only helper for simulating an existing v5 database.
Future<String> createV5Fixture(DatabaseService service) async {
  final db = await service.database;
  final path = db.path;

  await service.close();

  final fixture = await databaseFactoryFfi.openDatabase(
    path,
    options: sqflite.OpenDatabaseOptions(singleInstance: false),
  );

  try {
    await fixture.execute('DROP TABLE ${FinanceSchema.savingsEventsTable}');
    await fixture.execute('DROP TABLE ${FinanceSchema.savingsGoalsTable}');
    await fixture.execute('DROP TABLE ${FinanceSchema.budgetsTable}');
    await fixture.execute('DROP TABLE $_transactions');
    await fixture.execute('DROP TABLE $_categories');
    await fixture.execute('DROP TABLE $_accounts');

    await fixture.setVersion(5);
  } finally {
    await fixture.close();
  }

  return path;
}

// ==========================================
// TEST SUITE
// ==========================================

void main() {
  sqfliteFfiInit();

  // Configure once, not before every individual test.
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late List<DatabaseService> services;

  DatabaseService openUser(String uid) {
    final service = DatabaseService.forUser(uid);

    services.add(service);

    return service;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_finance_schema_',
    );

    await databaseFactoryFfi.setDatabasesPath(directory.path);

    services = [];
  });

  tearDown(() async {
    try {
      for (final service in services.reversed) {
        await service.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  // ==========================================
  // FRESH INSTALLATION
  // ==========================================

  test(
    'v9 cash migration preserves existing rows and isolates exact denomination CRUD',
    () async {
      final path = '${directory.path}/life_saarthi_pf13.db';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await FinanceSchema.createTables(db);
            await FinanceSchema.addTransactionTrash(db);
            await FinanceSchema.addBudgets(db);
            await FinanceSchema.addSavingsGoals(db);
            await db.insert(
              _accounts,
              createAccount('cash', type: 'cash', balance: 567),
            );
          },
        ),
      );
      await old.close();
      final service = openUser('pf13');
      final repo = FinanceCashRepository(service, () => false);
      expect(
        (await (await service.database).query(
          _accounts,
        )).single['opening_balance_paise'],
        567,
      );
      await repo.save(CashKind.note, 100);
      await repo.save(CashKind.coin, 100);
      await expectLater(
        repo.save(CashKind.note, 100),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(repo.save(CashKind.note, 0), throwsFormatException);
      await expectLater(
        repo.save(CashKind.coin, MoneyUtils.maxAbsPaise + 1),
        throwsRangeError,
      );
      final note = (await repo.denominations()).first;
      await repo.save(CashKind.note, 200, original: note);
      await expectLater(repo.remove(note), throwsStateError);
      expect(
        await FinanceCashRepository(
          openUser('pf13other'),
          () => false,
        ).denominations(),
        isEmpty,
      );
      await service.close();
      await expectLater(repo.denominations(), throwsStateError);
      final reopened = FinanceCashRepository(openUser('pf13'), () => false);
      expect((await reopened.denominations()).map((d) => d.valuePaise), [
        200,
        100,
      ]);
      await reopened.remove((await reopened.denominations()).first);
      expect((await reopened.denominations()).single.kind, CashKind.coin);
    },
  );
  test(
    'v10 upgrade preserves denominations, counts use dated snapshots without ledger writes',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${directory.path}/life_saarthi_counts.db',
        options: OpenDatabaseOptions(
          version: 10,
          onCreate: (db, _) async {
            await FinanceSchema.createTables(db);
            await FinanceSchema.addTransactionTrash(db);
            await FinanceSchema.addBudgets(db);
            await FinanceSchema.addSavingsGoals(db);
            await FinanceSchema.addDenominations(db);
            await db.insert('finance_denominations', {
              'kind': 'coin',
              'value_paise': 125,
            });
            await db.insert(
              _accounts,
              createAccount('cash', type: 'cash', balance: 501),
            );
            await db.insert(_accounts, createAccount('bank'));
            await db.insert(_categories, createCategory('food'));
            await db.insert(_transactions, {
              ...createTransaction(
                'exp',
                accountId: 'cash',
                categoryId: 'food',
                amount: 101,
              ),
              'transaction_date_ms': DateTime(
                2026,
                12,
                8,
                12,
              ).millisecondsSinceEpoch,
            });
            await db.insert(_transactions, {
              ...createTransaction(
                'later',
                accountId: 'cash',
                categoryId: 'food',
                amount: 25,
              ),
              'transaction_date_ms': DateTime(
                2026,
                12,
                9,
              ).millisecondsSinceEpoch,
            });
          },
        ),
      );
      await old.close();
      final service = openUser('counts');
      final db = await service.database;
      final accounts = await db.query(_accounts);
      final ledger = await db.query(_transactions);
      final repo = FinanceCashRepository(
        service,
        () => false,
        clock: () => DateTime(2026, 12, 10, 12),
      );
      final coin = (await repo.denominations()).single;
      final day = DateTime(2026, 12, 8);
      final count = await repo.recordCount('cash', day, {coin: 3});
      expect(count.counted, 375);
      expect(count.ledger, 400);
      expect(count.variance, BigInt.from(-25));
      expect(await db.query(_accounts), accounts);
      expect(await db.query(_transactions), ledger);
      await expectLater(
        repo.recordCount('bank', day, {coin: 1}),
        throwsStateError,
      );
      await expectLater(
        repo.recordCount('cash', DateTime(2026, 12, 6), {coin: 1}),
        throwsFormatException,
      );
      await expectLater(
        repo.recordCount('cash', DateTime(2026, 12, 11), {coin: 1}),
        throwsFormatException,
      );
      for (final quantity in [-1, MoneyUtils.maxAbsPaise]) {
        await expectLater(
          repo.recordCount('cash', day, {coin: quantity}),
          throwsFormatException,
        );
      }
      await db.execute(
        "CREATE TRIGGER reject_count_line BEFORE INSERT ON finance_cash_lines BEGIN SELECT RAISE(ABORT,'test rollback'); END",
      );
      await expectLater(
        repo.recordCount('cash', day, {coin: 1}),
        throwsA(isA<DatabaseException>()),
      );
      expect((await repo.history('cash')).single.id, count.id);
      await db.execute('DROP TRIGGER reject_count_line');
      await repo.remove(coin);
      await expectLater(
        repo.recordCount('cash', day, {coin: 1}),
        throwsStateError,
      );
      expect((await repo.lines(count.id)).single, (
        kind: CashKind.coin,
        value: 125,
        quantity: 3,
      ));
      expect((await repo.history('cash')).single.ledger, 400);
      expect(
        await FinanceCashRepository(
          openUser('other'),
          () => false,
        ).history('cash'),
        isEmpty,
      );
      expect(await db.query(_transactions), ledger);
    },
  );
  test('fresh database contains task and finance tables', () async {
    final db = await openUser('finance-a').database;

    expect(await db.getVersion(), 11);

    expect(
      await tableNames(db),
      containsAll([
        'tasks',
        'task_sync_metadata',
        'task_sync_outbox',
        'task_sync_pull_state',
        'task_sync_deferred',
        _accounts,
        _categories,
        _transactions,
        FinanceSchema.budgetsTable,
        FinanceSchema.savingsGoalsTable,
        FinanceSchema.savingsEventsTable,
      ]),
    );

    final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');

    expect(foreignKeys.single.values.single, 1);

    final indexes = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: 'type = ? AND tbl_name = ?',
      whereArgs: ['index', _transactions],
    );

    expect(
      indexes.map((row) => row['name']),
      containsAll([
        'idx_finance_tx_account_date',
        'idx_finance_tx_destination_date',
        'idx_finance_tx_category_date',
        'idx_finance_tx_date',
        'idx_finance_tx_reference',
        'idx_finance_tx_trash',
      ]),
    );
  });

  // ==========================================
  // ACCOUNT VALIDATION
  // ==========================================

  test('accounts support defaults and negative opening balances', () async {
    final db = await openUser('finance-a').database;

    await db.insert(_accounts, {
      ...createAccount('bank-a', balance: -50000),
      'last_four_digits': '0123',
    });

    final row = (await db.query(_accounts)).single;

    expect(row['opening_balance_paise'], -50000);
    expect(row['last_four_digits'], '0123');
    expect(row['currency'], 'inr');
    expect(row['is_archived'], 0);
  });

  test('accounts reject invalid monetary and structural values', () async {
    final db = await openUser('finance-a').database;

    final invalidValues = <Map<String, Object?>>[
      {'id': ''},
      {'name': '   '},
      {'account_type': 'invalid'},
      {'currency': 'usd'},
      {'opening_balance_paise': 100.5},
      {'opening_balance_paise': MoneyUtils.maxAbsPaise + 1},
      {'opening_balance_paise': -MoneyUtils.maxAbsPaise - 1},
      {'opening_balance_date': '2026-13-01'},
      {'opening_balance_date': '2026-02-30'},
      {'opening_balance_date': '2026-2-1'},
      {'last_four_digits': '123'},
      {'last_four_digits': 'abcd'},
      {'is_archived': 2},
    ];

    for (final invalid in invalidValues) {
      await expectDatabaseRejection(
        db.insert(_accounts, {...createAccount('invalid-account'), ...invalid}),
      );
    }

    expect(await db.query(_accounts), isEmpty);

    // A real leap-year date and the exact maximum are valid.
    await db.insert(_accounts, {
      ...createAccount('valid-account', balance: MoneyUtils.maxAbsPaise),
      'opening_balance_date': '2024-02-29',
    });

    expect(await db.query(_accounts), hasLength(1));
  });

  // ==========================================
  // CATEGORY VALIDATION
  // ==========================================

  test('categories enforce allowed values and defaults', () async {
    final db = await openUser('finance-a').database;

    await db.insert(_categories, createCategory('groceries'));

    final row = (await db.query(_categories)).single;

    expect(row['icon_key'], 'category');
    expect(row['is_system'], 0);
    expect(row['is_archived'], 0);

    for (final invalid in <Map<String, Object?>>[
      {'name': ''},
      {'category_type': 'transfer'},
      {'is_system': 3},
      {'is_archived': -1},
    ]) {
      await expectDatabaseRejection(
        db.insert(_categories, {
          ...createCategory('invalid-category'),
          ...invalid,
        }),
      );
    }

    expect(await db.query(_categories), hasLength(1));
  });

  // ==========================================
  // TRANSACTION VALIDATION
  // ==========================================

  test('database accepts all six valid transaction types', () async {
    final db = await openUser('finance-a').database;

    await seedAccountsAndCategories(db);

    await db.insert(
      _transactions,
      createTransaction(
        'salary',
        type: 'income',
        categoryId: 'cat-income',
        amount: 500000,
      ),
    );

    await db.insert(_transactions, createTransaction('groceries'));

    await db.insert(
      _transactions,
      createTransaction(
        'cash-withdrawal',
        type: 'transfer',
        categoryId: null,
        destinationAccountId: 'cash-a',
      ),
    );

    await db.insert(
      _transactions,
      createTransaction(
        'refund',
        type: 'expenseRefund',
        referenceTransactionId: 'groceries',
        amount: 1000,
      ),
    );

    await db.insert(
      _transactions,
      createTransaction(
        'salary-reversal',
        type: 'incomeReversal',
        categoryId: 'cat-income',
        referenceTransactionId: 'salary',
        amount: 1000,
      ),
    );

    await db.insert(
      _transactions,
      createTransaction(
        'correction',
        type: 'balanceAdjustment',
        categoryId: null,
        adjustmentDirection: 'decrease',
      ),
    );

    expect(await db.query(_transactions), hasLength(6));

    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('transactions reject invalid amounts and field combinations', () async {
    final db = await openUser('finance-a').database;

    await seedAccountsAndCategories(db);

    final invalidValues = <Map<String, Object?>>[
      {'amount_paise': 0},
      {'amount_paise': -500},
      {'amount_paise': 100.5},
      {'amount_paise': MoneyUtils.maxAbsPaise + 1},
      {'transaction_type': 'unknown'},
      {'category_id': null},
      {'destination_account_id': 'cash-a'},
      {'transaction_type': 'transfer', 'category_id': null},
      {
        'transaction_type': 'transfer',
        'destination_account_id': 'bank-a',
        'category_id': null,
      },
      {'transaction_type': 'transfer', 'destination_account_id': 'cash-a'},
      {'transaction_type': 'expenseRefund'},
      {
        'transaction_type': 'expenseRefund',
        'reference_transaction_id': 'invalid-tx',
      },
      {'transaction_type': 'incomeReversal', 'category_id': 'cat-income'},
      {'transaction_type': 'balanceAdjustment', 'category_id': null},
      {
        'transaction_type': 'balanceAdjustment',
        'category_id': null,
        'adjustment_direction': 'unknown',
      },
      {'adjustment_direction': 'increase'},
      {'transaction_date_ms': 'invalid-date'},
    ];

    for (final invalid in invalidValues) {
      await expectDatabaseRejection(
        db.insert(_transactions, {
          ...createTransaction('invalid-tx'),
          ...invalid,
        }),
      );
    }

    expect(await db.query(_transactions), isEmpty);
  });

  // ==========================================
  // FOREIGN KEY PROTECTION
  // ==========================================

  test('foreign keys reject missing referenced records', () async {
    final db = await openUser('finance-a').database;

    await seedAccountsAndCategories(db);

    await expectDatabaseRejection(
      db.insert(
        _transactions,
        createTransaction('invalid-account', accountId: 'missing-account'),
      ),
    );

    await expectDatabaseRejection(
      db.insert(
        _transactions,
        createTransaction('invalid-category', categoryId: 'missing-category'),
      ),
    );

    await expectDatabaseRejection(
      db.insert(
        _transactions,
        createTransaction(
          'invalid-destination',
          type: 'transfer',
          categoryId: null,
          destinationAccountId: 'missing-account',
        ),
      ),
    );

    await expectDatabaseRejection(
      db.insert(
        _transactions,
        createTransaction(
          'invalid-reference',
          type: 'expenseRefund',
          referenceTransactionId: 'missing-transaction',
        ),
      ),
    );

    expect(await db.query(_transactions), isEmpty);
  });

  test(
    'referenced accounts categories and original transactions cannot be deleted',
    () async {
      final db = await openUser('finance-a').database;

      await seedAccountsAndCategories(db);

      await db.insert(_transactions, createTransaction('original-expense'));

      await db.insert(
        _transactions,
        createTransaction(
          'refund',
          type: 'expenseRefund',
          referenceTransactionId: 'original-expense',
          amount: 1000,
        ),
      );

      await expectDatabaseRejection(
        db.delete(_accounts, where: 'id = ?', whereArgs: ['bank-a']),
      );

      await expectDatabaseRejection(
        db.delete(_categories, where: 'id = ?', whereArgs: ['cat-expense']),
      );

      await expectDatabaseRejection(
        db.delete(
          _transactions,
          where: 'id = ?',
          whereArgs: ['original-expense'],
        ),
      );

      // Archiving does not remove financial history.
      final changed = await db.update(
        _accounts,
        {'is_archived': 1},
        where: 'id = ?',
        whereArgs: ['bank-a'],
      );

      expect(changed, 1);
      expect(await db.query(_transactions), hasLength(2));
    },
  );

  // ==========================================
  // TRANSACTION ROLLBACK
  // ==========================================

  test('invalid insert rolls back preceding writes atomically', () async {
    final db = await openUser('finance-a').database;

    await expectLater(
      db.transaction<void>((txn) async {
        await txn.insert(_accounts, createAccount('bank-a'));

        // This transaction references a missing category.
        await txn.insert(_transactions, createTransaction('invalid'));
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    expect(await db.query(_accounts), isEmpty);
    expect(await db.query(_transactions), isEmpty);
  });

  // ==========================================
  // V5 -> V6 MIGRATION
  // ==========================================

  test('migration from v5 preserves all existing task tables', () async {
    final service = openUser('migration-user');

    final repository = TaskRepository(databaseService: service);

    await repository.insertTask(
      Task(
        id: 'existing-task',
        title: 'Preserve this task',
        priority: TaskPriority.high,
        status: TaskStatus.pending,
        createdAt: _date,
      ),
    );

    final db = await service.database;

    await db.insert('task_sync_pull_state', {
      'id': 1,
      'checkpoint_seconds': 100,
      'checkpoint_nanos': 200,
      'last_full_scan_ms': _timestamp,
    });

    await db.insert('task_sync_deferred', {'task_id': 'existing-task'});

    const existingTables = [
      'tasks',
      'task_sync_metadata',
      'task_sync_outbox',
      'task_sync_pull_state',
      'task_sync_deferred',
    ];

    final oldRows = <String, List<Map<String, Object?>>>{};

    for (final table in existingTables) {
      oldRows[table] = await db.query(table);
    }

    await createV5Fixture(service);

    // Opening the same user's database triggers migration.
    final migrated = await openUser('migration-user').database;

    expect(await migrated.getVersion(), 11);

    for (final table in existingTables) {
      expect(
        await migrated.query(table),
        oldRows[table],
        reason: 'Data changed in $table',
      );
    }

    expect(await migrated.query(_accounts), isEmpty);
    expect(await migrated.query(_categories), isEmpty);
    expect(await migrated.query(_transactions), isEmpty);

    expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('failed migration rolls back partial schema changes', () async {
    final service = openUser('rollback-user');
    await TaskRepository(databaseService: service).insertTask(
      Task(
        id: 'queued-before-upgrade',
        title: 'Preserve queued task',
        priority: TaskPriority.high,
        status: TaskStatus.pending,
        createdAt: _date,
      ),
    );
    final original = await service.database;
    final taskRows = await original.query('tasks');
    final queuedRows = await original.query('task_sync_outbox');
    expect(queuedRows, hasLength(1));

    final path = await createV5Fixture(service);

    // Intentionally introduce a schema collision.
    final fixture = await databaseFactoryFfi.openDatabase(
      path,
      options: sqflite.OpenDatabaseOptions(singleInstance: false),
    );

    try {
      await fixture.execute('''
          CREATE TABLE $_categories (
            id TEXT NOT NULL PRIMARY KEY
          )
        ''');
    } finally {
      await fixture.close();
    }

    final failedService = openUser('rollback-user');

    // Accounts creation succeeds first, categories then fail.
    await expectLater(
      failedService.database,
      throwsA(isA<sqflite.DatabaseException>()),
    );

    final inspection = await databaseFactoryFfi.openDatabase(
      path,
      options: sqflite.OpenDatabaseOptions(singleInstance: false),
    );

    try {
      expect(await inspection.getVersion(), 5);

      final tables = await tableNames(inspection);

      expect(tables, isNot(contains(_accounts)));
      expect(tables, isNot(contains(_transactions)));

      // The original collision table remains untouched.
      expect(tables, contains(_categories));

      expect(tables, contains('tasks'));
      expect(tables, contains('task_sync_outbox'));
      expect(await inspection.query('tasks'), taskRows);
      expect(await inspection.query('task_sync_outbox'), queuedRows);
      // Remove only the deliberately introduced collision in this temp fixture.
      await inspection.execute('DROP TABLE $_categories');
    } finally {
      await inspection.close();
    }

    final retried = await failedService.database;
    expect(await retried.getVersion(), 11);
    expect(await retried.query('tasks'), taskRows);
    expect(await retried.query('task_sync_outbox'), queuedRows);
    expect(await retried.query(_categories), isEmpty);
    expect(await retried.query(_transactions), isEmpty);
  });

  // ==========================================
  // USER ISOLATION AND PERSISTENCE
  // ==========================================

  test(
    'v7 upgrade preserves v6 ledger and retries a rolled-back migration',
    () async {
      final service = openUser('trash-upgrade');
      await TaskRepository(databaseService: service).insertTask(
        Task(
          id: 'task-v6',
          title: 'Existing task',
          priority: TaskPriority.high,
          status: TaskStatus.pending,
          createdAt: _date,
        ),
      );
      final path = await createV5Fixture(service);
      final fixture = await databaseFactoryFfi.openDatabase(path);
      await fixture.execute('PRAGMA foreign_keys = ON');
      await FinanceSchema.createTables(fixture);
      await fixture.setVersion(6);
      await seedAccountsAndCategories(fixture);
      await fixture.insert(_transactions, createTransaction('expense'));
      await fixture.insert(
        _transactions,
        createTransaction(
          'refund',
          type: 'expenseRefund',
          referenceTransactionId: 'expense',
        ),
      );
      await fixture.insert(
        _transactions,
        createTransaction(
          'transfer',
          type: 'transfer',
          destinationAccountId: 'cash-a',
          categoryId: null,
          amount: 129,
        ),
      );
      final oldRows = await fixture.query(_transactions, orderBy: 'id');
      final oldTasks = await fixture.query('tasks');
      final oldOutbox = await fixture.query('task_sync_outbox');
      await fixture.execute('CREATE INDEX idx_finance_tx_trash ON tasks (id)');
      await fixture.close();

      final upgrade = openUser('trash-upgrade');
      await expectLater(
        upgrade.database,
        throwsA(isA<sqflite.DatabaseException>()),
      );
      final inspection = await databaseFactoryFfi.openDatabase(path);
      expect(await inspection.getVersion(), 6);
      expect(await inspection.query(_transactions, orderBy: 'id'), oldRows);
      expect(await inspection.query('tasks'), oldTasks);
      expect(await inspection.query('task_sync_outbox'), oldOutbox);
      await inspection.execute('DROP INDEX idx_finance_tx_trash');
      await inspection.close();

      final migrated = await upgrade.database;
      expect(await migrated.getVersion(), 11);
      expect(await migrated.query(_transactions, orderBy: 'id'), [
        for (final row in oldRows) {...row, 'deleted_at_ms': null},
      ]);
      expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await expectDatabaseRejection(
        migrated.update(
          _transactions,
          {'deleted_at_ms': 'invalid'},
          where: 'id = ?',
          whereArgs: ['expense'],
        ),
      );
      await upgrade.close();
      final reopened = await openUser('trash-upgrade').database;
      expect(await reopened.query(_transactions, orderBy: 'id'), [
        for (final row in oldRows) {...row, 'deleted_at_ms': null},
      ]);
    },
  );

  test(
    'forward reopen preserves trash after an older app lowers only the version marker',
    () async {
      final initial = openUser('older-version-recovery');
      final db = await initial.database;
      await seedAccountsAndCategories(db);
      await db.insert(_transactions, {
        ...createTransaction('trashed'),
        'deleted_at_ms': _date.millisecondsSinceEpoch,
      });
      final original = await db.query(_transactions);
      final path = db.path;
      await initial.close();

      // Older released clients did not install an onDowngrade handler.
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(version: 6),
      );
      expect(await legacy.getVersion(), 6);
      expect(await legacy.query(_transactions), original);
      await legacy.close();

      final reopened = await openUser('older-version-recovery').database;
      expect(await reopened.getVersion(), 11);
      expect(await reopened.query(_transactions), original);
      expect(await reopened.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'v8 upgrades v7 with tombstones and resumes after a failed upgrade',
    () async {
      final initial = openUser('budget-upgrade');
      await TaskRepository(databaseService: initial).insertTask(
        Task(
          id: 'budget-task',
          title: 'Keep this task',
          priority: TaskPriority.high,
          status: TaskStatus.pending,
          createdAt: _date,
        ),
      );
      final db = await initial.database;
      await seedAccountsAndCategories(db);
      await db.insert(_transactions, {
        ...createTransaction('old-tombstone'),
        'deleted_at_ms': _date.millisecondsSinceEpoch,
      });
      final expectedRows = await db.query(_transactions);
      final expectedCategories = await db.query(_categories);
      final expectedAccounts = await db.query(_accounts);
      final expectedTasks = await db.query('tasks');
      final expectedOutbox = await db.query('task_sync_outbox');
      final path = db.path;
      await db.execute('DROP TABLE ${FinanceSchema.savingsEventsTable}');
      await db.execute('DROP TABLE ${FinanceSchema.savingsGoalsTable}');
      await db.execute('DROP TABLE ${FinanceSchema.budgetsTable}');
      await db.setVersion(7);
      await db.execute('CREATE INDEX idx_finance_budget_month ON tasks (id)');
      await initial.close();

      final migration = openUser('budget-upgrade');
      await expectLater(migration.database, throwsStateError);
      final rollback = await databaseFactoryFfi.openDatabase(path);
      expect(await rollback.getVersion(), 7);
      expect(await rollback.query(_transactions), expectedRows);
      expect(await rollback.query('task_sync_outbox'), expectedOutbox);
      await rollback.execute('DROP INDEX idx_finance_budget_month');
      await rollback.close();

      final migrated = await migration.database;
      expect(await migrated.getVersion(), 11);
      expect(await migrated.query(FinanceSchema.budgetsTable), isEmpty);
      expect(await migrated.query(_transactions), expectedRows);
      expect(await migrated.query(_accounts), expectedAccounts);
      expect(await migrated.query(_categories), expectedCategories);
      expect(await migrated.query('tasks'), expectedTasks);
      expect(await migrated.query('task_sync_outbox'), expectedOutbox);
      expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await migrated.insert(FinanceSchema.budgetsTable, {
        'id': 'dec-budget',
        'month_start': '2026-12-01',
        'limit_paise': 800,
        'created_at_ms': 1,
        'updated_at_ms': 1,
      });
      await migration.close();

      // Repeat an upgrade after an older app lowered the marker but left schema intact.
      final older = await databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(version: 7),
      );
      expect(await older.getVersion(), 7);
      await older.close();
      final reopened = await openUser('budget-upgrade').database;
      expect(await reopened.getVersion(), 11);
      expect(
        (await reopened.query(FinanceSchema.budgetsTable)).single['id'],
        'dec-budget',
      );
      expect(await reopened.query(_transactions), expectedRows);
    },
  );

  test(
    'v9 upgrades v8 after an interrupted schema write without changing earlier data',
    () async {
      final initial = openUser('goals-upgrade');
      await TaskRepository(databaseService: initial).insertTask(
        Task(
          id: 'goal-task',
          title: 'Preserve the Task and outbox',
          priority: TaskPriority.high,
          status: TaskStatus.pending,
          createdAt: _date,
        ),
      );
      final db = await initial.database;
      await seedAccountsAndCategories(db);
      await db.insert(_transactions, {
        ...createTransaction('deleted-before-v9'),
        'deleted_at_ms': _date.millisecondsSinceEpoch,
      });
      await db.insert(FinanceSchema.budgetsTable, {
        'id': 'preserved-budget',
        'month_start': '2026-12-01',
        'limit_paise': 4500,
        'created_at_ms': 1,
        'updated_at_ms': 1,
      });
      final tracked = <String, List<Map<String, Object?>>>{
        for (final table in [
          'tasks',
          'task_sync_outbox',
          _transactions,
          _accounts,
          _categories,
          FinanceSchema.budgetsTable,
        ])
          table: await db.query(table),
      };
      final path = db.path;
      await db.execute('DROP TABLE ${FinanceSchema.savingsEventsTable}');
      await db.execute('DROP TABLE ${FinanceSchema.savingsGoalsTable}');
      await db.setVersion(8);
      await expectLater(
        db.transaction((txn) async {
          await FinanceSchema.addSavingsGoals(txn, upgrading: true);
          throw StateError('Interrupted fixture upgrade');
        }),
        throwsStateError,
      );
      expect(
        await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE name LIKE 'finance_savings_%'",
        ),
        isEmpty,
      );
      await db.execute(
        'CREATE INDEX idx_finance_savings_event_history ON tasks (id)',
      );
      await initial.close();

      final upgrade = openUser('goals-upgrade');
      await expectLater(upgrade.database, throwsStateError);
      final stillOld = await databaseFactoryFfi.openDatabase(path);
      expect(await stillOld.getVersion(), 8);
      for (final entry in tracked.entries) {
        expect(await stillOld.query(entry.key), entry.value);
      }
      await stillOld.execute('DROP INDEX idx_finance_savings_event_history');
      await stillOld.close();

      final migrated = await upgrade.database;
      expect(await migrated.getVersion(), 11);
      expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      for (final entry in tracked.entries) {
        expect(await migrated.query(entry.key), entry.value);
      }
      await migrated.insert(FinanceSchema.savingsGoalsTable, {
        'id': 'travel',
        'name': 'Travel',
        'target_paise': 80000,
        'target_date': '2028-02-29',
        'created_at_ms': 1,
        'updated_at_ms': 1,
      });
      final event = {
        'id': 'first-event',
        'goal_id': 'travel',
        'event_type': 'contribution',
        'delta_paise': 500,
        'recorded_at_ms': 2,
      };
      await migrated.insert(FinanceSchema.savingsEventsTable, event);
      await expectDatabaseRejection(
        migrated.update(FinanceSchema.savingsEventsTable, {'delta_paise': 40}),
      );
      await expectDatabaseRejection(
        migrated.delete(FinanceSchema.savingsEventsTable),
      );
      await expectDatabaseRejection(
        migrated.insert(FinanceSchema.savingsEventsTable, {
          ...event,
          'delta_paise': 40,
        }, conflictAlgorithm: sqflite.ConflictAlgorithm.replace),
      );
      await expectDatabaseRejection(
        migrated.update(FinanceSchema.savingsGoalsTable, {
          'target_date': '2028-02-30',
        }),
      );
      for (final invalid in <Map<String, Object?>>[
        {'event_type': 'release'},
        {'event_type': 'correction', 'delta_paise': 0},
        {'goal_id': 'missing'},
        {'event_type': 'unknown'},
      ]) {
        await expectDatabaseRejection(
          migrated.insert(FinanceSchema.savingsEventsTable, {
            ...event,
            'id': 'invalid-event',
            ...invalid,
          }),
        );
      }
      await upgrade.close();

      final older = await databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(version: 8),
      );
      expect(await older.getVersion(), 8);
      await older.close();
      final reopened = await openUser('goals-upgrade').database;
      expect(await reopened.getVersion(), 11);
      expect(await reopened.query(FinanceSchema.savingsEventsTable), [event]);
      expect(await reopened.query(_transactions), tracked[_transactions]);
      expect(await reopened.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'the earliest supported Tasks database upgrades directly to v9',
    () async {
      final legacy = await databaseFactoryFfi.openDatabase(
        '${directory.path}/life_saarthi_direct-v1.db',
        options: sqflite.OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute('''
          CREATE TABLE tasks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            description TEXT,
            priority TEXT NOT NULL,
            status TEXT NOT NULL,
            created_at TEXT NOT NULL,
            due_date TEXT
          )
        '''),
        ),
      );
      final createdAt = _date.toIso8601String();
      await legacy.insert('tasks', {
        'id': 'legacy-task',
        'title': 'Keep the original task',
        'priority': 'high',
        'status': 'pending',
        'created_at': createdAt,
        'due_date': createdAt,
      });
      await legacy.close();

      final service = openUser('direct-v1');
      final upgraded = await service.database;
      expect(await upgraded.getVersion(), 11);
      expect(
        (await upgraded.query('tasks')).single,
        containsPair('created_at', createdAt),
      );
      expect(
        (await upgraded.query('tasks')).single,
        containsPair('due_date', createdAt),
      );
      expect(
        (await upgraded.query('tasks')).single,
        containsPair('completed_at', null),
      );
      final outbox = (await upgraded.query('task_sync_outbox')).single;
      expect(outbox['task_id'], 'legacy-task');
      expect(outbox['status'], 'pending');
      expect(outbox['payload'], contains('Keep the original task'));
      expect(await upgraded.query(_transactions), isEmpty);
      expect(await upgraded.query(FinanceSchema.budgetsTable), isEmpty);
      expect(await upgraded.query(FinanceSchema.savingsGoalsTable), isEmpty);
      expect(await upgraded.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await service.close();
      final reopened = await openUser('direct-v1').database;
      expect(await reopened.getVersion(), 11);
      expect(await reopened.query('task_sync_outbox'), [outbox]);
    },
  );

  test('a database from a newer app cannot be silently downgraded', () async {
    final initial = openUser('future-version-guard');
    final db = await initial.database;
    await seedAccountsAndCategories(db);
    await db.insert(_transactions, createTransaction('existing'));
    final original = await db.query(_transactions);
    final path = db.path;
    await db.setVersion(99);
    await initial.close();

    await expectLater(
      openUser('future-version-guard').database,
      throwsStateError,
    );
    final inspect = await databaseFactoryFfi.openDatabase(path);
    expect(await inspect.getVersion(), 99);
    expect(await inspect.query(_transactions), original);
    await inspect.close();
  });

  test(
    'finance data persists after reopen and remains isolated per user',
    () async {
      final serviceA = openUser('finance-user-a');
      final serviceB = openUser('finance-user-b');

      final dbA = await serviceA.database;
      final dbB = await serviceB.database;

      await seedAccountsAndCategories(dbA);

      await dbA.insert(_transactions, createTransaction('expense-a'));

      expect(dbA.path, isNot(dbB.path));

      expect(await dbB.query(_accounts), isEmpty);
      expect(await dbB.query(_categories), isEmpty);
      expect(await dbB.query(_transactions), isEmpty);

      await serviceA.close();

      final reopened = await openUser('finance-user-a').database;

      expect(await reopened.query(_accounts), hasLength(2));
      expect(await reopened.query(_categories), hasLength(2));

      final transactions = await reopened.query(_transactions);

      expect(transactions, hasLength(1));
      expect(transactions.single['id'], 'expense-a');
      expect(transactions.single['amount_paise'], 5000);

      expect(await reopened.rawQuery('PRAGMA foreign_keys'), [
        {'foreign_keys': 1},
      ]);
    },
  );

  test(
    'concurrent counts keep both transfer directions and lines isolated',
    () async {
      final service = openUser('parallel-counts');
      final db = await service.database;
      await seedAccountsAndCategories(db);
      final day = DateTime(2026, 12, 9);
      for (final (id, source, destination, amount, date) in [
        ('in', 'bank-a', 'cash-a', 525, day),
        ('out', 'cash-a', 'bank-a', 125, day),
        ('later', 'bank-a', 'cash-a', 50, DateTime(2026, 12, 10)),
      ]) {
        await db.insert(_transactions, {
          ...createTransaction(
            id,
            type: 'transfer',
            accountId: source,
            categoryId: null,
            destinationAccountId: destination,
            amount: amount,
          ),
          'transaction_date_ms': date.millisecondsSinceEpoch,
        });
      }
      final before = await db.query(_transactions, orderBy: 'id');
      final repo = FinanceCashRepository(
        service,
        () => false,
        clock: () => DateTime(2026, 12, 10, 12),
      );
      await repo.save(CashKind.coin, 100);
      final coin = (await repo.denominations()).single;
      final results = await Future.wait([
        for (final quantity in [0, 3, 5])
          repo.recordCount('cash-a', day, {coin: quantity}),
      ]);
      expect(results.map((count) => count.id).toSet(), hasLength(3));
      expect(results.map((count) => count.ledger), [400, 400, 400]);
      expect(
        results.map((count) => count.variance),
        [-400, -100, 100].map(BigInt.from),
      );
      expect(await repo.lines(results.first.id), isEmpty);
      expect((await repo.lines(results[1].id)).single.quantity, 3);
      expect((await repo.lines(results.last.id)).single.quantity, 5);
      expect(await db.query(_transactions, orderBy: 'id'), before);
    },
  );

  test('two counts on one day stay independent immutable snapshots', () async {
    final service = openUser('double-count');
    final db = await service.database;
    await db.insert(
      _accounts,
      createAccount('cash', type: 'cash', balance: 500),
    );
    final repo = FinanceCashRepository(
      service,
      () => false,
      clock: () => DateTime(2026, 12, 10, 12),
    );
    await repo.save(CashKind.note, 500);
    final note = (await repo.denominations()).single;
    final day = DateTime(2026, 12, 9);
    final first = await repo.recordCount('cash', day, {note: 2});
    final second = await repo.recordCount('cash', day, {note: 3});
    expect(first.id, isNot(second.id));
    expect(first.counted, 1000);
    expect(second.counted, 1500);
    expect(first.ledger, 500);
    expect(second.ledger, 500);
    final history = await repo.history('cash');
    expect(history.map((count) => count.id).toList(), [second.id, first.id]);
    expect((await repo.lines(first.id)).single.quantity, 2);
    expect((await repo.lines(second.id)).single.quantity, 3);
    // Counts never write ledger rows and never alter account rows.
    expect(await db.query(_transactions), isEmpty);
    expect(await db.query(_accounts), hasLength(1));
    await service.close();
  });
}
