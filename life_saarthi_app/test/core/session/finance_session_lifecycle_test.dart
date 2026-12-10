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
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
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
      expect(await runnableTaskDatabase, 6);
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
