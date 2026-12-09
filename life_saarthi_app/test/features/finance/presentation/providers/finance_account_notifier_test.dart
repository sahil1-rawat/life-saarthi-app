import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show insertExpense, makeAccount;

class ControlledAccountRepository extends FinanceAccountRepository {
  ControlledAccountRepository({required super.databaseService});

  Future<List<FinanceAccount>> Function()? nextRead;
  Future<void>? holdCreateResult;
  Future<void>? holdArchiveResult;
  int reads = 0;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) {
    reads++;
    final read = nextRead;
    nextRead = null;
    return read == null ? super.getAccounts(filter: filter) : read();
  }

  @override
  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    final hold = holdCreateResult;
    final committed = await super.createAccount(account);
    await hold;
    return committed;
  }

  @override
  Future<FinanceAccount> archiveAccount(String id) async {
    final hold = holdArchiveResult;
    final committed = await super.archiveAccount(id);
    await hold;
    return committed;
  }
}

Future<FinanceAccountState> initialState(ProviderContainer container) {
  final done = Completer<FinanceAccountState>();
  final subscription = container.listen(financeAccountNotifierProvider, (
    _,
    state,
  ) {
    if (!state.isInitialLoading && !done.isCompleted) done.complete(state);
  }, fireImmediately: true);
  return done.future.whenComplete(subscription.close);
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late DatabaseService database;
  late ControlledAccountRepository repository;
  late ProviderContainer container;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_finance_notifier_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    database = DatabaseService.forUser('finance-notifier-a');
    addTearDown(database.close);
    repository = ControlledAccountRepository(databaseService: database);
    container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        financeAccountRepositoryProvider.overrideWithValue(repository),
      ],
    );
  });

  FinanceAccountNotifier notifier() =>
      container.read(financeAccountNotifierProvider.notifier);
  FinanceAccountState state() => container.read(financeAccountNotifierProvider);

  void failNextRead() {
    repository.nextRead = () async => throw StateError('Read failed.');
  }

  test(
    'loads all accounts and derives active and archived collections',
    () async {
      await repository.createAccount(makeAccount('active'));
      await repository.createAccount(makeAccount('archived', name: 'Archive'));
      await repository.archiveAccount('archived');

      expect(state().isInitialLoading, isTrue);
      final loaded = await initialState(container);
      expect(loaded.accounts.map((account) => account.id), [
        'active',
        'archived',
      ]);
      expect(loaded.activeAccounts.single.id, 'active');
      expect(loaded.archivedAccounts.single.id, 'archived');
      expect(loaded.loadFailure, FinanceAccountLoadFailure.none);
    },
  );

  test('initial load failure can be recovered by refreshing', () async {
    failNextRead();
    final failed = await initialState(container);
    expect(failed.accounts, isEmpty);
    expect(failed.loadFailure, FinanceAccountLoadFailure.initialLoad);

    await repository.createAccount(makeAccount('recovered'));
    await notifier().refresh();
    expect(state().accounts.single.id, 'recovered');
    expect(state().loadFailure, FinanceAccountLoadFailure.none);
  });

  test('refresh shows progress and replaces the loaded collection', () async {
    await initialState(container);
    final pending = Completer<List<FinanceAccount>>();
    repository.nextRead = () => pending.future;
    final refresh = notifier().refresh();
    expect(state().isRefreshing, isTrue);
    pending.complete([makeAccount('new')]);
    await refresh;
    expect(state().accounts.single.id, 'new');
    expect(state().isRefreshing, isFalse);
  });

  test('failed refresh keeps previously loaded accounts', () async {
    await repository.createAccount(makeAccount('existing'));
    await initialState(container);
    failNextRead();
    await notifier().refresh();
    expect(state().accounts.single.id, 'existing');
    expect(state().loadFailure, FinanceAccountLoadFailure.refresh);
    expect(state().isRefreshing, isFalse);
  });

  test('creates and reads the persisted account', () async {
    await initialState(container);
    final created = await notifier().createAccount(makeAccount('new'));
    expect(state().accounts.single.toMap(), created.toMap());
    expect((await notifier().getAccountById('new'))?.toMap(), created.toMap());
    expect(await notifier().getAccountById('missing'), isNull);
  });

  test('updates accounts and adopts repository ordering', () async {
    await repository.createAccount(makeAccount('a', name: 'zeta'));
    await repository.createAccount(makeAccount('b', name: 'beta'));
    await initialState(container);
    final edited = await notifier().updateAccount(
      state().accounts.last.copyWith(name: 'Alpha'),
    );
    expect(edited.name, 'Alpha');
    expect(state().accounts.map((account) => account.id), ['a', 'b']);
  });

  test('archives and restores through the repository', () async {
    await repository.createAccount(makeAccount('account'));
    await initialState(container);
    expect((await notifier().archiveAccount('account')).isArchived, isTrue);
    expect(state().activeAccounts, isEmpty);
    expect(state().archivedAccounts.single.id, 'account');
    expect((await notifier().restoreAccount('account')).isArchived, isFalse);
    expect(state().activeAccounts.single.id, 'account');
    expect(state().archivedAccounts, isEmpty);
  });

  test(
    'rejects overlapping archive and restore and keeps a commit after refresh failure',
    () async {
      final original = await repository.createAccount(makeAccount('account'));
      await initialState(container);
      final release = Completer<void>();
      repository.holdArchiveResult = release.future;
      failNextRead();
      final write = notifier().archiveAccount(original.id);
      expect(state().isMutating, isTrue);
      await Future.wait([
        expectLater(notifier().archiveAccount(original.id), throwsStateError),
        expectLater(notifier().restoreAccount(original.id), throwsStateError),
      ]);
      expect(state().activeAccounts.single.toMap(), original.toMap());
      release.complete();

      final archived = await write;
      expect(state().activeAccounts, isEmpty);
      expect(state().archivedAccounts.single.toMap(), archived.toMap());
      expect(state().loadFailure, FinanceAccountLoadFailure.refresh);
      expect(state().mutationFailed, isFalse);
      expect(state().isMutating, isFalse);

      failNextRead();
      final restored = await notifier().restoreAccount(original.id);
      expect(state().activeAccounts.single.toMap(), restored.toMap());
      expect(state().archivedAccounts, isEmpty);
      expect(state().loadFailure, FinanceAccountLoadFailure.refresh);
      expect(state().mutationFailed, isFalse);
    },
  );

  test(
    'a failed mutation preserves accounts and allows another attempt',
    () async {
      await repository.createAccount(makeAccount('existing'));
      await initialState(container);
      final existing = state().accounts;
      await expectLater(
        notifier().createAccount(makeAccount('existing')),
        throwsStateError,
      );
      expect(state().accounts, same(existing));
      expect(state().mutationFailed, isTrue);
      expect(state().isMutating, isFalse);
      await notifier().createAccount(makeAccount('new', name: 'New bank'));
      expect(state().mutationFailed, isFalse);
    },
  );

  test('rejects overlapping mutations explicitly', () async {
    await initialState(container);
    final release = Completer<void>();
    repository.holdCreateResult = release.future;
    final write = notifier().createAccount(makeAccount('new'));
    expect(state().isMutating, isTrue);
    await expectLater(
      notifier().createAccount(makeAccount('new')),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('in progress'),
        ),
      ),
    );
    release.complete();
    await write;
    expect(state().accounts.single.id, 'new');
    expect(state().isMutating, isFalse);
  });

  test(
    'a refresh started during a mutation cannot overwrite its commit',
    () async {
      await initialState(container);
      final release = Completer<void>();
      repository.holdCreateResult = release.future;
      final write = notifier().createAccount(makeAccount('new'));
      final stale = Completer<List<FinanceAccount>>();
      repository.nextRead = () => stale.future;
      final refresh = notifier().refresh();

      release.complete();
      await write;
      stale.complete([]);
      await refresh;
      expect(state().accounts.single.id, 'new');
      expect(state().isRefreshing, isFalse);
    },
  );

  test('an older refresh failure cannot replace a newer result', () async {
    await initialState(container);
    final stale = Completer<List<FinanceAccount>>();
    repository.nextRead = () => stale.future;
    final older = notifier().refresh();
    repository.nextRead = () async => [makeAccount('latest')];
    await notifier().refresh();

    stale.completeError(StateError('Stale failure.'));
    await older;
    expect(state().accounts.single.id, 'latest');
    expect(state().loadFailure, FinanceAccountLoadFailure.none);
  });

  test('returns the committed account when reconciliation fails', () async {
    await repository.createAccount(makeAccount('a', name: 'zeta'));
    await repository.createAccount(makeAccount('b', name: 'alpha'));
    await repository.archiveAccount('b');
    await initialState(container);

    failNextRead();
    final committed = await notifier().createAccount(
      makeAccount('c', name: 'ZETA').copyWith(type: FinanceAccountType.current),
    );
    expect(committed.id, 'c');
    expect(state().accounts.map((account) => account.id), ['a', 'c', 'b']);
    expect(state().loadFailure, FinanceAccountLoadFailure.refresh);
    expect(state().mutationFailed, isFalse);
    await notifier().refresh();
    expect(state().accounts.map((account) => account.id), ['a', 'c', 'b']);
  });

  test('delegates transaction history lookup', () async {
    await repository.createAccount(makeAccount('account'));
    await initialState(container);
    expect(await notifier().hasTransactions('account'), isFalse);
    await database.runOperation((db) => insertExpense(db, 'account'));
    expect(await notifier().hasTransactions('account'), isTrue);
  });

  test(
    'disposal preserves an accepted write and skips reconciliation',
    () async {
      final scope = ProviderContainer(
        overrides: [
          financeAccountRepositoryProvider.overrideWithValue(repository),
        ],
      );
      await initialState(scope);
      final scopedNotifier = scope.read(
        financeAccountNotifierProvider.notifier,
      );
      final release = Completer<void>();
      repository.holdCreateResult = release.future;
      final write = scopedNotifier.createAccount(makeAccount('saved'));
      scope.dispose();
      release.complete();

      expect((await write).id, 'saved');
      expect((await repository.getAccountById('saved'))?.id, 'saved');
      expect(repository.reads, 1);
      await expectLater(
        scopedNotifier.getAccountById('saved'),
        throwsStateError,
      );
    },
  );

  test(
    'separate session containers keep distinct state and databases',
    () async {
      final otherDatabase = DatabaseService.forUser('finance-notifier-b');
      addTearDown(otherDatabase.close);
      final otherContainer = ProviderContainer.test(
        overrides: [databaseProvider.overrideWithValue(otherDatabase)],
      );
      await initialState(container);
      await initialState(otherContainer);
      await notifier().createAccount(makeAccount('shared-id', name: 'First'));
      final otherNotifier = otherContainer.read(
        financeAccountNotifierProvider.notifier,
      );
      expect(await otherNotifier.getAccountById('shared-id'), isNull);
      await otherNotifier.createAccount(
        makeAccount('shared-id', name: 'Second'),
      );
      expect(state().accounts.single.name, 'First');
      expect(
        otherContainer
            .read(financeAccountNotifierProvider)
            .accounts
            .single
            .name,
        'Second',
      );
    },
  );

  test('exposes immutable full and derived account collections', () async {
    await repository.createAccount(makeAccount('active'));
    await repository.createAccount(makeAccount('archived', name: 'Archive'));
    await repository.archiveAccount('archived');
    final loaded = await initialState(container);
    expect(loaded.accounts.clear, throwsUnsupportedError);
    expect(loaded.activeAccounts.clear, throwsUnsupportedError);
    expect(loaded.archivedAccounts.clear, throwsUnsupportedError);
  });
}
