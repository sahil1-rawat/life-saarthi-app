import 'dart:async';
import 'dart:io';

// QA-C01 follow-up verification: exercise the COMPLETE authenticated
// sign-out path (UserSession.close) with real SQLite, as required by the
// pre-redesign audit ("It does not exercise Firebase sign-out ... then
// exercise the complete sign-out path"). The Firebase auth boundary is
// stubbed at the platform layer, matching the Finance session lifecycle
// harness; the session, container, repositories and database are real.
//
// Probe-verified host behavior (deterministic over 5 runs): a task write
// accepted but not committed when the session closes is aborted by the
// database close. The caller receives the genuine SqfliteDatabaseException
// (database_closed), never a disposed-state StateError, the row stays
// unchanged, and close completes normally.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
    'an accepted task update during full sign-out reports a genuine database failure instead of a StateError',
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

      // QA-C01 on the complete sign-out path: the caller must receive the
      // genuine database failure, never a disposed-state StateError.
      Object? caught;
      var completed = false;
      try {
        await update;
        completed = true;
      } catch (error) {
        caught = error;
      }

      expect(
        completed,
        isFalse,
        reason:
            'The uncommitted write must not '
            'report success.',
      );
      expect(caught, isNotNull);
      expect(
        caught,
        isNot(isA<StateError>()),
        reason:
            'QA-C01: a disposed container must never surface as a '
            'StateError to the caller.',
      );
      expect(
        caught.toString(),
        contains('database_closed'),
        reason: 'The genuine cause is the database closing during sign-out.',
      );

      // The full sign-out path completes normally while the accepted hold
      // operation drains.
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

      // Data integrity: the aborted write changed nothing.
      final reopened = await openSession('task-shutdown-owner');
      final savedTasks = await reopened.container
          .read(taskRepositoryProvider)
          .getTasks();
      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'shutdown-A');
      expect(savedTasks.single.title, 'Original title');
      expect(savedTasks.single.status, TaskStatus.pending);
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
}
