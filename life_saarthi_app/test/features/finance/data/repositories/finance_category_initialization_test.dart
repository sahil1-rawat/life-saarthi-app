import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _catalog = DefaultFinanceCategories.all;
const _categoryTable = FinanceSchema.categoriesTable;
const _salary = 'system_income_salary';
const _food = 'system_expense_food_dining';
const _groceries = 'system_expense_groceries';
final _creationTime = DateTime.utc(2026, 12, 11, 9, 30, 15, 123);
final _olderTime = DateTime.utc(2025, 6, 8);

DefaultFinanceCategoryDefinition _definition(String id) =>
    _catalog.singleWhere((definition) => definition.id == id);

FinanceCategory _custom(
  String id,
  String name, {
  FinanceCategoryType type = FinanceCategoryType.expense,
  bool archived = false,
}) => FinanceCategory(
  id: id,
  name: name,
  type: type,
  isArchived: archived,
  createdAt: _olderTime,
  updatedAt: _olderTime,
);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late List<DatabaseService> services;
  late DatabaseService service;
  late FinanceCategoryRepository repository;
  late UserSessionLifecycle lifecycle;
  late DateTime now;
  late int clockReads;

  DatabaseService openService(String uid) {
    final database = DatabaseService.forUser(uid);
    services.add(database);
    return database;
  }

  Future<void> insertFixtures(Iterable<Map<String, Object?>> rows) =>
      service.runOperation((db) async {
        for (final row in rows) {
          await db.insert(_categoryTable, row);
        }
      });

  Future<Map<String, Map<String, Object?>>> categoryRows(
    DatabaseService database,
  ) => database.runOperation((db) async {
    final rows = await db.query(_categoryTable);
    return {for (final row in rows) row['id'] as String: row};
  });

  void expectOutcomes(
    FinanceCategoryInitializationResult result,
    FinanceCategoryInitializationOutcome fallback, [
    Map<String, FinanceCategoryInitializationOutcome> overrides = const {},
  ]) {
    final expected = {
      for (final definition in _catalog)
        definition.id: overrides[definition.id] ?? fallback,
    };
    expect(result.outcomesById, expected);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_category_init_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    services = [];
    service = openService('category-user-a');
    lifecycle = UserSessionLifecycle();
    now = _creationTime;
    clockReads = 0;
    repository = FinanceCategoryRepository(
      databaseService: service,
      clock: () {
        clockReads++;
        return now;
      },
      isSessionClosing: () => lifecycle.isClosing,
    );
    await service.database;
  });

  tearDown(() async {
    try {
      for (final database in services.reversed) {
        await database.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'inserts all 22 active system defaults with the same clock timestamp',
    () async {
      now = now.add(const Duration(microseconds: 456)).toLocal();
      final result = await repository.initializeDefaultCategories();
      expectOutcomes(result, FinanceCategoryInitializationOutcome.inserted);
      expect(
        result.outcomesById.keys,
        orderedEquals(_catalog.map((entry) => entry.id)),
      );
      expect(() => result.outcomesById.remove(_salary), throwsUnsupportedError);
      expect(clockReads, 1);

      final rows = await categoryRows(service);
      expect(rows, hasLength(22));
      expect(
        rows.values.where((row) => row['category_type'] == 'income'),
        hasLength(8),
      );
      expect(
        rows.values.where((row) => row['category_type'] == 'expense'),
        hasLength(14),
      );
      for (final definition in _catalog) {
        expect(rows[definition.id], {
          'id': definition.id,
          'name': definition.name,
          'category_type': definition.type.name,
          'icon_key': definition.iconKey,
          'is_system': 1,
          'is_archived': 0,
          'created_at_ms': _creationTime.millisecondsSinceEpoch,
          'updated_at_ms': _creationTime.millisecondsSinceEpoch,
        });
      }
      final salary = await repository.getCategoryById(_salary);
      expect(salary!.createdAt, _creationTime);
      expect(salary.updatedAt, _creationTime);
      expect(salary.createdAt.isUtc, isTrue);
      expect(salary.updatedAt.isUtc, isTrue);
    },
  );

  test(
    'repeated calls and a new repository preserve every persisted field',
    () async {
      await repository.initializeDefaultCategories();
      final original = await categoryRows(service);
      now = now.add(const Duration(days: 2));
      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.alreadyInitialized,
      );
      expect(clockReads, 1);

      final recreated = FinanceCategoryRepository(
        databaseService: service,
        clock: () => now,
      );
      expectOutcomes(
        await recreated.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.alreadyInitialized,
      );
      expect(await categoryRows(service), original);
    },
  );

  test(
    'fills a partial catalog while preserving the existing SQLite fields',
    () async {
      final salary =
          _definition(_salary).toCategory(timestamp: _olderTime).toMap()
            ..['name'] = '  Previous payroll name  '
            ..['icon_key'] = ''
            ..['updated_at_ms'] = _olderTime
                .add(const Duration(days: 1))
                .millisecondsSinceEpoch;
      final food = _definition(_food).toCategory(timestamp: _olderTime).toMap();
      await insertFixtures([salary, food]);

      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {
          _salary: FinanceCategoryInitializationOutcome.alreadyInitialized,
          _food: FinanceCategoryInitializationOutcome.alreadyInitialized,
        },
      );
      final rows = await categoryRows(service);
      expect(rows, hasLength(22));
      expect(rows[_salary], salary);
      expect(rows[_food], food);
      expect(
        rows[_groceries]!['created_at_ms'],
        _creationTime.millisecondsSinceEpoch,
      );
    },
  );

  test(
    'preserves customized and archived defaults, legacy duplicates and history',
    () async {
      final original = _definition(_food).toCategory(timestamp: _olderTime);
      final custom = _custom('custom', 'Meals');
      final legacyDuplicate = _custom('legacy', '  MEALS  ', archived: true);
      await insertFixtures([
        original.toMap(),
        custom.toMap(),
        legacyDuplicate.toMap(),
      ]);
      final customized = await repository.updateCategory(
        original.copyWith(name: 'Dining out', iconKey: 'personal_icon'),
      );
      await repository.archiveCategory(customized.id);

      final timestamp = _olderTime.millisecondsSinceEpoch;
      final transaction = {
        'id': 'expense-a',
        'account_id': 'account-a',
        'category_id': _food,
        'transaction_type': 'expense',
        'amount_paise': 5000,
        'transaction_date_ms': timestamp,
        'created_at_ms': timestamp,
        'updated_at_ms': timestamp,
      };
      await service.runOperation((db) async {
        await db.insert(FinanceSchema.accountsTable, {
          'id': 'account-a',
          'name': 'Cash',
          'account_type': 'cash',
          'opening_balance_paise': 0,
          'opening_balance_date': '2026-12-11',
          'created_at_ms': timestamp,
          'updated_at_ms': timestamp,
        });
        await db.insert(FinanceSchema.transactionsTable, transaction);
      });
      final before = await categoryRows(service);
      now = now.add(const Duration(days: 1));

      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {_food: FinanceCategoryInitializationOutcome.alreadyInitialized},
      );
      final after = await categoryRows(service);
      expect(after, hasLength(24));
      for (final entry in before.entries) {
        expect(after[entry.key], entry.value);
      }
      expect(after.values.any((row) => row['name'] == original.name), isFalse);
      expect(await repository.hasTransactions(_food), isTrue);
      final expenses = await service.runOperation(
        (db) => db.query(FinanceSchema.transactionsTable),
      );
      for (final entry in transaction.entries) {
        expect(expenses.single, containsPair(entry.key, entry.value));
      }
    },
  );

  test(
    'skips normalized active and archived conflicts and allows the other type',
    () async {
      final conflicts = [
        _custom('active', ' \t food  &\tDINING '),
        _custom('archived', '  GROCERIES ', archived: true),
        _custom('opposite-type', 'salary'),
      ];
      await insertFixtures(conflicts.map((category) => category.toMap()));

      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {
          _food: FinanceCategoryInitializationOutcome.activeNameConflict,
          _groceries: FinanceCategoryInitializationOutcome.archivedNameConflict,
        },
      );
      final rows = await categoryRows(service);
      expect(rows, hasLength(23));
      expect(rows.containsKey(_food), isFalse);
      expect(rows.containsKey(_groceries), isFalse);
      expect(rows[_salary]!['is_system'], 1);
      for (final category in conflicts) {
        expect(rows[category.id], category.toMap());
      }
    },
  );

  test(
    'reports incompatible reserved IDs separately and preserves their rows',
    () async {
      final nonSystem = _custom(
        _salary,
        'Legacy salary',
        type: FinanceCategoryType.income,
      );
      final wrongType = _definition(
        _food,
      ).toCategory(timestamp: _olderTime).toMap()..['category_type'] = 'income';
      final additionalNameConflict = _custom('custom-food', 'Food & Dining');
      await insertFixtures([
        nonSystem.toMap(),
        wrongType,
        additionalNameConflict.toMap(),
      ]);

      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {
          _salary: FinanceCategoryInitializationOutcome.incompatibleId,
          _food: FinanceCategoryInitializationOutcome.incompatibleId,
        },
      );
      final rows = await categoryRows(service);
      expect(rows, hasLength(23));
      expect(rows[_salary], nonSystem.toMap());
      expect(rows[_food], wrongType);
      expect(rows[additionalNameConflict.id], additionalNameConflict.toMap());
    },
  );

  test(
    'reconsiders a skipped default after the conflicting category is renamed',
    () async {
      final custom = await repository.createCategory(
        _custom('custom', 'Groceries'),
      );
      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {_groceries: FinanceCategoryInitializationOutcome.activeNameConflict},
      );
      now = now.add(const Duration(days: 3));
      final renamed = await repository.updateCategory(
        custom.copyWith(name: 'Household shopping'),
      );
      final before = await categoryRows(service);
      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.alreadyInitialized,
        {_groceries: FinanceCategoryInitializationOutcome.inserted},
      );
      final after = await categoryRows(service);
      expect(after, {
        ...before,
        _groceries: _definition(_groceries).toCategory(timestamp: now).toMap(),
      });
      expect(after[renamed.id], renamed.toMap());
    },
  );

  test(
    'serializes concurrent initialization across repository instances',
    () async {
      final recreated = FinanceCategoryRepository(
        databaseService: service,
        clock: () => now,
      );
      final existing = _custom('existing', 'Existing custom');
      final concurrent = _custom('concurrent', 'Concurrent custom');
      await insertFixtures([existing.toMap()]);
      final results = await Future.wait([
        repository.initializeDefaultCategories(),
        recreated.initializeDefaultCategories(),
        recreated.initializeDefaultCategories(),
        repository.createCategory(concurrent),
      ]);

      final attempts = results.whereType<FinanceCategoryInitializationResult>();
      final outcomeSets = attempts.map(
        (result) => result.outcomesById.values.toSet().single,
      );
      expect(
        outcomeSets,
        unorderedEquals([
          FinanceCategoryInitializationOutcome.inserted,
          FinanceCategoryInitializationOutcome.alreadyInitialized,
          FinanceCategoryInitializationOutcome.alreadyInitialized,
        ]),
      );
      for (final result in attempts) {
        expectOutcomes(result, result.outcomesById.values.first);
      }
      final rows = await categoryRows(service);
      expect(rows, hasLength(24));
      expect(rows.values.where((row) => row['is_system'] == 1), hasLength(22));
      expect(rows[existing.id], existing.toMap());
      expect(
        rows[concurrent.id],
        results.whereType<FinanceCategory>().single.toMap(),
      );
    },
  );

  test(
    'initialization racing a custom creation preserves one normalized owner',
    () async {
      final competing = FinanceCategoryRepository(
        databaseService: service,
        clock: () => now,
      );
      final custom = _custom('custom', '  FOOD\t&  DINING ');

      Future<Object> createCustom() async {
        try {
          return await competing.createCategory(custom);
        } on FinanceCategoryValidationError catch (error) {
          return error;
        }
      }

      final results = await Future.wait([
        createCustom(),
        repository.initializeDefaultCategories(),
      ]);
      final initialization = results
          .whereType<FinanceCategoryInitializationResult>()
          .single;
      final rows = await categoryRows(service);
      expect(rows, hasLength(22));

      final created = results.first;
      if (created is FinanceCategory) {
        expectOutcomes(
          initialization,
          FinanceCategoryInitializationOutcome.inserted,
          {_food: FinanceCategoryInitializationOutcome.activeNameConflict},
        );
        expect(rows[custom.id], created.toMap());
        expect(rows[_food], isNull);
      } else {
        expect(created, FinanceCategoryValidationError.duplicateNameAndType);
        expectOutcomes(
          initialization,
          FinanceCategoryInitializationOutcome.inserted,
        );
        expect(rows[custom.id], isNull);
        expect(
          rows[_food],
          _definition(_food).toCategory(timestamp: now).toMap(),
        );
      }
    },
  );

  test(
    'rolls back earlier inserts after a late SQLite failure and allows retry',
    () async {
      final existing = _custom('existing', 'Existing custom');
      final initialized = _definition(_food).toCategory(timestamp: _olderTime);
      await insertFixtures([existing.toMap(), initialized.toMap()]);
      final before = await categoryRows(service);
      await service.runOperation(
        (db) => db.execute('''
      CREATE TRIGGER reject_late_default BEFORE INSERT ON $_categoryTable
      WHEN NEW.id = '$_groceries'
        AND EXISTS (SELECT 1 FROM $_categoryTable WHERE id = '$_salary')
      BEGIN
        SELECT RAISE(ABORT, 'fixture rejects insert after salary');
      END
    '''),
      );

      await expectLater(
        repository.initializeDefaultCategories(),
        throwsA(
          isA<sqflite.DatabaseException>().having(
            (error) => error.toString(),
            'SQLite error',
            contains('fixture rejects insert after salary'),
          ),
        ),
      );
      expect(await categoryRows(service), before);

      await service.runOperation(
        (db) => db.execute('DROP TRIGGER reject_late_default'),
      );
      expectOutcomes(
        await repository.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.inserted,
        {_food: FinanceCategoryInitializationOutcome.alreadyInitialized},
      );
      final after = await categoryRows(service);
      expect(after, hasLength(23));
      expect(after[existing.id], existing.toMap());
      expect(after[initialized.id], initialized.toMap());
    },
  );

  test(
    'preserves archived customizations after reopen and isolates user databases',
    () async {
      final otherDatabase = openService('category-user-b');
      final other = FinanceCategoryRepository(
        databaseService: otherDatabase,
        clock: () => now,
      );
      expect(await other.getCategoryById(_salary), isNull);
      final results = await Future.wait([
        repository.initializeDefaultCategories(),
        other.initializeDefaultCategories(),
      ]);
      for (final result in results) {
        expectOutcomes(result, FinanceCategoryInitializationOutcome.inserted);
      }

      final salary = (await repository.getCategoryById(_salary))!;
      await repository.updateCategory(
        salary.copyWith(name: 'My paycheck', iconKey: 'paycheck'),
      );
      final archived = await repository.archiveCategory(_salary);
      final before = await categoryRows(service);
      await service.close();
      now = now.add(const Duration(days: 1));

      final reopenedService = openService('category-user-a');
      final reopened = FinanceCategoryRepository(
        databaseService: reopenedService,
        clock: () => now,
      );
      expectOutcomes(
        await reopened.initializeDefaultCategories(),
        FinanceCategoryInitializationOutcome.alreadyInitialized,
      );
      expect(await categoryRows(reopenedService), before);
      expect(
        (await reopened.getCategoryById(_salary))!.toMap(),
        archived.toMap(),
      );
      expect((await other.getCategoryById(_salary))!.toMap(), salary.toMap());
    },
  );

  test(
    'rejects new initialization during shutdown and drains admitted work',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final blockingWrite = service.runOperation(
        (db) => db.transaction((txn) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final admitted = repository.initializeDefaultCategories();
      lifecycle.beginClose();
      final closingError = expectLater(
        repository.initializeDefaultCategories(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('session has ended'),
          ),
        ),
      );
      var closed = false;
      final closing = service.close().then((_) => closed = true);
      try {
        await closingError;
        expect(closed, isFalse);
      } finally {
        release.complete();
        await blockingWrite;
        await closing;
      }

      expectOutcomes(
        await admitted,
        FinanceCategoryInitializationOutcome.inserted,
      );
      await expectLater(
        repository.initializeDefaultCategories(),
        throwsStateError,
      );
      final reopened = openService('category-user-a');
      expect(await categoryRows(reopened), hasLength(22));
    },
  );
}
