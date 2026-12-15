import 'dart:async';
import 'dart:io';

// PF-02: Dashboard loading-before-error masking correction.
//
// The defect: DashboardScreen checked `isLoading && !hasValue` (skeletons)
// BEFORE `hasError && !hasValue` (error + Retry). riverpod 3.4.3 emits a
// failed build as a composite state that keeps isLoading true alongside
// hasError while its default auto-retry policy backs off (10 attempts,
// 200 ms -> 6.4 s; triggerRetry in element.dart, QA-C02 probe-verified),
// so a persistent read failure was masked behind skeletons for the whole
// retry window (~38.6 s) instead of showing the error state with its
// Retry action immediately.
//
// These tests pin: the composite-state error-first ordering (the actual
// defect, reproduced with the production default retry policy), true
// first-load skeletons, the read-only single-operation retry, the
// in-flight guard against duplicate taps, data preservation on refresh
// failure with no state flashing, and session isolation across an
// authenticated session replacement.
//
// Harness facts (inherited from QA-C01.02/QA-C02, re-verified for PF-02):
// * The fake-repository tests override taskRepositoryProvider so the real
//   TaskNotifier runs against the fake; no database is opened.
//   profileAccountProvider is overridden with a constant stream (the
//   pattern established in finance_navigation_test.dart) because the
//   Dashboard header renders ProfileGreeting.
// * element.dart resolves retry as origin.retry ?? container.retry ??
//   ProviderContainer.defaultRetry: a container built WITHOUT a retry
//   argument keeps the production default policy, which is what the
//   composite-state regression test needs. The remaining tests disable
//   retries for a deterministic single error state and no stray timers.
// * The session test uses the proven real-session harness: stubbed
//   FirebaseAuthPlatform, noIsolate FFI factory, real SQLite, and
//   AppLifecycleState.inactive (TaskAutoSyncLifecycle keeps automatic sync
//   paused, so no Firestore is requested). Session initialization opens a
//   database through real dart:io I/O, so those calls run inside
//   tester.runAsync; post-open work completes with bounded fake pumps.
// * No unbounded pumpAndSettle and no bare fake-zone Future.delayed: the
//   skeletons, spinners and retry button animate forever, so every wait is
//   a bounded pump loop.
// * A failed retry shows the AppToast confirmation; its static 5-second
//   timer must be cleared inside the test body — the binding's
//   pending-timer invariant runs before tearDown.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/profile_providers.dart';
import 'package:life_saarthi_app/features/dashboard/presentation/dashboard_screen.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../tasks/fakes/fake_task_repository.dart';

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

Task _task(String id) {
  return Task(
    id: id,
    title: 'Task $id',
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: DateTime.utc(2026, 12, 15),
  );
}

/// A pending task due now, so it renders inside Today's Focus.
Task _taskDueToday(String id) {
  return Task(
    id: id,
    title: 'Task $id',
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: DateTime.utc(2026, 12, 15),
    dueDate: DateTime.now(),
  );
}

/// Disables riverpod's default auto-retry so a failed read produces one
/// deterministic plain error state without background retry timers. The
/// composite-state regression test intentionally does NOT use this.
Duration? _noAutoRetry(int retryCount, Object error) => null;

Future<ProviderContainer> _pumpDashboard(
  WidgetTester tester,
  FakeTaskRepository repository, {
  Duration? Function(int, Object)? retry,
}) async {
  // A null retry keeps the production default policy (element.dart falls
  // back to ProviderContainer.defaultRetry); pass _noAutoRetry for a
  // deterministic single error state.
  final container = ProviderContainer(
    overrides: [
      taskRepositoryProvider.overrideWithValue(repository),
      profileAccountProvider.overrideWith((ref) => Stream.value(null)),
    ],
    retry: retry,
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: DashboardScreen(onOpenFinance: () {})),
    ),
  );
  return container;
}

/// Bounded fake-time pumps. Never pumpAndSettle: the skeletons, spinners
/// and the retry button animate forever and would spin until the timeout.
Future<void> _pumpFrames(WidgetTester tester, [int turns = 12]) async {
  for (var turn = 0; turn < turns; turn++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// The Dashboard loading skeletons are private widget classes; they are
/// identified by their runtime type names so tests can assert that a
/// loading state never flashes over an error or a loaded view.
Finder _skeletonCards() => find.byWidgetPredicate(
  (widget) =>
      widget.runtimeType.toString() == '_OverviewSkeletonCard' ||
      widget.runtimeType.toString() == '_TodayFocusSkeletonCard',
);

Finder _retryButton() => find.widgetWithText(FilledButton, 'Retry');

Finder _retryingButton() => find.widgetWithText(FilledButton, 'Retrying\u2026');

/// The error card sits below the header and Geeta card in the scroll
/// column, so the Retry button can start below the test viewport. Bring it
/// into view before tapping; a tap that misses the button never fires the
/// callback and would silently fail the read-count assertions.
Future<void> _tapRetry(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await _pumpFrames(tester, 3);
  await tester.tap(finder);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final auth = _LocalAuth();

  group('DashboardScreen task read states (PF-02)', () {
    tearDown(AppToast.dismiss);

    testWidgets('first load shows skeletons only while the read is in flight', (
      tester,
    ) async {
      final repository = FakeTaskRepository();
      repository.getTasksGate = Completer<void>();

      await _pumpDashboard(tester, repository, retry: _noAutoRetry);
      await _pumpFrames(tester);

      // True first load: skeletons, no loaded content, no error surface.
      expect(_skeletonCards(), findsWidgets);
      expect(find.text('Total'), findsNothing);
      expect(find.text('Unable to load your tasks'), findsNothing);

      // Releasing the gate resolves the empty result.
      repository.getTasksGate!.complete();
      await _pumpFrames(tester);

      expect(_skeletonCards(), findsNothing);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Nothing due today'), findsOneWidget);
      expect(find.text('Unable to load your tasks'), findsNothing);
    });

    testWidgets(
      'a failed first read shows the error state immediately while riverpod '
      'auto-retry is pending (PF-02 regression)',
      (tester) async {
        final repository = FakeTaskRepository();
        repository.shouldFailGetTasks = true;

        // No retry override: a plain root container keeps the production
        // default retry policy, so the failed build emits the real
        // composite loading+error state that masked the error behind
        // skeletons before PF-02.
        final container = await _pumpDashboard(tester, repository);

        // Let the first build fail and the composite state settle. The
        // default first retry is scheduled 200 ms out; the bounded pumps
        // stay inside the retry window.
        await _pumpFrames(tester);

        // Premise: the failed build is the composite loading+error state.
        final state = container.read(taskNotifierProvider);
        expect(state.hasError, isTrue);
        expect(state.isLoading, isTrue);
        expect(state.hasValue, isFalse);

        // The defect: the old loading-first ordering rendered skeletons
        // here. The error state with its Retry action must be visible
        // immediately, with no skeleton flash.
        expect(find.text('Unable to load your tasks'), findsOneWidget);
        expect(_retryButton(), findsOneWidget);
        expect(_skeletonCards(), findsNothing);
        expect(find.text('Total'), findsNothing);

        // The unchanged default policy recovers in the background: let the
        // scheduled retry fire against a repaired read path.
        repository.shouldFailGetTasks = false;
        await repository.insertTask(_task('A'));

        await tester.pump(const Duration(milliseconds: 250));
        await _pumpFrames(tester);

        expect(find.text('Total'), findsOneWidget);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(_skeletonCards(), findsNothing);
        // One initial read plus exactly one scheduled auto-retry.
        expect(repository.getTasksCalls, 2);
      },
    );

    testWidgets('a settled failed read keeps the error state distinct', (
      tester,
    ) async {
      final repository = FakeTaskRepository();
      repository.shouldFailGetTasks = true;

      await _pumpDashboard(tester, repository, retry: _noAutoRetry);
      await _pumpFrames(tester);

      // The error is distinct from the loading skeletons and from loaded
      // content.
      expect(find.text('Unable to load your tasks'), findsOneWidget);
      expect(_retryButton(), findsOneWidget);
      expect(_skeletonCards(), findsNothing);
      expect(find.text('Total'), findsNothing);
      expect(find.text('Nothing due today'), findsNothing);
    });

    testWidgets(
      'retry performs one read-only operation and keeps the error on failure',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);
        repository.shouldFailGetTasks = true;

        await _pumpDashboard(tester, repository, retry: _noAutoRetry);
        await _pumpFrames(tester);
        expect(find.text('Unable to load your tasks'), findsOneWidget);

        repository.getTasksCalls = 0;
        repository.insertTaskCalls = 0;
        repository.updateTaskCalls = 0;
        repository.deleteTaskCalls = 0;

        await _tapRetry(tester, _retryButton());
        await _pumpFrames(tester);

        // Exactly one read, no writes, and the error state remains.
        expect(repository.getTasksCalls, 1);
        expect(repository.insertTaskCalls, 0);
        expect(repository.updateTaskCalls, 0);
        expect(repository.deleteTaskCalls, 0);
        expect(find.text('Unable to load your tasks'), findsOneWidget);
        expect(_retryButton(), findsOneWidget);
        expect(_skeletonCards(), findsNothing);

        // Clear the failed-retry confirmation toast before its static
        // timer can outlive the test.
        AppToast.dismiss();
      },
    );

    testWidgets(
      'repeated retry taps while in flight launch no duplicate operations',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);
        repository.shouldFailGetTasks = true;

        await _pumpDashboard(tester, repository, retry: _noAutoRetry);
        await _pumpFrames(tester);
        expect(find.text('Unable to load your tasks'), findsOneWidget);

        // Hold the next read in flight at the fake repository gate.
        repository.shouldFailGetTasks = false;
        final gate = Completer<void>();
        repository.getTasksGate = gate;
        repository.getTasksCalls = 0;

        await _tapRetry(tester, _retryButton());
        await _pumpFrames(tester, 3);

        // The first tap is in flight: the button shows its busy state and
        // repeated taps must not add operations.
        expect(_retryingButton(), findsOneWidget);
        await _tapRetry(tester, _retryingButton());
        await tester.pump();
        await _tapRetry(tester, _retryingButton());
        await tester.pump();
        expect(repository.getTasksCalls, 1);

        // Releasing the gate lets the single retry succeed.
        gate.complete();
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 1);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(find.text('Total'), findsOneWidget);
      },
    );

    testWidgets(
      'a successful retry swaps the error state for the populated view',
      (tester) async {
        final repository = FakeTaskRepository();
        repository.shouldFailGetTasks = true;

        await _pumpDashboard(tester, repository, retry: _noAutoRetry);
        await _pumpFrames(tester);
        expect(find.text('Unable to load your tasks'), findsOneWidget);

        // Fix the read path and add data, then retry.
        repository.shouldFailGetTasks = false;
        await repository.insertTask(_task('A'));
        repository.insertTaskCalls = 0;
        repository.getTasksCalls = 0;

        await _tapRetry(tester, _retryButton());
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 1);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(find.text('Total'), findsOneWidget);
        expect(_skeletonCards(), findsNothing);
      },
    );

    testWidgets(
      'a failed retry re-enables the button and a later tap retries again',
      (tester) async {
        final repository = FakeTaskRepository();
        repository.shouldFailGetTasks = true;

        await _pumpDashboard(tester, repository, retry: _noAutoRetry);
        await _pumpFrames(tester);
        repository.getTasksCalls = 0;

        await _tapRetry(tester, _retryButton());
        await _pumpFrames(tester);
        expect(repository.getTasksCalls, 1);
        expect(find.text('Unable to load your tasks'), findsOneWidget);
        expect(_retryButton(), findsOneWidget);

        // Clear the failed-retry confirmation toast before its static
        // timer can outlive the test.
        AppToast.dismiss();

        // A later attempt after the read path recovers succeeds.
        repository.shouldFailGetTasks = false;
        await repository.insertTask(_task('A'));

        await _tapRetry(tester, _retryButton());
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 2);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(find.text('Total'), findsOneWidget);
      },
    );

    testWidgets(
      'a refresh failure preserves previously loaded data with no state flash',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);

        final container = await _pumpDashboard(
          tester,
          repository,
          retry: _noAutoRetry,
        );
        await _pumpFrames(tester);
        expect(find.text('Total'), findsOneWidget);

        // Fail the next read and refresh through the real notifier.
        repository.shouldFailGetTasks = true;
        await expectLater(
          container.read(taskNotifierProvider.notifier).refreshTasks(),
          throwsA(isA<Exception>()),
        );
        await _pumpFrames(tester);

        // The populated view is preserved with no skeleton, error or busy
        // state flash (flicker-free rendering preserved).
        expect(find.text('Total'), findsOneWidget);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(_skeletonCards(), findsNothing);
        expect(_retryingButton(), findsNothing);
      },
    );
  });

  group('DashboardScreen session isolation (PF-02)', () {
    late DatabaseFactory? previousFactory;
    late Directory directory;

    setUpAll(() async {
      sqfliteFfiInit();
      setupFirebaseCoreMocks();
      FirebaseAuthPlatform.instance = auth;
      await Firebase.initializeApp();
      // Keep automatic Task sync paused so no Firestore is requested.
      // inactive keeps frame scheduling enabled (paused disables it).
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    });

    setUp(() async {
      previousFactory = databaseFactoryOrNull;
      directory = await Directory.systemTemp.createTemp(
        'life_saarthi_dashboard_',
      );
      final factory = createDatabaseFactoryFfi(noIsolate: true);
      await factory.setDatabasesPath(directory.path);
      databaseFactory = factory;
      auth.currentUser = null;
    });

    tearDown(() async {
      databaseFactory = previousFactory;
      await directory.delete(recursive: true);
    });

    testWidgets(
      'a replaced session shows only its own data, never the previous '
      'session\u2019s',
      (tester) async {
        // Session A: real session with two tasks due today; the Dashboard
        // must be populated with session A's data.
        auth.authenticate('pf-02-user-a');
        final sessionA = await tester.runAsync(
          () => UserSession.initialize(userId: 'pf-02-user-a'),
        );
        expect(sessionA, isNotNull);

        await tester.runAsync(() async {
          final repository = sessionA!.container.read(taskRepositoryProvider);
          await repository.insertTask(_taskDueToday('a-1'));
          await repository.insertTask(_taskDueToday('a-2'));
          await sessionA.container.read(taskNotifierProvider.future);
        });

        await tester.pumpWidget(
          MaterialApp(
            home: UncontrolledProviderScope(
              container: sessionA!.container,
              child: DashboardScreen(onOpenFinance: () {}),
            ),
          ),
        );
        await _pumpFrames(tester, 20);

        expect(find.text('Task a-1'), findsOneWidget);
        expect(find.text('Task a-2'), findsOneWidget);
        expect(find.text('Unable to load your tasks'), findsNothing);
        expect(_skeletonCards(), findsNothing);

        // Replace the session: unmount, close A, open empty session B.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(sessionA.close);

        auth.authenticate('pf-02-user-b');
        final sessionB = await tester.runAsync(
          () => UserSession.initialize(userId: 'pf-02-user-b'),
        );
        expect(sessionB, isNotNull);

        // Pre-load session B's notifier inside the real-async zone: the
        // first database access opens the file through real dart:io I/O,
        // which cannot complete under fake pumps (same hazard the
        // QA-C01.02 sign-out test documents).
        await tester.runAsync(() async {
          await sessionB!.container.read(taskNotifierProvider.future);
        });

        await tester.pumpWidget(
          MaterialApp(
            home: UncontrolledProviderScope(
              container: sessionB!.container,
              child: DashboardScreen(onOpenFinance: () {}),
            ),
          ),
        );
        await _pumpFrames(tester, 30);

        // Session B has no tasks: the loaded empty Dashboard, and none of
        // A's data.
        expect(find.text('Nothing due today'), findsOneWidget);
        expect(find.text('Task a-1'), findsNothing);
        expect(find.text('Task a-2'), findsNothing);
        expect(find.text('Unable to load your tasks'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(sessionB.close);
      },
    );
  });
}
