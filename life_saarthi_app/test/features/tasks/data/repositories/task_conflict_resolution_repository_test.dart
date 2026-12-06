import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task_conflict_comparison.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_conflict_resolution_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_conflict_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_outbox_repository.dart';

final _date = DateTime.utc(2026, 1, 1);
const _taskId = 'test-task';
const _outbox = TaskSyncOutboxRepository();

// No Firebase calls. Represents a server record already fetched by the caller.

class _Cloud implements CloudTaskRecord {
  _Cloud({this.task, this.revision = 2});

  @override
  final Task? task;

  @override
  final int revision;

  @override
  final String mutationId = '22222222222222222222222222222222';

  @override
  String get id => _taskId;

  @override
  DateTime get updatedAt => _date.add(Duration(days: revision));

  @override
  int get schemaVersion => 1;

  @override
  bool get isDeleted => task == null;
}

Task _task(String title) => Task(
  id: _taskId,
  title: title,
  description: null,
  priority: TaskPriority.high,
  status: TaskStatus.pending,
  createdAt: _date,
  dueDate: null,
  completedAt: null,
);
Map<String, Object?> _row(String title) => {
  'id': _taskId,
  'title': title,
  'description': null,
  'priority': 'high',
  'status': 'pending',
  'created_at': _date.toIso8601String(),
  'due_date': null,
  'completed_at': null,
};

void main() {
  sqfliteFfiInit();
  late Database db;
  late TaskSyncConflictRepository conflicts;
  late TaskConflictResolutionRepository resolver;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    // Isolated schema fixture for the relevant version-4 columns and constraints.
    await db.execute('''CREATE TABLE tasks (
      id TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL, description TEXT,
      priority TEXT NOT NULL, status TEXT NOT NULL, created_at TEXT NOT NULL,
      due_date TEXT, completed_at TEXT)''');
    await db.execute(
      '''CREATE TABLE task_sync_metadata (
      task_id TEXT PRIMARY KEY NOT NULL, cloud_revision INTEGER NOT NULL DEFAULT 0 CHECK(cloud_revision >= 0),
      cloud_updated_at TEXT, cloud_mutation_id TEXT, is_deleted INTEGER NOT NULL DEFAULT 0 CHECK(is_deleted IN (0,1)))''',
    );
    await db.execute(
      '''CREATE TABLE task_sync_outbox (
      sequence_id INTEGER PRIMARY KEY AUTOINCREMENT, mutation_id TEXT NOT NULL UNIQUE,
      task_id TEXT NOT NULL, operation TEXT NOT NULL CHECK(operation IN ('upsert','delete')),
      payload TEXT, base_revision INTEGER CHECK(base_revision >= 0),
      status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','in_flight','conflict')),
      created_at TEXT NOT NULL, retry_count INTEGER NOT NULL DEFAULT 0 CHECK(retry_count >= 0), last_error TEXT,
      CHECK((operation = 'upsert' AND payload IS NOT NULL) OR (operation = 'delete' AND payload IS NULL)))''',
    );
    conflicts = TaskSyncConflictRepository.withDatabase(() async => db);
    resolver = TaskConflictResolutionRepository(conflictRepository: conflicts);
  });
  tearDown(() async {
    await db.close();
  });

  Future<TaskConflictComparison> seed({
    bool localDeleted = false,
    bool cloudDeleted = false,
  }) async {
    await db.transaction((txn) async {
      await txn.insert('task_sync_metadata', {
        'task_id': _taskId,
        'cloud_revision': 1,
        'cloud_mutation_id': '11111111111111111111111111111111',
        'is_deleted': 0,
      });
      if (localDeleted) {
        await _outbox.enqueueDelete(txn: txn, taskId: _taskId);
      } else {
        await txn.insert('tasks', _row('Local'));
        await _outbox.enqueueUpsert(txn: txn, taskData: _row('Local'));
      }
      await txn.update('task_sync_outbox', {
        'status': 'conflict',
        'last_error': 'cloud_revision_conflict',
      });
    });
    final conflict = (await conflicts.getConflicts()).single;
    final snapshot = await conflicts.getLocalSnapshot(
      taskId: _taskId,
      expectedMutationId: conflict.mutationId,
    );
    return TaskConflictComparison(
      localSnapshot: snapshot,
      cloudRecord: _Cloud(task: cloudDeleted ? null : _task('Cloud')),
      fetchedAt: _date,
    );
  }

  Future<TaskConflictResolutionResult> resolve(
    TaskConflictComparison comparison,
    TaskConflictResolution option,
  ) => resolver.resolve(
    reviewed: comparison,
    resolution: option,
    freshCloud: comparison.cloudRecord,
    ensureActive: () {},
  );
  Future<List<Map<String, Object?>>> queue() =>
      db.query('task_sync_outbox', orderBy: 'sequence_id');
  Future<List<Map<String, Object?>>> tasks() => db.query('tasks');
  Future<Map<String, Object?>> metadata() async => (await db.query(
    'task_sync_metadata',
    where: 'task_id = ?',
    whereArgs: [_taskId],
  )).single;

  test(
    'keep local rebases one fresh mutation and retains latest local fields',
    () async {
      final first = await seed();
      await db.transaction((txn) async {
        await txn.update(
          'tasks',
          {'title': 'Latest local'},
          where: 'id = ?',
          whereArgs: [_taskId],
        );
        await _outbox.enqueueUpsert(txn: txn, taskData: _row('Latest local'));
      });
      final snapshot = await conflicts.getLocalSnapshot(
        taskId: _taskId,
        expectedMutationId: first.localSnapshot.conflict.mutationId,
      );
      final latest = TaskConflictComparison(
        localSnapshot: snapshot,
        cloudRecord: first.cloudRecord,
        fetchedAt: _date,
      );
      await resolve(latest, TaskConflictResolution.keepLocal);
      expect((await tasks()).single['title'], 'Latest local');
      final pending = (await queue()).single;
      expect(pending['base_revision'], 2);
      expect(pending['status'], 'pending');
      expect(
        pending['mutation_id'],
        isNot(first.localSnapshot.conflict.mutationId),
      );
      expect((await metadata())['cloud_revision'], 2);
    },
  );
  test(
    'use cloud replaces local and removes only the conflict chain',
    () async {
      final comparison = await seed();
      await db.transaction((txn) async {
        final other = {..._row('Other'), 'id': 'other-task'};
        await txn.insert('tasks', other);
        await _outbox.enqueueUpsert(txn: txn, taskData: other);
      });
      await resolve(comparison, TaskConflictResolution.useCloud);
      expect(
        (await tasks()).where((row) => row['id'] == _taskId).single['title'],
        'Cloud',
      );
      expect((await queue()).single['task_id'], 'other-task');
      expect(await conflicts.getConflictCount(), 0);
    },
  );
  test(
    'keep both preserves cloud and creates a new base-zero mutation',
    () async {
      final comparison = await seed();
      final result = await resolve(comparison, TaskConflictResolution.keepBoth);
      expect(result.newTaskId, isNotNull);
      expect(result.newTaskId, isNot(_taskId));
      expect((await tasks()).length, 2);
      expect(
        (await tasks())
            .where((row) => row['id'] == result.newTaskId)
            .single['title'],
        'Local',
      );
      expect(
        (await tasks()).where((row) => row['id'] == _taskId).single['title'],
        'Cloud',
      );
      expect((await queue()).single['base_revision'], 0);
      expect((await queue()).single['task_id'], result.newTaskId);
    },
  );
  test('save local as new never resurrects tombstoned identity', () async {
    final comparison = await seed(cloudDeleted: true);
    final result = await resolve(
      comparison,
      TaskConflictResolution.saveLocalAsNew,
    );
    expect((await tasks()).single['id'], result.newTaskId);
    expect((await metadata())['is_deleted'], 1);
    expect((await queue()).single['base_revision'], 0);
  });
  test('confirm deletion queues delete at reviewed revision', () async {
    final comparison = await seed(localDeleted: true);
    await resolve(comparison, TaskConflictResolution.confirmDeletion);
    expect(await tasks(), isEmpty);
    expect((await queue()).single['operation'], 'delete');
    expect((await queue()).single['base_revision'], 2);
  });
  test('use cloud restores a locally deleted task', () async {
    await resolve(
      await seed(localDeleted: true),
      TaskConflictResolution.useCloud,
    );
    expect((await tasks()).single['title'], 'Cloud');
    expect(await queue(), isEmpty);
  });
  test('accept cloud tombstone when both versions deleted', () async {
    await resolve(
      await seed(localDeleted: true, cloudDeleted: true),
      TaskConflictResolution.useCloud,
    );
    expect(await tasks(), isEmpty);
    expect(await queue(), isEmpty);
    expect((await metadata())['is_deleted'], 1);
  });
  test(
    'stale local snapshot rejects resolution without losing mutations',
    () async {
      final comparison = await seed();
      await db.transaction((txn) async {
        await txn.update('tasks', {'title': 'New edit'});
        await _outbox.enqueueUpsert(txn: txn, taskData: _row('New edit'));
      });
      await expectLater(
        resolve(comparison, TaskConflictResolution.useCloud),
        throwsStateError,
      );
      expect((await tasks()).single['title'], 'New edit');
      expect((await queue()).length, 2);
      expect(await conflicts.getConflictCount(), 1);
    },
  );
  test('changed cloud revision rejects stale decision', () async {
    final comparison = await seed();
    await expectLater(
      resolver.resolve(
        reviewed: comparison,
        resolution: TaskConflictResolution.keepLocal,
        freshCloud: _Cloud(task: _task('New remote'), revision: 3),
        ensureActive: () {},
      ),
      throwsStateError,
    );
    expect((await tasks()).single['title'], 'Local');
    expect(await conflicts.getConflictCount(), 1);
  });
  test(
    'outbox insertion failure rolls back local and metadata changes',
    () async {
      final comparison = await seed();
      await db.execute(
        "CREATE TRIGGER fail_enqueue BEFORE INSERT ON task_sync_outbox BEGIN SELECT RAISE(ABORT, 'forced failure'); END",
      );
      await expectLater(
        resolve(comparison, TaskConflictResolution.keepLocal),
        throwsA(isA<DatabaseException>()),
      );
      expect((await tasks()).single['title'], 'Local');
      expect((await metadata())['cloud_revision'], 1);
      expect((await queue()).single['status'], 'conflict');
    },
  );
  test(
    'missing cloud and forbidden resurrection leave conflict untouched',
    () async {
      final comparison = await seed(cloudDeleted: true);
      final missing = TaskConflictComparison(
        localSnapshot: comparison.localSnapshot,
        cloudRecord: null,
        fetchedAt: _date,
      );
      expect(missing.canResolve, isFalse);
      await expectLater(
        resolve(missing, TaskConflictResolution.useCloud),
        throwsStateError,
      );
      await expectLater(
        resolve(comparison, TaskConflictResolution.keepLocal),
        throwsStateError,
      );
      expect((await tasks()).single['title'], 'Local');
      expect(await conflicts.getConflictCount(), 1);
    },
  );
  test('session closes inside resolution transaction and rolls back', () async {
    final comparison = await seed();
    int checks = 0;
    await expectLater(
      resolver.resolve(
        reviewed: comparison,
        resolution: TaskConflictResolution.keepLocal,
        freshCloud: comparison.cloudRecord,
        ensureActive: () {
          if (++checks >= 5) throw StateError('Session closed');
        },
      ),
      throwsStateError,
    );
    expect((await metadata())['cloud_revision'], 1);
    expect((await queue()).single['status'], 'conflict');
  });
}
