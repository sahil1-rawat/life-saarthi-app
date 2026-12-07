import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _initialTime = DateTime.utc(2026, 12, 7, 10);

FinanceAccount makeAccount(
  String id, {
  String name = 'SBI Bank',
  int balance = 100000,
  bool archived = false,
}) {
  return FinanceAccount(
    id: id,
    name: name,
    type: FinanceAccountType.savings,
    openingBalancePaise: balance,
    openingBalanceDate: DateTime.utc(2026, 12, 7),
    bankName: 'State Bank of India',
    lastFourDigits: '0123',
    isArchived: archived,
    createdAt: _initialTime,
    updatedAt: _initialTime,
  );
}

Future<void> insertExpense(sqflite.Database db, String accountId) async {
  final timestamp = _initialTime.millisecondsSinceEpoch;

  await db.insert(FinanceSchema.categoriesTable, {
    'id': 'category-a',
    'name': 'Groceries',
    'category_type': 'expense',
    'created_at_ms': timestamp,
    'updated_at_ms': timestamp,
  });

  await db.insert(FinanceSchema.transactionsTable, {
    'id': 'expense-a',
    'account_id': accountId,
    'category_id': 'category-a',
    'transaction_type': 'expense',
    'amount_paise': 5000,
    'transaction_date_ms': timestamp,
    'created_at_ms': timestamp,
    'updated_at_ms': timestamp,
  });
}

Future<void> insertTransfer(
  sqflite.Database db, {
  required String source,
  required String destination,
}) async {
  final timestamp = _initialTime.millisecondsSinceEpoch;

  await db.insert(FinanceSchema.transactionsTable, {
    'id': 'transfer-a',
    'account_id': source,
    'destination_account_id': destination,
    'transaction_type': 'transfer',
    'amount_paise': 5000,
    'transaction_date_ms': timestamp,
    'created_at_ms': timestamp,
    'updated_at_ms': timestamp,
  });
}

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;

  late List<DatabaseService> services;

  late DatabaseService service;

  late FinanceAccountRepository repository;

  late DateTime now;

  DatabaseService openService(String uid) {
    final value = DatabaseService.forUser(uid);

    services.add(value);

    return value;
  }

  FinanceAccountRepository makeRepository(DatabaseService database) {
    return FinanceAccountRepository(
      databaseService: database,
      clock: () => now,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_finance_account_',
    );

    await databaseFactoryFfi.setDatabasesPath(directory.path);

    services = [];
    now = _initialTime;

    service = openService('finance-user-a');

    repository = makeRepository(service);

    await service.database;
  });

  tearDown(() async {
    try {
      for (final value in services.reversed) {
        await value.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  // ==========================================
  // CREATE AND READ
  // ==========================================

  test('01: creates account and retrieves identical values', () async {
    final created = await repository.createAccount(makeAccount('account-a'));

    final retrieved = await repository.getAccountById('account-a');

    expect(retrieved, isNotNull);
    expect(retrieved!.toMap(), created.toMap());

    expect(created.createdAt, now);
    expect(created.updatedAt, now);

    final accounts = await repository.getAccounts();

    expect(accounts, hasLength(1));
    expect(accounts.single.id, 'account-a');
  });

  test('02: empty database and missing account return empty results', () async {
    expect(await repository.getAccounts(), isEmpty);

    expect(await repository.getAccountById('missing'), isNull);
  });

  test('03: duplicate account ID is rejected without overwriting', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    await expectLater(
      repository.createAccount(
        makeAccount('account-a', name: 'Different Bank'),
      ),
      throwsStateError,
    );

    final retrieved = await repository.getAccountById('account-a');

    expect(retrieved!.toMap(), original.toMap());

    expect(await repository.getAccounts(), hasLength(1));
  });

  test('04: duplicate names are allowed for distinct IDs', () async {
    await repository.createAccount(makeAccount('account-a'));

    await repository.createAccount(makeAccount('account-b'));

    expect(await repository.getAccounts(), hasLength(2));
  });

  test('05: negative opening balance is persisted exactly', () async {
    final account = await repository.createAccount(
      makeAccount('account-a', balance: -50000),
    );

    final retrieved = await repository.getAccountById(account.id);

    expect(retrieved!.openingBalancePaise, -50000);
  });

  test('06: new archived account is rejected', () async {
    await expectLater(
      repository.createAccount(makeAccount('account-a', archived: true)),
      throwsArgumentError,
    );

    expect(await repository.getAccounts(), isEmpty);
  });

  // ==========================================
  // UPDATE
  // ==========================================

  test('07: editing preserves ID and creation timestamp', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    now = now.add(const Duration(minutes: 1));

    final updated = await repository.updateAccount(
      original.copyWith(
        name: 'Salary Account',
        type: FinanceAccountType.current,
      ),
    );

    expect(updated.id, original.id);
    expect(updated.createdAt, original.createdAt);
    expect(updated.currency, original.currency);

    expect(updated.name, 'Salary Account');
    expect(updated.type, FinanceAccountType.current);
    expect(updated.updatedAt, now);

    final persisted = await repository.getAccountById(original.id);

    expect(persisted!.toMap(), updated.toMap());
  });

  test('08: caller cannot overwrite creation timestamp', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final forged = FinanceAccount.fromMap({
      ...original.toMap(),
      'name': 'Updated Bank',
      'created_at_ms': 0,
    });

    final updated = await repository.updateAccount(forged);

    expect(updated.createdAt, original.createdAt);
    expect(updated.name, 'Updated Bank');
  });

  test('09: optional bank details can be cleared', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    await repository.updateAccount(
      original.copyWith(bankName: null, lastFourDigits: null),
    );

    final persisted = await repository.getAccountById(original.id);

    expect(persisted!.bankName, isNull);
    expect(persisted.lastFourDigits, isNull);
  });

  test(
    '10: opening balance and date can change without transactions',
    () async {
      final original = await repository.createAccount(makeAccount('account-a'));

      final updated = await repository.updateAccount(
        original.copyWith(
          openingBalancePaise: 250000,
          openingBalanceDate: DateTime.utc(2026, 12, 1),
        ),
      );

      expect(updated.openingBalancePaise, 250000);

      expect(updated.openingBalanceDate, DateTime.utc(2026, 12, 1));
    },
  );

  test(
    '11: opening balance and date are protected after transactions',
    () async {
      final original = await repository.createAccount(makeAccount('account-a'));

      final db = await service.database;

      await insertExpense(db, original.id);

      expect(await repository.hasTransactions(original.id), isTrue);

      await expectLater(
        repository.updateAccount(
          original.copyWith(openingBalancePaise: 999999),
        ),
        throwsStateError,
      );

      await expectLater(
        repository.updateAccount(
          original.copyWith(openingBalanceDate: DateTime.utc(2026, 12, 1)),
        ),
        throwsStateError,
      );

      final persisted = await repository.getAccountById(original.id);

      expect(persisted!.toMap(), original.toMap());

      expect(await db.query(FinanceSchema.transactionsTable), hasLength(1));
    },
  );

  test('12: incoming transfers also protect opening balance', () async {
    final source = await repository.createAccount(makeAccount('source'));

    final destination = await repository.createAccount(
      makeAccount('destination'),
    );

    await insertTransfer(
      await service.database,
      source: source.id,
      destination: destination.id,
    );

    expect(await repository.hasTransactions(source.id), isTrue);

    expect(await repository.hasTransactions(destination.id), isTrue);

    await expectLater(
      repository.updateAccount(
        destination.copyWith(openingBalancePaise: 999999),
      ),
      throwsStateError,
    );
  });

  test('13: descriptive fields remain editable with transactions', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final db = await service.database;

    await insertExpense(db, original.id);

    final before = await db.query(FinanceSchema.transactionsTable);

    final updated = await repository.updateAccount(
      original.copyWith(name: 'Primary Bank Account'),
    );

    expect(updated.name, 'Primary Bank Account');

    expect(await db.query(FinanceSchema.transactionsTable), before);
  });

  test('14: stale account snapshot cannot overwrite newer edits', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final latest = await repository.updateAccount(
      original.copyWith(name: 'Latest Name'),
    );

    await expectLater(
      repository.updateAccount(original.copyWith(name: 'Stale Name')),
      throwsStateError,
    );

    final persisted = await repository.getAccountById(original.id);

    expect(persisted!.toMap(), latest.toMap());
  });

  test('15: unchanged update does not modify timestamp', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    now = now.add(const Duration(minutes: 10));

    final updated = await repository.updateAccount(original);

    expect(updated.toMap(), original.toMap());
  });

  test('16: timestamps advance despite same or backward clock', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final first = await repository.updateAccount(
      original.copyWith(name: 'First Update'),
    );

    expect(
      first.updatedAt,
      original.updatedAt.add(const Duration(milliseconds: 1)),
    );

    now = now.subtract(const Duration(days: 1));

    final second = await repository.updateAccount(
      first.copyWith(name: 'Second Update'),
    );

    expect(second.updatedAt.isAfter(first.updatedAt), isTrue);
  });

  // ==========================================
  // ARCHIVE AND RESTORE
  // ==========================================

  test('17: archive hides account without deleting history', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final db = await service.database;

    await insertExpense(db, original.id);

    final history = await db.query(FinanceSchema.transactionsTable);

    final archived = await repository.archiveAccount(original.id);

    expect(archived.isArchived, isTrue);

    expect(await repository.getAccounts(), isEmpty);

    expect(
      await repository.getAccounts(filter: FinanceAccountFilter.archived),
      hasLength(1),
    );

    expect(await db.query(FinanceSchema.transactionsTable), history);
  });

  test('18: restoring account makes it active again', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    await repository.archiveAccount(original.id);

    final restored = await repository.restoreAccount(original.id);

    expect(restored.isArchived, isFalse);
    expect(restored.createdAt, original.createdAt);

    expect(await repository.getAccounts(), hasLength(1));

    expect(
      await repository.getAccounts(filter: FinanceAccountFilter.archived),
      isEmpty,
    );
  });

  test('19: repeated archive and restore are idempotent', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final firstArchive = await repository.archiveAccount(original.id);

    now = now.add(const Duration(minutes: 1));

    final secondArchive = await repository.archiveAccount(original.id);

    expect(secondArchive.toMap(), firstArchive.toMap());

    final firstRestore = await repository.restoreAccount(original.id);

    now = now.add(const Duration(minutes: 1));

    final secondRestore = await repository.restoreAccount(original.id);

    expect(secondRestore.toMap(), firstRestore.toMap());
  });

  test('20: archived account must be restored before editing', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final archived = await repository.archiveAccount(original.id);

    await expectLater(
      repository.updateAccount(archived.copyWith(name: 'Invalid Edit')),
      throwsStateError,
    );
  });

  test('21: regular update cannot bypass archival API', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    await expectLater(
      repository.updateAccount(original.copyWith(isArchived: true)),
      throwsStateError,
    );

    final persisted = await repository.getAccountById(original.id);

    expect(persisted!.isArchived, isFalse);
  });

  test('22: missing account mutations are rejected', () async {
    await expectLater(
      repository.updateAccount(makeAccount('missing')),
      throwsStateError,
    );

    await expectLater(repository.archiveAccount('missing'), throwsStateError);

    await expectLater(repository.restoreAccount('missing'), throwsStateError);

    await expectLater(repository.hasTransactions('missing'), throwsStateError);
  });

  // ==========================================
  // FILTERING AND SORTING
  // ==========================================

  test('23: filters return deterministic account ordering', () async {
    await repository.createAccount(makeAccount('z', name: 'Z Bank'));

    await repository.createAccount(makeAccount('b', name: 'alpha'));

    await repository.createAccount(makeAccount('a', name: 'Alpha'));

    await repository.createAccount(
      makeAccount('archived', name: 'Archived Bank'),
    );

    await repository.archiveAccount('archived');

    final active = await repository.getAccounts();

    expect(active.map((account) => account.id).toList(), ['a', 'b', 'z']);

    final archived = await repository.getAccounts(
      filter: FinanceAccountFilter.archived,
    );

    expect(archived.single.id, 'archived');

    final all = await repository.getAccounts(filter: FinanceAccountFilter.all);

    expect(all.map((account) => account.id).toList(), [
      'a',
      'b',
      'z',
      'archived',
    ]);
  });

  // ==========================================
  // ATOMICITY AND CONCURRENCY
  // ==========================================

  test('24: failed database update preserves original account', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final db = await service.database;

    await db.execute('''
      CREATE TRIGGER reject_finance_account_update
      BEFORE UPDATE ON finance_accounts
      BEGIN
        SELECT RAISE(ABORT, 'Test update failure');
      END
    ''');

    await expectLater(
      repository.updateAccount(original.copyWith(name: 'Failed Update')),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    final persisted = await repository.getAccountById(original.id);

    expect(persisted!.toMap(), original.toMap());
  });

  test('25: concurrent duplicate creation succeeds only once', () async {
    Future<bool> attempt(String name) async {
      try {
        await repository.createAccount(makeAccount('same-id', name: name));

        return true;
      } on StateError {
        return false;
      }
    }

    final results = await Future.wait([
      attempt('First Account'),
      attempt('Second Account'),
    ]);

    expect(results.where((result) => result), hasLength(1));

    expect(await repository.getAccounts(), hasLength(1));
  });

  // ==========================================
  // USER ISOLATION AND PERSISTENCE
  // ==========================================

  test('26: separate users can use same ID independently', () async {
    final otherService = openService('finance-user-b');

    final otherRepository = makeRepository(otherService);

    await repository.createAccount(makeAccount('same-id', name: 'User A Bank'));

    expect(await otherRepository.getAccountById('same-id'), isNull);

    await otherRepository.createAccount(
      makeAccount('same-id', name: 'User B Bank'),
    );

    await repository.archiveAccount('same-id');

    final accountB = await otherRepository.getAccountById('same-id');

    expect(accountB!.name, 'User B Bank');
    expect(accountB.isArchived, isFalse);
  });

  test('27: account persists after closing and reopening database', () async {
    final original = await repository.createAccount(makeAccount('account-a'));

    final archived = await repository.archiveAccount(original.id);

    await service.close();

    final reopened = makeRepository(openService('finance-user-a'));

    final persisted = await reopened.getAccountById(original.id);

    expect(persisted!.toMap(), archived.toMap());
  });

  test('28: closed database session rejects repository operations', () async {
    await service.close();

    await expectLater(repository.getAccounts(), throwsStateError);

    await expectLater(
      repository.createAccount(makeAccount('account-a')),
      throwsStateError,
    );
  });
}
