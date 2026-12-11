import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _clockTime = DateTime.utc(2026, 12, 11, 9, 30, 15, 123);
final _inputTime = DateTime.utc(2025, 9, 16);

FinanceCategory _category(
  String id, {
  String? name,
  FinanceCategoryType type = FinanceCategoryType.expense,
  String iconKey = 'category',
  bool system = false,
  bool archived = false,
  DateTime? updatedAt,
}) => FinanceCategory(
  id: id,
  name: name ?? id,
  type: type,
  iconKey: iconKey,
  isSystem: system,
  isArchived: archived,
  createdAt: _inputTime,
  updatedAt: updatedAt ?? _inputTime,
);

Matcher _updateIssue(FinanceCategoryUpdateIssue issue) => throwsA(
  isA<FinanceCategoryUpdateError>().having(
    (error) => error.issue,
    'issue',
    issue,
  ),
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

  DatabaseService openService(String uid) {
    final database = DatabaseService.forUser(uid);
    services.add(database);
    return database;
  }

  Future<void> insertFixtures(
    Iterable<FinanceCategory> categories, {
    DatabaseService? database,
  }) => (database ?? service).runOperation((db) async {
    for (final category in categories) {
      await db.insert(FinanceSchema.categoriesTable, category.toMap());
    }
  });

  Future<FinanceCategory> loadCategory(String id) async =>
      (await repository.getCategoryById(id))!;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('life_saarthi_category_');
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    services = [];
    service = openService('category-user-a');
    lifecycle = UserSessionLifecycle();
    now = _clockTime;
    repository = FinanceCategoryRepository(
      databaseService: service,
      clock: () => now,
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

  group('creation and reads', () {
    test(
      'persists both types with exact IDs and clock-controlled fields',
      () async {
        now = _clockTime.add(const Duration(microseconds: 456)).toLocal();
        for (final type in FinanceCategoryType.values) {
          final id = " ${type.name}'? ";
          final category = _category(
            id,
            name: '  Custom   category  ',
            type: type,
            iconKey: 'future_icon',
          );
          final saved = await repository.createCategory(category);
          expect(saved.toMap(), {
            'id': id,
            'name': 'Custom   category',
            'category_type': type.name,
            'icon_key': 'future_icon',
            'is_system': 0,
            'is_archived': 0,
            'created_at_ms': _clockTime.millisecondsSinceEpoch,
            'updated_at_ms': _clockTime.millisecondsSinceEpoch,
          });
          expect(saved.createdAt, _clockTime);
          expect(saved.updatedAt, _clockTime);
          expect((await loadCategory(id)).toMap(), saved.toMap());
        }
      },
    );

    test('rejects a duplicate ID without overwriting the stored row', () async {
      final saved = await repository.createCategory(_category('existing'));
      await expectLater(
        repository.createCategory(_category(saved.id, name: 'Different name')),
        throwsA(FinanceCategoryValidationError.duplicateId),
      );
      expect((await loadCategory(saved.id)).toMap(), saved.toMap());
    });

    test('rejects custom IDs using either reserved system prefix', () async {
      for (final id in [
        'system_income_salary',
        'system_expense_food_dining',
        ' \tSySTEM_EXPENSE_fake\n',
        'System_ income_ fake',
      ]) {
        await expectLater(
          repository.createCategory(_category(id)),
          throwsA(FinanceCategoryValidationError.reservedId),
        );
      }
      expect(
        await repository.getCategories(filter: FinanceCategoryFilter.all),
        isEmpty,
      );
    });

    test('rejects public system, archived and blank-icon creation', () async {
      final cases = {
        _category('system', system: true):
            FinanceCategoryValidationError.systemOnCreate,
        _category('archived', archived: true):
            FinanceCategoryValidationError.archivedOnCreate,
        _category('empty', iconKey: ''):
            FinanceCategoryValidationError.blankIconKey,
        _category('whitespace', iconKey: ' \t\n'):
            FinanceCategoryValidationError.blankIconKey,
      };
      for (final entry in cases.entries) {
        await expectLater(
          repository.createCategory(entry.key),
          throwsA(entry.value),
        );
      }
      expect(
        await repository.getCategories(filter: FinanceCategoryFilter.all),
        isEmpty,
      );
    });

    test(
      'returns null for missing IDs and rejects blank ID arguments',
      () async {
        expect(await repository.getCategoryById('absent'), isNull);
        expect(await repository.getCategories(), isEmpty);
        for (final operation in <Future<Object?> Function(String)>[
          repository.getCategoryById,
          repository.hasTransactions,
          repository.archiveCategory,
          repository.restoreCategory,
        ]) {
          await expectLater(operation(' \t\n '), throwsArgumentError);
        }
      },
    );

    test(
      'filters every type and archive combination with immutable sorted results',
      () async {
        await insertFixtures([
          _category(
            'income-z',
            name: 'ÉCOLE',
            type: FinanceCategoryType.income,
          ),
          _category('expense-b', name: 'école'),
          _category('expense-a', name: 'zebra'),
          _category(
            'archived-income',
            name: 'alpha',
            type: FinanceCategoryType.income,
            archived: true,
          ),
          _category('archived-expense', name: 'Bravo', archived: true),
        ]);
        final active = await repository.getCategories();
        expect(active.map((category) => category.id), [
          'expense-a',
          'expense-b',
          'income-z',
        ]);
        expect(() => active.removeAt(0), throwsUnsupportedError);
        expect(() => active[0] = active.last, throwsUnsupportedError);
        final expected = {
          FinanceCategoryFilter.active: {
            null: ['expense-a', 'expense-b', 'income-z'],
            FinanceCategoryType.income: ['income-z'],
            FinanceCategoryType.expense: ['expense-a', 'expense-b'],
          },
          FinanceCategoryFilter.archived: {
            null: ['archived-income', 'archived-expense'],
            FinanceCategoryType.income: ['archived-income'],
            FinanceCategoryType.expense: ['archived-expense'],
          },
          FinanceCategoryFilter.all: {
            null: [
              'expense-a',
              'expense-b',
              'income-z',
              'archived-income',
              'archived-expense',
            ],
            FinanceCategoryType.income: ['income-z', 'archived-income'],
            FinanceCategoryType.expense: [
              'expense-a',
              'expense-b',
              'archived-expense',
            ],
          },
        };
        for (final byFilter in expected.entries) {
          for (final byType in byFilter.value.entries) {
            final categories = await repository.getCategories(
              filter: byFilter.key,
              type: byType.key,
            );
            expect(categories.map((category) => category.id), byType.value);
          }
        }
        expect((await loadCategory('archived-income')).isArchived, isTrue);
      },
    );

    test('propagates a decoding failure for a malformed legacy row', () async {
      await service.runOperation(
        (db) => db.insert(
          FinanceSchema.categoriesTable,
          _category('invalid').toMap()..['name'] = '\t',
        ),
      );
      await expectLater(repository.getCategories(), throwsArgumentError);
      await expectLater(
        repository.getCategoryById('invalid'),
        throwsArgumentError,
      );
    });
  });

  group('duplicate identity', () {
    test(
      'rejects exact, case and whitespace variants within the same type',
      () async {
        await repository.createCategory(
          _category('primary', name: 'School Meals'),
        );
        for (final variant in [
          'School Meals',
          'school meals',
          '\t SCHOOL \t MEALS  ',
        ]) {
          await expectLater(
            repository.createCategory(_category('duplicate', name: variant)),
            throwsA(FinanceCategoryValidationError.duplicateNameAndType),
          );
        }
        await repository.createCategory(
          _category(
            'other-type',
            name: 'School Meals',
            type: FinanceCategoryType.income,
          ),
        );
        expect(await repository.getCategories(), hasLength(2));
      },
    );

    test('rejects creation and rename against an archived identity', () async {
      final saved = await repository.createCategory(
        _category('active', name: 'Bills'),
      );
      await insertFixtures([
        _category('archived', name: 'Holiday  Trip', archived: true),
      ]);
      await expectLater(
        repository.createCategory(_category('other', name: 'holiday trip')),
        throwsA(FinanceCategoryValidationError.archivedDuplicateNameAndType),
      );
      await expectLater(
        repository.updateCategory(saved.copyWith(name: 'HOLIDAY TRIP')),
        throwsA(FinanceCategoryValidationError.archivedDuplicateNameAndType),
      );
      expect((await loadCategory(saved.id)).toMap(), saved.toMap());
    });

    test(
      'admits only one concurrent create for a normalized identity',
      () async {
        Future<Object> create(String id, String name) async {
          try {
            return await repository.createCategory(_category(id, name: name));
          } on FinanceCategoryValidationError catch (error) {
            return error;
          }
        }

        final results = await Future.wait([
          create('first', 'Shared name'),
          create('second', 'SHARED\tNAME'),
        ]);
        expect(
          results.whereType<FinanceCategoryValidationError>().single,
          FinanceCategoryValidationError.duplicateNameAndType,
        );
        expect(
          (await repository.getCategories()).single.id,
          results.whereType<FinanceCategory>().single.id,
        );
      },
    );

    test(
      'allows edits to legacy duplicates and a rename to resolve the conflict',
      () async {
        final first = _category('first', name: 'Travel Fund');
        final duplicate = _category(
          'duplicate',
          name: '  travel  fund  ',
          archived: true,
        );
        final other = _category('other', name: 'Other Active');
        await insertFixtures([first, duplicate, other]);

        final edited = await repository.updateCategory(
          first.copyWith(name: 'Travel  FUND', iconKey: 'updated'),
        );
        expect(edited.name, 'Travel  FUND');
        expect(edited.iconKey, 'updated');
        await expectLater(
          repository.updateCategory(edited.copyWith(name: 'OTHER  ACTIVE')),
          throwsA(FinanceCategoryValidationError.duplicateNameAndType),
        );
        expect((await loadCategory(first.id)).toMap(), edited.toMap());
        expect(
          (await repository.updateCategory(
            edited.copyWith(name: 'Commute'),
          )).name,
          'Commute',
        );
        expect((await loadCategory(duplicate.id)).toMap(), duplicate.toMap());
      },
    );
  });

  group('updates', () {
    test(
      'edits system descriptions while preserving stored immutable fields',
      () async {
        final system = DefaultFinanceCategories.income.first.toCategory(
          timestamp: _clockTime,
        );
        await insertFixtures([system]);
        final edited = await repository.updateCategory(
          _category(
            system.id,
            name: 'Paycheck',
            type: system.type,
            iconKey: 'custom_icon',
            system: true,
            updatedAt: system.updatedAt,
          ),
        );
        expect(edited.name, 'Paycheck');
        expect(edited.iconKey, 'custom_icon');
        expect(edited.id, system.id);
        expect(edited.type, system.type);
        expect(edited.isSystem, isTrue);
        expect(edited.createdAt, system.createdAt);
        expect((await loadCategory(system.id)).toMap(), edited.toMap());
      },
    );

    test('rejects type, system identity and direct archive changes', () async {
      final saved = await repository.createCategory(_category('existing'));
      final cases = {
        _category(
          saved.id,
          type: FinanceCategoryType.income,
          updatedAt: saved.updatedAt,
        ): FinanceCategoryUpdateIssue.immutableType,
        _category(saved.id, system: true, updatedAt: saved.updatedAt):
            FinanceCategoryUpdateIssue.immutableSystemFlag,
        saved.copyWith(isArchived: true):
            FinanceCategoryUpdateIssue.archiveStatus,
      };
      for (final entry in cases.entries) {
        await expectLater(
          repository.updateCategory(entry.key),
          _updateIssue(entry.value),
        );
        expect((await loadCategory(saved.id)).toMap(), saved.toMap());
      }
    });

    test(
      'checks versions at millisecond precision and keeps no-op timestamps',
      () async {
        final saved = await repository.createCategory(_category('existing'));
        now = now.add(const Duration(hours: 1));
        final unchanged = await repository.updateCategory(saved);
        expect(unchanged.toMap(), saved.toMap());

        final versionWithMicroseconds = saved.updatedAt.add(
          const Duration(microseconds: 999),
        );
        final edited = await repository.updateCategory(
          saved.copyWith(name: 'Renamed', updatedAt: versionWithMicroseconds),
        );
        expect(edited.updatedAt, now);
        await expectLater(
          repository.updateCategory(saved.copyWith(name: 'Late edit')),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        expect((await loadCategory(saved.id)).toMap(), edited.toMap());
      },
    );

    test(
      'rejects one of two concurrent edits based on the same version',
      () async {
        final saved = await repository.createCategory(_category('existing'));

        Future<Object> rename(String name) async {
          try {
            return await repository.updateCategory(saved.copyWith(name: name));
          } on FinanceCategoryUpdateError catch (error) {
            return error.issue;
          }
        }

        final results = await Future.wait([
          rename('First edit'),
          rename('Second edit'),
        ]);
        expect(
          results.whereType<FinanceCategoryUpdateIssue>().single,
          FinanceCategoryUpdateIssue.stale,
        );
        expect(
          (await loadCategory(saved.id)).toMap(),
          results.whereType<FinanceCategory>().single.toMap(),
        );
      },
    );

    test(
      'advances each write when the clock is unchanged or moves backwards',
      () async {
        final saved = await repository.createCategory(_category('existing'));
        final first = await repository.updateCategory(
          saved.copyWith(name: 'New name'),
        );
        expect(
          first.updatedAt,
          saved.updatedAt.add(const Duration(milliseconds: 1)),
        );
        now = now.subtract(const Duration(days: 1));
        final second = await repository.updateCategory(
          first.copyWith(iconKey: 'new_icon'),
        );
        expect(
          second.updatedAt,
          first.updatedAt.add(const Duration(milliseconds: 1)),
        );
        expect((await loadCategory(saved.id)).toMap(), second.toMap());
      },
    );

    test(
      'preserves legacy icon strings and rejects replacing them with blank keys',
      () async {
        final fixtures = [
          _category('empty', iconKey: ''),
          _category('whitespace', iconKey: ' \t '),
          _category('unknown', iconKey: 'legacy_unknown'),
        ];
        await insertFixtures(fixtures);
        for (final fixture in fixtures) {
          final edited = await repository.updateCategory(
            fixture.copyWith(name: 'Edited ${fixture.id}'),
          );
          expect((await loadCategory(fixture.id)).iconKey, fixture.iconKey);
          await expectLater(
            repository.updateCategory(edited.copyWith(iconKey: '\n')),
            throwsA(FinanceCategoryValidationError.blankIconKey),
          );
          expect((await loadCategory(fixture.id)).toMap(), edited.toMap());
        }
      },
    );

    test('requires restoration before editing an archived category', () async {
      final saved = await repository.createCategory(_category('existing'));
      final archived = await repository.archiveCategory(saved.id);
      await expectLater(
        repository.updateCategory(archived.copyWith(name: 'Edit')),
        _updateIssue(FinanceCategoryUpdateIssue.archived),
      );
      expect((await loadCategory(saved.id)).toMap(), archived.toMap());
    });
  });

  group('archive, restore and history', () {
    test(
      'archives and restores custom categories with idempotent timestamps',
      () async {
        final saved = await repository.createCategory(_category('existing'));
        final archived = await repository.archiveCategory(saved.id);
        expect(
          archived.toMap(),
          saved
              .copyWith(
                isArchived: true,
                updatedAt: _clockTime.add(const Duration(milliseconds: 1)),
              )
              .toMap(),
        );
        expect(await repository.getCategories(), isEmpty);
        expect(
          (await repository.archiveCategory(saved.id)).toMap(),
          archived.toMap(),
        );

        final restored = await repository.restoreCategory(saved.id);
        expect(
          restored.toMap(),
          saved
              .copyWith(
                updatedAt: _clockTime.add(const Duration(milliseconds: 2)),
              )
              .toMap(),
        );
        expect(
          (await repository.restoreCategory(saved.id)).toMap(),
          restored.toMap(),
        );
        expect((await loadCategory(saved.id)).toMap(), restored.toMap());
      },
    );

    test(
      'preserves system category fields and historical transaction references',
      () async {
        final system = DefaultFinanceCategories.expense.first.toCategory(
          timestamp: _clockTime,
        );
        await insertFixtures([system]);
        final storedName = '  ${system.name}  ';
        final timestamp = _clockTime.millisecondsSinceEpoch;
        final transaction = <String, Object?>{
          'id': 'expense-a',
          'account_id': 'account-a',
          'category_id': system.id,
          'transaction_type': 'expense',
          'amount_paise': 5000,
          'transaction_date_ms': timestamp,
          'created_at_ms': timestamp,
          'updated_at_ms': timestamp,
        };
        await service.runOperation((db) async {
          await db.update(FinanceSchema.categoriesTable, {'name': storedName});
          await db.insert(FinanceSchema.accountsTable, {
            'id': 'account-a',
            'name': 'Cash',
            'account_type': 'cash',
            'opening_balance_paise': 0,
            'opening_balance_date': '2026-12-11',
            'created_at_ms': timestamp,
            'updated_at_ms': timestamp,
          });
        });
        expect(await repository.hasTransactions(system.id), isFalse);
        await service.runOperation(
          (db) => db.insert(FinanceSchema.transactionsTable, transaction),
        );

        final archived = await repository.archiveCategory(system.id);
        expect(
          archived.toMap(),
          system
              .copyWith(isArchived: true, updatedAt: archived.updatedAt)
              .toMap(),
        );
        expect(await repository.hasTransactions(system.id), isTrue);
        final restored = await repository.restoreCategory(system.id);
        expect(
          restored.toMap(),
          system.copyWith(updatedAt: restored.updatedAt).toMap(),
        );
        await expectLater(
          repository.updateCategory(
            _category(
              system.id,
              type: FinanceCategoryType.income,
              system: true,
              updatedAt: restored.updatedAt,
            ),
          ),
          _updateIssue(FinanceCategoryUpdateIssue.immutableType),
        );
        expect(await repository.hasTransactions(system.id), isTrue);
        await service.runOperation((db) async {
          final rows = await db.query(FinanceSchema.transactionsTable);
          for (final entry in transaction.entries) {
            expect(rows.single, containsPair(entry.key, entry.value));
          }
          final categories = await db.query(FinanceSchema.categoriesTable);
          expect(categories.single['name'], storedName);
        });
      },
    );

    test(
      'restore rejects active conflicts and permits other archived duplicates',
      () async {
        final archived = _category(
          'archived',
          name: ' Shared  name ',
          archived: true,
        );
        final active = _category('active', name: 'SHARED NAME');
        final otherType = _category(
          'income',
          name: 'Shared name',
          type: FinanceCategoryType.income,
        );
        await insertFixtures([archived, active, otherType]);
        await expectLater(
          repository.restoreCategory(archived.id),
          throwsA(FinanceCategoryValidationError.duplicateNameAndType),
        );
        expect((await loadCategory(archived.id)).toMap(), archived.toMap());

        final archivedConflict = await repository.archiveCategory(active.id);
        expect(
          (await repository.restoreCategory(archived.id)).isArchived,
          isFalse,
        );
        expect(
          (await loadCategory(active.id)).toMap(),
          archivedConflict.toMap(),
        );
        expect((await loadCategory(otherType.id)).toMap(), otherType.toMap());
      },
    );

    test(
      'concurrent conflicting restores activate at most one category',
      () async {
        final first = _category('first', name: 'Legacy name', archived: true);
        final second = _category(
          'second',
          name: 'LEGACY  NAME',
          archived: true,
        );
        await insertFixtures([first, second]);

        Future<Object> restore(String id) async {
          try {
            return await repository.restoreCategory(id);
          } on FinanceCategoryValidationError catch (error) {
            return error;
          }
        }

        final results = await Future.wait([
          restore(first.id),
          restore(second.id),
        ]);
        final restored = results.whereType<FinanceCategory>().single;
        expect(
          results.whereType<FinanceCategoryValidationError>().single,
          FinanceCategoryValidationError.duplicateNameAndType,
        );
        expect((await repository.getCategories()).single.id, restored.id);
        final rejected = [
          first,
          second,
        ].singleWhere((category) => category.id != restored.id);
        expect((await loadCategory(rejected.id)).toMap(), rejected.toMap());
      },
    );

    test(
      'requires an existing category for mutations and transaction checks',
      () async {
        for (final operation in [
          () => repository.updateCategory(_category('missing')),
          () => repository.archiveCategory('missing'),
          () => repository.restoreCategory('missing'),
          () => repository.hasTransactions('missing'),
        ]) {
          await expectLater(
            operation(),
            _updateIssue(FinanceCategoryUpdateIssue.missing),
          );
        }
      },
    );
  });

  group('category data protection', () {
    test(
      'rejects an update that strips the system flag from a stored default',
      () async {
        final system = DefaultFinanceCategories.income.first.toCategory(
          timestamp: _clockTime,
        );
        await insertFixtures([system]);

        await expectLater(
          repository.updateCategory(
            _category(
              system.id,
              name: system.name,
              type: system.type,
              updatedAt: system.updatedAt,
            ),
          ),
          _updateIssue(FinanceCategoryUpdateIssue.immutableSystemFlag),
        );
        expect((await loadCategory(system.id)).toMap(), system.toMap());
      },
    );

    test(
      'version-checked archive rejects stale snapshots even if already archived',
      () async {
        final original = await repository.createCategory(
          _category('archive-target'),
        );
        final edited = await repository.updateCategory(
          original.copyWith(iconKey: 'new_icon'),
        );
        await expectLater(
          repository.archiveCategory(
            original.id,
            expectedUpdatedAt: original.updatedAt,
          ),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        expect((await loadCategory(original.id)).toMap(), edited.toMap());

        final sameMillisecond = edited.updatedAt
            .add(const Duration(microseconds: 999))
            .toLocal();
        final archived = await repository.archiveCategory(
          original.id,
          expectedUpdatedAt: sameMillisecond,
        );
        expect(
          archived.toMap(),
          edited
              .copyWith(
                isArchived: true,
                updatedAt: edited.updatedAt.add(
                  const Duration(milliseconds: 1),
                ),
              )
              .toMap(),
        );
        await expectLater(
          repository.archiveCategory(
            original.id,
            expectedUpdatedAt: edited.updatedAt,
          ),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        expect(
          (await repository.archiveCategory(
            original.id,
            expectedUpdatedAt: archived.updatedAt,
          )).toMap(),
          archived.toMap(),
        );
        expect((await loadCategory(original.id)).toMap(), archived.toMap());
      },
    );

    test(
      'version-checked restore protects the archived row and advances a backward clock',
      () async {
        final active = await repository.createCategory(
          _category('restore-target'),
        );
        final archived = await repository.archiveCategory(active.id);
        await expectLater(
          repository.restoreCategory(
            active.id,
            expectedUpdatedAt: active.updatedAt,
          ),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        expect((await loadCategory(active.id)).toMap(), archived.toMap());

        now = now.subtract(const Duration(days: 1));
        final restored = await repository.restoreCategory(
          active.id,
          expectedUpdatedAt: archived.updatedAt,
        );
        expect(
          restored.toMap(),
          archived
              .copyWith(
                isArchived: false,
                updatedAt: archived.updatedAt.add(
                  const Duration(milliseconds: 1),
                ),
              )
              .toMap(),
        );
        await expectLater(
          repository.restoreCategory(
            active.id,
            expectedUpdatedAt: archived.updatedAt,
          ),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        expect(
          (await repository.restoreCategory(
            active.id,
            expectedUpdatedAt: restored.updatedAt,
          )).toMap(),
          restored.toMap(),
        );
        expect((await loadCategory(active.id)).toMap(), restored.toMap());
      },
    );

    test(
      'preserves income, expense, refund and reversal rows through category changes',
      () async {
        final income = DefaultFinanceCategories.income.first.toCategory(
          timestamp: _clockTime,
        );
        await insertFixtures([income]);
        final expense = await repository.createCategory(
          _category('custom-expense'),
        );
        final unrelated = await repository.createCategory(
          _category('unrelated'),
        );
        final timestamp = _clockTime.millisecondsSinceEpoch;
        final transactions = [
          ('pay', FinanceTransactionType.income, income.id, 100000, null),
          ('shopping', FinanceTransactionType.expense, expense.id, 6500, null),
          (
            'refund',
            FinanceTransactionType.expenseRefund,
            expense.id,
            1700,
            'shopping',
          ),
          (
            'reversal',
            FinanceTransactionType.incomeReversal,
            income.id,
            4300,
            'pay',
          ),
        ];
        await service.runOperation((db) async {
          await db.insert(FinanceSchema.accountsTable, {
            'id': 'account-a',
            'name': 'Cash',
            'account_type': 'cash',
            'opening_balance_paise': 9500,
            'opening_balance_date': '2026-12-10',
            'created_at_ms': timestamp,
            'updated_at_ms': timestamp,
          });
          for (final (index, (id, type, categoryId, amount, referenceId))
              in transactions.indexed) {
            await db.insert(FinanceSchema.transactionsTable, {
              'id': id,
              'account_id': 'account-a',
              'category_id': categoryId,
              'reference_transaction_id': referenceId,
              'transaction_type': type.name,
              'amount_paise': amount,
              'transaction_date_ms': timestamp - 1000 + index,
              'created_at_ms': timestamp,
              'updated_at_ms': timestamp + index,
            });
          }
        });

        Future<Map<String, List<Map<String, Object?>>>> financialRows() =>
            service.runOperation(
              (db) async => {
                for (final table in [
                  FinanceSchema.transactionsTable,
                  FinanceSchema.accountsTable,
                ])
                  table: await db.query(table, orderBy: 'id ASC'),
              },
            );

        final originalRows = await financialRows();
        for (final category in [income, expense]) {
          final edited = await repository.updateCategory(
            category.copyWith(
              name: 'Renamed ${category.name}',
              iconKey: 'updated_icon',
            ),
          );
          expect(edited.id, category.id);
          expect(edited.type, category.type);
          expect(await financialRows(), originalRows);
          final archived = await repository.archiveCategory(
            category.id,
            expectedUpdatedAt: edited.updatedAt,
          );
          expect(archived.isArchived, isTrue);
          expect(await repository.hasTransactions(category.id), isTrue);
          expect(await financialRows(), originalRows);
          final restored = await repository.restoreCategory(
            category.id,
            expectedUpdatedAt: archived.updatedAt,
          );
          expect(restored.isArchived, isFalse);
          expect(restored.id, category.id);
          expect(await financialRows(), originalRows);
        }
        expect((await loadCategory(unrelated.id)).toMap(), unrelated.toMap());
      },
    );

    Future<Object> attemptWrite(Future<FinanceCategory> request) async {
      try {
        return await request;
      } on FinanceCategoryValidationError catch (error) {
        return error;
      }
    }

    test(
      'permits only one claimant when a rename and create race for a name',
      () async {
        final original = await repository.createCategory(_category('existing'));
        final results = await Future.wait([
          attemptWrite(
            repository.updateCategory(original.copyWith(name: 'Shared name')),
          ),
          attemptWrite(
            repository.createCategory(
              _category('created', name: ' SHARED\tNAME '),
            ),
          ),
        ]);
        final winner = results.whereType<FinanceCategory>().single;
        expect(
          results.whereType<FinanceCategoryValidationError>().single,
          FinanceCategoryValidationError.duplicateNameAndType,
        );
        expect((await loadCategory(winner.id)).toMap(), winner.toMap());
        if (winner.id == original.id) {
          expect(await repository.getCategoryById('created'), isNull);
        } else {
          expect((await loadCategory(original.id)).toMap(), original.toMap());
        }
      },
    );

    test('a competing create cannot take an identity being restored', () async {
      final saved = await repository.createCategory(
        _category('existing', name: 'Shared name'),
      );
      final archived = await repository.archiveCategory(saved.id);
      final results = await Future.wait([
        attemptWrite(
          repository.restoreCategory(
            archived.id,
            expectedUpdatedAt: archived.updatedAt,
          ),
        ),
        attemptWrite(
          repository.createCategory(
            _category('created', name: ' SHARED\tNAME '),
          ),
        ),
      ]);
      final restored = results.whereType<FinanceCategory>().single;
      expect(restored.id, saved.id);
      expect(restored.isArchived, isFalse);
      expect(
        results.whereType<FinanceCategoryValidationError>().single,
        isIn([
          FinanceCategoryValidationError.duplicateNameAndType,
          FinanceCategoryValidationError.archivedDuplicateNameAndType,
        ]),
      );
      expect(
        (await repository.getCategories(
          filter: FinanceCategoryFilter.all,
        )).single.toMap(),
        restored.toMap(),
      );
    });

    test(
      'a queued version check sees an admitted edit during session shutdown',
      () async {
        final saved = await repository.createCategory(_category('pending'));
        final entered = Completer<void>();
        final release = Completer<void>();
        final blockingWrite = service.runOperation(
          (db) => db.transaction((txn) async {
            entered.complete();
            await release.future;
          }),
        );
        await entered.future;

        final edit = repository.updateCategory(
          saved.copyWith(name: 'Latest edit'),
        );
        final staleArchive = expectLater(
          repository.archiveCategory(
            saved.id,
            expectedUpdatedAt: saved.updatedAt,
          ),
          _updateIssue(FinanceCategoryUpdateIssue.stale),
        );
        lifecycle.beginClose();
        try {
          await expectLater(
            repository.archiveCategory(
              saved.id,
              expectedUpdatedAt: saved.updatedAt,
            ),
            throwsStateError,
          );
        } finally {
          final closing = service.close();
          release.complete();
          await blockingWrite;
          await closing;
        }

        await staleArchive;
        final edited = await edit;
        final reopened = FinanceCategoryRepository(
          databaseService: openService('category-user-a'),
        );
        expect(
          (await reopened.getCategoryById(saved.id))!.toMap(),
          edited.toMap(),
        );
        expect(edited.isArchived, isFalse);
      },
    );
  });

  group('SQLite persistence and session lifecycle', () {
    test(
      'persists category edits and archive state across database reopen',
      () async {
        final saved = await repository.createCategory(_category('existing'));
        await repository.updateCategory(
          saved.copyWith(name: 'Edited', iconKey: 'replacement'),
        );
        final archived = await repository.archiveCategory(saved.id);
        await service.close();

        final reopened = FinanceCategoryRepository(
          databaseService: openService('category-user-a'),
        );
        expect(await reopened.getCategories(), isEmpty);
        expect(
          (await reopened.getCategoryById(saved.id))!.toMap(),
          archived.toMap(),
        );
      },
    );

    test(
      'keeps matching system IDs isolated in separate user databases',
      () async {
        final secondDb = openService('category-user-b');
        final second = FinanceCategoryRepository(databaseService: secondDb);
        final system = DefaultFinanceCategories.expense.first.toCategory(
          timestamp: _clockTime,
        );
        await insertFixtures([system]);
        expect(await second.getCategoryById(system.id), isNull);
        await insertFixtures([
          system.copyWith(name: 'Other user name'),
        ], database: secondDb);

        await repository.archiveCategory(system.id);
        expect((await loadCategory(system.id)).isArchived, isTrue);
        expect((await second.getCategories()).single.name, 'Other user name');
        await service.close();
        await expectLater(
          repository.getCategoryById(system.id),
          throwsStateError,
        );
        expect((await second.getCategoryById(system.id))!.isArchived, isFalse);
      },
    );

    test(
      'blocks new operations and drains an admitted write during shutdown',
      () async {
        final transactionEntered = Completer<void>();
        final releaseTransaction = Completer<void>();
        final blockingWrite = service.runOperation(
          (db) => db.transaction((txn) async {
            transactionEntered.complete();
            await releaseTransaction.future;
          }),
        );
        await transactionEntered.future;

        expect(repository.isSessionClosing, isFalse);
        final acceptedWrite = repository.createCategory(_category('accepted'));
        lifecycle.beginClose();
        expect(repository.isSessionClosing, isTrue);
        try {
          await expectLater(
            repository.createCategory(_category('rejected')),
            throwsA(
              isA<StateError>().having(
                (error) => error.message,
                'message',
                contains('session has ended'),
              ),
            ),
          );
          await expectLater(repository.getCategories(), throwsStateError);
        } finally {
          final closing = service.close();
          releaseTransaction.complete();
          await blockingWrite;
          await acceptedWrite;
          await closing;
        }

        final reopened = FinanceCategoryRepository(
          databaseService: openService('category-user-a'),
        );
        expect((await reopened.getCategories()).single.id, 'accepted');
      },
    );

    test(
      'propagates SQLite write failures and rolls back partial changes',
      () async {
        final saved = await repository.createCategory(_category('existing'));
        await service.runOperation(
          (db) => db.execute('''
        CREATE TRIGGER reject_archive AFTER UPDATE ON ${FinanceSchema.categoriesTable}
        WHEN NEW.is_archived = 1
        BEGIN
          SELECT RAISE(FAIL, 'fixture rejected archive');
        END
      '''),
        );
        await expectLater(
          repository.archiveCategory(saved.id),
          throwsA(isA<sqflite.DatabaseException>()),
        );
        expect((await loadCategory(saved.id)).toMap(), saved.toMap());
      },
    );
  });
}
