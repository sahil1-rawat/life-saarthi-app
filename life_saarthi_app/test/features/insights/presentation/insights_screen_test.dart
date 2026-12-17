import 'dart:async';
import 'dart:io';

// QA-C02: Insights failed-read handling and read-only retry.
//
// The audit defect: InsightsScreen converted a database read error into an
// empty list and rendered the ordinary empty state, so an unavailable result
// was indistinguishable from an empty one and no recovery existed. These
// tests pin the four distinct states (loading, empty, populated, error),
// the read-only single-operation retry, the in-flight guard against
// duplicate taps, data preservation on refresh failure, and session
// isolation across an authenticated session replacement.
//
// Harness facts (established while writing QA-C01.02):
// * The fake-repository tests override taskRepositoryProvider so the real
//   TaskNotifier runs against the fake; no database is opened.
// * The session test uses the proven real-session harness: stubbed
//   FirebaseAuthPlatform, noIsolate FFI factory, real SQLite, and
//   AppLifecycleState.inactive (frames enabled; TaskAutoSyncLifecycle keeps
//   automatic sync paused, so no Firestore is requested).
// * Session initialization opens a database through real dart:io I/O, which
//   only completes with real event-loop turns, so those calls run inside
//   tester.runAsync; post-open work completes with bounded fake pumps.
// * No unbounded pumpAndSettle and no bare fake-zone Future.delayed: the
//   loading spinner animates forever, so every wait is a bounded pump loop.
// * riverpod 3.4.3 emits a build failure as a COMPOSITE state that keeps
//   isLoading true alongside the error (probe-verified: runtimeType
//   AsyncLoading, isLoading=true, hasError=true, hasValue=false), and its
//   DEFAULT retry policy re-runs a failed build up to 10 times with
//   exponential backoff (200 ms doubling to 6.4 s; plain Exceptions only —
//   Error subtypes such as the session-closed StateError skip retries).
//   The screen therefore checks the error state BEFORE loading, and these
//   tests pin that order. To keep the UI contract deterministic and free
//   of stray retry timers, the fake-repository tests build their container
//   with retries disabled; production keeps the default policy. A bare
//   `container.read(...future)` await on a failed build never completes.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/features/insights/presentation/insights_screen.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insights_empty_state.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insights_error_state.dart';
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
    createdAt: DateTime.utc(2026, 12, 14),
  );
}

/// Disables riverpod's default auto-retry for the fake-repository tests so
/// a failed read produces one deterministic plain error state without
/// background retry timers. Production keeps riverpod's default policy.
Duration? _noAutoRetry(int retryCount, Object error) => null;

Future<ProviderContainer> _pumpInsights(
  WidgetTester tester,
  FakeTaskRepository repository, {
  bool automatic = false,
}) async {
  final container = ProviderContainer(
    overrides: [taskRepositoryProvider.overrideWithValue(repository)],
    retry: automatic ? null : _noAutoRetry,
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: InsightsScreen()),
    ),
  );
  return container;
}

/// Bounded fake-time pumps. Never pumpAndSettle: the loading spinner and
/// the retry spinner animate forever and would spin until the timeout.
Future<void> _pumpFrames(WidgetTester tester, [int turns = 12]) async {
  for (var turn = 0; turn < turns; turn++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Finder _retryButton() => find.descendant(
  of: find.byType(InsightsErrorState),
  matching: find.byType(FilledButton),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final auth = _LocalAuth();
  late DatabaseFactory? previousFactory;
  late Directory directory;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
    // Keep automatic Task sync paused so no Firestore is requested.
    // inactive keeps frame scheduling enabled (paused disables it).
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  });

  setUp(() async {
    previousFactory = databaseFactoryOrNull;
    directory = await Directory.systemTemp.createTemp('life_saarthi_insights_');
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    await factory.setDatabasesPath(directory.path);
    databaseFactory = factory;
    auth.currentUser = null;
  });

  tearDown(() async {
    databaseFactory = previousFactory;
    await directory.delete(recursive: true);
  });

  group('InsightsScreen read states (QA-C02)', () {
    for (final holdManual in [false, true]) {
      testWidgets(
        'PF08 scheduled read after manual retry (manual pending = $holdManual)',
        (tester) async {
          final repository = FakeTaskRepository(initialTasks: [_task('A')])
            ..shouldFailGetTasks = true;
          await _pumpInsights(tester, repository, automatic: true);
          await _pumpFrames(tester, 5);
          expect(repository.getTasksCalls, 1);
          expect(find.byType(InsightsErrorState), findsOneWidget);
          repository.shouldFailGetTasks = false;
          final gate = Completer<void>();
          if (holdManual) repository.getTasksGate = gate;
          await tester.tap(_retryButton());
          await _pumpFrames(tester, 3);
          expect(repository.getTasksCalls, 2);
          if (!holdManual) {
            expect(find.byType(InsightsErrorState), findsNothing);
          }
          await tester.pump(const Duration(milliseconds: 300));
          await _pumpFrames(tester, 3);
          final afterDeadline = repository.getTasksCalls;
          gate.complete();
          await _pumpFrames(tester);
          expect(afterDeadline, 3);
          expect(find.byType(InsightsErrorState), findsNothing);
          await tester.pump(const Duration(seconds: 45));
          await _pumpFrames(tester);
          expect(repository.getTasksCalls, 3);
        },
      );
    }
    testWidgets('loading state is distinct while the first read is in flight', (
      tester,
    ) async {
      final repository = FakeTaskRepository();
      repository.getTasksGate = Completer<void>();

      await _pumpInsights(tester, repository);
      await _pumpFrames(tester);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(InsightsEmptyState), findsNothing);
      expect(find.byType(InsightsErrorState), findsNothing);

      // Releasing the gate resolves the empty result.
      repository.getTasksGate!.complete();
      await _pumpFrames(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(InsightsEmptyState), findsOneWidget);
      expect(find.byType(InsightsErrorState), findsNothing);
    });

    testWidgets('an empty result renders the empty state, not an error', (
      tester,
    ) async {
      final repository = FakeTaskRepository();

      await _pumpInsights(tester, repository);
      await _pumpFrames(tester);

      expect(find.byType(InsightsEmptyState), findsOneWidget);
      expect(find.text('No insights yet'), findsOneWidget);
      expect(find.byType(InsightsErrorState), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a populated result renders the insight cards', (tester) async {
      final repository = FakeTaskRepository(
        initialTasks: [_task('A'), _task('B'), _task('C')],
      );

      await _pumpInsights(tester, repository);
      await _pumpFrames(tester);

      expect(find.byType(InsightsEmptyState), findsNothing);
      expect(find.byType(InsightsErrorState), findsNothing);
      expect(find.text('Total Tasks'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a failed first read renders the distinct error state', (
      tester,
    ) async {
      final repository = FakeTaskRepository();
      repository.shouldFailGetTasks = true;

      await _pumpInsights(tester, repository);
      await _pumpFrames(tester);

      // The error is distinct from the empty state and from loading.
      expect(find.byType(InsightsErrorState), findsOneWidget);
      expect(find.text('Couldn\u2019t load insights'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(InsightsEmptyState), findsNothing);
      expect(find.text('No insights yet'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
      'retry performs one read-only operation and keeps the error on failure',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);
        repository.shouldFailGetTasks = true;

        await _pumpInsights(tester, repository);
        await _pumpFrames(tester);
        expect(find.byType(InsightsErrorState), findsOneWidget);

        repository.getTasksCalls = 0;
        repository.insertTaskCalls = 0;
        repository.updateTaskCalls = 0;
        repository.deleteTaskCalls = 0;

        await tester.tap(find.text('Retry'));
        await _pumpFrames(tester);

        // Exactly one read, no writes, and the error state remains.
        expect(repository.getTasksCalls, 1);
        expect(repository.insertTaskCalls, 0);
        expect(repository.updateTaskCalls, 0);
        expect(repository.deleteTaskCalls, 0);
        expect(find.byType(InsightsErrorState), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'a successful retry swaps the error state for the populated view',
      (tester) async {
        final repository = FakeTaskRepository();
        repository.shouldFailGetTasks = true;

        await _pumpInsights(tester, repository);
        await _pumpFrames(tester);
        expect(find.byType(InsightsErrorState), findsOneWidget);

        // Fix the read path and add data, then retry.
        repository.shouldFailGetTasks = false;
        await repository.insertTask(_task('A'));
        repository.insertTaskCalls = 0;
        repository.getTasksCalls = 0;

        await tester.tap(find.text('Retry'));
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 1);
        expect(find.byType(InsightsErrorState), findsNothing);
        expect(find.text('Total Tasks'), findsOneWidget);
      },
    );

    testWidgets(
      'repeated retry taps while in flight launch no duplicate operations',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);
        repository.shouldFailGetTasks = true;

        await _pumpInsights(tester, repository);
        await _pumpFrames(tester);
        expect(find.byType(InsightsErrorState), findsOneWidget);

        // Hold the next read in flight at the fake repository gate.
        repository.shouldFailGetTasks = false;
        final gate = Completer<void>();
        repository.getTasksGate = gate;
        repository.getTasksCalls = 0;

        await tester.tap(_retryButton());
        await _pumpFrames(tester, 3);

        // The first tap is in flight; repeated taps must not add operations.
        await tester.tap(_retryButton());
        await tester.pump();
        await tester.tap(_retryButton());
        await tester.pump();
        expect(repository.getTasksCalls, 1);

        // Releasing the gate lets the single retry succeed.
        gate.complete();
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 1);
        expect(find.byType(InsightsErrorState), findsNothing);
        expect(find.text('Total Tasks'), findsOneWidget);
      },
    );

    testWidgets(
      'a failed retry re-enables the button and a later tap retries again',
      (tester) async {
        final repository = FakeTaskRepository();
        repository.shouldFailGetTasks = true;

        await _pumpInsights(tester, repository);
        await _pumpFrames(tester);
        repository.getTasksCalls = 0;

        await tester.tap(find.text('Retry'));
        await _pumpFrames(tester);
        expect(repository.getTasksCalls, 1);
        expect(find.byType(InsightsErrorState), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        // A later attempt after the read path recovers succeeds.
        repository.shouldFailGetTasks = false;
        await repository.insertTask(_task('A'));

        await tester.tap(find.text('Retry'));
        await _pumpFrames(tester);

        expect(repository.getTasksCalls, 2);
        expect(find.byType(InsightsErrorState), findsNothing);
        expect(find.text('Total Tasks'), findsOneWidget);
      },
    );

    testWidgets(
      'a refresh failure preserves previously loaded data on screen',
      (tester) async {
        final repository = FakeTaskRepository(initialTasks: [_task('A')]);
        final container = ProviderContainer(
          overrides: [taskRepositoryProvider.overrideWithValue(repository)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: InsightsScreen()),
          ),
        );
        await _pumpFrames(tester);
        expect(find.text('Total Tasks'), findsOneWidget);

        // Fail the next read and refresh through the real notifier.
        repository.shouldFailGetTasks = true;
        await expectLater(
          container.read(taskNotifierProvider.notifier).refreshTasks(),
          throwsA(isA<Exception>()),
        );
        await _pumpFrames(tester);

        // The populated view is preserved with no spinner, empty state or
        // error state flash (flicker-free rendering preserved).
        expect(find.text('Total Tasks'), findsOneWidget);
        expect(find.byType(InsightsEmptyState), findsNothing);
        expect(find.byType(InsightsErrorState), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );
  });

  group('InsightsScreen session isolation (QA-C02)', () {
    testWidgets(
      'a replaced session shows only its own data, never the previous session\u2019s',
      (tester) async {
        // Session A: real session with two tasks; Insights must be populated.
        auth.authenticate('qa-c02-user-a');
        final sessionA = await tester.runAsync(
          () => UserSession.initialize(userId: 'qa-c02-user-a'),
        );
        expect(sessionA, isNotNull);

        await tester.runAsync(() async {
          final repository = sessionA!.container.read(taskRepositoryProvider);
          await repository.insertTask(_task('a-1'));
          await repository.insertTask(_task('a-2'));
          await sessionA.container.read(taskNotifierProvider.future);
        });

        await tester.pumpWidget(
          MaterialApp(
            home: UncontrolledProviderScope(
              container: sessionA!.container,
              child: const InsightsScreen(),
            ),
          ),
        );
        await _pumpFrames(tester, 20);

        expect(find.text('Total Tasks'), findsOneWidget);
        expect(find.byType(InsightsEmptyState), findsNothing);
        expect(find.byType(InsightsErrorState), findsNothing);

        // Replace the session: unmount, close A, open empty session B.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(sessionA.close);

        auth.authenticate('qa-c02-user-b');
        final sessionB = await tester.runAsync(
          () => UserSession.initialize(userId: 'qa-c02-user-b'),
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
              child: const InsightsScreen(),
            ),
          ),
        );
        await _pumpFrames(tester, 30);

        // Session B has no tasks: the empty state, and none of A's data.
        expect(find.byType(InsightsEmptyState), findsOneWidget);
        expect(find.text('No insights yet'), findsOneWidget);
        expect(find.text('Total Tasks'), findsNothing);
        expect(find.byType(InsightsErrorState), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(sessionB.close);
      },
    );
  });
}
