import 'dart:async';
import 'dart:io';

// QA-C09 Phase 1 lifecycle coverage: TaskSyncQueueRepository and
// TaskCloudApplyRepository operation admission, drain timing, genuine
// failure propagation, transaction atomicity, interrupted-sync recovery,
// cross-user isolation and queue-summary behavior. Mirrors the QA-C01.02
// TaskRepository contract (task_repository_lifecycle_test.dart). Plain Dart
// tests against real SQLite (FFI); no widget harness needed.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/remote_task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_cloud_apply_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_status_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _sessionClosed = isA<StateError>().having(
  (error) => error.message,
  'message',
  'Database session is closed.',
);

final _epoch = DateTime.utc(2026, 12, 23);

// A mutation that was never claimed: every queue write guard rejects it with
// a genuine StateError, never a session error.
const _phantomMutation = TaskSyncMutation(
  sequenceId: 999,
  mutationId: 'phantom',
  taskId: 'phantom-task',
  operation: TaskSyncOperation.upsert,
  baseRevision: 0,
  task: null,
);

const _appliedRevisionOne = RemoteMutationResult(
  status: RemoteMutationStatus.applied,
  cloudRevision: 1,
);

Task _task(String id, {String title = 'Original title'}) {
  return Task(
    id: id,
    title: title,
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: _epoch,
  );
}

// Server record fixture: no Firebase calls or credentials.
class _Cloud implements CloudTaskRecord {
  _Cloud(this.id, this.revision, {bool deleted = false})
    : updatedAt = _epoch.add(Duration(seconds: revision)),
      task = deleted ? null : _task(id, title: '$id revision $revision');

  @override
  final String id;
  @override
  final int revision;
  @override
  final Task? task;
  @override
  bool get isDeleted => task == null;
  @override
  int get schemaVersion => 1;
  @override
  String get mutationId => revision.toRadixString(16).padLeft(32, '0');
  @override
  final DateTime updatedAt;
}

// A record whose payload identifier disagrees with the document identifier:
// a genuine failure raised mid-transaction.
class _MismatchedCloud implements CloudTaskRecord {
  _MismatchedCloud()
    : updatedAt = _epoch.add(const Duration(seconds: 1)),
      task = _task('mismatched-inner-id');

  @override
  final String id = 'mismatched-record-id';
  @override
  final int revision = 1;
  @override
  final Task? task;
  @override
  bool get isDeleted => task == null;
  @override
  int get schemaVersion => 1;
  @override
  String get mutationId => 'mismatched'.padLeft(32, '0');
  @override
  final DateTime updatedAt;
}

Future<List<Map<String, Object?>>> outboxRows(
  DatabaseService service, {
  String? taskId,
}) => service.runOperation((db) {
  return db.query(
    'task_sync_outbox',
    where: taskId == null ? null : 'task_id = ?',
    whereArgs: taskId == null ? null : [taskId],
    orderBy: 'sequence_id',
  );
});

Future<List<Map<String, Object?>>> metadataRows(
  DatabaseService service, {
  String? taskId,
}) => service.runOperation((db) {
  return db.query(
    'task_sync_metadata',
    where: taskId == null ? null : 'task_id = ?',
    whereArgs: taskId == null ? null : [taskId],
  );
});

Future<List<Map<String, Object?>>> taskRows(
  DatabaseService service, {
  String? taskId,
}) => service.runOperation((db) {
  return db.query(
    'tasks',
    where: taskId == null ? null : 'id = ?',
    whereArgs: taskId == null ? null : [taskId],
  );
});

// Simulates a session that was killed while a mutation was claimed.
Future<void> markOutOfFlight(DatabaseService service, String taskId) =>
    service.runOperation(
      (db) => db.update(
        'task_sync_outbox',
        {'status': 'in_flight'},
        where: 'task_id = ?',
        whereArgs: [taskId],
      ),
    );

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
      'life_saarthi_sync_safety_',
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

  test(
    'the lifecycle gate rejects every queue and cloud-apply operation once shutdown begins',
    () async {
      final service = openService('phase1-gate');
      final lifecycle = UserSessionLifecycle()..beginClose();
      final queue = TaskSyncQueueRepository(
        databaseService: service,
        isSessionClosing: () => lifecycle.isClosing,
      );
      final apply = TaskCloudApplyRepository(
        databaseService: service,
        isSessionClosing: () => lifecycle.isClosing,
      );

      await expectLater(
        queue.recoverInterruptedOperations(),
        throwsA(_sessionClosed),
      );
      await expectLater(queue.claimNext(), throwsA(_sessionClosed));
      await expectLater(
        queue.markFailed(mutation: _phantomMutation, errorCode: 'network'),
        throwsA(_sessionClosed),
      );
      await expectLater(
        queue.markConflict(mutation: _phantomMutation),
        throwsA(_sessionClosed),
      );
      await expectLater(
        queue.acknowledge(
          mutation: _phantomMutation,
          result: _appliedRevisionOne,
        ),
        throwsA(_sessionClosed),
      );
      await expectLater(queue.getQueueSummary(), throwsA(_sessionClosed));
      await expectLater(queue.getPendingCount(), throwsA(_sessionClosed));
      await expectLater(queue.getConflictCount(), throwsA(_sessionClosed));
      await expectLater(
        apply.applyRecords([_Cloud('gate-cloud', 1)]),
        throwsA(_sessionClosed),
      );

      // Rejection happens at admission: the database was never opened.
      expect(
        File('${directory.path}/life_saarthi_phase1-gate.db').existsSync(),
        isFalse,
      );
    },
  );

  test('the lifecycle gate closes exactly at the shutdown boundary', () async {
    final service = openService('phase1-boundary');
    final lifecycle = UserSessionLifecycle();
    final tasks = TaskRepository(databaseService: service);
    final queue = TaskSyncQueueRepository(
      databaseService: service,
      isSessionClosing: () => lifecycle.isClosing,
    );
    final apply = TaskCloudApplyRepository(
      databaseService: service,
      isSessionClosing: () => lifecycle.isClosing,
    );

    // Before shutdown both repositories work normally.
    await tasks.insertTask(_task('boundary-A'));
    expect(await queue.getPendingCount(), 1);
    final applied = await apply.applyRecords([_Cloud('boundary-cloud', 1)]);
    expect(applied.inserted, 1);
    expect((await queue.getQueueSummary()).pendingCount, 1);

    // Shutdown begins: even reads and empty batches are rejected.
    lifecycle.beginClose();
    await expectLater(
      queue.recoverInterruptedOperations(),
      throwsA(_sessionClosed),
    );
    await expectLater(queue.claimNext(), throwsA(_sessionClosed));
    await expectLater(queue.getQueueSummary(), throwsA(_sessionClosed));
    await expectLater(queue.getPendingCount(), throwsA(_sessionClosed));
    await expectLater(queue.getConflictCount(), throwsA(_sessionClosed));
    await expectLater(
      apply.applyRecords([_Cloud('boundary-late', 1)]),
      throwsA(_sessionClosed),
    );

    // No new row can appear after the boundary.
    final rows = await taskRows(service);
    expect(rows, hasLength(2));
    expect(
      rows.map((row) => row['id']),
      containsAll(['boundary-A', 'boundary-cloud']),
    );
    final metadata = await metadataRows(service);
    expect(metadata, hasLength(2));
  });

  test(
    'accepted queue recovery drains and commits while the database closes',
    () async {
      final service = openService('phase1-drain');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);
      await tasks.insertTask(_task('drain-A'));
      await markOutOfFlight(service, 'drain-A');

      // Hold the writer so the recovery is accepted but cannot commit yet.
      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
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

      // Close must not finish while accepted work is still pending.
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
      await recovery;
      await closing;
      await held;

      // The drained write committed exactly once.
      final reopened = openService('phase1-drain');
      final rows = await outboxRows(reopened, taskId: 'drain-A');
      expect(rows, hasLength(1));
      expect(rows.single['status'], 'pending');
    },
  );

  test(
    'accepted cloud-apply operations drain and commit while the database closes',
    () async {
      final service = openService('phase1-apply-drain');
      final apply = TaskCloudApplyRepository(databaseService: service);

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      final applying = apply.applyRecords([_Cloud('drain-cloud', 1)]);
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
      final result = await applying;
      expect(result.inserted, 1);
      await closing;
      await held;

      // The drained batch committed exactly once.
      final reopened = openService('phase1-apply-drain');
      expect(await taskRows(reopened, taskId: 'drain-cloud'), hasLength(1));
      final metadata = await metadataRows(reopened, taskId: 'drain-cloud');
      expect(metadata.single['cloud_revision'], 1);
    },
  );

  test(
    'a genuine queue failure during shutdown propagates unchanged',
    () async {
      final service = openService('phase1-fail');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);
      await tasks.insertTask(_task('fail-A'));

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // Acknowledging a mutation that was never claimed: a genuine failure,
      // accepted before shutdown begins.
      final failing = queue.acknowledge(
        mutation: _phantomMutation,
        result: _appliedRevisionOne,
      );
      for (var turn = 0; turn < 5; turn++) {
        await Future<void>.delayed(Duration.zero);
      }

      final closing = service.close();
      release.complete();

      Object? caught;
      try {
        await failing;
      } catch (error) {
        caught = error;
      }
      expect(
        caught,
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Mutation is no longer claimed.',
        ),
        reason: 'The genuine failure must survive shutdown unchanged.',
      );

      await closing;
      await held;

      final reopened = openService('phase1-fail');
      final rows = await outboxRows(reopened, taskId: 'fail-A');
      expect(rows, hasLength(1));
      expect(rows.single['status'], 'pending');
    },
  );

  test(
    'a failed multi-record apply rolls back every record atomically',
    () async {
      final service = openService('phase1-rollback');
      final tasks = TaskRepository(databaseService: service);
      final apply = TaskCloudApplyRepository(databaseService: service);
      await tasks.insertTask(_task('rb-A'));
      final outboxBefore = await outboxRows(service, taskId: 'rb-A');

      // The first record applies cleanly inside the transaction; the second
      // raises a genuine failure mid-transaction.
      await expectLater(
        apply.applyRecords([_Cloud('rb-ok', 1), _MismatchedCloud()]),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Cloud task identifier mismatch.',
          ),
        ),
      );

      // Nothing from the aborted transaction survived.
      expect(await taskRows(service, taskId: 'rb-ok'), isEmpty);
      expect(await metadataRows(service, taskId: 'rb-ok'), isEmpty);
      expect(await outboxRows(service, taskId: 'rb-A'), outboxBefore);
      expect((await tasks.getTasks()).single.id, 'rb-A');
    },
  );

  test(
    'concurrent accepted operations complete without deadlock during shutdown',
    () async {
      final service = openService('phase1-conc');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);
      final apply = TaskCloudApplyRepository(databaseService: service);
      await tasks.insertTask(_task('conc-A'));
      await markOutOfFlight(service, 'conc-A');

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // Several operations accepted behind the hold, in different shapes.
      final operations = <Future<void>>[
        queue.recoverInterruptedOperations(),
        apply.applyRecords([_Cloud('conc-cloud', 1)]).then((_) {}),
        queue.getQueueSummary().then((_) {}),
        queue.getPendingCount().then((_) {}),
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

      final reopened = openService('phase1-conc');
      final rows = await outboxRows(reopened, taskId: 'conc-A');
      expect(rows.single['status'], 'pending');
      expect(await taskRows(reopened, taskId: 'conc-cloud'), hasLength(1));
      expect(await metadataRows(reopened, taskId: 'conc-cloud'), hasLength(1));
    },
  );

  test(
    'interrupted synchronization is recovered and re-driven idempotently',
    () async {
      final service = openService('phase1-rec');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);
      await tasks.insertTask(_task('rec-A'));

      final original = (await outboxRows(service)).single;
      expect(original['status'], 'pending');
      expect(original['base_revision'], 0);

      // Simulate a killed session: the mutation was claimed but never finished.
      await markOutOfFlight(service, 'rec-A');
      expect((await queue.getQueueSummary()).inFlightCount, 1);

      // Recovery resets the interrupted work.
      await queue.recoverInterruptedOperations();
      final recovered = await queue.getQueueSummary();
      expect(recovered.pendingCount, 1);
      expect(recovered.inFlightCount, 0);

      // The recovered mutation is re-claimable with its identity intact.
      final mutation = await queue.claimNext();
      expect(mutation, isNotNull);
      expect(mutation!.taskId, 'rec-A');
      expect(mutation.baseRevision, 0);
      expect((await outboxRows(service)).single['status'], 'in_flight');

      // markFailed returns it to pending with retry bookkeeping and preserves
      // the mutationId: retries are idempotent by mutation identity.
      await queue.markFailed(mutation: mutation, errorCode: 'network');
      final afterFail = (await outboxRows(service)).single;
      expect(afterFail['status'], 'pending');
      expect(afterFail['retry_count'], 1);
      expect(afterFail['last_error'], 'network');
      expect(afterFail['mutation_id'], original['mutation_id']);

      // The same mutation can be claimed again (re-driven safely).
      final redrive = (await queue.claimNext())!;
      expect(redrive.sequenceId, mutation.sequenceId);

      // A conflict blocks the chain and survives recovery (recovery only
      // resets interrupted in-flight work).
      await queue.markConflict(mutation: redrive);
      final conflicted = await queue.getQueueSummary();
      expect(conflicted.conflictCount, 1);
      expect(conflicted.pendingCount, 0);
      expect(await queue.getConflictCount(), 1);
      expect(await queue.getPendingCount(), 0);

      await queue.recoverInterruptedOperations();
      final afterRecovery = await queue.getQueueSummary();
      expect(afterRecovery.conflictCount, 1);
      expect(afterRecovery.pendingCount, 0);
    },
  );

  test(
    'acknowledge commits metadata, re-bases dependent mutations and updates the summary',
    () async {
      final service = openService('phase1-ack');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);
      await tasks.insertTask(_task('ack-A'));
      await tasks.updateTask(_task('ack-A', title: 'Second edit'));

      final first = (await queue.claimNext())!;
      expect(first.baseRevision, 0);

      await queue.acknowledge(mutation: first, result: _appliedRevisionOne);

      // The acknowledged mutation is gone; the dependent mutation was
      // re-based onto the acknowledged cloud revision.
      final rows = await outboxRows(service, taskId: 'ack-A');
      expect(rows, hasLength(1));
      expect(rows.single['base_revision'], 1);
      final metadata = (await metadataRows(service, taskId: 'ack-A')).single;
      expect(metadata['cloud_revision'], 1);

      final summary = await queue.getQueueSummary();
      expect(summary.pendingCount, 1);
      expect(summary.eligibleCount, 1);

      // The re-based mutation claims and can conflict.
      final second = (await queue.claimNext())!;
      expect(second.baseRevision, 1);
      await queue.markConflict(mutation: second);
      final conflicted = await queue.getQueueSummary();
      expect(conflicted.conflictCount, 1);
      expect(conflicted.pendingCount, 0);
    },
  );

  test(
    'queue summary and counts track every state through the gated reads',
    () async {
      final service = openService('phase1-sum');
      final tasks = TaskRepository(databaseService: service);
      final queue = TaskSyncQueueRepository(databaseService: service);

      await tasks.insertTask(_task('sum-A'));
      await tasks.updateTask(_task('sum-A', title: 'Second edit'));
      await tasks.insertTask(_task('sum-B'));

      var summary = await queue.getQueueSummary();
      expect(summary.pendingCount, 3);
      expect(summary.inFlightCount, 0);
      expect(summary.conflictCount, 0);
      expect(summary.blockedCount, 0);
      expect(summary.eligibleCount, 2);
      expect(await queue.getPendingCount(), 3);
      expect(await queue.getConflictCount(), 0);

      // Claim the first eligible mutation.
      final claimed = (await queue.claimNext())!;
      expect(claimed.taskId, 'sum-A');
      summary = await queue.getQueueSummary();
      expect(summary.pendingCount, 2);
      expect(summary.inFlightCount, 1);
      expect(summary.eligibleCount, 1);
      expect(await queue.getPendingCount(), 3);

      // Conflict blocks the dependent operation of the same task.
      await queue.markConflict(mutation: claimed);
      summary = await queue.getQueueSummary();
      expect(summary.conflictCount, 1);
      expect(summary.pendingCount, 2);
      expect(summary.blockedCount, 1);
      expect(summary.eligibleCount, 1);
      expect(summary.hasConflicts, isTrue);
      expect(await queue.getPendingCount(), 2);
      expect(await queue.getConflictCount(), 1);
    },
  );

  test(
    'account switching keeps users isolated and the closed session rejects',
    () async {
      // Session A.
      final serviceA = openService('phase1-switch-a');
      final lifecycleA = UserSessionLifecycle();
      final tasksA = TaskRepository(databaseService: serviceA);
      final queueA = TaskSyncQueueRepository(
        databaseService: serviceA,
        isSessionClosing: () => lifecycleA.isClosing,
      );
      final applyA = TaskCloudApplyRepository(
        databaseService: serviceA,
        isSessionClosing: () => lifecycleA.isClosing,
      );

      await tasksA.insertTask(_task('iso-A'));
      final applied = await applyA.applyRecords([_Cloud('iso-cloud', 1)]);
      expect(applied.inserted, 1);

      // Session B sees only its own storage.
      final serviceB = openService('phase1-switch-b');
      final tasksB = TaskRepository(databaseService: serviceB);
      final queueB = TaskSyncQueueRepository(databaseService: serviceB);
      expect(await tasksB.getTasks(), isEmpty);
      expect((await queueB.getQueueSummary()).isEmpty, isTrue);

      // Sign out A: the boundary rejects new A operations.
      lifecycleA.beginClose();
      await expectLater(queueA.getQueueSummary(), throwsA(_sessionClosed));
      await expectLater(
        applyA.applyRecords([_Cloud('iso-late', 1)]),
        throwsA(_sessionClosed),
      );
      await serviceA.close();

      // A's committed data is intact and its pending mutation survives the
      // sign-out, re-drivable by the next session.
      final reopenedA = openService('phase1-switch-a');
      final tasksReopenedA = TaskRepository(databaseService: reopenedA);
      expect(
        (await tasksReopenedA.getTasks()).map((task) => task.id),
        containsAll(['iso-A', 'iso-cloud']),
      );
      final queueReopenedA = TaskSyncQueueRepository(
        databaseService: reopenedA,
      );
      expect((await queueReopenedA.getQueueSummary()).pendingCount, 1);
      expect(await queueReopenedA.getPendingCount(), 1);

      // B was never touched by A's writes or its shutdown.
      expect(await tasksB.getTasks(), isEmpty);
      expect(await outboxRows(serviceB), isEmpty);
    },
  );

  test(
    'applyRecords behavior is preserved through the gated transaction',
    () async {
      final service = openService('phase1-behave');
      final tasks = TaskRepository(databaseService: service);
      final apply = TaskCloudApplyRepository(databaseService: service);

      final inserted = await apply.applyRecords([_Cloud('behave-1', 1)]);
      expect(inserted.inserted, 1);
      expect(inserted.hasChanges, isTrue);

      final unchanged = await apply.applyRecords([_Cloud('behave-1', 1)]);
      expect(unchanged.unchanged, 1);
      expect(unchanged.hasChanges, isFalse);

      // A local unsynchronized edit defers the newer cloud record.
      await tasks.updateTask(_task('behave-1', title: 'Local edit'));
      final deferred = await apply.applyRecords([
        _Cloud('behave-1', 2),
      ], trackDeferred: true);
      expect(deferred.deferred, 1);
      final deferredRows = await service.runOperation(
        (db) => db.query('task_sync_deferred'),
      );
      expect(deferredRows.single['task_id'], 'behave-1');

      // The tombstone defers too while the local chain remains unresolved.
      final tombstone = await apply.applyRecords([
        _Cloud('behave-1', 3, deleted: true),
      ], trackDeferred: true);
      expect(tombstone.deferred, 1);
      expect((await tasks.getTasks()).single.title, 'Local edit');
      final metadata = (await metadataRows(service, taskId: 'behave-1')).single;
      expect(metadata['cloud_revision'], 1);
    },
  );

  test(
    'the status provider read path is gated by the session lifecycle',
    () async {
      final service = openService('phase1-status');
      final lifecycle = UserSessionLifecycle();
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(service),
          userSessionLifecycleProvider.overrideWithValue(lifecycle),
        ],
      );
      addTearDown(container.dispose);

      await TaskRepository(
        databaseService: service,
      ).insertTask(_task('status-A'));

      // Before shutdown the status read works through the provider.
      final summary = await container.read(taskSyncStatusProvider.future);
      expect(summary.pendingCount, 1);
      expect(summary.hasPendingChanges, isTrue);

      // Once shutdown begins, the same read path is rejected at admission.
      lifecycle.beginClose();
      await expectLater(
        container.read(taskSyncStatusProvider.future),
        throwsA(_sessionClosed),
      );
    },
  );
}
