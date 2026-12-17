import 'dart:async';
import 'dart:io';

// Stub the installed Firebase plugins at their platform boundary.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_eligibility.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
// Intercept SQLite calls without replacing the production session or repository.
// ignore: depend_on_referenced_packages, implementation_imports
import 'package:sqflite_common/src/mixin/factory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../features/finance/data/repositories/finance_account_repository_test.dart'
    show makeAccount;

class _LocalAuth extends FirebaseAuthPlatform {
  @override
  UserPlatform? currentUser;

  void authenticate(String uid) {
    currentUser = _VerifiedUser(this, uid);
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;
}

class _NoMultiFactor extends MultiFactorPlatform {
  _NoMultiFactor(super.auth);
}

class _VerifiedUser extends UserPlatform {
  _VerifiedUser(FirebaseAuthPlatform auth, String uid)
    : super(
        auth,
        _NoMultiFactor(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(
            uid: uid,
            isAnonymous: false,
            isEmailVerified: true,
          ),
          providerData: [],
        ),
      );
}

FinanceAccountNotifier notifierOf(UserSession session) =>
    session.container.read(financeAccountNotifierProvider.notifier);

FinanceAccountRepository repositoryOf(UserSession session) =>
    session.container.read(financeAccountRepositoryProvider);

Future<FinanceAccountState> loadAccounts(UserSession session) async {
  final loaded = Completer<FinanceAccountState>();
  final subscription = session.container.listen(
    financeAccountNotifierProvider,
    (_, state) {
      if (!state.isInitialLoading && !loaded.isCompleted) {
        loaded.complete(state);
      }
    },
    fireImmediately: true,
  );
  return loaded.future.whenComplete(subscription.close);
}

Future<({void Function() release, Future<void> done})> holdSqlite(
  UserSession session,
) async {
  final entered = Completer<void>();
  final release = Completer<void>();
  void unlock() {
    if (!release.isCompleted) release.complete();
  }

  final done = session.databaseService.runOperation(
    (db) => db.transaction((_) async {
      entered.complete();
      await release.future;
    }),
  );
  addTearDown(() async {
    unlock();
    await done;
  });
  await entered.future;
  return (release: unlock, done: done);
}

Future<void> containerDisposal(UserSession session) {
  final disposed = Completer<void>();
  final witness = Provider<void>((ref) => ref.onDispose(disposed.complete));
  session.container.read(witness);
  return disposed.future;
}

Future<FinanceCategoryInitializationState> automaticCategoryResult(
  UserSession session,
) async {
  final done = Completer<FinanceCategoryInitializationState>();
  final subscription = session.container.listen(
    financeCategoryInitializationProvider,
    (_, state) {
      if (!done.isCompleted &&
          state.status != FinanceCategoryInitializationStatus.initializing &&
          state.status != FinanceCategoryInitializationStatus.idle) {
        done.complete(state);
      }
    },
    fireImmediately: true,
  );
  return done.future.whenComplete(subscription.close);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  final auth = _LocalAuth();
  final sessionEnded = throwsA(
    isA<StateError>().having(
      (error) => error.message,
      'message',
      'The Finance account session has ended.',
    ),
  );

  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
    // Keep automatic Task sync paused so these tests never request Firestore.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  });

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_finance_session_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    auth.currentUser = null;
  });

  Future<UserSession> openSession(String uid) async {
    auth.authenticate(uid);
    final session = await UserSession.initialize(userId: uid);
    addTearDown(session.close);
    return session;
  }

  test(
    'accepted transaction drains on sign-out and reopens only for the owning session',
    () async {
      const owner = 'transaction-owner';
      const accountId = 'shared-account-id';
      const categoryId = 'shared-expense-id';
      final session = await openSession(owner);
      await automaticCategoryResult(session);
      await repositoryOf(session).createAccount(makeAccount(accountId));
      await session.container
          .read(financeCategoryRepositoryProvider)
          .createCategory(
            FinanceCategory(
              id: categoryId,
              name: 'Session fixture category',
              type: FinanceCategoryType.expense,
              createdAt: DateTime.utc(2026, 12, 7),
              updatedAt: DateTime.utc(2026, 12, 7),
            ),
          );
      final repo = session.container.read(financeTransactionRepositoryProvider);
      final draft = repo.newTransactionDraft(
        accountId: accountId,
        categoryId: categoryId,
        type: FinanceTransactionType.expense,
        amountPaise: 701,
        transactionDate: DateTime(2026, 12, 8),
      );
      final guard = await holdSqlite(session);
      final accepted = repo.createTransaction(draft);
      final closing = session.close();
      try {
        await expectLater(repo.getTransactionById(draft.id), throwsStateError);
        await expectLater(repo.getHistory(), throwsStateError);
        await expectLater(
          repo.getAccountBalancePaise(accountId),
          throwsStateError,
        );
        await expectLater(repo.createTransaction(draft), throwsStateError);
        await expectLater(repo.updateTransaction(draft), throwsStateError);
      } finally {
        guard.release();
      }
      final saved = await accepted;
      await closing;
      expect(saved.id, draft.id);

      final other = await openSession('transaction-other');
      await automaticCategoryResult(other);
      await repositoryOf(
        other,
      ).createAccount(makeAccount(accountId, balance: 13));
      final otherRepo = other.container.read(
        financeTransactionRepositoryProvider,
      );
      expect(await otherRepo.getTransactionById(draft.id), isNull);
      expect(
        (await otherRepo.getHistory(accountId: accountId)).entries,
        isEmpty,
      );
      expect(await otherRepo.getAccountBalancePaise(accountId), 13);
      await other.close();

      final reopened = await openSession(owner);
      final reopenedRepo = reopened.container.read(
        financeTransactionRepositoryProvider,
      );
      expect(
        (await reopenedRepo.getTransactionById(draft.id))?.toMap(),
        saved.toMap(),
      );
      expect(
        await reopenedRepo.getAccountBalancePaise(accountId),
        100000 - 701,
      );
      await expectLater(
        reopenedRepo.createTransaction(draft),
        throwsA(
          isA<FinanceTransactionError>().having(
            (error) => error.issue,
            'issue',
            FinanceTransactionIssue.duplicate,
          ),
        ),
      );
      expect(
        (await reopenedRepo.getHistory()).entries.single.toMap(),
        saved.toMap(),
      );
    },
  );

  test(
    'an accepted transfer drains before close and applies both balance effects',
    () async {
      const owner = 'transfer-session-owner';
      final session = await openSession(owner);
      await automaticCategoryResult(session);
      await repositoryOf(
        session,
      ).createAccount(makeAccount('source', name: 'Source', balance: 100));
      await repositoryOf(
        session,
      ).createAccount(makeAccount('target', name: 'Target', balance: 200));
      final repo = session.container.read(financeTransactionRepositoryProvider);
      final draft = repo.newTransferDraft(
        fromAccountId: 'source',
        toAccountId: 'target',
        amountPaise: 129,
        transactionDate: DateTime(2026, 12, 8),
      );
      final guard = await holdSqlite(session);
      final accepted = repo.createTransfer(draft);
      final closing = session.close();
      try {
        await expectLater(repo.createTransfer(draft), throwsStateError);
        await expectLater(repo.getTransferById(draft.id), throwsStateError);
        await expectLater(repo.updateTransfer(draft), throwsStateError);
      } finally {
        guard.release();
      }
      final saved = await accepted;
      await closing;
      final reopened = await openSession(owner);
      final storage = reopened.container.read(
        financeTransactionRepositoryProvider,
      );
      expect((await storage.getTransferById(draft.id))?.toMap(), saved.toMap());
      expect(await storage.getAccountBalancePaise('source'), -29);
      expect(await storage.getAccountBalancePaise('target'), 329);
      expect(
        (await storage.getHistory(includeTransfers: true)).entries.single.id,
        draft.id,
      );
    },
  );

  test(
    'the full category lifecycle preserves history, defaults and account isolation',
    () async {
      const owner = 'lifecycle-owner';
      final session = await openSession(owner);
      await automaticCategoryResult(session);
      final notifier = session.container.read(
        financeCategoryNotifierProvider.notifier,
      );
      final repository = session.container.read(
        financeCategoryRepositoryProvider,
      );
      await notifier.refresh();
      final timestamp = DateTime.utc(2026).millisecondsSinceEpoch;
      final category = await notifier.createCategory(
        FinanceCategory(
          id: 'lifecycle-custom',
          name: 'Travel fixture',
          type: FinanceCategoryType.expense,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      await repositoryOf(
        session,
      ).createAccount(makeAccount('lifecycle-account'));
      final transaction = <String, Object?>{
        'id': 'lifecycle-expense',
        'account_id': 'lifecycle-account',
        'category_id': category.id,
        'transaction_type': 'expense',
        'amount_paise': 5000,
        'transaction_date_ms': timestamp,
        'created_at_ms': timestamp,
        'updated_at_ms': timestamp,
      };
      await session.databaseService.runOperation(
        (db) => db.insert(FinanceSchema.transactionsTable, transaction),
      );
      final edited = await notifier.updateCategory(
        category.copyWith(name: 'Renamed travel fixture', iconKey: 'travel'),
      );
      final archived = await notifier.archiveCategory(
        edited.id,
        expectedUpdatedAt: edited.updatedAt,
      );
      expect(await repository.hasTransactions(archived.id), isTrue);
      expect(
        (await repository.getCategories()).map((row) => row.id),
        isNot(contains(archived.id)),
      );
      expect(
        evaluateOrdinaryTransactionCategory(
          transactionType: FinanceTransactionType.expense,
          category: archived,
        ),
        FinanceCategoryEligibility.archived,
      );
      await expectLater(
        notifier.restoreCategory(
          archived.id,
          expectedUpdatedAt: edited.updatedAt,
        ),
        throwsA(
          isA<FinanceCategoryUpdateError>().having(
            (error) => error.issue,
            'issue',
            FinanceCategoryUpdateIssue.stale,
          ),
        ),
      );
      final restored = await notifier.restoreCategory(
        archived.id,
        expectedUpdatedAt: archived.updatedAt,
      );
      expect(
        evaluateOrdinaryTransactionCategory(
          transactionType: FinanceTransactionType.expense,
          category: restored,
        ),
        FinanceCategoryEligibility.eligible,
      );
      final finalCategory = await notifier.updateCategory(
        restored.copyWith(name: 'Final travel fixture'),
      );
      expect(
        finalCategory.toMap(),
        category
            .copyWith(
              name: 'Final travel fixture',
              iconKey: 'travel',
              updatedAt: finalCategory.updatedAt,
            )
            .toMap(),
      );

      final defaults = await repository.getCategories();
      final first = defaults.firstWhere((row) => row.isSystem);
      final second = defaults.firstWhere(
        (row) => row.isSystem && row.id != first.id,
      );
      final renamedDefault = await notifier.updateCategory(
        first.copyWith(name: 'Renamed system fixture'),
      );
      final archivedDefault = await notifier.archiveCategory(
        second.id,
        expectedUpdatedAt: second.updatedAt,
      );
      await session.close();

      final other = await openSession('lifecycle-other');
      await automaticCategoryResult(other);
      final otherRepository = other.container.read(
        financeCategoryRepositoryProvider,
      );
      expect(await otherRepository.getCategoryById(category.id), isNull);
      expect(
        (await otherRepository.getCategoryById(first.id))!.name,
        first.name,
      );
      expect(
        (await otherRepository.getCategoryById(second.id))!.isArchived,
        isFalse,
      );
      await other.close();

      final reopened = await openSession(owner);
      final initialized = await automaticCategoryResult(reopened);
      final persisted = reopened.container.read(
        financeCategoryRepositoryProvider,
      );
      expect(
        initialized.result!.outcomesById.values,
        everyElement(FinanceCategoryInitializationOutcome.alreadyInitialized),
      );
      expect(
        (await persisted.getCategoryById(finalCategory.id))!.toMap(),
        finalCategory.toMap(),
      );
      expect(
        (await persisted.getCategoryById(renamedDefault.id))!.toMap(),
        renamedDefault.toMap(),
      );
      expect(
        (await persisted.getCategoryById(archivedDefault.id))!.toMap(),
        archivedDefault.toMap(),
      );
      expect(
        (await persisted.getCategories(
          filter: FinanceCategoryFilter.all,
        )).length,
        23,
      );
      final stored = await reopened.databaseService.runOperation(
        (db) => db.query(FinanceSchema.transactionsTable),
      );
      for (final entry in transaction.entries) {
        expect(stored.single, containsPair(entry.key, entry.value));
      }
    },
  );

  test(
    'competing edit and archive with the same version admit only one write',
    () async {
      final session = await openSession('category-concurrency');
      await automaticCategoryResult(session);
      final repository = session.container.read(
        financeCategoryRepositoryProvider,
      );
      final original = (await repository.getCategories()).first;
      Future<Object> outcome(Future<FinanceCategory> operation) => operation
          .then<Object>((saved) => saved, onError: (Object error) => error);
      final results = await Future.wait([
        outcome(
          repository.updateCategory(original.copyWith(name: 'Concurrent edit')),
        ),
        outcome(
          repository.archiveCategory(
            original.id,
            expectedUpdatedAt: original.updatedAt,
          ),
        ),
      ]);
      final saved = results.whereType<FinanceCategory>().single;
      final rejected = results.whereType<FinanceCategoryUpdateError>().single;
      expect(
        rejected.issue == FinanceCategoryUpdateIssue.stale ||
            rejected.issue == FinanceCategoryUpdateIssue.archived,
        isTrue,
      );
      expect(
        (await repository.getCategoryById(original.id))!.toMap(),
        saved.toMap(),
      );
    },
  );

  test(
    'custom category creation persists icon keys only in the owning session',
    () async {
      final first = await openSession('category-owner');
      await automaticCategoryResult(first);
      final notifier = first.container.read(
        financeCategoryNotifierProvider.notifier,
      );
      final draft = FinanceCategory(
        id: 'custom-category',
        name: '  Weekend   market  ',
        type: FinanceCategoryType.expense,
        iconKey: 'groceries',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final saved = await notifier.createCategory(draft);
      expect(
        first.container
            .read(financeCategoryNotifierProvider)
            .activeExpenseCategories
            .singleWhere((row) => row.id == saved.id)
            .toMap(),
        saved.toMap(),
      );
      await expectLater(
        notifier.createCategory(
          FinanceCategory(
            id: 'duplicate-custom-category',
            name: 'weekend market',
            type: draft.type,
            iconKey: 'category',
            createdAt: draft.createdAt,
            updatedAt: draft.updatedAt,
          ),
        ),
        throwsA(FinanceCategoryValidationError.duplicateNameAndType),
      );
      await first.close();

      final second = await openSession('category-other-user');
      await automaticCategoryResult(second);
      expect(
        await second.container
            .read(financeCategoryRepositoryProvider)
            .getCategoryById(saved.id),
        isNull,
      );
      await second.close();

      final reopened = await openSession('category-owner');
      await automaticCategoryResult(reopened);
      final stored = await reopened.container
          .read(financeCategoryRepositoryProvider)
          .getCategoryById(saved.id);
      expect(stored!.toMap(), saved.toMap());
    },
  );

  test(
    'workspace opens during automatic seeding and returning users keep their data',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final factory = buildDatabaseFactory(
        invokeMethod: (method, [arguments]) async {
          if (!entered.isCompleted &&
              method == 'query' &&
              arguments is Map &&
              (arguments['sql'] as String).contains(
                'FROM ${FinanceSchema.categoriesTable}',
              )) {
            entered.complete();
            await release.future;
          }
          return (databaseFactoryFfi as SqfliteInvokeHandler)
              .invokeMethod<dynamic>(method, arguments);
        },
      );
      await factory.setDatabasesPath(
        await databaseFactoryFfi.getDatabasesPath(),
      );
      sqflite.databaseFactory = factory;
      addTearDown(() => sqflite.databaseFactory = databaseFactoryFfi);
      // Release before the session teardown tries to drain an accepted seed.
      late final UserSession first;
      try {
        first = await openSession('categories-a');
        await entered.future;
        expect(
          first.container.read(financeCategoryInitializationProvider).status,
          FinanceCategoryInitializationStatus.initializing,
        );
      } finally {
        release.complete();
      }
      final provider = financeCategoryInitializationProvider;
      final ready = await automaticCategoryResult(first);
      expect(ready.status, FinanceCategoryInitializationStatus.ready);
      expect(
        ready.result!.outcomesById.values,
        List.filled(22, FinanceCategoryInitializationOutcome.inserted),
      );
      expect(first.container.exists(financeCategoryNotifierProvider), isFalse);
      final firstRepository = first.container.read(
        financeCategoryRepositoryProvider,
      );
      final firstController = first.container.read(provider.notifier);
      final original = (await firstRepository.getCategories()).first;
      await firstRepository.updateCategory(
        original.copyWith(name: 'Personal category'),
      );
      final archived = await firstRepository.archiveCategory(original.id);
      final account = await repositoryOf(
        first,
      ).createAccount(makeAccount('kept'));
      await first.close();

      final second = await openSession('categories-b');
      final other = await automaticCategoryResult(second);
      expect(other.result, isNot(same(ready.result)));
      expect(second.databaseService, isNot(same(first.databaseService)));
      expect(
        second.container.read(provider.notifier),
        isNot(same(firstController)),
      );
      final secondRepository = second.container.read(
        financeCategoryRepositoryProvider,
      );
      expect(secondRepository, isNot(same(firstRepository)));
      expect(
        (await secondRepository.getCategoryById(original.id))!.name,
        original.name,
      );
      expect(
        (await secondRepository.getCategoryById(original.id))!.isArchived,
        isFalse,
      );
      final secondNotifier = second.container.read(
        financeCategoryNotifierProvider.notifier,
      );
      await secondNotifier.refresh();
      final secondCategories = second.container.read(
        financeCategoryNotifierProvider,
      );
      expect(secondCategories.categories, hasLength(22));
      await second.close();

      final reopened = await openSession('categories-a');
      final returning = await automaticCategoryResult(reopened);
      expect(
        returning.result!.outcomesById.values,
        List.filled(
          22,
          FinanceCategoryInitializationOutcome.alreadyInitialized,
        ),
      );
      final reopenedNotifier = reopened.container.read(
        financeCategoryNotifierProvider.notifier,
      );
      await reopenedNotifier.refresh();
      expect(reopenedNotifier, isNot(same(secondNotifier)));
      expect(
        reopened.container
            .read(financeCategoryNotifierProvider)
            .archivedCategories
            .single
            .toMap(),
        archived.toMap(),
      );
      expect(
        (await repositoryOf(reopened).getAccountById(account.id))!.toMap(),
        account.toMap(),
      );
    },
  );

  test(
    'a legacy conflict is reported and can be rechecked after a rename',
    () async {
      const uid = 'category-conflict';
      final database = DatabaseService.forUser(uid);
      final definition = DefaultFinanceCategories.all.first;
      final repository = FinanceCategoryRepository(databaseService: database);
      final custom = await repository.createCategory(
        FinanceCategory(
          id: 'custom',
          name: definition.name,
          type: definition.type,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      await database.close();

      final session = await openSession(uid);
      final state = await automaticCategoryResult(session);
      expect(
        state.status,
        FinanceCategoryInitializationStatus.readyWithConflicts,
      );
      expect(
        state.result!.outcomesById[definition.id],
        FinanceCategoryInitializationOutcome.activeNameConflict,
      );
      final scoped = session.container.read(financeCategoryRepositoryProvider);
      expect(
        (await scoped.getCategoryById(custom.id))!.toMap(),
        custom.toMap(),
      );
      expect(await scoped.getCategoryById(definition.id), isNull);
      final tasks = session.container.read(taskRepositoryProvider);
      await tasks.insertTask(
        Task(
          id: 'local-task',
          title: 'Local task',
          priority: TaskPriority.medium,
          status: TaskStatus.pending,
          createdAt: DateTime.utc(2026),
        ),
      );
      final notifier = session.container.read(
        financeCategoryNotifierProvider.notifier,
      );
      await notifier.refresh();
      expect(
        session.container.read(financeCategoryNotifierProvider).categories,
        hasLength(22),
      );
      await notifier.updateCategory(custom.copyWith(name: 'Custom renamed'));
      await session.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      expect(
        session.container.read(financeCategoryInitializationProvider).status,
        FinanceCategoryInitializationStatus.ready,
      );
      expect(await scoped.getCategoryById(definition.id), isNotNull);
      expect(
        session.container.read(financeCategoryNotifierProvider).categories,
        hasLength(23),
      );
      expect((await tasks.getTasks()).single.id, 'local-task');
    },
  );

  test(
    'seed transaction failure rolls back and leaves the workspace usable for retry',
    () async {
      const uid = 'category-failure';
      final database = DatabaseService.forUser(uid);
      await database.runOperation(
        (db) => db.execute('''
      CREATE TRIGGER reject_category_seed
      AFTER INSERT ON ${FinanceSchema.categoriesTable}
      WHEN NEW.id = '${DefaultFinanceCategories.all.last.id}'
      BEGIN
        SELECT RAISE(ABORT, 'Controlled category failure');
      END
    '''),
      );
      await database.close();
      final session = await openSession(uid);
      final state = await automaticCategoryResult(session);
      expect(state.status, FinanceCategoryInitializationStatus.failed);
      expect(state.result, isNull);
      final repository = session.container.read(
        financeCategoryRepositoryProvider,
      );
      expect(await repository.getCategories(), isEmpty);
      expect(
        await session.container.read(taskRepositoryProvider).getTasks(),
        isEmpty,
      );
      await repositoryOf(session).createAccount(makeAccount('available'));

      await session.databaseService.runOperation(
        (db) => db.execute('DROP TRIGGER reject_category_seed'),
      );
      await session.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      expect(
        session.container.read(financeCategoryInitializationProvider).status,
        FinanceCategoryInitializationStatus.ready,
      );
      expect(await repository.getCategories(), hasLength(22));
      expect(
        await repositoryOf(session).getAccountById('available'),
        isNotNull,
      );
    },
  );

  test(
    'closing retires an in-flight seed while SQLite drains the transaction',
    () async {
      final session = await openSession('category-close');
      final provider = financeCategoryInitializationProvider;
      final observed = <FinanceCategoryInitializationStatus>[];
      session.container.listen(
        provider,
        (_, next) => observed.add(next.status),
        fireImmediately: true,
      );
      final controller = session.container.read(provider.notifier);
      final attempt = controller.retry();
      final closing = session.close();
      expect(session.close(), same(closing));
      await expectLater(controller.retry(), throwsStateError);
      await Future.wait([closing, attempt]);
      expect(observed, [FinanceCategoryInitializationStatus.initializing]);
      final reopened = await openSession('category-close');
      final result = await automaticCategoryResult(reopened);
      expect(
        result.result!.outcomesById.values,
        List.filled(
          22,
          FinanceCategoryInitializationOutcome.alreadyInitialized,
        ),
      );
    },
  );

  test(
    'Finance is lazy and works in the authenticated local session',
    () async {
      final session = await openSession('user-a');
      expect(
        session.container.exists(financeAccountRepositoryProvider),
        isFalse,
      );
      expect(session.container.exists(financeAccountNotifierProvider), isFalse);
      expect(
        session.container.read(databaseProvider),
        same(session.databaseService),
      );

      expect((await loadAccounts(session)).accounts, isEmpty);
      final created = await notifierOf(session).createAccount(makeAccount('a'));
      final rows = await session.databaseService.runOperation(
        (db) => db.query(FinanceSchema.accountsTable),
      );
      expect(rows.single, created.toMap());
      expect((await repositoryOf(session).getAccountById('a'))?.id, 'a');
    },
  );

  test(
    'close immediately rejects new Finance work and drains an accepted write',
    () async {
      final session = await openSession('user-a');
      await loadAccounts(session);
      final repository = repositoryOf(session);
      final notifier = notifierOf(session);
      final held = await holdSqlite(session);
      final write = notifier.createAccount(makeAccount('saved'));
      final disposed = containerDisposal(session);

      final closing = session.close();
      expect(session.isClosed, isTrue);
      expect(session.close(), same(closing));

      // Call before yielding: the container and shared database still exist.
      expect(
        session.container.read(databaseProvider),
        same(session.databaseService),
      );
      final runnableTaskDatabase = session.databaseService.runOperation(
        (db) => db.getVersion(),
      );
      final rejected = Future.wait([
        expectLater(repository.getAccounts(), sessionEnded),
        expectLater(repository.getAccountById('saved'), sessionEnded),
        expectLater(repository.hasTransactions('saved'), sessionEnded),
        expectLater(
          repository.createAccount(makeAccount('rejected')),
          sessionEnded,
        ),
        expectLater(
          repository.updateAccount(makeAccount('saved')),
          sessionEnded,
        ),
        expectLater(repository.archiveAccount('saved'), sessionEnded),
        expectLater(repository.restoreAccount('saved'), sessionEnded),
        expectLater(notifier.refresh(), sessionEnded),
        expectLater(
          notifier.createAccount(makeAccount('rejected')),
          sessionEnded,
        ),
      ]);

      await disposed;
      held.release();
      await held.done;
      await rejected;
      expect(await runnableTaskDatabase, 10);
      expect((await write).id, 'saved');
      await closing;
      expect(session.taskSyncSession.engine.isStopped, isTrue);
      expect(session.close(), same(closing));
      await expectLater(notifier.getAccountById('saved'), sessionEnded);

      final reopened = await openSession('user-a');
      expect(repositoryOf(reopened), isNot(same(repository)));
      final restored = await loadAccounts(reopened);
      expect(restored.accounts.map((account) => account.id), ['saved']);
    },
  );

  test(
    'a pending load cannot publish after disposal or into a switched session',
    () async {
      final first = await openSession('user-a');
      final firstRepository = repositoryOf(first);
      await firstRepository.createAccount(makeAccount('shared', name: 'First'));
      final held = await holdSqlite(first);
      final started = Completer<void>();
      final observed = <FinanceAccountState>[];
      first.container.listen(financeAccountNotifierProvider, (_, next) {
        observed.add(next);
        if (!started.isCompleted) started.complete();
      });
      await started.future;
      expect(observed.single.isInitialLoading, isTrue);
      final oldNotifier = notifierOf(first);
      final disposed = containerDisposal(first);
      final oldClosing = first.close();
      await disposed;

      final second = await openSession('user-b');
      expect(repositoryOf(second), isNot(same(firstRepository)));
      expect(notifierOf(second), isNot(same(oldNotifier)));
      expect((await loadAccounts(second)).accounts, isEmpty);
      await notifierOf(
        second,
      ).createAccount(makeAccount('shared', name: 'Second'));

      held.release();
      await held.done;
      await oldClosing;
      expect(observed, hasLength(1));
      expect(observed.single.accounts, isEmpty);
      expect((await loadAccounts(second)).accounts.single.name, 'Second');

      await second.close();
      final reopened = await openSession('user-a');
      expect((await loadAccounts(reopened)).accounts.single.name, 'First');
    },
  );

  test(
    'Finance saves independently in two authenticated files and reloads the original account',
    () async {
      final first = await openSession('isolation-a');
      expect((await loadAccounts(first)).accounts, isEmpty);
      final fixture = makeAccount(
        'same-id',
        name: 'Shared savings',
      ).copyWith(openingBalanceDate: DateTime.utc(2020));
      final original = await notifierOf(first).createAccount(fixture);
      final updated = await notifierOf(first).updateAccount(
        original.copyWith(openingBalancePaise: 123456, lastFourDigits: '0042'),
      );
      final firstPath = await first.databaseService.runOperation(
        (db) async => db.path,
      );
      final firstRepository = repositoryOf(first);
      await first.close();
      await expectLater(firstRepository.getAccounts(), sessionEnded);

      final second = await openSession('isolation-b');
      expect(second.container, isNot(same(first.container)));
      expect((await loadAccounts(second)).accounts, isEmpty);
      final other = await notifierOf(
        second,
      ).createAccount(fixture.copyWith(openingBalancePaise: -321));
      final secondPath = await second.databaseService.runOperation(
        (db) async => db.path,
      );
      expect(secondPath, isNot(firstPath));
      expect(await File(firstPath).exists(), isTrue);
      expect(await File(secondPath).exists(), isTrue);
      expect(
        (await loadAccounts(second)).accounts.single.toMap(),
        other.toMap(),
      );
      await second.close();

      final reopened = await openSession('isolation-a');
      expect(reopened.container, isNot(same(first.container)));
      expect(
        await reopened.databaseService.runOperation((db) async => db.path),
        firstPath,
      );
      expect(
        (await loadAccounts(reopened)).accounts.single.toMap(),
        updated.toMap(),
      );
      expect(
        await reopened.databaseService.runOperation(
          (db) => db.query(FinanceSchema.accountsTable),
        ),
        [updated.toMap()],
      );
    },
  );

  for (final archive in [true, false]) {
    test(
      'session close drains an admitted ${archive ? 'archive' : 'restore'}',
      () async {
        final session = await openSession('user-a');
        final repository = repositoryOf(session);
        final account = await repository.createAccount(makeAccount('saved'));
        if (!archive) await repository.archiveAccount(account.id);
        await loadAccounts(session);
        final held = await holdSqlite(session);
        final notifier = notifierOf(session);
        final admitted = archive
            ? notifier.archiveAccount(account.id)
            : notifier.restoreAccount(account.id);
        final disposed = containerDisposal(session);
        final closing = session.close();
        final rejected = Future.wait([
          expectLater(notifier.archiveAccount(account.id), sessionEnded),
          expectLater(notifier.restoreAccount(account.id), sessionEnded),
        ]);

        await disposed;
        held.release();
        await held.done;
        await rejected;
        final committed = await admitted;
        await closing;
        expect(committed.isArchived, archive);
        final reopened = await openSession('user-a');
        expect(
          (await loadAccounts(reopened)).accounts.single.toMap(),
          committed.toMap(),
        );
      },
    );
  }

  test(
    'a failed accepted Finance write releases shutdown and rolls back',
    () async {
      final session = await openSession('user-a');
      final repository = repositoryOf(session);
      await repository.createAccount(makeAccount('existing'));
      await loadAccounts(session);
      await session.databaseService.runOperation(
        (db) => db.execute('''
        CREATE TEMP TRIGGER fail_account_write
        AFTER INSERT ON ${FinanceSchema.accountsTable}
        BEGIN
          SELECT RAISE(ABORT, 'Test write failure');
        END
      '''),
      );
      final held = await holdSqlite(session);
      final write = notifierOf(
        session,
      ).createAccount(makeAccount('rejected', name: 'Different bank'));
      final rejected = expectLater(
        write,
        throwsA(isA<sqflite.DatabaseException>()),
      );
      final disposed = containerDisposal(session);
      final closing = session.close();

      await disposed;
      held.release();
      await held.done;
      await rejected;
      await closing;

      final reopened = await openSession('user-a');
      final accounts = (await loadAccounts(reopened)).accounts;
      expect(accounts.single.name, 'SBI Bank');
    },
  );

  test(
    'startup failure can be retried and shutdown can skip Finance',
    () async {
      await expectLater(
        UserSession.initialize(userId: 'user-a'),
        throwsStateError,
      );
      final session = await openSession('user-a');
      expect(
        session.container.exists(financeAccountRepositoryProvider),
        isFalse,
      );
      expect(session.container.exists(financeAccountNotifierProvider), isFalse);
      final closing = session.close();
      expect(session.close(), same(closing));
      await closing;
      expect(session.autoSyncLifecycle.isClosed, isTrue);
      expect(session.taskSyncSession.engine.isStopped, isTrue);
      await expectLater(session.databaseService.database, throwsStateError);
    },
  );
}
