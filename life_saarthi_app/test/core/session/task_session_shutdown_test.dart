import 'dart:async';
import 'dart:io';

// QA-C01 follow-up verification: exercise the COMPLETE authenticated
// sign-out path (UserSession.close) with real SQLite, as required by the
// pre-redesign audit ("It does not exercise Firebase sign-out ... then
// exercise the complete sign-out path"). The Firebase auth boundary is
// stubbed at the platform layer, matching the Finance session lifecycle
// harness; the session, container, repositories and database are real.
//
// Probe-verified host behavior before QA-C01.02 (deterministic over 5
// runs): a task write accepted but not committed when the session closed
// was aborted by the database close, because TaskRepository bypassed
// DatabaseService.runOperation(). QA-C01.02 routes the repository through
// runOperation(), so writes accepted before shutdown drain and commit
// while the session closes; the caller never sees a StateError.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_conflict_controller.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_status_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// QA-C09 Phase 1: the gated sync repositories share the session lifecycle
// instance, so the shutdown boundary rejects new sync work and the status
// read path while accepted work drains through the full sign-out.
final _sessionClosed = isA<StateError>().having(
  (error) => error.message,
  'message',
  'Database session is closed.',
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

Task _createTask(String id, {String title = 'Original title'}) {
  return Task(
    id: id,
    title: title,
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: DateTime.utc(2026, 12, 14),
  );
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  final auth = _LocalAuth();

  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
    // Keep automatic Task sync paused so these tests never request Firestore.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  });

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_task_shutdown_',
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
    'an accepted task update during full sign-out drains and commits',
    () async {
      final session = await openSession('task-shutdown-owner');
      final repository = session.container.read(taskRepositoryProvider);

      final task = _createTask('shutdown-A');
      await repository.insertTask(task);
      await session.container.read(taskNotifierProvider.future);

      // Hold the database writer with a tracked operation so the task update
      // is accepted but cannot commit until the hold is released.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = session.databaseService.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // Sign out while the update is accepted and in flight.
      final update = session.container
          .read(taskNotifierProvider.notifier)
          .updateTask(task.copyWith(title: 'Renamed before sign-out'));

      // Let the accepted write reach the queued database handler.
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      final closing = session.close();
      release.complete();

      // QA-C01.02: the accepted write is drain-tracked through
      // runOperation(), so it commits during shutdown instead of being
      // aborted. A committed write must never report failure, and a
      // disposed container must never surface as a StateError.
      Object? caught;
      var completed = false;
      try {
        await update;
        completed = true;
      } catch (error) {
        caught = error;
      }

      expect(caught, isNull, reason: 'A drained write must commit cleanly.');
      expect(completed, isTrue);

      // The full sign-out path completes only after the accepted work drains.
      await closing;
      await held;

      // After sign-out the closed session rejects new task operations.
      await expectLater(
        repository.insertTask(_createTask('after-close')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Database session is closed.',
          ),
        ),
      );

      // Data integrity: the drained write committed exactly once.
      final reopened = await openSession('task-shutdown-owner');
      final savedTasks = await reopened.container
          .read(taskRepositoryProvider)
          .getTasks();
      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'shutdown-A');
      expect(savedTasks.single.title, 'Renamed before sign-out');
      expect(savedTasks.single.status, TaskStatus.pending);

      // Atomic outbox bookkeeping: the insert and the drained update each
      // committed with their own pending upsert, and no extra mutation was
      // duplicated by the drain.
      final outboxRows = await reopened.databaseService.runOperation(
        (db) => db.query(
          'task_sync_outbox',
          where: 'task_id = ? AND status = ?',
          whereArgs: ['shutdown-A', 'pending'],
        ),
      );
      expect(outboxRows, hasLength(2));
      expect(outboxRows.every((row) => row['operation'] == 'upsert'), isTrue);
      await reopened.close();

      // Replacement-session isolation: another user sees only their own
      // storage, unaffected by the disposed session.
      final other = await openSession('task-shutdown-other');
      final otherTasks = await other.container
          .read(taskRepositoryProvider)
          .getTasks();
      expect(otherTasks, isEmpty);
      await other.close();
    },
  );

  test(
    'a committed task update survives full sign-out and reopens only for its owning session',
    () async {
      final session = await openSession('task-committed-owner');
      final repository = session.container.read(taskRepositoryProvider);

      final task = _createTask('committed-A');
      await repository.insertTask(task);
      await session.container.read(taskNotifierProvider.future);

      // Commit the update fully before sign-out.
      await session.container
          .read(taskNotifierProvider.notifier)
          .updateTask(task.copyWith(title: 'Renamed before closing'));

      await session.close();

      // The committed write survives the complete sign-out path and reopens
      // for its owning session, including the notifier view.
      final reopened = await openSession('task-committed-owner');
      final reopenedTasks = await reopened.container.read(
        taskNotifierProvider.future,
      );
      expect(reopenedTasks, hasLength(1));
      expect(reopenedTasks.single.title, 'Renamed before closing');

      // The committed write kept its sync bookkeeping: the outbox holds a
      // pending upsert for the task.
      final outboxRows = await reopened.databaseService.runOperation(
        (db) => db.query(
          'task_sync_outbox',
          where: 'task_id = ? AND status = ?',
          whereArgs: ['committed-A', 'pending'],
        ),
      );
      expect(outboxRows, isNotEmpty);
      await reopened.close();

      // Replacement-session isolation: the other user never sees the
      // owner's committed task.
      final other = await openSession('task-committed-other');
      final otherTasks = await other.container
          .read(taskRepositoryProvider)
          .getTasks();
      expect(otherTasks, isEmpty);
      await other.close();
    },
  );

  test(
    'a new task operation is rejected once sign-out begins while accepted work drains',
    () async {
      final session = await openSession('task-boundary-owner');
      final repository = session.container.read(taskRepositoryProvider);

      final task = _createTask('boundary-A');
      await repository.insertTask(task);
      await session.container.read(taskNotifierProvider.future);

      // Hold the writer so the sign-out stays open and draining.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = session.databaseService.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // An update accepted before shutdown begins.
      final update = repository.updateTask(
        task.copyWith(title: 'Boundary update'),
      );
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      // Sign-out begins: operation admission closes at this boundary,
      // synchronously, before any async shutdown work.
      final closing = session.close();
      expect(session.isClosed, isTrue);

      // Genuinely new operations cannot be accepted once shutdown begins,
      // even while the database is still open and draining accepted work.
      await expectLater(
        repository.insertTask(_createTask('boundary-late')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Database session is closed.',
          ),
        ),
      );
      await expectLater(
        repository.getTasks(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Database session is closed.',
          ),
        ),
      );

      // The accepted update still drains and commits during the drain.
      release.complete();
      await update;
      await closing;
      await held;

      // The drained update committed exactly once and the late operations
      // left nothing behind.
      final reopened = await openSession('task-boundary-owner');
      final saved = await reopened.container
          .read(taskRepositoryProvider)
          .getTasks();
      expect(saved, hasLength(1));
      expect(saved.single.id, 'boundary-A');
      expect(saved.single.title, 'Boundary update');
      await reopened.close();
    },
  );

  test(
    'gated sync repositories and the status path honor the full sign-out boundary',
    () async {
      final session = await openSession('sync-signout-owner');
      final repository = session.container.read(taskRepositoryProvider);

      final task = _createTask('syncout-A');
      await repository.insertTask(task);
      await session.container.read(taskNotifierProvider.future);

      // The status read path works through the session container before
      // shutdown (QA-C09 Phase 1, OD-4).
      final summary = await session.container.read(
        taskSyncStatusProvider.future,
      );
      expect(summary.pendingCount, 1);

      // Mirror the production wiring: the same lifecycle instance the
      // session closes gates the sync queue repository.
      final lifecycle = session.container.read(userSessionLifecycleProvider);
      final queue = TaskSyncQueueRepository(
        databaseService: session.databaseService,
        isSessionClosing: () => lifecycle.isClosing,
      );

      // Simulate a killed session: the mutation was claimed but never
      // completed, leaving interrupted work to recover.
      await session.databaseService.runOperation(
        (db) => db.update(
          'task_sync_outbox',
          {'status': 'in_flight'},
          where: 'task_id = ?',
          whereArgs: ['syncout-A'],
        ),
      );

      // Hold the database writer so the recovery is accepted but cannot
      // commit until the hold is released.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = session.databaseService.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final recovery = queue.recoverInterruptedOperations();
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      // Sign-out begins: operation admission closes synchronously.
      final closing = session.close();
      expect(session.isClosed, isTrue);

      // Genuinely new sync operations and the status read are rejected at
      // the boundary while the database is still open and draining.
      await expectLater(queue.claimNext(), throwsA(_sessionClosed));
      await expectLater(
        session.container.read(taskSyncStatusProvider.future),
        throwsA(_sessionClosed),
      );

      // The accepted recovery drains and commits during the full sign-out.
      release.complete();
      await recovery;
      await closing;
      await held;

      // The drained recovery committed exactly once: the interrupted
      // mutation is pending again and re-drivable by the next session.
      final reopened = await openSession('sync-signout-owner');
      final outboxRows = await reopened.databaseService.runOperation(
        (db) => db.query(
          'task_sync_outbox',
          where: 'task_id = ?',
          whereArgs: ['syncout-A'],
        ),
      );
      expect(outboxRows, hasLength(1));
      expect(outboxRows.single['status'], 'pending');
      await reopened.close();
    },
  );

  test(
    'conflict operations drain safely through the full sign-out path',
    () async {
      final session = await openSession('conflict-signout-owner');
      final repository = session.container.read(taskRepositoryProvider);

      final task = _createTask('conflictout-A');
      await repository.insertTask(task);
      await session.container.read(taskNotifierProvider.future);

      // Drive the task into conflict through the session lifecycle-gated
      // sync queue (QA-C09 Phase 2 wiring).
      final lifecycle = session.container.read(userSessionLifecycleProvider);
      final queue = TaskSyncQueueRepository(
        databaseService: session.databaseService,
        isSessionClosing: () => lifecycle.isClosing,
      );
      await queue.markConflict(mutation: (await queue.claimNext())!);

      // The session-owned conflict controller reads the conflict.
      final controller = session.container.read(taskConflictControllerProvider);
      expect(await controller.getConflicts(), hasLength(1));

      // Hold the database writer so the conflict read is accepted but
      // cannot complete until the hold is released.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = session.databaseService.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final read = controller.getConflicts();
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      // Sign-out begins: admission closes synchronously.
      var closeCompleted = false;
      final closing = session.close().then((_) => closeCompleted = true);
      expect(session.isClosed, isTrue);
      expect(
        lifecycle.isClosing,
        isTrue,
        reason:
            'The session shares its lifecycle with the conflict repository; '
            'no admission bypass exists.',
      );

      // Genuinely new conflict work is rejected once sign-out begins.
      await expectLater(
        controller.getConflicts(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Conflict session is closed.',
          ),
        ),
      );

      // The accepted read drains at the database level: the full sign-out
      // cannot complete until the held writer releases. The controller's
      // staleness guard then reports the closed session to the caller
      // instead of returning data across the boundary (pre-existing
      // behavior, preserved by Phase 2).
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        closeCompleted,
        isFalse,
        reason: 'Close must wait for the accepted conflict read to drain.',
      );
      release.complete();
      await expectLater(
        read,
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Conflict session is closed.',
          ),
        ),
      );
      await closing;
      await held;
      expect(closeCompleted, isTrue);

      // The conflict survives the sign-out, re-drivable by the next session.
      final reopened = await openSession('conflict-signout-owner');
      final reopenedController = reopened.container.read(
        taskConflictControllerProvider,
      );
      expect(await reopenedController.getConflicts(), hasLength(1));
      await reopened.close();
    },
  );
}
