import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late DatabaseService database;
  late ProviderContainer container;
  late DateTime now;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_finance_provider_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);

    database = DatabaseService.forUser('finance-user-a');
    addTearDown(database.close);
    now = DateTime.utc(2026, 12, 8, 9);
    container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        financeAccountClockProvider.overrideWithValue(() => now),
      ],
    );
  });

  test('uses the database supplied by the session override', () async {
    final repository = container.read(financeAccountRepositoryProvider);
    await repository.createAccount(makeAccount('account'));

    final rows = await database.runOperation(
      (db) => db.query('finance_accounts', columns: ['id']),
    );
    expect(rows.single['id'], 'account');
  });

  test('reuses the repository within the same container', () {
    final repository = container.read(financeAccountRepositoryProvider);
    expect(container.read(financeAccountRepositoryProvider), same(repository));
  });

  test('isolates repositories and persisted accounts between users', () async {
    final otherDatabase = DatabaseService.forUser('finance-user-b');
    addTearDown(otherDatabase.close);
    final otherContainer = ProviderContainer.test(
      overrides: [databaseProvider.overrideWithValue(otherDatabase)],
    );
    final first = container.read(financeAccountRepositoryProvider);
    final second = otherContainer.read(financeAccountRepositoryProvider);
    expect(second, isNot(same(first)));

    await first.createAccount(makeAccount('account', name: 'First'));
    expect(await second.getAccountById('account'), isNull);
    await second.createAccount(makeAccount('account', name: 'Second'));
    expect((await first.getAccountById('account'))?.name, 'First');
    expect((await second.getAccountById('account'))?.name, 'Second');
  });

  test('reads the injected clock when each write occurs', () async {
    final repository = container.read(financeAccountRepositoryProvider);
    final created = await repository.createAccount(makeAccount('account'));
    expect(created.createdAt, now);
    expect(created.updatedAt, now);

    now = now.add(const Duration(minutes: 1));
    final archived = await repository.archiveAccount(created.id);
    expect(archived.createdAt, created.createdAt);
    expect(archived.updatedAt, now);
    expect((await repository.getAccountById(created.id))?.updatedAt, now);
  });

  test('fails when the authenticated database override is missing', () {
    final unscoped = ProviderContainer.test();
    expect(
      () => unscoped.read(financeAccountRepositoryProvider),
      throwsA(
        isA<Exception>().having(
          (exception) => exception.toString(),
          'message',
          contains('Initialize a user session first'),
        ),
      ),
    );
  });

  test('disposing the container leaves the shared database open', () async {
    final scope = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    final repository = scope.read(financeAccountRepositoryProvider);

    final pending = repository.createAccount(makeAccount('account'));
    scope.dispose();

    final created = await pending;
    final rows = await database.runOperation(
      (db) => db.query('finance_accounts'),
    );
    expect(rows.single['id'], created.id);

    await database.close();
    await expectLater(repository.getAccounts(), throwsStateError);
  });
}
