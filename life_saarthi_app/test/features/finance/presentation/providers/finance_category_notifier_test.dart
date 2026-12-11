import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _now = DateTime.utc(2026, 12, 11, 10, 30);

FinanceCategory _draft(
  String id, {
  String? name,
  FinanceCategoryType type = FinanceCategoryType.expense,
}) => FinanceCategory(
  id: id,
  name: name ?? id,
  type: type,
  createdAt: DateTime.utc(2025),
  updatedAt: DateTime.utc(2025),
);

Iterable<String> _ids(List<FinanceCategory> categories) =>
    categories.map((category) => category.id);

class _ControlledRepository extends FinanceCategoryRepository {
  _ControlledRepository({
    required super.databaseService,
    super.clock,
    super.isSessionClosing,
  });

  Future<List<FinanceCategory>> Function()? nextRead;
  Future<void> Function(FinanceCategory)? afterWrite;
  final reads = <(FinanceCategoryFilter, FinanceCategoryType?)>[];
  int writes = 0;
  DateTime? archiveVersion;
  DateTime? restoreVersion;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) {
    reads.add((filter, type));
    final read = nextRead;
    nextRead = null;
    return read == null
        ? super.getCategories(filter: filter, type: type)
        : read();
  }

  Future<FinanceCategory> _completeWrite(Future<FinanceCategory> write) async {
    writes++;
    final onCommit = afterWrite;
    afterWrite = null;
    final committed = await write;
    await onCommit?.call(committed);
    return committed;
  }

  @override
  Future<FinanceCategory> createCategory(FinanceCategory category) =>
      _completeWrite(super.createCategory(category));

  @override
  Future<FinanceCategory> updateCategory(FinanceCategory category) =>
      _completeWrite(super.updateCategory(category));

  @override
  Future<FinanceCategory> archiveCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) {
    archiveVersion = expectedUpdatedAt;
    return _completeWrite(
      super.archiveCategory(id, expectedUpdatedAt: expectedUpdatedAt),
    );
  }

  @override
  Future<FinanceCategory> restoreCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) {
    restoreVersion = expectedUpdatedAt;
    return _completeWrite(
      super.restoreCategory(id, expectedUpdatedAt: expectedUpdatedAt),
    );
  }
}

Future<FinanceCategoryState> _finishedLoading(ProviderContainer container) {
  final done = Completer<FinanceCategoryState>();
  final subscription = container.listen(financeCategoryNotifierProvider, (
    _,
    state,
  ) {
    if (!state.isInitialLoading && !state.isRefreshing && !done.isCompleted) {
      done.complete(state);
    }
  }, fireImmediately: true);
  return done.future.whenComplete(subscription.close);
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late DatabaseService database;
  late UserSessionLifecycle lifecycle;
  late _ControlledRepository repository;
  late ProviderContainer container;

  DatabaseService openDatabase(String user) {
    final database = DatabaseService.forUser(user);
    addTearDown(database.close);
    return database;
  }

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_category_notifier_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    database = openDatabase('notifier-a');
    lifecycle = UserSessionLifecycle();
    repository = _ControlledRepository(
      databaseService: database,
      clock: () => _now,
      isSessionClosing: () => lifecycle.isClosing,
    );
    container = ProviderContainer.test(
      overrides: [
        financeCategoryRepositoryProvider.overrideWithValue(repository),
      ],
    );
  });

  FinanceCategoryNotifier notifier() =>
      container.read(financeCategoryNotifierProvider.notifier);
  FinanceCategoryState state() =>
      container.read(financeCategoryNotifierProvider);

  void failNextRead() {
    repository.nextRead = () async => throw StateError('Fixture read failure');
  }

  test(
    'publishes initial loading before reading and derives immutable ordered views',
    () async {
      await repository.createCategory(_draft('expense-active', name: 'B'));
      await repository.createCategory(
        _draft('income-active', name: 'a', type: FinanceCategoryType.income),
      );
      await repository.createCategory(_draft('expense-archived', name: 'D'));
      await repository.createCategory(
        _draft('income-archived', name: 'c', type: FinanceCategoryType.income),
      );
      await repository.archiveCategory('expense-archived');
      await repository.archiveCategory('income-archived');

      final initial = state();
      expect(initial.isInitialLoading, isTrue);
      expect(initial.isRefreshing, isFalse);
      expect(initial.hasLoadedCategories, isFalse);
      expect(repository.reads, isEmpty);
      final loaded = await _finishedLoading(container);
      expect(repository.reads, [(FinanceCategoryFilter.all, null)]);
      expect(loaded.hasLoadedCategories, isTrue);
      expect(loaded.loadFailure, FinanceCategoryLoadFailure.none);
      expect(_ids(loaded.categories), [
        'income-active',
        'expense-active',
        'income-archived',
        'expense-archived',
      ]);
      expect(_ids(loaded.activeCategories), [
        'income-active',
        'expense-active',
      ]);
      expect(_ids(loaded.archivedCategories), [
        'income-archived',
        'expense-archived',
      ]);
      expect(_ids(loaded.incomeCategories), [
        'income-active',
        'income-archived',
      ]);
      expect(_ids(loaded.expenseCategories), [
        'expense-active',
        'expense-archived',
      ]);
      expect(_ids(loaded.activeIncomeCategories), ['income-active']);
      expect(_ids(loaded.activeExpenseCategories), ['expense-active']);
      expect(_ids(loaded.archivedIncomeCategories), ['income-archived']);
      expect(_ids(loaded.archivedExpenseCategories), ['expense-archived']);
      for (final view in [
        loaded.categories,
        loaded.activeCategories,
        loaded.archivedCategories,
        loaded.incomeCategories,
        loaded.expenseCategories,
        loaded.activeIncomeCategories,
        loaded.activeExpenseCategories,
        loaded.archivedIncomeCategories,
        loaded.archivedExpenseCategories,
      ]) {
        expect(() => view.clear(), throwsUnsupportedError);
      }
    },
  );

  test(
    'successfully reads and refreshes an empty database without seeding',
    () async {
      final loaded = await _finishedLoading(container);
      expect(loaded.categories, isEmpty);
      expect(loaded.hasLoadedCategories, isTrue);
      expect(loaded.loadFailure, FinanceCategoryLoadFailure.none);

      await notifier().refresh();
      expect(state().categories, isEmpty);
      expect(state().hasLoadedCategories, isTrue);
      final rows = await database.runOperation(
        (db) => db.query(FinanceSchema.categoriesTable),
      );
      expect(rows, isEmpty);
    },
  );

  test(
    'clears an initial load error on retry and publishes a full snapshot',
    () async {
      failNextRead();
      final failed = await _finishedLoading(container);
      expect(failed.categories, isEmpty);
      expect(failed.hasLoadedCategories, isFalse);
      expect(failed.loadFailure, FinanceCategoryLoadFailure.initialLoad);

      final saved = await repository.createCategory(_draft('found'));
      final pending = Completer<List<FinanceCategory>>();
      repository.nextRead = () => pending.future;
      final retry = notifier().refresh();
      expect(state().loadFailure, FinanceCategoryLoadFailure.none);
      expect(state().isInitialLoading, isTrue);
      pending.complete([saved]);
      await retry;
      expect(state().hasLoadedCategories, isTrue);
      expect(_ids(state().categories), [saved.id]);
      expect(state().loadFailure, FinanceCategoryLoadFailure.none);
    },
  );

  test(
    'keeps the last snapshot during a refresh failure and replaces it on retry',
    () async {
      final original = await repository.createCategory(_draft('existing'));
      final loaded = await _finishedLoading(container);
      final pending = Completer<List<FinanceCategory>>();
      repository.nextRead = () => pending.future;
      final refresh = notifier().refresh();
      expect(state().isRefreshing, isTrue);
      expect(state().categories, same(loaded.categories));
      pending.completeError(StateError('Fixture refresh failure'));
      await refresh;
      expect(state().isRefreshing, isFalse);
      expect(state().hasLoadedCategories, isTrue);
      expect(state().loadFailure, FinanceCategoryLoadFailure.refresh);
      expect(state().categories, same(loaded.categories));

      await repository.updateCategory(
        original.copyWith(name: 'Refreshed name'),
      );
      await notifier().refresh();
      expect(state().categories.single.name, 'Refreshed name');
      expect(state().loadFailure, FinanceCategoryLoadFailure.none);
    },
  );

  test(
    'creates and replaces a category by ID using repository timestamps',
    () async {
      await _finishedLoading(container);
      final created = await notifier().createCategory(_draft('new'));
      expect(created.updatedAt, _now);
      expect(state().categories.single.toMap(), created.toMap());
      expect(
        (await notifier().getCategoryById(created.id))?.toMap(),
        created.toMap(),
      );
      expect(await notifier().getCategoryById('missing'), isNull);
      expect(await notifier().hasTransactions(created.id), isFalse);

      final edited = await notifier().updateCategory(
        created.copyWith(name: 'Edited', iconKey: 'new_icon'),
      );
      expect(edited.updatedAt, _now.add(const Duration(milliseconds: 1)));
      expect(state().categories.single.toMap(), edited.toMap());
      expect(state().isMutating, isFalse);
    },
  );

  test(
    'archives and restores system and custom categories with unchanged version arguments',
    () async {
      final system = DefaultFinanceCategories.income.first.toCategory(
        timestamp: _now,
      );
      await database.runOperation(
        (db) => db.insert(FinanceSchema.categoriesTable, system.toMap()),
      );
      final custom = await repository.createCategory(_draft('custom'));
      await _finishedLoading(container);
      for (final category in [system, custom]) {
        final originalVersion = category.updatedAt
            .add(const Duration(microseconds: 123))
            .toLocal();
        final archived = await notifier().archiveCategory(
          category.id,
          expectedUpdatedAt: originalVersion,
        );
        expect(repository.archiveVersion, same(originalVersion));
        expect(state().archivedCategories.single.toMap(), archived.toMap());
        expect(_ids(state().activeCategories), isNot(contains(category.id)));
        expect(archived.isSystem, category.isSystem);

        final archivedVersion = archived.updatedAt.toLocal();
        final restored = await notifier().restoreCategory(
          category.id,
          expectedUpdatedAt: archivedVersion,
        );
        expect(repository.restoreVersion, same(archivedVersion));
        expect(state().archivedCategories, isEmpty);
        expect(
          state().activeCategories
              .singleWhere((item) => item.id == category.id)
              .toMap(),
          restored.toMap(),
        );
        expect(restored.isSystem, category.isSystem);
      }
    },
  );

  test(
    'propagates typed validation and stale errors without changing the collection',
    () async {
      final original = await repository.createCategory(_draft('existing'));
      final loaded = await _finishedLoading(container);
      await expectLater(
        notifier().createCategory(
          _draft('duplicate', name: original.name.toUpperCase()),
        ),
        throwsA(FinanceCategoryValidationError.duplicateNameAndType),
      );
      expect(state().categories, same(loaded.categories));
      expect(state().mutationFailed, isTrue);
      expect(state().isMutating, isFalse);

      final edited = await notifier().updateCategory(
        original.copyWith(name: 'Latest'),
      );
      expect(state().mutationFailed, isFalse);
      final latest = state().categories;
      final staleError = throwsA(
        isA<FinanceCategoryUpdateError>().having(
          (error) => error.issue,
          'issue',
          FinanceCategoryUpdateIssue.stale,
        ),
      );
      await expectLater(
        notifier().updateCategory(original.copyWith(name: 'Stale')),
        staleError,
      );
      expect(state().categories, same(latest));
      expect(state().mutationFailed, isTrue);
      await expectLater(
        notifier().archiveCategory(
          edited.id,
          expectedUpdatedAt: original.updatedAt,
        ),
        staleError,
      );
      expect(state().categories, same(latest));
      expect(state().isMutating, isFalse);
    },
  );

  test(
    'rejects overlapping writes before calling the repository a second time',
    () async {
      await _finishedLoading(container);
      final entered = Completer<void>();
      final release = Completer<void>();
      repository.afterWrite = (_) {
        entered.complete();
        return release.future;
      };
      final first = notifier().createCategory(_draft('first'));
      await entered.future;
      try {
        expect(state().isMutating, isTrue);
        expect(state().categories, isEmpty);
        await expectLater(
          notifier().createCategory(_draft('second')),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('change is in progress'),
            ),
          ),
        );
        expect(repository.writes, 1);
        expect(state().mutationFailed, isFalse);
      } finally {
        release.complete();
        await first;
      }
      expect(state().isMutating, isFalse);
      expect(_ids(state().categories), ['first']);
    },
  );

  for (final oldReadFails in [false, true]) {
    test(
      'ignores an older refresh ${oldReadFails ? 'failure' : 'success'} after a newer refresh',
      () async {
        await _finishedLoading(container);
        final pending = Completer<List<FinanceCategory>>();
        repository.nextRead = () => pending.future;
        final oldRefresh = notifier().refresh();
        final latest = await repository.createCategory(_draft('latest'));
        await notifier().refresh();
        final current = state();

        if (oldReadFails) {
          pending.completeError(StateError('Fixture stale read failure'));
        } else {
          pending.complete([_draft('obsolete')]);
        }
        await oldRefresh;
        expect(state(), same(current));
        expect(state().categories.single.toMap(), latest.toMap());
        expect(state().loadFailure, FinanceCategoryLoadFailure.none);
      },
    );
  }

  test(
    'an in-flight pre-write read cannot overwrite a committed partial snapshot',
    () async {
      final pending = Completer<List<FinanceCategory>>();
      final readEntered = Completer<void>();
      repository.nextRead = () {
        readEntered.complete();
        return pending.future;
      };
      state();
      await readEntered.future;
      final existing = await repository.createCategory(_draft('unloaded'));
      final refreshEntered = Completer<void>();
      final refreshResponse = Completer<List<FinanceCategory>>();
      repository.nextRead = () {
        refreshEntered.complete();
        return refreshResponse.future;
      };
      final mutation = notifier().createCategory(_draft('committed'));
      await refreshEntered.future;
      expect(_ids(state().categories), ['committed']);
      expect(state().hasLoadedCategories, isFalse);
      expect(state().isRefreshing, isTrue);
      pending.complete([existing]);
      refreshResponse.completeError(StateError('Reconciliation failed'));
      final committed = await mutation;
      expect(state().categories.single.toMap(), committed.toMap());
      expect(state().hasLoadedCategories, isFalse);
      expect(state().loadFailure, FinanceCategoryLoadFailure.refresh);
      expect(state().mutationFailed, isFalse);

      await notifier().refresh();
      expect(_ids(state().categories), ['committed', 'unloaded']);
      expect(state().hasLoadedCategories, isTrue);
      expect(state().loadFailure, FinanceCategoryLoadFailure.none);
    },
  );

  for (final operation in ['create', 'update', 'archive', 'restore']) {
    test(
      'a committed $operation remains successful when reconciliation fails',
      () async {
        final original = await repository.createCategory(_draft('existing'));
        if (operation == 'restore') {
          await repository.archiveCategory(original.id);
        }
        await _finishedLoading(container);
        final writesBefore = repository.writes;
        failNextRead();
        final active = notifier();
        final committed = await switch (operation) {
          'create' => active.createCategory(_draft('created')),
          'update' => active.updateCategory(original.copyWith(name: 'Edited')),
          'archive' => active.archiveCategory(original.id),
          _ => active.restoreCategory(original.id),
        };
        expect(
          state().categories
              .singleWhere((category) => category.id == committed.id)
              .toMap(),
          committed.toMap(),
        );
        expect(state().hasLoadedCategories, isTrue);
        expect(state().mutationFailed, isFalse);
        expect(state().isMutating, isFalse);
        expect(state().loadFailure, FinanceCategoryLoadFailure.refresh);
        expect(repository.writes, writesBefore + 1);

        await active.refresh();
        expect(
          state().categories
              .singleWhere((category) => category.id == committed.id)
              .toMap(),
          committed.toMap(),
        );
        expect(state().loadFailure, FinanceCategoryLoadFailure.none);
        expect(repository.writes, writesBefore + 1);
      },
    );
  }

  test(
    'locally merged categories sort like a repository refresh for non-ASCII ties',
    () async {
      await repository.createCategory(
        _draft('id-z', name: 'éclair', type: FinanceCategoryType.income),
      );
      await repository.createCategory(_draft('latin', name: 'Zebra'));
      final archived = await repository.createCategory(
        _draft('archived', name: 'Aardvark'),
      );
      await repository.archiveCategory(archived.id);
      await _finishedLoading(container);

      failNextRead();
      await notifier().createCategory(_draft('id-a', name: 'ÉCLAIR'));
      final mergedIds = _ids(state().categories).toList();
      expect(mergedIds, ['latin', 'id-a', 'id-z', 'archived']);
      await notifier().refresh();
      expect(_ids(state().categories), mergedIds);
    },
  );

  test(
    'invalidation retires pending reads before and after the provider rebuilds',
    () async {
      await _finishedLoading(container);
      final pending = Completer<List<FinanceCategory>>();
      repository.nextRead = () => pending.future;
      final oldNotifier = notifier();
      final oldRefresh = oldNotifier.refresh();
      container.invalidate(financeCategoryNotifierProvider);
      await expectLater(oldNotifier.refresh(), throwsStateError);

      final fresh = await repository.createCategory(_draft('fresh'));
      final reloaded = await _finishedLoading(container);
      pending.complete([_draft('obsolete')]);
      await oldRefresh;
      expect(state(), same(reloaded));
      expect(state().categories.single.toMap(), fresh.toMap());
    },
  );

  test(
    'an obsolete mutation cannot publish or clear progress of a new build',
    () async {
      await _finishedLoading(container);
      final firstEntered = Completer<void>();
      final firstRelease = Completer<void>();
      repository.afterWrite = (_) {
        firstEntered.complete();
        return firstRelease.future;
      };
      final first = notifier().createCategory(_draft('first'));
      await firstEntered.future;
      container.invalidate(financeCategoryNotifierProvider);
      expect(_ids((await _finishedLoading(container)).categories), ['first']);

      final secondEntered = Completer<void>();
      final secondRelease = Completer<void>();
      repository.afterWrite = (_) {
        secondEntered.complete();
        return secondRelease.future;
      };
      final second = notifier().createCategory(_draft('second'));
      await secondEntered.future;
      final beforeOldCompletion = state();
      try {
        firstRelease.complete();
        expect((await first).id, 'first');
        expect(state(), same(beforeOldCompletion));
        expect(state().isMutating, isTrue);
      } finally {
        secondRelease.complete();
        await second;
      }
      expect(state().isMutating, isFalse);
      expect(_ids(state().categories), ['first', 'second']);
    },
  );

  test(
    'a pending read is retired when the repository dependency is replaced',
    () async {
      final otherDatabase = openDatabase('notifier-b');
      final secondRepository = FinanceCategoryRepository(
        databaseService: otherDatabase,
        clock: () => _now,
      );
      await repository.createCategory(_draft('first'));
      await secondRepository.createCategory(_draft('second'));
      FinanceCategoryRepository selected = repository;
      final scope = ProviderContainer.test(
        overrides: [
          financeCategoryRepositoryProvider.overrideWith((ref) => selected),
        ],
      );
      final observed = <FinanceCategoryState>[];
      scope.listen(
        financeCategoryNotifierProvider,
        (_, state) => observed.add(state),
      );
      await _finishedLoading(scope);
      final pending = Completer<List<FinanceCategory>>();
      repository.nextRead = () => pending.future;
      final refresh = scope
          .read(financeCategoryNotifierProvider.notifier)
          .refresh();

      selected = secondRepository;
      scope.invalidate(financeCategoryRepositoryProvider);
      pending.complete([_draft('obsolete')]);
      await refresh;
      final rebuilt = await _finishedLoading(scope);
      expect(_ids(rebuilt.categories), ['second']);
      expect(
        observed.expand((state) => _ids(state.categories)),
        isNot(contains('obsolete')),
      );
    },
  );

  test(
    'rejects new operations during session close and drains an admitted SQLite write',
    () async {
      final loaded = await _finishedLoading(container);
      final active = notifier();
      final entered = Completer<void>();
      final release = Completer<void>();
      final blockingWrite = database.runOperation(
        (db) => db.transaction((txn) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final admitted = active.createCategory(_draft('accepted'));
      final beforeClose = state();
      expect(beforeClose.isMutating, isTrue);
      lifecycle.beginClose();
      try {
        await expectLater(active.refresh(), throwsStateError);
        await expectLater(active.getCategoryById('accepted'), throwsStateError);
        await expectLater(active.hasTransactions('accepted'), throwsStateError);
        await expectLater(
          active.createCategory(_draft('rejected')),
          throwsStateError,
        );
      } finally {
        final closing = database.close();
        release.complete();
        await blockingWrite;
        await closing;
      }
      final committed = await admitted;
      expect(state(), same(beforeClose));
      expect(state().categories, same(loaded.categories));
      final reopened = FinanceCategoryRepository(
        databaseService: openDatabase('notifier-a'),
      );
      expect(
        (await reopened.getCategories()).single.toMap(),
        committed.toMap(),
      );
      expect(repository.writes, 1);
    },
  );

  test(
    'disposal suppresses read completion and rejects calls on the old notifier',
    () async {
      final scope = ProviderContainer(
        overrides: [
          financeCategoryRepositoryProvider.overrideWithValue(repository),
        ],
      );
      final observed = <FinanceCategoryState>[];
      scope.listen(
        financeCategoryNotifierProvider,
        (_, state) => observed.add(state),
      );
      await _finishedLoading(scope);
      final active = scope.read(financeCategoryNotifierProvider.notifier);
      final pending = Completer<List<FinanceCategory>>();
      repository.nextRead = () => pending.future;
      final refresh = active.refresh();
      final seenBeforeDisposal = observed.length;
      scope.dispose();
      pending.complete([_draft('late')]);
      await refresh;
      expect(observed, hasLength(seenBeforeDisposal));
      await expectLater(active.getCategoryById('late'), throwsStateError);
      await expectLater(active.archiveCategory('late'), throwsStateError);
    },
  );

  test(
    'separate user containers maintain independent reactive category state',
    () async {
      final otherDatabase = openDatabase('notifier-b');
      final other = ProviderContainer.test(
        overrides: [databaseProvider.overrideWithValue(otherDatabase)],
      );
      await _finishedLoading(container);
      await _finishedLoading(other);
      final first = await notifier().createCategory(
        _draft('shared-id', name: 'First'),
      );
      final second = await other
          .read(financeCategoryNotifierProvider.notifier)
          .createCategory(_draft('shared-id', name: 'Second'));
      expect(state().categories.single.toMap(), first.toMap());
      expect(
        other.read(financeCategoryNotifierProvider).categories.single.toMap(),
        second.toMap(),
      );
      await notifier().archiveCategory(first.id);
      expect(state().activeCategories, isEmpty);
      expect(
        other
            .read(financeCategoryNotifierProvider)
            .activeCategories
            .single
            .name,
        'Second',
      );
    },
  );
}
