import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

FinanceCategory _draft(String id, String name) => FinanceCategory(
  id: id,
  name: name,
  type: FinanceCategoryType.expense,
  createdAt: DateTime.utc(2025),
  updatedAt: DateTime.utc(2025),
);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late DatabaseService database;
  late UserSessionLifecycle lifecycle;
  late ProviderContainer container;
  late DateTime now;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_category_provider_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    database = DatabaseService.forUser('category-a');
    addTearDown(database.close);
    lifecycle = UserSessionLifecycle();
    now = DateTime.utc(2026, 12, 11, 9);
    container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        userSessionLifecycleProvider.overrideWithValue(lifecycle),
        financeCategoryClockProvider.overrideWithValue(() => now),
      ],
    );
  });

  test(
    'uses the scoped database, reuses the repository and reads the clock per write',
    () async {
      final repository = container.read(financeCategoryRepositoryProvider);
      expect(
        container.read(financeCategoryRepositoryProvider),
        same(repository),
      );
      final initialTimestamp = now;
      final created = await repository.createCategory(
        _draft('custom', 'Custom'),
      );
      expect(created.createdAt, initialTimestamp);
      expect(created.updatedAt, initialTimestamp);

      now = now.add(const Duration(hours: 1));
      final archived = await repository.archiveCategory(created.id);
      final rows = await database.runOperation(
        (db) => db.query(FinanceSchema.categoriesTable),
      );
      expect(archived.createdAt, initialTimestamp);
      expect(archived.updatedAt, now);
      expect(rows.single, archived.toMap());
    },
  );

  test(
    'constructs the repository without initializing default categories',
    () async {
      final repository = container.read(financeCategoryRepositoryProvider);
      expect(await repository.getCategories(), isEmpty);
      final rows = await database.runOperation(
        (db) => db.query(FinanceSchema.categoriesTable),
      );
      expect(rows, isEmpty);
    },
  );

  test(
    'shares the existing database with the Finance Account provider',
    () async {
      final accountRepository = container.read(
        financeAccountRepositoryProvider,
      );
      final categoryRepository = container.read(
        financeCategoryRepositoryProvider,
      );
      final account = await accountRepository.createAccount(
        makeAccount('account'),
      );
      final category = await categoryRepository.createCategory(
        _draft('category', 'Category'),
      );
      expect((await accountRepository.getAccounts()).single.id, account.id);
      expect((await categoryRepository.getCategories()).single.id, category.id);

      lifecycle.beginClose();
      expect(categoryRepository.isSessionClosing, isTrue);
      await expectLater(categoryRepository.getCategories(), throwsStateError);
      await expectLater(accountRepository.getAccounts(), throwsStateError);
    },
  );

  test(
    'independent containers isolate category IDs, databases and lifecycles',
    () async {
      final otherDatabase = DatabaseService.forUser('category-b');
      addTearDown(otherDatabase.close);
      final otherContainer = ProviderContainer.test(
        overrides: [databaseProvider.overrideWithValue(otherDatabase)],
      );
      final first = container.read(financeCategoryRepositoryProvider);
      final second = otherContainer.read(financeCategoryRepositoryProvider);
      expect(first, isNot(same(second)));

      await first.createCategory(_draft('shared-id', 'First'));
      expect(await second.getCategoryById('shared-id'), isNull);
      await second.createCategory(_draft('shared-id', 'Second'));
      expect((await first.getCategoryById('shared-id'))?.name, 'First');
      expect((await second.getCategoryById('shared-id'))?.name, 'Second');
      lifecycle.beginClose();
      expect(second.isSessionClosing, isFalse);
      expect((await second.getCategories()).single.name, 'Second');
    },
  );

  test('requires an authenticated database override', () {
    final unscoped = ProviderContainer.test();
    expect(
      () => unscoped.read(financeCategoryRepositoryProvider),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('Initialize a user session first'),
        ),
      ),
    );
  });

  test('container disposal leaves the existing database open', () async {
    final scope = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    final repository = scope.read(financeCategoryRepositoryProvider);
    final pending = repository.createCategory(_draft('category', 'Category'));
    scope.dispose();

    final created = await pending;
    final rows = await database.runOperation(
      (db) => db.query(FinanceSchema.categoriesTable),
    );
    expect(rows.single, created.toMap());
  });
}
