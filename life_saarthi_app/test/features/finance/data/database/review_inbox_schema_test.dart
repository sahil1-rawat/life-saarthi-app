import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 1 (D12): additive schema v11 -> v12 migration verification.
// Isolated host test databases only; the physical installation is untouched.
// No repository, notifier or ingestion code exists yet: these tests verify
// the structures, constraints, indexes and lifecycle guarantees only.

final _timestamp = DateTime.utc(2026, 12, 21).millisecondsSinceEpoch;

const _accounts = FinanceSchema.accountsTable;
const _categories = FinanceSchema.categoriesTable;
const _transactions = FinanceSchema.transactionsTable;
const _reviewInbox = FinanceSchema.reviewInboxTable;
const _reviewMap = FinanceSchema.reviewAccountMapTable;
const _tombstones = FinanceSchema.reviewDedupTombstonesTable;

const _legacyTables = [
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
  'finance_denominations',
  'finance_cash_counts',
  'finance_cash_lines',
];

// ==========================================
// FIXTURES
// ==========================================

Map<String, Object?> createAccount(
  String id, {
  String type = 'savings',
  int balance = 100000,
  String? lastFour,
  bool archived = false,
}) {
  return {
    'id': id,
    'name': id,
    'account_type': type,
    'opening_balance_paise': balance,
    'opening_balance_date': '2026-12-07',
    'last_four_digits': lastFour,
    'is_archived': archived ? 1 : 0,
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
  int? deletedAtMs,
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
    'deleted_at_ms': deletedAtMs,
  };
}

/// Deterministic 64-character lowercase hex delivery identity.
String deliveryKey(int n) => n.toRadixString(16).padLeft(64, '0');

Map<String, Object?> createReviewRow(
  String id, {
  String source = 'com.phonepe.app',
  String action = 'received',
  int amount = 5000,
  required String key,
  String? fingerprint,
  int keyReused = 0,
  String? reference,
  String? suffix,
  String? party,
  int? postedMs,
  int? eventTimeMs,
  String status = 'review_required',
  String? accountId,
  String? ledgerId,
  String? matchedId,
  int? recordedAtMs,
}) {
  return {
    'id': id,
    'source': source,
    'action': action,
    'amount_paise': amount,
    'delivery_key': key,
    'content_fingerprint': fingerprint ?? 'f' * 64,
    'key_reused': keyReused,
    'reference': reference,
    'suffix': suffix,
    'party': party,
    'posted_ms': postedMs,
    'event_time_ms': eventTimeMs,
    'status': status,
    'account_id': accountId,
    'ledger_id': ledgerId,
    'matched_id': matchedId,
    'recorded_at_ms': recordedAtMs,
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  };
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

Future<Map<String, List<Map<String, Object?>>>> snapshotAll(
  sqflite.Database db,
) async {
  final snapshot = <String, List<Map<String, Object?>>>{};

  for (final table in _legacyTables) {
    snapshot[table] = await db.query(table);
  }

  return snapshot;
}

/// Rewinds an open v12 database to a populated legacy v11 state by removing
/// only the additive review structures and lowering the file version.
Future<String> rewindToV11(DatabaseService service) async {
  final db = await service.database;
  final path = db.path;

  await service.close();

  final fixture = await databaseFactoryFfi.openDatabase(
    path,
    options: sqflite.OpenDatabaseOptions(singleInstance: false),
  );

  try {
    await fixture.execute('DROP TABLE $_reviewInbox');
    await fixture.execute('DROP TABLE $_reviewMap');
    await fixture.execute('DROP TABLE $_tombstones');

    final leftovers = await fixture.query(
      'sqlite_master',
      columns: ['name'],
      where: "name LIKE 'review%' OR name LIKE 'idx_review%'",
    );

    expect(leftovers, isEmpty, reason: 'Review objects survived the rewind');
    await fixture.setVersion(11);
  } finally {
    await fixture.close();
  }

  return path;
}

Future<void> seedPopulatedLegacyData(sqflite.Database db) async {
  await db.insert(_accounts, createAccount('bank-a', lastFour: '1234'));
  await db.insert(
    _accounts,
    createAccount('bank-b', type: 'current', balance: 50000, lastFour: '5678'),
  );
  await db.insert(
    _accounts,
    createAccount('cash-a', type: 'cash', balance: 0, archived: true),
  );

  await db.insert(_categories, createCategory('cat-expense'));
  await db.insert(_categories, createCategory('cat-income', type: 'income'));

  // One row of every ledger type, plus a refund/reversal reference pair and
  // a soft-deleted entry, so the migration is verified against the full
  // constraint surface of v11.
  await db.insert(
    _transactions,
    createTransaction(
      'tx-income',
      type: 'income',
      categoryId: 'cat-income',
      amount: 25000,
    ),
  );
  await db.insert(_transactions, createTransaction('tx-expense', amount: 5000));
  await db.insert(
    _transactions,
    createTransaction(
      'tx-transfer',
      type: 'transfer',
      categoryId: null,
      destinationAccountId: 'bank-b',
      amount: 10000,
    ),
  );
  await db.insert(
    _transactions,
    createTransaction(
      'tx-refund',
      type: 'expenseRefund',
      amount: 2000,
      referenceTransactionId: 'tx-expense',
    ),
  );
  await db.insert(
    _transactions,
    createTransaction(
      'tx-reversal',
      type: 'incomeReversal',
      categoryId: 'cat-income',
      amount: 5000,
      referenceTransactionId: 'tx-income',
    ),
  );
  await db.insert(
    _transactions,
    createTransaction(
      'tx-adjustment',
      type: 'balanceAdjustment',
      accountId: 'bank-b',
      categoryId: null,
      adjustmentDirection: 'increase',
      amount: 1000,
    ),
  );
  await db.insert(
    _transactions,
    createTransaction('tx-deleted', amount: 3000, deletedAtMs: _timestamp),
  );

  await db.insert(FinanceSchema.budgetsTable, {
    'id': 'budget-1',
    'month_start': '2026-12-01',
    'category_id': 'cat-expense',
    'limit_paise': 50000,
    'is_archived': 0,
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  });

  await db.insert(FinanceSchema.savingsGoalsTable, {
    'id': 'goal-1',
    'name': 'Emergency fund',
    'target_paise': 100000,
    'target_date': '2027-01-01',
    'is_archived': 0,
    'created_at_ms': _timestamp,
    'updated_at_ms': _timestamp,
  });
  await db.insert(FinanceSchema.savingsEventsTable, {
    'id': 'event-1',
    'goal_id': 'goal-1',
    'event_type': 'contribution',
    'delta_paise': 10000,
    'recorded_at_ms': _timestamp,
  });

  await db.insert('finance_denominations', {
    'kind': 'note',
    'value_paise': 100,
  });
  await db.insert('finance_denominations', {'kind': 'coin', 'value_paise': 5});

  await db.insert('finance_cash_counts', {
    'account_id': 'bank-a',
    'count_date': '2026-12-21',
    'recorded_at_ms': _timestamp,
    'counted_paise': 56700,
    'ledger_paise': 56700,
  });
  await db.insert('finance_cash_lines', {
    'count_id': 1,
    'kind': 'note',
    'value_paise': 100,
    'quantity': 500,
  });

  await db.insert('tasks', {
    'id': 'task-1',
    'title': 'Existing task',
    'priority': 'high',
    'status': 'pending',
    'created_at': '2026-12-21T00:00:00.000Z',
  });
  await db.insert('task_sync_metadata', {
    'task_id': 'task-1',
    'cloud_revision': 0,
    'is_deleted': 0,
  });
  await db.insert('task_sync_outbox', {
    'mutation_id': 'mut-1',
    'task_id': 'task-1',
    'operation': 'upsert',
    'payload': '{}',
    'status': 'pending',
    'created_at': '2026-12-21T00:00:00.000Z',
    'retry_count': 0,
  });
  await db.insert('task_sync_pull_state', {
    'id': 1,
    'checkpoint_seconds': 100,
    'checkpoint_nanos': 200,
    'last_full_scan_ms': _timestamp,
  });
  await db.insert('task_sync_deferred', {'task_id': 'task-1'});
}

// ==========================================
// TEST SUITE
// ==========================================

void main() {
  sqfliteFfiInit();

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
      'life_saarthi_review_inbox_',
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
    'fresh install creates version 12 with empty review structures',
    () async {
      final db = await openUser('fresh-user').database;

      expect(await db.getVersion(), 12);

      final tables = await tableNames(db);

      expect(tables, containsAll(_legacyTables));
      expect(tables, containsAll([_reviewInbox, _reviewMap, _tombstones]));

      expect(await db.query(_reviewInbox), isEmpty);
      expect(await db.query(_reviewMap), isEmpty);
      expect(await db.query(_tombstones), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      final indexes = await db.query(
        'sqlite_master',
        columns: ['name', 'sql'],
        where: "name LIKE 'idx_review_inbox%'",
      );

      expect(
        indexes.map((row) => row['name']),
        containsAll([
          'idx_review_inbox_delivery',
          'idx_review_inbox_ledger',
          'idx_review_inbox_status',
        ]),
      );
      expect(
        indexes.firstWhere(
          (row) => row['name'] == 'idx_review_inbox_ledger',
        )['sql'],
        contains('WHERE ledger_id IS NOT NULL'),
      );

      final indexList = await db.rawQuery('PRAGMA index_list($_reviewInbox)');
      final uniqueByName = {
        for (final row in indexList) row['name'] as String: row['unique'] == 1,
      };

      expect(uniqueByName['idx_review_inbox_delivery'], isTrue);
      expect(uniqueByName['idx_review_inbox_ledger'], isTrue);
      expect(uniqueByName['idx_review_inbox_status'], isFalse);
    },
  );

  // ==========================================
  // POPULATED v11 -> v12 MIGRATION
  // ==========================================

  test(
    'populated v11 database migrates additively without changing data',
    () async {
      final service = openUser('migration-user');
      final seeded = await service.database;

      await seedPopulatedLegacyData(seeded);

      final before = await snapshotAll(seeded);
      final ledger = FinanceTransactionRepository(databaseService: service);
      // readLedgerBalance rejects non-ordinary types (balanceUnavailable),
      // so the seeded refund/reversal/adjustment rows are compared through
      // the ordinary-type summary plus the byte-identical account and
      // transaction snapshots above; together they fully determine derived
      // balances.
      final summariesBefore = {
        for (final id in ['bank-a', 'bank-b', 'cash-a'])
          id: await ledger.getSummary(accountId: id),
      };

      final path = await rewindToV11(service);

      // Reopening the same user's database triggers the v11 -> v12 migration.
      final reopened = openUser('migration-user');
      final migrated = await reopened.database;

      expect(await migrated.getVersion(), 12);

      for (final table in _legacyTables) {
        expect(
          await migrated.query(table),
          before[table],
          reason: 'Data changed in $table during migration',
        );
      }

      final ledgerAfter = FinanceTransactionRepository(
        databaseService: reopened,
      );
      final summariesAfter = {
        for (final id in ['bank-a', 'bank-b', 'cash-a'])
          id: await ledgerAfter.getSummary(accountId: id),
      };

      expect(summariesAfter, summariesBefore);
      expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // Review structures exist, are empty, and the legacy file survived.
      expect(File(path).existsSync(), isTrue);
      final tables = await tableNames(migrated);

      expect(tables, containsAll([_reviewInbox, _reviewMap, _tombstones]));
      expect(await migrated.query(_reviewInbox), isEmpty);
      expect(await migrated.query(_reviewMap), isEmpty);
      expect(await migrated.query(_tombstones), isEmpty);
    },
  );

  test(
    'repeated database opening is idempotent and review data persists',
    () async {
      final service = openUser('reopen-user');
      final db = await service.database;

      await db.insert(_accounts, createAccount('bank-a'));
      await db.insert(
        _reviewInbox,
        createReviewRow('row-1', key: deliveryKey(1)),
      );

      await service.close();

      for (var reopen = 0; reopen < 2; reopen++) {
        final reopened = openUser('reopen-user');
        try {
          final current = await reopened.database;

          expect(await current.getVersion(), 12);

          final tables = await tableNames(current);

          expect(tables, containsAll([_reviewInbox, _reviewMap, _tombstones]));
          expect(await current.query(_accounts), hasLength(1));
          expect(await current.query(_reviewInbox), hasLength(1));
          expect((await current.query(_reviewInbox)).single['id'], 'row-1');
        } finally {
          await reopened.close();
        }
      }
    },
  );

  // ==========================================
  // MIGRATION FAILURE AND RETRY
  // ==========================================

  test(
    'failed v12 migration rolls back completely and retry recovers',
    () async {
      final service = openUser('rollback-user');
      final seeded = await service.database;

      await seedPopulatedLegacyData(seeded);

      final before = await snapshotAll(seeded);
      final path = await rewindToV11(service);

      // Introduce a wrong-shaped review_inbox collision: the upgrade guard
      // must detect the incomplete review schema before creating anything.
      final fixture = await databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(singleInstance: false),
      );

      try {
        await fixture.execute('CREATE TABLE $_reviewInbox (x INTEGER)');
      } finally {
        await fixture.close();
      }

      final failed = openUser('rollback-user');

      await expectLater(failed.database, throwsStateError);

      final inspection = await databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(singleInstance: false),
      );

      try {
        expect(await inspection.getVersion(), 11);

        // The collision survives untouched and nothing else was created.
        final columns = await inspection.rawQuery(
          'PRAGMA table_info($_reviewInbox)',
        );

        expect(columns.map((column) => column['name']), ['x']);

        final tables = await tableNames(inspection);

        expect(tables, isNot(contains(_reviewMap)));
        expect(tables, isNot(contains(_tombstones)));

        for (final table in _legacyTables) {
          expect(await inspection.query(table), before[table]);
        }

        await inspection.execute('DROP TABLE $_reviewInbox');
      } finally {
        await inspection.close();
      }

      // Retry after removing the collision completes the migration.
      final retried = await failed.database;

      expect(await retried.getVersion(), 12);

      for (final table in _legacyTables) {
        expect(await retried.query(table), before[table]);
      }

      final columns = await retried.rawQuery(
        'PRAGMA table_info($_reviewInbox)',
      );

      expect(
        columns.map((column) => column['name']),
        containsAll([
          'id',
          'source',
          'action',
          'amount_paise',
          'delivery_key',
          'content_fingerprint',
          'status',
          'ledger_id',
        ]),
      );
      expect(await retried.query(_reviewInbox), isEmpty);
      expect(await retried.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  // ==========================================
  // DOWNGRADE REFUSAL
  // ==========================================

  test('downgrade refusal keeps the v12 database intact', () async {
    final service = openUser('downgrade-user');
    final db = await service.database;

    await db.insert(_accounts, createAccount('bank-a'));
    await db.insert(_categories, createCategory('cat-expense'));
    await db.insert(
      _transactions,
      createTransaction('tx-1', accountId: 'bank-a'),
    );
    await db.insert(
      _reviewInbox,
      createReviewRow('row-1', key: deliveryKey(1)),
    );

    final path = db.path;

    await service.close();

    // An older binary refusing the newer database must throw and leave the
    // file untouched: no deletion, no recreation, no schema change.
    await expectLater(
      databaseFactoryFfi.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(
          version: 11,
          onDowngrade: (db, oldVersion, newVersion) {
            throw StateError(
              'This database requires a newer version of Life Saarthi.',
            );
          },
        ),
      ),
      throwsStateError,
    );

    expect(File(path).existsSync(), isTrue);

    final inspection = await databaseFactoryFfi.openDatabase(
      path,
      options: sqflite.OpenDatabaseOptions(singleInstance: false),
    );

    try {
      expect(await inspection.getVersion(), 12);

      final tables = await tableNames(inspection);

      expect(
        tables,
        containsAll([
          _legacyTables.first,
          _reviewInbox,
          _reviewMap,
          _tombstones,
        ]),
      );
      expect(await inspection.query(_accounts), hasLength(1));
      expect(await inspection.query(_transactions), hasLength(1));
      expect(await inspection.query(_reviewInbox), hasLength(1));
    } finally {
      await inspection.close();
    }
  });

  // ==========================================
  // PER-USER ISOLATION
  // ==========================================

  test('review structures are isolated per user database', () async {
    final userA = openUser('isolation-a');
    final dbA = await userA.database;

    await dbA.insert(_accounts, createAccount('bank-a'));
    await dbA.insert(
      _reviewInbox,
      createReviewRow('row-a', key: deliveryKey(1)),
    );

    final userB = openUser('isolation-b');
    final dbB = await userB.database;

    expect(dbB.path, contains('life_saarthi_isolation-b.db'));
    expect(dbB.path, isNot(dbA.path));
    expect(await dbB.query(_reviewInbox), isEmpty);
    expect(await dbB.query(_reviewMap), isEmpty);
    expect(await dbB.query(_tombstones), isEmpty);
    expect(await dbB.query(_accounts), isEmpty);

    expect(await dbA.query(_reviewInbox), hasLength(1));

    await userB.close();

    expect(await dbA.query(_reviewInbox), hasLength(1));
    expect((await dbA.query(_reviewInbox)).single['id'], 'row-a');
  });

  // ==========================================
  // REVIEW INBOX CONSTRAINTS
  // ==========================================

  test(
    'review inbox enforces delivery identity and ledger link uniqueness',
    () async {
      final db = await openUser('identity-user').database;

      await db.insert(_accounts, createAccount('bank-a'));
      await db.insert(_categories, createCategory('cat-expense'));
      await db.insert(
        _transactions,
        createTransaction('tx-1', accountId: 'bank-a'),
      );

      await db.insert(
        _reviewInbox,
        createReviewRow('row-1', key: deliveryKey(1), accountId: 'bank-a'),
      );

      // Same delivery identity for the same source is rejected.
      await expectLater(
        db.insert(_reviewInbox, createReviewRow('row-2', key: deliveryKey(1))),
        throwsA(isA<sqflite.DatabaseException>()),
      );

      // The same key string under a different source is a distinct identity.
      await db.insert(
        _reviewInbox,
        createReviewRow(
          'row-3',
          source: 'com.sbi.lotusintouch',
          key: deliveryKey(1),
        ),
      );

      // One ledger entry may back at most one inbox row.
      await db.insert(
        _reviewInbox,
        createReviewRow('row-4', key: deliveryKey(4), ledgerId: 'tx-1'),
      );

      await expectLater(
        db.insert(
          _reviewInbox,
          createReviewRow('row-5', key: deliveryKey(5), ledgerId: 'tx-1'),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );

      // Multiple unlinked rows coexist (partial unique index).
      await db.insert(
        _reviewInbox,
        createReviewRow('row-6', key: deliveryKey(6)),
      );

      // Foreign keys are enforced for both optional links.
      await expectLater(
        db.insert(
          _reviewInbox,
          createReviewRow('row-7', key: deliveryKey(7), ledgerId: 'missing'),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );

      await expectLater(
        db.insert(
          _reviewInbox,
          createReviewRow('row-8', key: deliveryKey(8), accountId: 'missing'),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );
    },
  );

  test(
    'review inbox enforces paise bounds, classifications and key formats',
    () async {
      final db = await openUser('constraints-user').database;
      var seq = 100;

      Future<void> expectRejected(Map<String, Object?> overrides) async {
        seq++;

        await expectLater(
          db.insert(
            _reviewInbox,
            createReviewRow('row-$seq', key: deliveryKey(seq))
              ..addAll(overrides),
          ),
          throwsA(isA<sqflite.DatabaseException>()),
        );
      }

      // Valid boundary amount and all eight parser actions are accepted.
      await db.insert(
        _reviewInbox,
        createReviewRow(
          'row-max',
          key: deliveryKey(99),
          amount: MoneyUtils.maxAbsPaise,
        ),
      );

      for (final action in [
        'paid',
        'sent',
        'received',
        'debited',
        'credited',
        'refunded',
        'reversed',
        'transferred',
      ]) {
        seq++;

        await db.insert(
          _reviewInbox,
          createReviewRow('row-$seq', key: deliveryKey(seq), action: action),
        );
      }

      for (final status in [
        'detected',
        'review_required',
        'duplicate',
        'ignored',
        'recorded',
      ]) {
        seq++;

        await db.insert(
          _reviewInbox,
          createReviewRow('row-$seq', key: deliveryKey(seq), status: status),
        );
      }

      // Integer paise bounds mirror the ledger exactly. A numeric string such
      // as '100' is coerced by SQLite INTEGER affinity, so the typeof check
      // is probed with a non-numeric string instead.
      await expectRejected({'amount_paise': 0});
      await expectRejected({'amount_paise': -5});
      await expectRejected({'amount_paise': 1.5});
      await expectRejected({'amount_paise': 'abc'});
      await expectRejected({'amount_paise': MoneyUtils.maxAbsPaise + 1});

      // Classification and source allowlists.
      await expectRejected({'status': 'bogus'});
      await expectRejected({'action': 'bogus'});
      await expectRejected({'source': 'com.evil.app'});

      // Masked suffix format.
      await expectRejected({'suffix': '12'});
      await expectRejected({'suffix': '12345'});
      await expectRejected({'suffix': 'abcd'});
      await expectRejected({'reference': '   '});

      // Flag and timestamp integrity.
      await expectRejected({'key_reused': 2});
      await expectRejected({'created_at_ms': null});
      await expectRejected({'created_at_ms': 'text'});
      await expectRejected({'posted_ms': 'text'});
      await expectRejected({'event_time_ms': 1.5});

      // SHA-256 lowercase hex delivery identities only.
      await expectRejected({'delivery_key': 'a' * 63});
      await expectRejected({'delivery_key': 'A' * 64});
      await expectRejected({'content_fingerprint': 'f' * 63});

      // Identifier sanity.
      await expectRejected({'id': '   '});

      // Valid optional fields remain accepted.
      seq++;

      await db.insert(
        _reviewInbox,
        createReviewRow(
          'row-$seq',
          key: deliveryKey(seq),
          suffix: '1234',
          reference: '202612210001',
          party: 'Ravi',
          postedMs: _timestamp,
          eventTimeMs: _timestamp,
          keyReused: 1,
          status: 'recorded',
          recordedAtMs: _timestamp,
        ),
      );
    },
  );

  // ==========================================
  // ACCOUNT MAPPING AND TOMBSTONE CONSTRAINTS
  // ==========================================

  test('account mapping enforces uniqueness, references and restrict', () async {
    final db = await openUser('mapping-user').database;

    await db.insert(_accounts, createAccount('bank-a', lastFour: '1234'));

    await db.insert(_reviewMap, {
      'source': 'com.phonepe.app',
      'suffix': '1234',
      'account_id': 'bank-a',
      'created_at_ms': _timestamp,
      'updated_at_ms': _timestamp,
    });

    // One mapping per source + masked suffix.
    await expectLater(
      db.insert(_reviewMap, {
        'source': 'com.phonepe.app',
        'suffix': '1234',
        'account_id': 'bank-a',
        'created_at_ms': _timestamp,
        'updated_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    // The same suffix under another source is distinct.
    await db.insert(_reviewMap, {
      'source': 'com.sbi.lotusintouch',
      'suffix': '1234',
      'account_id': 'bank-a',
      'created_at_ms': _timestamp,
      'updated_at_ms': _timestamp,
    });

    await expectLater(
      db.insert(_reviewMap, {
        'source': 'com.google.android.apps.nbu.paisa.user',
        'suffix': '1234',
        'account_id': 'missing',
        'created_at_ms': _timestamp,
        'updated_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await expectLater(
      db.insert(_reviewMap, {
        'source': 'com.phonepe.app',
        'suffix': '12',
        'account_id': 'bank-a',
        'created_at_ms': _timestamp,
        'updated_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await expectLater(
      db.insert(_reviewMap, {
        'source': 'com.phonepe.app',
        'suffix': '5678',
        'account_id': 'bank-a',
        'created_at_ms': null,
        'updated_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    // Referenced accounts cannot be hard-deleted (consistent with cash counts).
    await expectLater(
      db.delete(_accounts, where: 'id = ?', whereArgs: ['bank-a']),
      throwsA(isA<sqflite.DatabaseException>()),
    );
  });

  test('tombstones enforce guard identity and ledger reference', () async {
    final db = await openUser('tombstone-user').database;

    await db.insert(_accounts, createAccount('bank-a'));
    await db.insert(_categories, createCategory('cat-expense'));
    await db.insert(
      _transactions,
      createTransaction('tx-1', accountId: 'bank-a'),
    );

    await db.insert(_tombstones, {
      'source': 'com.phonepe.app',
      'delivery_key': deliveryKey(1),
      'recorded_ledger_id': 'tx-1',
      'recorded_at_ms': _timestamp,
    });

    await expectLater(
      db.insert(_tombstones, {
        'source': 'com.phonepe.app',
        'delivery_key': deliveryKey(1),
        'recorded_ledger_id': 'tx-1',
        'recorded_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await db.insert(_tombstones, {
      'source': 'com.sbi.lotusintouch',
      'delivery_key': deliveryKey(1),
      'recorded_ledger_id': 'tx-1',
      'recorded_at_ms': _timestamp,
    });

    await expectLater(
      db.insert(_tombstones, {
        'source': 'com.phonepe.app',
        'delivery_key': deliveryKey(2),
        'recorded_ledger_id': 'missing',
        'recorded_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await expectLater(
      db.insert(_tombstones, {
        'source': 'com.phonepe.app',
        'delivery_key': deliveryKey(3),
        'recorded_ledger_id': null,
        'recorded_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await expectLater(
      db.insert(_tombstones, {
        'source': 'com.phonepe.app',
        'delivery_key': 'a' * 63,
        'recorded_ledger_id': 'tx-1',
        'recorded_at_ms': _timestamp,
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    await expectLater(
      db.insert(_tombstones, {
        'source': 'com.phonepe.app',
        'delivery_key': deliveryKey(4),
        'recorded_ledger_id': 'tx-1',
        'recorded_at_ms': 'text',
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );
  });

  // ==========================================
  // SESSION LIFECYCLE
  // ==========================================

  test(
    'closed session rejects review writes and accepted data persists',
    () async {
      final service = openUser('review-lifecycle-user');
      final db = await service.database;

      await db.insert(
        _reviewInbox,
        createReviewRow('row-1', key: deliveryKey(1)),
      );

      await service.close();

      await expectLater(service.runOperation((db) async {}), throwsStateError);

      final reopened = openUser('review-lifecycle-user');

      try {
        final current = await reopened.database;

        expect(await current.getVersion(), 12);
        expect(await current.query(_reviewInbox), hasLength(1));
        expect((await current.query(_reviewInbox)).single['id'], 'row-1');
      } finally {
        await reopened.close();
      }
    },
  );
}
