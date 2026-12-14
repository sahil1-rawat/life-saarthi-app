import 'dart:async';
import 'dart:io';

// QA-C01.02 repository lifecycle coverage: the TaskRepository operation
// admission gate, drain timing, genuine failure propagation, atomic
// task/outbox consistency and post-commit notification safety. Plain Dart
// tests against real SQLite (FFI); no widget harness needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _sessionClosed = isA<StateError>().having(
  (error) => error.message,
  'message',
  'Database session is closed.',
);

Task _createTask(String id, {String title = 'Original title'}) {
  return Task(
    id: id,
    title: title,
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: DateTime.utc(2026, 12, 14),
  );
}

Future<int> pendingOutboxCount(DatabaseService service, {String? taskId}) =>
    service.runOperation((db) async {
      final rows = await db.query(
        'task_sync_outbox',
        where: taskId == null ? 'status = ?' : 'task_id = ? AND status = ?',
        whereArgs: taskId == null ? const ['pending'] : [taskId, 'pending'],
      );

      return rows.length;
    });

Future<String?> taskTitle(DatabaseService service, String id) async {
  final rows = await service.runOperation(
    (db) => db.query('tasks', where: 'id = ?', whereArgs: [id]),
  );

  return rows.isEmpty ? null : rows.single['title'] as String?;
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'life_saarthi_task_repo_lifecycle_',
    );
    addTearDown(() => directory.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(directory.path);
  });

  test(
    'the lifecycle gate rejects every operation once shutdown begins',
    () async {
      final service = DatabaseService.forUser('gate-user');
      addTearDown(service.close);

      // The database is never opened: rejection happens at admission.
      final repository = TaskRepository(
        databaseService: service,
        isSessionClosing: () => true,
      );

      await expectLater(repository.getTasks(), throwsA(_sessionClosed));
      await expectLater(
        repository.insertTask(_createTask('gate-A')),
        throwsA(_sessionClosed),
      );
      await expectLater(
        repository.updateTask(_createTask('gate-A')),
        throwsA(_sessionClosed),
      );
      await expectLater(
        repository.deleteTask('gate-A'),
        throwsA(_sessionClosed),
      );
    },
  );

  test('the lifecycle gate closes exactly at the shutdown boundary', () async {
    final service = DatabaseService.forUser('gate-boundary-user');
    addTearDown(service.close);

    var closing = false;
    final repository = TaskRepository(
      databaseService: service,
      isSessionClosing: () => closing,
    );

    // Before shutdown the repository works normally.
    await repository.insertTask(_createTask('boundary-A'));
    expect(await taskTitle(service, 'boundary-A'), 'Original title');

    // Shutdown begins: even reads are rejected and no new row can appear.
    closing = true;
    await expectLater(repository.getTasks(), throwsA(_sessionClosed));
    await expectLater(
      repository.insertTask(_createTask('boundary-late')),
      throwsA(_sessionClosed),
    );
    expect(await taskTitle(service, 'boundary-late'), isNull);
  });

  test('accepted updates drain and commit while the database closes', () async {
    final service = DatabaseService.forUser('drain-user');
    addTearDown(service.close);
    final repository = TaskRepository(databaseService: service);
    await repository.insertTask(_createTask('drain-A'));

    // Hold the writer so the update is accepted but cannot commit yet.
    final entered = Completer<void>();
    final release = Completer<void>();
    final held = service.runOperation(
      (db) => db.transaction((_) async {
        entered.complete();
        await release.future;
      }),
    );
    await entered.future;

    final update = repository.updateTask(
      _createTask('drain-A', title: 'Drained title'),
    );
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
    await update;
    await closing;
    await held;

    // The drained write committed exactly once.
    final reopened = DatabaseService.forUser('drain-user');
    addTearDown(reopened.close);
    expect(await taskTitle(reopened, 'drain-A'), 'Drained title');
    expect(await pendingOutboxCount(reopened, taskId: 'drain-A'), 2);
  });

  test(
    'a genuine update failure during shutdown propagates unchanged',
    () async {
      final service = DatabaseService.forUser('fail-during-shutdown-user');
      addTearDown(service.close);
      final repository = TaskRepository(databaseService: service);
      await repository.insertTask(_createTask('fail-A'));

      final entered = Completer<void>();
      final release = Completer<void>();
      final held = service.runOperation(
        (db) => db.transaction((_) async {
          entered.complete();
          await release.future;
        }),
      );
      await entered.future;

      // A genuinely failing update, accepted before shutdown.
      final failing = repository.updateTask(_createTask('missing-task'));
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
          'Task does not exist.',
        ),
        reason: 'The genuine failure must survive shutdown unchanged.',
      );

      await closing;
      await held;

      final reopened = DatabaseService.forUser('fail-during-shutdown-user');
      addTearDown(reopened.close);
      expect(await taskTitle(reopened, 'fail-A'), 'Original title');
      expect(await pendingOutboxCount(reopened, taskId: 'fail-A'), 1);
    },
  );

  test('concurrent accepted operations complete without deadlock', () async {
    final service = DatabaseService.forUser('concurrency-user');
    addTearDown(service.close);
    final repository = TaskRepository(databaseService: service);
    await repository.insertTask(_createTask('conc-A', title: 'Before'));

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
      repository.updateTask(_createTask('conc-A', title: 'After')),
      repository.insertTask(_createTask('conc-B')),
      repository.deleteTask('conc-missing'),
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

    final reopened = DatabaseService.forUser('concurrency-user');
    addTearDown(reopened.close);
    expect(await taskTitle(reopened, 'conc-A'), 'After');
    expect(await taskTitle(reopened, 'conc-B'), 'Original title');
    // conc-A: two upserts; conc-B: one upsert; no delete row.
    expect(await pendingOutboxCount(reopened), 3);
  });

  test('a failed update leaves no partial task or outbox mutations', () async {
    final service = DatabaseService.forUser('rollback-user');
    addTearDown(service.close);
    final repository = TaskRepository(databaseService: service);
    await repository.insertTask(_createTask('rb-A'));
    final outboxBefore = await pendingOutboxCount(service, taskId: 'rb-A');

    await expectLater(
      repository.updateTask(_createTask('rb-missing')),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Task does not exist.',
        ),
      ),
    );

    expect(await pendingOutboxCount(service, taskId: 'rb-A'), outboxBefore);
    expect(await taskTitle(service, 'rb-A'), 'Original title');
  });

  test(
    'a duplicate insert aborts atomically without duplicate outbox entries',
    () async {
      final service = DatabaseService.forUser('dup-user');
      addTearDown(service.close);
      final repository = TaskRepository(databaseService: service);
      await repository.insertTask(_createTask('dup-A'));
      final outboxBefore = await pendingOutboxCount(service, taskId: 'dup-A');

      Object? caught;
      try {
        await repository.insertTask(_createTask('dup-A'));
      } catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
      expect(
        caught,
        isNot(isA<StateError>()),
        reason: 'A genuine constraint failure, not a session error.',
      );

      // The aborted transaction left no duplicate task or outbox rows.
      final rows = await service.runOperation(
        (db) => db.query('tasks', where: 'id = ?', whereArgs: ['dup-A']),
      );
      expect(rows, hasLength(1));
      expect(await pendingOutboxCount(service, taskId: 'dup-A'), outboxBefore);
    },
  );

  test(
    'successful mutations keep task and outbox rows consistent without duplicates',
    () async {
      final service = DatabaseService.forUser('consistency-user');
      addTearDown(service.close);
      final repository = TaskRepository(databaseService: service);

      await repository.insertTask(_createTask('cons-A'));
      expect(await pendingOutboxCount(service, taskId: 'cons-A'), 1);

      await repository.updateTask(_createTask('cons-A', title: 'Updated'));
      expect(await taskTitle(service, 'cons-A'), 'Updated');
      expect(await pendingOutboxCount(service, taskId: 'cons-A'), 2);

      await repository.insertTask(_createTask('cons-B'));
      expect(await pendingOutboxCount(service), 3);

      await repository.deleteTask('cons-A');
      final rows = await service.runOperation((db) => db.query('tasks'));
      expect(rows, hasLength(1));
      expect(rows.single['id'], 'cons-B');
      // cons-A: two upserts + one delete; cons-B: one upsert.
      expect(await pendingOutboxCount(service, taskId: 'cons-A'), 3);
      expect(await pendingOutboxCount(service, taskId: 'cons-B'), 1);

      // Replacement-session isolation at the storage level.
      final other = DatabaseService.forUser('consistency-other');
      addTearDown(other.close);
      final otherRows = await other.runOperation((db) => db.query('tasks'));
      expect(otherRows, isEmpty);
    },
  );

  test(
    'post-commit notification fires once per committed mutation and never for no-ops',
    () async {
      final service = DatabaseService.forUser('notify-user');
      addTearDown(service.close);
      var notifications = 0;
      final repository = TaskRepository(
        databaseService: service,
        onLocalMutation: () => notifications++,
      );

      await repository.insertTask(_createTask('notify-A'));
      expect(notifications, 1);
      await repository.updateTask(_createTask('notify-A', title: 'Notified'));
      expect(notifications, 2);
      await repository.deleteTask('notify-A');
      expect(notifications, 3);

      // A no-op delete changes nothing and must not notify.
      await repository.deleteTask('notify-missing');
      expect(notifications, 3, reason: 'A no-op delete must not notify.');
    },
  );

  test('a retired change notifier cannot fail a committed write', () async {
    final service = DatabaseService.forUser('retired-user');
    addTearDown(service.close);

    // Simulates a retired session: the container disposed its change
    // notifier while the repository still holds the callback.
    final retired = TaskLocalChanges()..dispose();
    final repository = TaskRepository(
      databaseService: service,
      onLocalMutation: retired.notify,
    );

    // A committed write must still complete cleanly: the retired callback
    // cannot throw and never reports a committed write as failed.
    await repository.insertTask(_createTask('retired-A'));
    await repository.updateTask(
      _createTask('retired-A', title: 'After retirement'),
    );
    expect(await taskTitle(service, 'retired-A'), 'After retirement');
  });
}
