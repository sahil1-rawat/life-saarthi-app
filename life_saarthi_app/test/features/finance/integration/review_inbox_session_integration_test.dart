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
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_admission.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_entry.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_error.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_ledger_revision_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_figures_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_controller.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_pilot.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

// AT-06 sub-step 4 (D12/D13): session-level integration of the durable
// review inbox. Real UserSession instances drive lifecycle, close/drain and
// user switching; a feature-enabled overlay container shares the session's
// databaseService and lifecycle instance so the wired controller can be
// exercised against the production session machinery. The feature gate
// stays disabled in every real session (default), matching production.
// Isolated host test databases only; no production ingestion, no native
// changes.

final _posted = DateTime.utc(2026, 4, 12, 10);
final _event = DateTime.utc(2026, 4, 12, 9, 58);

String _key(String seed) => Sha256Utils.hexOfString(seed);

ReviewAdmission _alert({
  String source = 'com.phonepe.app',
  String action = 'paid',
  int amount = 50000,
  String key = 'session-delivery-1',
  String? suffix,
}) => ReviewAdmission(
  source: source,
  action: action,
  amountPaise: amount,
  deliveryKey: _key(key),
  posted: _posted,
  suffix: suffix,
  eventTime: _event,
);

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

Future<FinanceCategory> firstExpenseCategory(UserSession session) async {
  final categories = await session.container
      .read(financeCategoryRepositoryProvider)
      .getCategories();
  return categories.firstWhere(
    (category) =>
        category.type == FinanceCategoryType.expense && !category.isArchived,
  );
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
      'The review inbox session has ended.',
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
      'life_saarthi_review_session_',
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

  /// A feature-enabled overlay sharing the session's database service and
  /// lifecycle instance — the controller under the production session
  /// machinery with the durable gate turned on. The real session container
  /// keeps the default (disabled) gate.
  ProviderContainer openEnabledOverlay(UserSession session) {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(session.databaseService),
        userSessionLifecycleProvider.overrideWithValue(
          session.container.read(userSessionLifecycleProvider),
        ),
        reviewInboxFeatureEnabledProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a real session starts with the durable inbox disabled and the startup '
      'hook inert', () async {
    final session = await openSession('inbox-startup');
    await automaticCategoryResult(session);

    final state = session.container.read(reviewInboxControllerProvider);
    expect(state.loadState, ReviewInboxLoadState.disabled);
    expect(state.entries, isEmpty);
    expect(state.consentGranted, isFalse);
    expect(state.notificationAccessGranted, isFalse);

    // The unawaited startup hook performed no database work whatsoever.
    final reviewRows = await session.databaseService.runOperation(
      (db) => db.query(FinanceSchema.reviewInboxTable),
    );
    expect(reviewRows, isEmpty);

    // The transient review-only pilot coexists independently.
    expect(session.container.read(reviewPilotProvider), isEmpty);

    // The repository is session-scoped: one instance per container,
    // wired to the session's own database service.
    final repository = session.container.read(reviewInboxRepositoryProvider);
    expect(
      identical(
        repository,
        session.container.read(reviewInboxRepositoryProvider),
      ),
      isTrue,
    );

    // Every durable operation is refused while the gate is off.
    final controller = session.container.read(
      reviewInboxControllerProvider.notifier,
    );
    await expectLater(
      controller.loadInbox(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'The durable review inbox is disabled.',
        ),
      ),
    );
    expect(
      session.container.read(reviewInboxControllerProvider).loadState,
      ReviewInboxLoadState.disabled,
    );
  });

  test(
    'sign-out drains an accepted admission and rejects further durable work',
    () async {
      final session = await openSession('inbox-drain-admit');
      await automaticCategoryResult(session);
      final overlay = openEnabledOverlay(session);
      final controller = overlay.read(reviewInboxControllerProvider.notifier);
      controller.setConsent(true);
      controller.setNotificationAccessGranted(true);

      final held = await holdSqlite(session);
      final admitted = controller.admitBatch([_alert(suffix: '1234')]);
      final closing = session.close();

      // Call before yielding: the shared lifecycle is already closing, so
      // new durable work is rejected while SQLite drains the admission.
      await expectLater(controller.loadInbox(), sessionEnded);
      await expectLater(
        controller.admitBatch([_alert(key: 'rejected')]),
        sessionEnded,
      );

      held.release();
      await held.done;
      final entries = await admitted;
      await closing;

      expect(entries.single.status, ReviewInboxStatus.reviewRequired);

      // The admission committed durably during the drain.
      final probe = DatabaseService.forUser('inbox-drain-admit');
      try {
        final rows = await probe.runOperation(
          (db) => db.query(FinanceSchema.reviewInboxTable),
        );
        expect(rows, hasLength(1));
        expect(rows.single['status'], 'review_required');
        expect(rows.single['source'], 'com.phonepe.app');
      } finally {
        await probe.close();
      }
    },
  );

  test(
    'sign-out drains an accepted recording, commits it durably and publishes '
    'nothing into the dying session',
    () async {
      final session = await openSession('inbox-drain-record');
      await automaticCategoryResult(session);
      await session.container
          .read(financeAccountRepositoryProvider)
          .createAccount(
            makeAccount(
              'cash',
              name: 'Review cash',
            ).copyWith(openingBalanceDate: DateTime.utc(2026, 4, 1)),
          );
      final expense = await firstExpenseCategory(session);

      final overlay = openEnabledOverlay(session);
      final controller = overlay.read(reviewInboxControllerProvider.notifier);
      controller.setConsent(true);
      controller.setNotificationAccessGranted(true);
      final admitted = await controller.admitBatch([_alert(suffix: '1234')]);

      final held = await holdSqlite(session);
      final recording = controller.recordConfirmed(
        admitted.single.id,
        ReviewRecording(accountId: 'cash', categoryId: expense.id),
      );
      final closing = session.close();

      await expectLater(controller.loadInbox(), sessionEnded);

      held.release();
      await held.done;
      final saved = await recording;
      await closing;

      expect(saved.type, FinanceTransactionType.expense);
      expect(saved.amountPaise, 50000);

      // The recording committed durably during the drain...
      final probe = DatabaseService.forUser('inbox-drain-record');
      try {
        final ledger = await probe.runOperation(
          (db) => db.query(FinanceSchema.transactionsTable),
        );
        expect(ledger, hasLength(1));
        final inbox = await probe.runOperation(
          (db) => db.query(FinanceSchema.reviewInboxTable),
        );
        expect(inbox.single['status'], 'recorded');
        expect(inbox.single['ledger_id'], saved.id);
      } finally {
        await probe.close();
      }

      // ...while nothing was published into the dying session: the
      // controller published no issue and no refreshed Finance state.
      final dyingState = overlay.read(reviewInboxControllerProvider);
      expect(dyingState.lastIssue, isNull);
      expect(
        overlay.exists(financeLedgerRevisionProvider),
        isFalse, // never refreshed: no Finance consumer was touched
      );
    },
  );

  test(
    'user switching isolates the durable inbox and its repositories',
    () async {
      final first = await openSession('inbox-user-a');
      await automaticCategoryResult(first);
      final firstRepository = first.container.read(
        reviewInboxRepositoryProvider,
      );
      final firstOverlay = openEnabledOverlay(first);
      final firstController = firstOverlay.read(
        reviewInboxControllerProvider.notifier,
      );
      firstController.setConsent(true);
      firstController.setNotificationAccessGranted(true);
      final admitted = await firstController.admitBatch([
        _alert(suffix: '1234'),
      ]);
      await first.close();

      final second = await openSession('inbox-user-b');
      await automaticCategoryResult(second);
      final secondRepository = second.container.read(
        reviewInboxRepositoryProvider,
      );
      expect(secondRepository, isNot(same(firstRepository)));

      // The second user sees an empty inbox and cannot reach the first
      // user's entries even with their exact ids.
      final secondOverlay = openEnabledOverlay(second);
      final secondController = secondOverlay.read(
        reviewInboxControllerProvider.notifier,
      );
      await secondController.loadInbox();
      expect(secondController.state.entries, isEmpty);
      await expectLater(
        secondController.duplicateCandidates(admitted.single.id),
        throwsA(
          isA<ReviewInboxError>().having(
            (error) => error.issue,
            'issue',
            ReviewInboxIssue.entryMissing,
          ),
        ),
      );
      await second.close();

      // The first user's data survived sign-out and returns with the account.
      final reopened = await openSession('inbox-user-a');
      final rows = await reopened.databaseService.runOperation(
        (db) => db.query(FinanceSchema.reviewInboxTable),
      );
      expect(rows, hasLength(1));
      expect(rows.single['status'], 'review_required');
    },
  );

  test('provider disposal during an in-flight recording commits durably and '
      'publishes nothing', () async {
    final session = await openSession('inbox-session-dispose');
    await automaticCategoryResult(session);
    await session.container
        .read(financeAccountRepositoryProvider)
        .createAccount(
          makeAccount(
            'cash',
            name: 'Review cash',
          ).copyWith(openingBalanceDate: DateTime.utc(2026, 4, 1)),
        );
    final expense = await firstExpenseCategory(session);

    // Inline container: this test disposes it explicitly mid-body.
    final overlay = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(session.databaseService),
        userSessionLifecycleProvider.overrideWithValue(
          session.container.read(userSessionLifecycleProvider),
        ),
        reviewInboxFeatureEnabledProvider.overrideWithValue(true),
      ],
    );
    final controller = overlay.read(reviewInboxControllerProvider.notifier);
    controller.setConsent(true);
    controller.setNotificationAccessGranted(true);
    final admitted = await controller.admitBatch([_alert(suffix: '1234')]);

    final held = await holdSqlite(session);
    final recording = controller.recordConfirmed(
      admitted.single.id,
      ReviewRecording(accountId: 'cash', categoryId: expense.id),
    );
    // Dispose the overlay while the recording is in flight, then drain.
    overlay.dispose();
    held.release();
    await held.done;
    final saved = await recording;
    expect(saved.type, FinanceTransactionType.expense);

    // The committed recording is durable in the session database.
    final probe = DatabaseService.forUser('inbox-session-dispose');
    try {
      final ledger = await probe.runOperation(
        (db) => db.query(FinanceSchema.transactionsTable),
      );
      expect(ledger, hasLength(1));
    } finally {
      await probe.close();
    }
  });

  test('recorded transactions refresh balances, summaries and revisions in the '
      'live session database', () async {
    final session = await openSession('inbox-session-refresh');
    await automaticCategoryResult(session);
    final accounts = session.container.read(financeAccountRepositoryProvider);
    await accounts.createAccount(
      makeAccount(
        'cash',
        name: 'Review cash',
      ).copyWith(openingBalanceDate: DateTime.utc(2026, 4, 1)),
    );
    await accounts.createAccount(
      makeAccount(
        'bank',
        name: 'Review bank',
      ).copyWith(openingBalanceDate: DateTime.utc(2026, 4, 1)),
    );
    final expense = await firstExpenseCategory(session);
    final sessionRepository = session.container.read(
      financeTransactionRepositoryProvider,
    );

    final overlay = openEnabledOverlay(session);
    final controller = overlay.read(reviewInboxControllerProvider.notifier);
    controller.setConsent(true);
    controller.setNotificationAccessGranted(true);

    // 1. Ordinary expense.
    final paid = await controller.admitBatch([_alert(key: 'refresh-paid')]);
    await controller.recordConfirmed(
      paid.single.id,
      ReviewRecording(accountId: 'cash', categoryId: expense.id),
    );
    expect(
      overlay.read(financeCurrentBalanceProvider('cash').future),
      completion(equals(50000)),
    );
    expect(overlay.read(financeLedgerRevisionProvider), (all: 1, expenses: 1));

    // 2. A refund against an original posted through the session itself.
    final original = await sessionRepository.createTransaction(
      sessionRepository.newTransactionDraft(
        accountId: 'cash',
        categoryId: expense.id,
        type: FinanceTransactionType.expense,
        amountPaise: 30000,
        transactionDate: DateTime(2026, 4, 12, 12),
      ),
    );
    final refunded = await controller.admitBatch([
      _alert(action: 'refunded', amount: 10000, key: 'refresh-refund'),
    ]);
    await controller.recordConfirmed(
      refunded.single.id,
      ReviewRecording(
        accountId: 'cash',
        categoryId: expense.id,
        referenceTransactionId: original.id,
      ),
    );
    // D13 event-period semantics: the refund nets the expense and bumps
    // the spending revision so budget consumers stay fresh.
    expect(
      overlay.read(financeCurrentBalanceProvider('cash').future),
      completion(equals(30000)),
    );
    expect(overlay.read(financeLedgerRevisionProvider), (all: 2, expenses: 2));

    // 3. A transfer moves both affected account balances.
    final transferred = await controller.admitBatch([
      _alert(action: 'transferred', amount: 20000, key: 'refresh-transfer'),
    ]);
    final transfer = await controller.recordConfirmed(
      transferred.single.id,
      ReviewRecording(accountId: 'cash', destinationAccountId: 'bank'),
    );
    expect(transfer.type, FinanceTransactionType.transfer);
    expect(
      overlay.read(financeCurrentBalanceProvider('cash').future),
      completion(equals(10000)),
    );
    expect(
      overlay.read(financeCurrentBalanceProvider('bank').future),
      completion(equals(120000)),
    );
    expect(overlay.read(financeLedgerRevisionProvider), (all: 3, expenses: 2));

    // The summary nets the refund into expenses (50000 + 30000 - 10000).
    final summary = await overlay.read(
      financeTransactionSummaryProvider((
        accountId: 'cash',
        categoryId: null,
        type: null,
        fromInclusive: null,
        beforeExclusive: null,
        search: '',
      )).future,
    );
    expect(summary.expensePaise, 70000);

    // The session's own transaction repository observes the same rows
    // (transfers through their dedicated reader; getTransactionById only
    // covers ordinary/correction types).
    expect(await sessionRepository.getTransferById(transfer.id), isNotNull);
    expect(
      (await sessionRepository.getTransactionById(original.id)),
      isNotNull,
    );

    // Unrelated Finance work continues in the live session.
    final extra = await sessionRepository.createTransaction(
      sessionRepository.newTransactionDraft(
        accountId: 'bank',
        categoryId: expense.id,
        type: FinanceTransactionType.expense,
        amountPaise: 100,
        transactionDate: DateTime(2026, 4, 13, 12),
      ),
    );
    expect(extra.id, isNotEmpty);
  });
}

/// Waits for the automatic category seeding kicked off by session startup.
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
