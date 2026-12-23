import 'dart:async';
import 'dart:io';

// QA-C09 Phase 2 lifecycle coverage: TaskSyncConflictRepository and
// TaskConflictResolutionRepository operation admission, drain timing, the
// approved abort-on-close resolution semantics (OD-2), atomic rollback on
// intentional cancellation, genuine failure propagation, concurrency, retry
// after reopening, cross-user isolation and behavior preservation. Mirrors
// the QA-C01.02 contract (task_repository_lifecycle_test.dart) and the
// Phase 1 suite (task_sync_session_safety_test.dart). Plain Dart tests
// against real SQLite (FFI); no widget harness needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task_conflict_comparison.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_conflict_resolution_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_conflict_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _sessionClosed = isA<StateError>().having(
  (error) => error.message,
  'message',
  'Database session is closed.',
);

final _conflictClosed = isA<StateError>().having(
  (error) => error.message,
  'message',
  'Conflict session is closed.',
);

final _epoch = DateTime.utc(2026, 12, 23);

Task _task(String id, {String title = 'Local'}) {
  return Task(
    id: id,
    title: title,
    description: null,
    priority: TaskPriority.high,
    status: TaskStatus.pending,
    createdAt: _epoch,
    dueDate: null,
    completedAt: null,
  );
}

// Server record fixture: no Firebase calls or credentials.
class _Cloud implements CloudTaskRecord {
  _Cloud({required String taskId})
    : _taskId = taskId,
      task = _task(taskId, title: 'Cloud');

  final String _taskId;

  @override
  final Task? task;
  @override
  final int revision = 2;
  @override
  final String mutationId = '22222222222222222222222222222222';
  @override
  String get id => _taskId;
  @override
  DateTime get updatedAt => _epoch.add(Duration(days: revision));
  @override
  int get schemaVersion => 1;
  @override
  bool get isDeleted => task == null;
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late List<DatabaseService> services;

  DatabaseService openService(String uid) {
    final value = DatabaseService.forUser(uid);
    services.add(value);
    return value;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_conflict_safety_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    services = [];
  });

  tearDown(() async {
    try {
      for (final value in services.reversed) {
        await value.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  // Seeds a conflict through the production flow: a local task mutation is
  // claimed and marked conflicted, exactly as the sync engine leaves it.
  Future<TaskConflictComparison> seedConflict(
    DatabaseService service, {
    String taskId = 'conflict-a',
  }) async {
    await TaskRepository(databaseService: service).insertTask(_task(taskId));
    await service.runOperation(
      (db) => db.update(
        'task_sync_outbox',
        {'status': 'conflict', 'last_error': 'cloud_revision_conflict'},
        where: 'task_id = ?',
        whereArgs: [taskId],
      ),
    );

    final conflicts = TaskSyncConflictRepository(databaseService: service);
    final conflict = (await conflicts.getConflicts()).singleWhere(
      (candidate) => candidate.taskId == taskId,
    );
    final snapshot = await conflicts.getLocalSnapshot(
      taskId: taskId,
      expectedMutationId: conflict.mutationId,
    );
    return TaskConflictComparison(
      localSnapshot: snapshot,
      cloudRecord: _Cloud(taskId: taskId),
      fetchedAt: _epoch,
    );
  }

  Future<TaskConflictResolutionResult> resolve(
    TaskConflictResolutionRepository resolver,
    TaskConflictComparison comparison,
    TaskConflictResolution option, {
    void Function()? ensureActive,
  }) => resolver.resolve(
    reviewed: comparison,
    resolution: option,
    freshCloud: comparison.cloudRecord,
    ensureActive: ensureActive ?? () {},
  );

  test(
    'the lifecycle gate rejects conflict reads and resolution once shutdown begins',
    () async {
      final service = openService('phase2-gate');
      final comparison = await seedConflict(service);

      final lifecycle = UserSessionLifecycle()..beginClose();
      final conflicts = TaskSyncConflictRepository(
        databaseService: service,
        isSessionClosing: () => lifecycle.isClosing,
      );
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      await expectLater(conflicts.getConflicts(), throwsA(_sessionClosed));
      await expectLater(conflicts.getConflictCount(), throwsA(_sessionClosed));
      await expectLater(
        conflicts.getLocalSnapshot(
          taskId: comparison.taskId,
          expectedMutationId: comparison.localSnapshot.conflict.mutationId,
        ),
        throwsA(_sessionClosed),
      );
      await expectLater(
        resolve(resolver, comparison, TaskConflictResolution.useCloud),
        throwsA(_sessionClosed),
      );

      // Rejection happens at admission: nothing was resolved.
      final ungated = TaskSyncConflictRepository(databaseService: service);
      expect(await ungated.getConflictCount(), 1);
    },
  );

  test(
    'an accepted resolution interrupted by session shutdown aborts and rolls back atomically',
    () async {
      final service = openService('phase2-abort');
      final comparison = await seedConflict(service);

      final lifecycle = UserSessionLifecycle();
      final conflicts = TaskSyncConflictRepository(
        databaseService: service,
        isSessionClosing: () => lifecycle.isClosing,
      );
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      // Hold the writer so the resolution is accepted but cannot commit yet.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // The resolution mirrors the controller: ensureActive aborts once the
      // session lifecycle reports closing (OD-2 abort-on-close semantics).
      final resolving = resolve(
        resolver,
        comparison,
        TaskConflictResolution.useCloud,
        ensureActive: () {
          if (lifecycle.isClosing) {
            throw StateError('Conflict session is closed.');
          }
        },
      );
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      // Shutdown begins while the resolution is in flight.
      lifecycle.beginClose();
      var closeCompleted = false;
      final closing = service.close().then((_) => closeCompleted = true);
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      release.complete();

      Object? caught;
      try {
        await resolving;
      } catch (error) {
        caught = error;
      }
      expect(
        caught,
        _conflictClosed,
        reason:
            'The interrupted resolution aborts with the conflict-closed '
            'error instead of committing.',
      );
      await closing;
      await held;
      expect(closeCompleted, isTrue);

      // Atomic rollback (OD-2): the aborted resolution left no partial
      // changes; the conflict is intact for a user retry.
      final reopened = openService('phase2-abort');
      final ungated = TaskSyncConflictRepository(databaseService: reopened);
      expect(await ungated.getConflictCount(), 1);
      final rows = await reopened.runOperation(
        (db) =>
            db.query('tasks', where: 'id = ?', whereArgs: [comparison.taskId]),
      );
      expect(rows.single['title'], 'Local');
      final metadata = await reopened.runOperation(
        (db) => db.query(
          'task_sync_metadata',
          where: 'task_id = ?',
          whereArgs: [comparison.taskId],
        ),
      );
      expect(metadata.single['cloud_revision'], 0);
    },
  );

  test('accepted conflict reads drain while the database closes', () async {
    final service = openService('phase2-read-drain');
    await seedConflict(service);

    final conflicts = TaskSyncConflictRepository(databaseService: service);

    final entered = Completer<void>();
    final release = Completer<void>();
    final held = service.runOperation(
      (db) => db.transaction((_) async {
        entered.complete();
        await release.future;
      }),
    );
    await entered.future;

    final read = conflicts.getConflicts();
    for (var turn = 0; turn < 5; turn++) {
      await Future<void>.delayed(Duration.zero);
    }

    var closeCompleted = false;
    final closing = service.close().then((_) => closeCompleted = true);
    for (var turn = 0; turn < 5; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(
      closeCompleted,
      isFalse,
      reason: 'Close must drain accepted operations first.',
    );

    release.complete();
    expect(await read, hasLength(1));
    await closing;
    await held;
    expect(closeCompleted, isTrue);
  });

  test(
    'a genuine database failure inside resolution propagates unchanged during shutdown',
    () async {
      final service = openService('phase2-fail');
      final comparison = await seedConflict(service);

      // A genuine failure inside the resolution transaction.
      await service.runOperation(
        (db) => db.execute(
          "CREATE TRIGGER fail_enqueue BEFORE INSERT ON task_sync_outbox "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END",
        ),
      );

      final conflicts = TaskSyncConflictRepository(databaseService: service);
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // Accepted before shutdown: the transaction reaches the genuine
      // failure while the database is closing.
      final resolving = resolve(
        resolver,
        comparison,
        TaskConflictResolution.keepLocal,
      );
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      var closeCompleted = false;
      final closing = service.close().then((_) => closeCompleted = true);
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      release.complete();

      Object? caught;
      try {
        await resolving;
      } catch (error) {
        caught = error;
      }
      expect(
        caught,
        isA<sqflite.DatabaseException>(),
        reason: 'The genuine failure must survive shutdown unchanged.',
      );
      await closing;
      await held;
      expect(closeCompleted, isTrue);

      // Rollback: no partial changes from the failed resolution.
      final reopened = openService('phase2-fail');
      final rows = await reopened.runOperation(
        (db) =>
            db.query('tasks', where: 'id = ?', whereArgs: [comparison.taskId]),
      );
      expect(rows.single['title'], 'Local');
      final metadata = await reopened.runOperation(
        (db) => db.query(
          'task_sync_metadata',
          where: 'task_id = ?',
          whereArgs: [comparison.taskId],
        ),
      );
      expect(metadata.single['cloud_revision'], 0);
      final ungated = TaskSyncConflictRepository(databaseService: reopened);
      expect(await ungated.getConflictCount(), 1);
    },
  );

  test(
    'concurrent conflict operations complete without deadlock during shutdown',
    () async {
      final service = openService('phase2-conc');
      final comparisonA = await seedConflict(service, taskId: 'conc-a');
      final comparisonB = await seedConflict(service, taskId: 'conc-b');

      final conflicts = TaskSyncConflictRepository(databaseService: service);
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // Resolutions past every abort check commit through the drain while
      // reads queue behind them.
      final operations = <Future<void>>[
        resolve(
          resolver,
          comparisonA,
          TaskConflictResolution.useCloud,
        ).then((_) {}),
        resolve(
          resolver,
          comparisonB,
          TaskConflictResolution.keepLocal,
        ).then((_) {}),
        conflicts.getConflicts().then((_) {}),
        conflicts.getConflictCount().then((_) {}),
      ];
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      final closing = service.close();
      release.complete();

      // Every accepted operation finishes: no deadlock, no lost writes.
      await Future.wait(operations).timeout(const Duration(seconds: 10));
      await closing;
      await held;

      final reopened = openService('phase2-conc');
      final rows = await reopened.runOperation(
        (db) => db.query('tasks', orderBy: 'id'),
      );
      final titles = {
        for (final row in rows) row['id'] as String: row['title'] as String,
      };
      // Both resolutions committed exactly once through the drain.
      expect(titles['conc-a'], 'Cloud');
      expect(titles['conc-b'], 'Local');
      final ungated = TaskSyncConflictRepository(databaseService: reopened);
      expect(await ungated.getConflictCount(), 0);
    },
  );

  test(
    'retry after reopening the session resolves an aborted conflict',
    () async {
      final service = openService('phase2-retry');
      final comparison = await seedConflict(service);

      final lifecycle = UserSessionLifecycle();
      final conflicts = TaskSyncConflictRepository(
        databaseService: service,
        isSessionClosing: () => lifecycle.isClosing,
      );
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final resolving = resolve(
        resolver,
        comparison,
        TaskConflictResolution.useCloud,
        ensureActive: () {
          if (lifecycle.isClosing) {
            throw StateError('Conflict session is closed.');
          }
        },
      );
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      lifecycle.beginClose();
      final closing = service.close();
      release.complete();
      await expectLater(resolving, throwsA(_conflictClosed));
      await closing;
      await held;

      // Reopen: a fresh session resolves the same conflict successfully —
      // the abort left the conflict intact and user-retryable.
      final reopened = openService('phase2-retry');
      final ungated = TaskSyncConflictRepository(databaseService: reopened);
      final conflict = (await ungated.getConflicts()).single;
      expect(conflict.taskId, comparison.taskId);
      final snapshot = await ungated.getLocalSnapshot(
        taskId: comparison.taskId,
        expectedMutationId: conflict.mutationId,
      );
      final fresh = TaskConflictComparison(
        localSnapshot: snapshot,
        cloudRecord: comparison.cloudRecord,
        fetchedAt: _epoch,
      );
      final retryResolver = TaskConflictResolutionRepository(
        conflictRepository: ungated,
      );
      final result = await resolve(
        retryResolver,
        fresh,
        TaskConflictResolution.useCloud,
      );
      expect(result.taskId, comparison.taskId);
      expect(result.queuedOperations, 0);

      final rows = await reopened.runOperation(
        (db) =>
            db.query('tasks', where: 'id = ?', whereArgs: [comparison.taskId]),
      );
      expect(rows.single['title'], 'Cloud');
      expect(await ungated.getConflictCount(), 0);
    },
  );

  test(
    'conflict data stays isolated between users across session switches',
    () async {
      final serviceA = openService('phase2-switch-a');
      final comparison = await seedConflict(serviceA);

      // Sign out user A.
      final lifecycleA = UserSessionLifecycle();
      final conflictsA = TaskSyncConflictRepository(
        databaseService: serviceA,
        isSessionClosing: () => lifecycleA.isClosing,
      );
      lifecycleA.beginClose();
      final resolverA = TaskConflictResolutionRepository(
        conflictRepository: conflictsA,
      );
      await expectLater(
        resolve(resolverA, comparison, TaskConflictResolution.useCloud),
        throwsA(_sessionClosed),
      );
      await serviceA.close();

      // User B never sees A's conflict and cannot resolve it.
      final serviceB = openService('phase2-switch-b');
      final conflictsB = TaskSyncConflictRepository(databaseService: serviceB);
      expect(await conflictsB.getConflicts(), isEmpty);
      expect(await conflictsB.getConflictCount(), 0);
      await expectLater(
        conflictsB.getLocalSnapshot(
          taskId: comparison.taskId,
          expectedMutationId: comparison.localSnapshot.conflict.mutationId,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Task conflict no longer exists.',
          ),
        ),
      );

      // A's data survived the sign-out untouched and unresolved.
      final reopenedA = openService('phase2-switch-a');
      final ungatedA = TaskSyncConflictRepository(databaseService: reopenedA);
      expect(await ungatedA.getConflictCount(), 1);
      final rows = await reopenedA.runOperation(
        (db) =>
            db.query('tasks', where: 'id = ?', whereArgs: [comparison.taskId]),
      );
      expect(rows.single['title'], 'Local');
    },
  );

  test(
    'existing conflict resolution behavior is preserved through the tracked path',
    () async {
      final service = openService('phase2-behave');
      final comparison = await seedConflict(service);

      final conflicts = TaskSyncConflictRepository(databaseService: service);
      final resolver = TaskConflictResolutionRepository(
        conflictRepository: conflicts,
      );

      // keepLocal: local fields retained, one fresh mutation at the cloud
      // revision, metadata advanced.
      final keep = await resolve(
        resolver,
        comparison,
        TaskConflictResolution.keepLocal,
      );
      expect(keep.queuedOperations, 1);
      final rows = await service.runOperation(
        (db) =>
            db.query('tasks', where: 'id = ?', whereArgs: [comparison.taskId]),
      );
      expect(rows.single['title'], 'Local');
      final queue = await service.runOperation(
        (db) => db.query(
          'task_sync_outbox',
          where: 'task_id = ?',
          whereArgs: [comparison.taskId],
        ),
      );
      expect(queue.single['status'], 'pending');
      expect(queue.single['base_revision'], 2);
      final metadata = await service.runOperation(
        (db) => db.query(
          'task_sync_metadata',
          where: 'task_id = ?',
          whereArgs: [comparison.taskId],
        ),
      );
      expect(metadata.single['cloud_revision'], 2);
      expect(await conflicts.getConflictCount(), 0);

      // useCloud on a second conflict replaces the local task and clears
      // only its own chain.
      final comparisonB = await seedConflict(service, taskId: 'conflict-b');
      final cloud = await resolve(
        resolver,
        comparisonB,
        TaskConflictResolution.useCloud,
      );
      expect(cloud.queuedOperations, 0);
      final rowsB = await service.runOperation(
        (db) => db.query('tasks', where: 'id = ?', whereArgs: ['conflict-b']),
      );
      expect(rowsB.single['title'], 'Cloud');
      expect(await conflicts.getConflictCount(), 0);
    },
  );
}
