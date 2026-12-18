import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_cloud_apply_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _date = DateTime.utc(2026, 1, 1);

Task _task(String id, String title) => Task(
  id: id,
  title: title,
  description: null,
  priority: TaskPriority.medium,
  status: TaskStatus.pending,
  createdAt: _date,
  dueDate: null,
  completedAt: null,
);

// Server record fixture: no Firebase calls or credentials.
class _Cloud implements CloudTaskRecord {
  _Cloud(this.id, this.revision, this.task);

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
  DateTime get updatedAt => _date.add(Duration(seconds: revision));
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late List<DatabaseService> services;
  late DatabaseService service;
  late TaskRepository tasks;
  late TaskSyncQueueRepository queue;

  DatabaseService openService(String uid) {
    final value = DatabaseService.forUser(uid);
    services.add(value);
    return value;
  }

  Future<List<Map<String, Object?>>> outbox(DatabaseService source) async {
    return (await source.database).query(
      'task_sync_outbox',
      orderBy: 'sequence_id',
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_sync_test_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    services = [];
    service = openService('reliability_a');
    tasks = TaskRepository(databaseService: service);
    queue = TaskSyncQueueRepository(databaseService: service);
    await service.database;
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
    '01: production CRUD persists ordered mutations and post-commit events',
    () async {
      var notifications = 0;
      final repository = TaskRepository(
        databaseService: service,
        onLocalMutation: () {
          notifications++;
        },
      );
      await repository.insertTask(_task('a', 'Original'));
      await repository.updateTask(_task('a', 'Edited'));
      await repository.deleteTask('a');
      await repository.deleteTask('a'); // No-op.
      final rows = await outbox(service);
      expect(await repository.getTasks(), isEmpty);
      expect(notifications, 3);
      expect(rows.map((row) => row['operation']), [
        'upsert',
        'upsert',
        'delete',
      ]);
      expect(rows.map((row) => row['base_revision']), [0, null, null]);
      expect(rows.map((row) => row['mutation_id']).toSet(), hasLength(3));
      expect(jsonDecode(rows[1]['payload'] as String)['title'], 'Edited');
      expect(rows[2]['payload'], isNull);
      final summary = await queue.getQueueSummary();
      expect(summary.pendingCount, 3);
      expect(summary.eligibleCount, 1);
    },
  );

  test(
    '02: failed outbox insertion rolls back task and suppresses notification',
    () async {
      var notifications = 0;
      final repository = TaskRepository(
        databaseService: service,
        onLocalMutation: () {
          notifications++;
        },
      );
      final db = await service.database;
      await db.execute(
        "CREATE TRIGGER fail_enqueue BEFORE INSERT ON task_sync_outbox BEGIN SELECT RAISE(ABORT, 'forced failure'); END",
      );
      await expectLater(
        repository.insertTask(_task('a', 'Rollback')),
        throwsA(isA<DatabaseException>()),
      );
      expect(await repository.getTasks(), isEmpty);
      expect(await outbox(service), isEmpty);
      expect(await db.query('task_sync_metadata'), isEmpty);
      expect(notifications, 0);
    },
  );

  test(
    '03: interrupted claim survives restart and retries same mutation',
    () async {
      await tasks.insertTask(_task('a', 'Pending'));
      final first = (await queue.claimNext())!;
      expect((await queue.getQueueSummary()).inFlightCount, 1);
      expect(await queue.claimNext(), isNull);
      await service.close();
      final reopened = openService('reliability_a');
      final recovered = TaskSyncQueueRepository(databaseService: reopened);
      await recovered.recoverInterruptedOperations();
      final second = (await recovered.claimNext())!;
      expect(second.mutationId, first.mutationId);
      expect(second.sequenceId, first.sequenceId);
      await recovered.markFailed(mutation: second, errorCode: 'unavailable');
      final row = (await outbox(reopened)).single;
      expect(row['status'], 'pending');
      expect(row['retry_count'], 1);
      expect(row['last_error'], 'unavailable');
      expect((await recovered.claimNext())!.mutationId, first.mutationId);
    },
  );

  test('04: conflict blocks only its own dependent mutations', () async {
    await tasks.insertTask(_task('a', 'First'));
    await tasks.updateTask(_task('a', 'Dependent'));
    await tasks.insertTask(_task('b', 'Independent'));
    final first = (await queue.claimNext())!;
    expect(first.taskId, 'a');
    await queue.markConflict(mutation: first);
    final summary = await queue.getQueueSummary();
    expect(summary.conflictCount, 1);
    expect(summary.pendingCount, 2);
    expect(summary.blockedCount, 1);
    expect(summary.eligibleCount, 1);
    final independent = (await queue.claimNext())!;
    expect(independent.taskId, 'b');
    await queue.markConflict(mutation: independent);
    expect(await queue.claimNext(), isNull);
    expect((await queue.getQueueSummary()).hasEligibleOperations, isFalse);
    expect((await outbox(service)), hasLength(3));
  });

  test(
    '05: eligibility remains correct beyond 50 processed conflicting heads',
    () async {
      for (var i = 0; i < 55; i++) {
        await tasks.insertTask(_task('task-$i', 'Task $i'));
      }
      expect((await queue.getQueueSummary()).eligibleCount, 55);
      for (var i = 0; i < 50; i++) {
        final claimed = (await queue.claimNext())!;
        expect(claimed.taskId, 'task-$i');
        await queue.markConflict(mutation: claimed);
      }
      final summary = await queue.getQueueSummary();
      expect(summary.conflictCount, 50);
      expect(summary.eligibleCount, 5);
      expect(summary.hasEligibleOperations, isTrue);
      for (var i = 50; i < 55; i++) {
        final claimed = (await queue.claimNext())!;
        expect(claimed.taskId, 'task-$i');
        await queue.markConflict(mutation: claimed);
      }
      expect(await queue.claimNext(), isNull);
      expect((await queue.getQueueSummary()).hasEligibleOperations, isFalse);
    },
  );

  test(
    '06: cloud application handles duplicate, stale and tombstone records',
    () async {
      final apply = TaskCloudApplyRepository(databaseService: service);
      final first = _Cloud('a', 1, _task('a', 'Server first'));
      final second = _Cloud('a', 2, _task('a', 'Server latest'));
      expect((await apply.applyRecords([first])).hasChanges, isTrue);
      expect((await apply.applyRecords([first])).hasChanges, isFalse);
      expect((await apply.applyRecords([second])).hasChanges, isTrue);
      expect((await apply.applyRecords([first])).hasChanges, isFalse);
      expect((await tasks.getTasks()).single.title, 'Server latest');
      expect(
        (await apply.applyRecords([_Cloud('a', 3, null)])).hasChanges,
        isTrue,
      );
      expect((await apply.applyRecords([second])).hasChanges, isFalse);
      expect(await tasks.getTasks(), isEmpty);
      expect(await outbox(service), isEmpty);
      final metadata = (await (await service.database).query(
        'task_sync_metadata',
      )).single;
      expect(metadata['cloud_revision'], 3);
      expect(metadata['is_deleted'], 1);
    },
  );

  test(
    '07: downloads never overwrite a pending or conflicted local task',
    () async {
      final apply = TaskCloudApplyRepository(databaseService: service);
      await apply.applyRecords([_Cloud('a', 1, _task('a', 'Cloud original'))]);
      await tasks.updateTask(_task('a', 'My local edit'));
      final incoming = _Cloud('a', 2, _task('a', 'Cloud edit'));
      expect((await apply.applyRecords([incoming])).hasChanges, isFalse);
      expect((await tasks.getTasks()).single.title, 'My local edit');
      final mutation = (await queue.claimNext())!;
      await queue.markConflict(mutation: mutation);
      expect(
        (await apply.applyRecords([_Cloud('a', 3, null)])).hasChanges,
        isFalse,
      );
      expect((await tasks.getTasks()).single.title, 'My local edit');
      expect(
        (await outbox(service)).single['mutation_id'],
        mutation.mutationId,
      );
    },
  );

  test(
    '08: separate user files preserve independent data after close and reopen',
    () async {
      await tasks.insertTask(_task('a', 'Account A'));
      final other = openService('reliability_b');
      final otherTasks = TaskRepository(databaseService: other);
      expect((await service.database).path, isNot((await other.database).path));
      expect(await otherTasks.getTasks(), isEmpty);
      await otherTasks.insertTask(_task('b', 'Account B'));
      expect((await outbox(other)).single['task_id'], 'b');
      await service.close();
      await other.close();
      final reopenedA = openService('reliability_a');
      final reopenedB = openService('reliability_b');
      expect(
        (await TaskRepository(
          databaseService: reopenedA,
        ).getTasks()).single.title,
        'Account A',
      );
      expect(
        (await TaskRepository(
          databaseService: reopenedB,
        ).getTasks()).single.title,
        'Account B',
      );
      expect((await outbox(reopenedA)).single['task_id'], 'a');
      expect((await outbox(reopenedB)).single['task_id'], 'b');
    },
  );

  test(
    '09: version-2-shaped database upgrades to v6 with existing task queued',
    () async {
      await tasks.insertTask(_task('a', 'Existing v2 task'));
      final path = (await service.database).path;
      await service.close();
      // Construct a historical-shaped fixture from a disposable test database.
      final fixture = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await fixture.execute('DROP TABLE task_sync_outbox');
        await fixture.execute('DROP TABLE task_sync_metadata');
        await fixture.execute('DROP TABLE task_sync_pull_state');
        await fixture.execute('DROP TABLE task_sync_deferred');
        await fixture.execute('DROP TABLE finance_savings_events');
        await fixture.execute('DROP TABLE finance_savings_goals');
        await fixture.execute('DROP TABLE finance_budgets');
        await fixture.execute('DROP TABLE finance_transactions');
        await fixture.execute('DROP TABLE finance_categories');
        await fixture.execute('DROP TABLE finance_accounts');
        await fixture.setVersion(2);
      } finally {
        await fixture.close();
      }
      final migrated = openService('reliability_a');
      expect(await (await migrated.database).getVersion(), 11);
      expect(
        (await TaskRepository(
          databaseService: migrated,
        ).getTasks()).single.title,
        'Existing v2 task',
      );
      final row = (await outbox(migrated)).single;
      expect(row['base_revision'], 0);
      expect(jsonDecode(row['payload'] as String)['title'], 'Existing v2 task');
    },
  );

  test(
    '10: v3 initial outbox migration retains latest task and removes obsolete chain',
    () async {
      await tasks.insertTask(_task('a', 'Initial'));
      await tasks.updateTask(_task('a', 'Latest'));
      await tasks.insertTask(_task('b', 'Will delete'));
      await tasks.deleteTask('b');
      final path = (await service.database).path;
      await service.close();
      final fixture = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await fixture.execute('DROP TABLE task_sync_pull_state');
        await fixture.execute('DROP TABLE task_sync_deferred');

        // Remove Finance tables to simulate a genuine v3 schema.
        await fixture.execute('DROP TABLE finance_savings_events');
        await fixture.execute('DROP TABLE finance_savings_goals');
        await fixture.execute('DROP TABLE finance_budgets');
        await fixture.execute('DROP TABLE finance_transactions');
        await fixture.execute('DROP TABLE finance_categories');
        await fixture.execute('DROP TABLE finance_accounts');

        await fixture.setVersion(3);
      } finally {
        await fixture.close();
      }
      final migrated = openService('reliability_a');
      expect(await (await migrated.database).getVersion(), 11);
      expect(
        (await TaskRepository(
          databaseService: migrated,
        ).getTasks()).single.title,
        'Latest',
      );
      final row = (await outbox(migrated)).single;
      expect(row['task_id'], 'a');
      expect(row['base_revision'], 0);
      expect(jsonDecode(row['payload'] as String)['title'], 'Latest');
      expect(
        (await (await migrated.database).query(
          'task_sync_metadata',
        )).single['task_id'],
        'a',
      );
    },
  );
}
