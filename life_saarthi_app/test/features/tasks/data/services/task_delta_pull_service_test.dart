import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task_cloud_page.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_cloud_apply_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_scheduler.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_delta_pull_service.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _epoch = DateTime.utc(2026, 1, 1);

Task _task(String id, String title) => Task(
  id: id,
  title: title,
  description: null,
  priority: TaskPriority.medium,
  status: TaskStatus.pending,
  createdAt: _epoch,
  dueDate: null,
  completedAt: null,
);

class _Record implements CloudTaskRecord {
  _Record(this.id, this.revision, int seconds, {bool deleted = false})
    : updatedAt = _epoch.add(Duration(seconds: seconds)),
      task = deleted ? null : _task(id, '$id revision $revision');

  @override
  final String id;
  @override
  final int revision;
  @override
  final DateTime updatedAt;
  @override
  final Task? task;
  @override
  bool get isDeleted => task == null;
  @override
  int get schemaVersion => 1;
  @override
  String get mutationId => revision.toRadixString(16).padLeft(32, '0');

  TaskCloudCursor get cursor =>
      TaskCloudCursor(updatedAt: Timestamp.fromDate(updatedAt), id: id);
}

class _Remote {
  final Map<String, _Record> records = {};
  final List<Timestamp?> starts = [];
  int returnedDocuments = 0;
  int directReads = 0;
  int? failAtCall;
  void Function()? onPage;

  void put(_Record record) {
    records[record.id] = record;
  }

  Future<TaskCloudPage> page({
    Timestamp? fromInclusive,
    TaskCloudCursor? after,
    required int pageSize,
  }) async {
    starts.add(fromInclusive);
    if (starts.length == failAtCall) {
      throw StateError('Simulated network failure');
    }
    int compare(TaskCloudCursor a, TaskCloudCursor b) {
      final time = compareTaskTimestamps(a.updatedAt, b.updatedAt);
      return time == 0 ? a.id.compareTo(b.id) : time;
    }

    final selected = records.values.where((record) {
      return (fromInclusive == null ||
              compareTaskTimestamps(record.cursor.updatedAt, fromInclusive) >=
                  0) &&
          (after == null || compare(record.cursor, after) > 0);
    }).toList()..sort((a, b) => compare(a.cursor, b.cursor));
    final rows = selected.take(pageSize).toList();
    returnedDocuments += rows.length;
    onPage?.call();
    return TaskCloudPage(
      records: rows,
      lastCursor: rows.isEmpty ? null : rows.last.cursor,
    );
  }

  Future<CloudTaskRecord?> one(String id) async {
    directReads++;
    return records[id];
  }
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late List<DatabaseService> opened;
  late DatabaseService database;
  late TaskRepository tasks;
  late _Remote remote;
  late DateTime now;
  late Duration elapsed;
  late TaskDeltaPullService service;

  DatabaseService open(String uid) {
    final db = DatabaseService.forUser(uid);
    opened.add(db);
    return db;
  }

  TaskDeltaPullService make(DatabaseService db, {int pageSize = 2}) =>
      TaskDeltaPullService(
        databaseService: db,
        cloudApplyRepository: TaskCloudApplyRepository(databaseService: db),
        fetchPage: remote.page,
        fetchTask: remote.one,
        now: () => now,
        elapsed: () => elapsed,
        pageSize: pageSize,
      );

  Future<List<Map<String, Object?>>> checkpoint(DatabaseService db) async =>
      (await db.database).query('task_sync_pull_state');

  Future<List<Map<String, Object?>>> deferred(DatabaseService db) async =>
      (await db.database).query('task_sync_deferred');

  Future<CloudApplyResult?> pull({bool force = true}) =>
      service.pull(force: force, isActive: () => true);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_delta_test_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    opened = [];
    database = open('delta-a');
    tasks = TaskRepository(databaseService: database);
    remote = _Remote();
    now = _epoch.add(const Duration(days: 100));
    elapsed = Duration.zero;
    service = make(database);
    await database.database;
  });

  tearDown(() async {
    try {
      for (final db in opened.reversed) {
        await db.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'first pull pages equal timestamps without skipping documents',
    () async {
      for (final id in ['c', 'a', 'e', 'b', 'd']) {
        remote.put(_Record(id, 1, 10));
      }
      final result = await pull();
      expect(result!.inserted, 5);
      expect(remote.starts, hasLength(3));
      expect(remote.starts.every((value) => value == null), isTrue);
      expect(remote.returnedDocuments, 5);
      expect(await tasks.getTasks(), hasLength(5));
      expect(
        (await checkpoint(database)).single['checkpoint_seconds'],
        Timestamp.fromDate(_epoch.add(const Duration(seconds: 10))).seconds,
      );
    },
  );

  test(
    'delta reads only changed and overlap records; checkpoint persists after reopen',
    () async {
      for (var i = 0; i < 10; i++) {
        remote.put(_Record('task-$i', 1, 10 * i));
      }
      await pull();
      await database.close();
      database = open('delta-a');
      service = make(database);
      tasks = TaskRepository(databaseService: database);
      remote.put(_Record('task-2', 2, 110));
      remote.returnedDocuments = 0;
      remote.starts.clear();
      final result = await pull();
      expect(result!.updated, 1);
      expect(remote.returnedDocuments, 2); // prior boundary plus changed record
      expect(remote.starts.first, isNotNull);
      expect(
        (await tasks.getTasks())
            .singleWhere((task) => task.id == 'task-2')
            .title,
        'task-2 revision 2',
      );
    },
  );

  test(
    'new record at previous timestamp and lower document ID is replayed',
    () async {
      remote.put(_Record('z', 1, 10));
      await pull();
      remote.put(_Record('a', 1, 10));
      expect((await pull())!.inserted, 1);
      expect(await tasks.getTasks(), hasLength(2));
    },
  );

  test(
    'cloud tombstone is downloaded without creating an outbox mutation',
    () async {
      remote.put(_Record('a', 1, 10));
      await pull();
      remote.put(_Record('a', 2, 20, deleted: true));
      expect((await pull())!.deleted, 1);
      expect(await tasks.getTasks(), isEmpty);
      final db = await database.database;
      expect(await db.query('task_sync_outbox'), isEmpty);
      expect((await db.query('task_sync_metadata')).single['is_deleted'], 1);
    },
  );

  test(
    'failed later page preserves previous checkpoint and safely replays',
    () async {
      remote.put(_Record('old', 1, 10));
      await pull();
      final before = await checkpoint(database);
      remote.put(_Record('a', 1, 20));
      remote.put(_Record('b', 1, 30));
      remote.put(_Record('c', 1, 40));
      remote.failAtCall = remote.starts.length + 2;
      await expectLater(pull(), throwsStateError);
      expect(await checkpoint(database), before);
      remote.failAtCall = null;
      await pull(force: false); // failed pull is never suppressed by cooldown
      expect(await tasks.getTasks(), hasLength(4));
      expect(
        (await checkpoint(database)).single['checkpoint_seconds'],
        Timestamp.fromDate(_epoch.add(const Duration(seconds: 40))).seconds,
      );
    },
  );

  test('deferred records persist while local conflict chain remains', () async {
    remote.put(_Record('a', 1, 10));
    await pull();
    await tasks.updateTask(_task('a', 'Unsynchronized edit'));
    final queue = TaskSyncQueueRepository(databaseService: database);
    await queue.markConflict(mutation: (await queue.claimNext())!);
    remote.put(_Record('a', 2, 20));
    remote.put(_Record('new', 1, 100));
    final result = await pull();
    expect(result!.deferred, 1);
    expect((await deferred(database)).single['task_id'], 'a');
    expect(
      (await tasks.getTasks()).singleWhere((task) => task.id == 'a').title,
      'Unsynchronized edit',
    );
    await pull();
    expect(remote.directReads, 0); // blocked tasks are not read individually
    expect(await deferred(database), hasLength(1));
  });

  test(
    'unblocked deferred ID is read even after timestamp checkpoint advanced',
    () async {
      remote.put(_Record('a', 1, 10));
      await pull();
      await tasks.updateTask(_task('a', 'Local edit'));
      remote.put(_Record('a', 2, 20));
      remote.put(_Record('new', 1, 100));
      await pull();
      await database.close();
      database = open('delta-a');
      service = make(database);
      tasks = TaskRepository(databaseService: database);
      // Simulate a cleared local chain without advancing the per-record revision.
      // Production conflict resolution normally also applies the reviewed record.
      await (await database.database).delete(
        'task_sync_outbox',
        where: 'task_id = ?',
        whereArgs: ['a'],
      );
      await pull();
      expect(remote.directReads, 1);
      expect(await deferred(database), isEmpty);
      expect(
        (await tasks.getTasks()).singleWhere((task) => task.id == 'a').title,
        'a revision 2',
      );
    },
  );

  test(
    'deferred marker failure rolls back page changes and preserves checkpoint',
    () async {
      remote.put(_Record('a', 1, 10));
      await pull();
      final before = await checkpoint(database);
      await tasks.updateTask(_task('a', 'Local edit'));
      remote.put(_Record('new', 1, 20));
      remote.put(_Record('a', 2, 30));
      // Ensure the insert of new and deferred update share one page.
      service = make(database, pageSize: 10);
      await (await database.database).execute(
        "CREATE TRIGGER fail_deferred BEFORE INSERT ON task_sync_deferred BEGIN SELECT RAISE(ABORT, 'test failure'); END",
      );
      await expectLater(pull(), throwsA(isA<DatabaseException>()));
      expect(await checkpoint(database), before);
      expect(await deferred(database), isEmpty);
      expect((await tasks.getTasks()).single.title, 'Local edit');
    },
  );

  test(
    'automatic cooldown skips idle reads but forced pulls bypass it',
    () async {
      remote.put(_Record('a', 1, 10));
      await pull(force: false);
      final calls = remote.starts.length;
      elapsed = const Duration(seconds: 59);
      expect(await pull(force: false), isNull);
      expect(remote.starts.length, calls);
      expect(await pull(), isNotNull);
      expect(remote.starts.length, calls + 1);
      elapsed = const Duration(seconds: 119);
      expect(await pull(force: false), isNotNull);
    },
  );

  test(
    'weekly full reconciliation and backward device clock trigger full query',
    () async {
      remote.put(_Record('a', 1, 100));
      await pull();
      remote.put(_Record('older-unseen', 1, 20));
      await pull();
      expect(await tasks.getTasks(), hasLength(1));
      now = now.add(const Duration(days: 7));
      await pull(force: false);
      expect(remote.starts.last, isNull);
      expect(await tasks.getTasks(), hasLength(2));
      now = now.subtract(const Duration(days: 1));
      await pull(force: false);
      expect(remote.starts.last, isNull);
    },
  );

  test(
    'stopped session does not apply fetched page or save a checkpoint',
    () async {
      remote.put(_Record('a', 1, 10));
      var active = true;
      remote.onPage = () {
        active = false;
      };
      expect(await service.pull(force: true, isActive: () => active), isNull);
      expect(await tasks.getTasks(), isEmpty);
      expect(await checkpoint(database), isEmpty);
    },
  );

  test(
    'v4 to v6 migration preserves tasks, metadata and pending mutation IDs',
    () async {
      await tasks.insertTask(_task('a', 'Existing v4 task'));
      final db = await database.database;
      final oldTasks = await db.query('tasks');
      final oldMetadata = await db.query('task_sync_metadata');
      final oldQueue = await db.query('task_sync_outbox');
      final path = db.path;
      await database.close();
      final fixture = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await fixture.execute('DROP TABLE task_sync_pull_state');
        await fixture.execute('DROP TABLE task_sync_deferred');

        await fixture.execute('DROP TABLE finance_savings_events');
        await fixture.execute('DROP TABLE finance_savings_goals');
        await fixture.execute('DROP TABLE finance_budgets');
        await fixture.execute('DROP TABLE finance_transactions');
        await fixture.execute('DROP TABLE finance_categories');
        await fixture.execute('DROP TABLE finance_accounts');

        await fixture.setVersion(4);
      } finally {
        await fixture.close();
      }
      database = open('delta-a');
      final migrated = await database.database;
      expect(await migrated.getVersion(), 11);
      expect(await migrated.query('tasks'), oldTasks);
      expect(await migrated.query('task_sync_metadata'), oldMetadata);
      expect(await migrated.query('task_sync_outbox'), oldQueue);
      expect(await checkpoint(database), isEmpty);
      expect(await deferred(database), isEmpty);
    },
  );

  test('different UID receives a separate initial checkpoint', () async {
    remote.put(_Record('a', 1, 10));
    await pull();
    final other = open('delta-b');
    expect(await checkpoint(other), isEmpty);
    expect(await deferred(other), isEmpty);
    expect(await TaskRepository(databaseService: other).getTasks(), isEmpty);
    await make(other).pull(force: false, isActive: () => true);
    expect(remote.starts.last, isNull);
    expect(await checkpoint(other), hasLength(1));
  });

  testWidgets(
    'scheduler selects separate manual callback and keeps automatic debounce',
    (tester) async {
      var auto = 0;
      var manual = 0;
      final scheduler = TaskAutoSyncScheduler(
        runSync: () async {
          auto++;
          return const TaskAutoSyncOutcome.idle();
        },
        runManualSync: () async {
          manual++;
          return const TaskAutoSyncOutcome.idle();
        },
      );
      try {
        scheduler.resume();
        await tester.pump(Duration.zero);
        expect(auto, 1);
        await scheduler.syncNow();
        expect(manual, 1);
        scheduler.requestSync();
        await tester.pump(const Duration(milliseconds: 2999));
        expect(auto, 1);
        await tester.pump(const Duration(milliseconds: 1));
        expect(auto, 2);
        await tester.pump(const Duration(minutes: 2));
        expect(auto, 2);
      } finally {
        scheduler.dispose();
      }
    },
  );
}
