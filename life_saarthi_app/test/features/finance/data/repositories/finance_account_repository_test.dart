import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _initialTime = DateTime(2026, 12, 7, 10).toUtc();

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

  test('04: the same name is allowed for a different account type', () async {
    await repository.createAccount(makeAccount('account-a'));

    await repository.createAccount(
      makeAccount('account-b').copyWith(type: FinanceAccountType.current),
    );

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

      await expectLater(
        repository.updateAccount(
          original.copyWith(openingBalanceDate: DateTime.utc(2026, 12, 8)),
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
      makeAccount('destination', name: 'Destination bank'),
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

    await repository.createAccount(
      makeAccount(
        'a',
        name: 'Alpha',
      ).copyWith(type: FinanceAccountType.current),
    );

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

  group('name and type uniqueness', () {
    test(
      'rejects identical names, case variants and collapsed whitespace',
      () async {
        final original = await repository.createAccount(
          makeAccount('first', name: '  City\t  Bank  '),
        );
        expect(original.name, 'City\t  Bank');

        for (final name in [
          'City\t  Bank',
          'CITY\t  BANK',
          ' city   bank ',
          'city\u00a0bank',
        ]) {
          await expectLater(
            repository.createAccount(
              makeAccount('duplicate', name: name).copyWith(
                bankName: 'Another institution',
                lastFourDigits: '9999',
              ),
            ),
            throwsA(FinanceAccountValidationError.duplicateNameAndType),
          );
        }
        final different = await repository.createAccount(
          makeAccount('different', name: 'Village Bank'),
        );
        expect(different.type, original.type);
        expect(await repository.getAccounts(), hasLength(2));
      },
    );

    test('an archived account reserves its name and type', () async {
      await repository.createAccount(makeAccount('original'));
      await repository.archiveAccount('original');
      await expectLater(
        repository.createAccount(makeAccount('another')),
        throwsA(FinanceAccountValidationError.archivedDuplicateNameAndType),
      );
      expect(await repository.getAccounts(), isEmpty);
      expect(
        (await repository.getAccounts(
          filter: FinanceAccountFilter.archived,
        )).single.id,
        'original',
      );
    });

    test(
      'concurrent creates with different IDs cannot claim the same key',
      () async {
        Future<bool> create(String id, String name) async {
          try {
            await repository.createAccount(makeAccount(id, name: name));
            return true;
          } on FinanceAccountValidationError catch (error) {
            expect(error, FinanceAccountValidationError.duplicateNameAndType);
            return false;
          }
        }

        final results = await Future.wait([
          create('first', 'Shared Bank'),
          create('second', 'shared   bank'),
        ]);
        expect(results, unorderedEquals([true, false]));
        expect(await repository.getAccounts(), hasLength(1));
      },
    );

    test(
      'rejects conflicting rename or type changes and excludes the same account',
      () async {
        final first = await repository.createAccount(
          makeAccount('first', name: 'Primary'),
        );
        final second = await repository.createAccount(
          makeAccount('second', name: 'Secondary'),
        );
        final current = await repository.createAccount(
          makeAccount(
            'current',
            name: 'Primary',
          ).copyWith(type: FinanceAccountType.current),
        );
        await expectLater(
          repository.updateAccount(second.copyWith(name: ' PRIMARY ')),
          throwsA(FinanceAccountValidationError.duplicateNameAndType),
        );
        await expectLater(
          repository.updateAccount(
            current.copyWith(type: FinanceAccountType.savings),
          ),
          throwsA(FinanceAccountValidationError.duplicateNameAndType),
        );
        final updated = await repository.updateAccount(
          first.copyWith(name: 'PRIMARY'),
        );
        expect(updated.name, 'PRIMARY');
        expect((await repository.getAccountById('second'))?.name, 'Secondary');
        expect(
          (await repository.getAccountById('current'))?.type,
          FinanceAccountType.current,
        );
      },
    );

    test(
      'the same normalized name and type are valid in separate user databases',
      () async {
        final other = makeRepository(openService('finance-user-b'));
        await repository.createAccount(makeAccount('first', name: 'City Bank'));
        await other.createAccount(makeAccount('second', name: 'city  bank'));
        expect((await repository.getAccounts()).single.id, 'first');
        expect((await other.getAccounts()).single.id, 'second');
      },
    );

    test(
      'legacy duplicates remain accessible and can be renamed safely',
      () async {
        final db = await service.database;
        final original = makeAccount('first', name: 'City Bank');
        final duplicate = makeAccount('second', name: 'city bank');
        await db.insert(FinanceSchema.accountsTable, original.toMap());
        await db.insert(FinanceSchema.accountsTable, duplicate.toMap());
        await insertExpense(db, duplicate.id);
        final transactions = await db.query(FinanceSchema.transactionsTable);

        final accounts = await repository.getAccounts();
        expect(accounts.map((account) => account.toMap()), [
          original.toMap(),
          duplicate.toMap(),
        ]);
        final edited = await repository.updateAccount(
          duplicate.copyWith(bankName: 'Bank branch'),
        );
        final renamed = await repository.updateAccount(
          edited.copyWith(name: 'City Bank Reserve'),
        );
        expect(renamed.name, 'City Bank Reserve');
        expect(await repository.getAccounts(), hasLength(2));
        expect(
          (await repository.getAccountById('first'))?.toMap(),
          original.toMap(),
        );
        expect(await db.query(FinanceSchema.transactionsTable), transactions);
      },
    );
  });

  group('opening balance calendar date', () {
    test(
      'accepts today and the past using an injected UTC instant at local midnight',
      () async {
        final midnight = DateTime(2026, 12, 7, 0, 5);
        now = midnight.toUtc();
        final today = DateTime.utc(midnight.year, midnight.month, midnight.day);
        final openedToday = await repository.createAccount(
          makeAccount(
            'today',
            name: 'Today',
          ).copyWith(openingBalanceDate: today),
        );
        final past = today.subtract(const Duration(days: 1));
        final openedInPast = await repository.createAccount(
          makeAccount('past', name: 'Past').copyWith(openingBalanceDate: past),
        );
        expect(openedToday.openingBalanceDate, today);
        expect(openedInPast.openingBalanceDate, past);
      },
    );

    test('rejects tomorrow even at the end of the local day', () async {
      now = DateTime(2026, 12, 7, 23, 55).toUtc();
      await expectLater(
        repository.createAccount(
          makeAccount(
            'tomorrow',
          ).copyWith(openingBalanceDate: DateTime.utc(2026, 12, 8)),
        ),
        throwsA(FinanceAccountValidationError.futureOpeningBalanceDate),
      );
      expect(await repository.getAccounts(), isEmpty);
    });

    test(
      'interprets an offset-bearing clock instant in the device local zone',
      () async {
        now = DateTime.parse('2026-12-08T00:05:00+05:30');
        final local = now.toLocal();
        final today = DateTime.utc(local.year, local.month, local.day);
        final created = await repository.createAccount(
          makeAccount('offset').copyWith(openingBalanceDate: today),
        );
        expect(created.openingBalanceDate, today);
        await expectLater(
          repository.updateAccount(
            created.copyWith(
              openingBalanceDate: today.add(const Duration(days: 1)),
            ),
          ),
          throwsA(FinanceAccountValidationError.futureOpeningBalanceDate),
        );
        expect(
          (await repository.getAccountById(created.id))?.toMap(),
          created.toMap(),
        );
      },
    );

    test(
      'preserves a legacy future date until a valid replacement is chosen',
      () async {
        final future = makeAccount(
          'legacy',
        ).copyWith(openingBalanceDate: DateTime.utc(2026, 12, 9));
        await service.runOperation(
          (db) => db.insert(FinanceSchema.accountsTable, future.toMap()),
        );
        expect(
          (await repository.getAccountById(future.id))?.toMap(),
          future.toMap(),
        );

        final edited = await repository.updateAccount(
          future.copyWith(name: 'Legacy account'),
        );
        expect(edited.openingBalanceDate, future.openingBalanceDate);
        final corrected = await repository.updateAccount(
          edited.copyWith(openingBalanceDate: DateTime.utc(2026, 12, 7)),
        );
        expect(corrected.openingBalanceDate, DateTime.utc(2026, 12, 7));
      },
    );
  });

  group('edit account storage contract', () {
    test(
      'rejects opening changes when history is added after the edit check',
      () async {
        final original = await repository.createAccount(makeAccount('race'));
        expect(await repository.hasTransactions(original.id), isFalse);

        await service.runOperation((db) => insertExpense(db, original.id));
        await expectLater(
          repository.updateAccount(
            original.copyWith(
              name: 'New name',
              openingBalancePaise: -314,
              openingBalanceDate: DateTime.utc(2026, 12, 5),
            ),
          ),
          throwsA(
            isA<FinanceAccountUpdateError>().having(
              (error) => error.issue,
              'issue',
              FinanceAccountUpdateIssue.openingProtected,
            ),
          ),
        );

        final stored = await repository.getAccountById(original.id);
        expect(stored!.toMap(), original.toMap());
        final permitted = await repository.updateAccount(
          original.copyWith(name: 'New name'),
        );
        expect(permitted.name, 'New name');
        expect(permitted.openingBalancePaise, original.openingBalancePaise);
        expect(await repository.hasTransactions(original.id), isTrue);
      },
    );

    test(
      'excludes the edited ID, persists cleared details and rejects stale input',
      () async {
        final original = await repository.createAccount(makeAccount('details'));
        final edited = await repository.updateAccount(
          original.copyWith(
            name: 'sbi   bank',
            bankName: null,
            lastFourDigits: null,
          ),
        );
        expect(edited.id, original.id);
        expect(edited.createdAt, original.createdAt);
        expect(edited.updatedAt.isAfter(original.updatedAt), isTrue);
        expect(edited.bankName, isNull);
        expect(edited.lastFourDigits, isNull);
        await expectLater(
          repository.updateAccount(
            original.copyWith(bankName: 'Stale details'),
          ),
          throwsA(
            isA<FinanceAccountUpdateError>().having(
              (error) => error.issue,
              'issue',
              FinanceAccountUpdateIssue.stale,
            ),
          ),
        );
        expect(
          (await repository.getAccountById(original.id))!.toMap(),
          edited.toMap(),
        );
      },
    );
  });

  group('archive and restore identity checks', () {
    test(
      'archives a legacy duplicate individually and preserves transaction references',
      () async {
        final first = makeAccount('first', name: 'City Bank', balance: -325);
        final second = makeAccount('second', name: 'cItY   bAnK', balance: 0);
        await service.runOperation((db) async {
          await db.insert(FinanceSchema.accountsTable, first.toMap());
          await db.insert(FinanceSchema.accountsTable, second.toMap());
          await insertTransfer(db, source: first.id, destination: second.id);
        });
        final before = await service.runOperation(
          (db) => db.query(FinanceSchema.transactionsTable),
        );

        final archivedFirst = await repository.archiveAccount(first.id);
        expect(
          archivedFirst.toMap(),
          first
              .copyWith(isArchived: true, updatedAt: archivedFirst.updatedAt)
              .toMap(),
        );
        await expectLater(
          repository.restoreAccount(first.id),
          throwsA(FinanceAccountValidationError.duplicateNameAndType),
        );
        expect(
          (await repository.getAccountById(first.id))!.toMap(),
          archivedFirst.toMap(),
        );
        expect(
          (await repository.getAccountById(second.id))!.toMap(),
          second.toMap(),
        );

        await repository.archiveAccount(second.id);
        final restoredFirst = await repository.restoreAccount(first.id);
        expect(
          restoredFirst.toMap(),
          first.copyWith(updatedAt: restoredFirst.updatedAt).toMap(),
        );
        expect(
          (await repository.getAccountById(second.id))!.isArchived,
          isTrue,
        );
        expect(
          await service.runOperation(
            (db) => db.query(FinanceSchema.transactionsTable),
          ),
          before,
        );
      },
    );

    test(
      'only one concurrent restore can activate a normalized legacy identity',
      () async {
        final first = makeAccount('first', name: 'Legacy Bank', archived: true);
        final second = makeAccount(
          'second',
          name: 'legacy bank',
          archived: true,
        );
        await service.runOperation((db) async {
          await db.insert(FinanceSchema.accountsTable, first.toMap());
          await db.insert(FinanceSchema.accountsTable, second.toMap());
        });

        final results = await Future.wait([
          for (final account in [first, second])
            () async {
              try {
                return await repository.restoreAccount(account.id);
              } on FinanceAccountValidationError catch (error) {
                return error;
              }
            }(),
        ]);
        final activated = results.whereType<FinanceAccount>().single;
        expect(
          results.whereType<FinanceAccountValidationError>().single,
          FinanceAccountValidationError.duplicateNameAndType,
        );
        expect((await repository.getAccounts()).single.id, activated.id);
        final archived = await repository.getAccounts(
          filter: FinanceAccountFilter.archived,
        );
        expect(archived.single.id, isNot(activated.id));
        final repeated = await repository.restoreAccount(activated.id);
        expect(repeated.toMap(), activated.toMap());
      },
    );

    test(
      'restoration conflicts are scoped to the account type and user database',
      () async {
        final archived = await repository.createAccount(
          makeAccount('shared', name: 'City Bank'),
        );
        await repository.archiveAccount(archived.id);
        await repository.createAccount(
          makeAccount(
            'current',
            name: 'city bank',
          ).copyWith(type: FinanceAccountType.current),
        );
        final other = makeRepository(openService('finance-user-b'));
        final otherAccount = await other.createAccount(
          makeAccount('shared', name: 'CITY BANK'),
        );

        final restored = await repository.restoreAccount(archived.id);
        expect(restored.isArchived, isFalse);
        expect(restored.type, FinanceAccountType.savings);
        expect(await repository.getAccounts(), hasLength(2));
        expect(
          (await other.getAccountById(otherAccount.id))!.toMap(),
          otherAccount.toMap(),
        );
      },
    );
  });
}
