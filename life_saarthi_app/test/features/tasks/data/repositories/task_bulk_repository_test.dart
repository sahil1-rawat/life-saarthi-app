import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_bulk_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:life_saarthi_app/features/tasks/utils/bulk_task_input.dart';

final _time = DateTime.utc(2026, 1, 1);
Task _task(String id) => Task(
  id: id,
  title: 'Task $id',
  description: 'Details $id',
  priority: TaskPriority.medium,
  status: TaskStatus.pending,
  createdAt: _time,
);

void main() {
  group('Bulk input', () {
    test('parses CRLF, blanks, whitespace and duplicate titles', () {
      expect(BulkTaskInput.parse('  A \r\n\n B\r A\n '), ['A', 'B', 'A']);
    });
    test('validates count and title length', () {
      expect(BulkTaskInput.validate([]), isNotNull);
      expect(BulkTaskInput.validate(List.filled(101, 'x')), isNotNull);
      expect(BulkTaskInput.validate([List.filled(201, 'x').join()]), isNotNull);
      expect(BulkTaskInput.validate(['bad\x00name']), isNotNull);
      expect(BulkTaskInput.validate(['साहिल', '買い物']), isNull);
    });
    test('creates unique pending tasks with shared defaults', () {
      final tasks = BulkTaskInput.createTasks(
        titles: ['A', 'A'],
        priority: TaskPriority.high,
        createdAt: _time,
        dueDate: _time,
      );
      expect(tasks.map((task) => task.id).toSet(), hasLength(2));
      expect(
        tasks.every(
          (task) =>
              task.status == TaskStatus.pending &&
              task.priority == TaskPriority.high &&
              task.dueDate == _time &&
              task.completedAt == null,
        ),
        isTrue,
      );
    });
  });
  group('Production SQLite bulk operations', () {
    late Directory directory;
    late DatabaseService service;
    late TaskBulkRepository bulk;
    late TaskRepository tasks;
    late int events;
    Future<List<Map<String, Object?>>> outbox() async =>
        (await service.database).query(
          'task_sync_outbox',
          orderBy: 'sequence_id',
        );
    setUp(() async {
      sqfliteFfiInit();
      sqflite.databaseFactory = databaseFactoryFfi;
      directory = await Directory.systemTemp.createTemp('life_saarthi_bulk_');
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      service = DatabaseService.forUser('bulk_a');
      events = 0;
      bulk = TaskBulkRepository(
        databaseService: service,
        onLocalMutation: () => events++,
      );
      tasks = TaskRepository(databaseService: service);
      await service.database;
    });
    tearDown(() async {
      await bulk.close();
      await service.close();
      await directory.delete(recursive: true);
    });
    test(
      '50 tasks commit together with unique base-zero mutations and one event',
      () async {
        final result = await bulk.addTasks(
          List.generate(50, (i) => _task('t$i')),
        );
        expect(result.changedCount, 50);
        expect(await tasks.getTasks(), hasLength(50));
        final rows = await outbox();
        expect(rows, hasLength(50));
        expect(
          rows.every(
            (row) => row['operation'] == 'upsert' && row['base_revision'] == 0,
          ),
          isTrue,
        );
        expect(rows.map((row) => row['mutation_id']).toSet(), hasLength(50));
        expect(events, 1);
      },
    );
    test('duplicate ID rejected before writes', () async {
      expect(
        () => bulk.addTasks([_task('a'), _task('a')]),
        throwsArgumentError,
      );
      expect(await tasks.getTasks(), isEmpty);
      expect(await outbox(), isEmpty);
      expect(events, 0);
    });
    test('existing or tombstoned identity aborts entire batch', () async {
      final db = await service.database;
      await db.insert('task_sync_metadata', {
        'task_id': 'deleted',
        'cloud_revision': 2,
        'is_deleted': 1,
      });
      await expectLater(
        bulk.addTasks([_task('new'), _task('deleted')]),
        throwsStateError,
      );
      expect(await tasks.getTasks(), isEmpty);
      expect(await outbox(), isEmpty);
      expect(events, 0);
    });
    test(
      'outbox failure on later insert rolls back earlier rows and metadata',
      () async {
        final db = await service.database;
        await db.execute(
          "CREATE TRIGGER fail_bulk BEFORE INSERT ON task_sync_outbox WHEN NEW.task_id = 'b' BEGIN SELECT RAISE(ABORT, 'forced'); END",
        );
        await expectLater(
          bulk.addTasks([_task('a'), _task('b')]),
          throwsA(isA<DatabaseException>()),
        );
        expect(await tasks.getTasks(), isEmpty);
        expect(await outbox(), isEmpty);
        expect(await db.query('task_sync_metadata'), isEmpty);
        expect(events, 0);
      },
    );
    test(
      'complete preserves an already completed timestamp; pending clears it',
      () async {
        await bulk.addTasks([_task('a'), _task('b')]);
        await bulk.changeStatus({'a'}, TaskStatus.completed, _time);
        final later = _time.add(const Duration(hours: 1));
        final result = await bulk.changeStatus(
          {'a', 'b'},
          TaskStatus.completed,
          later,
        );
        expect(result.changedCount, 1);
        final map = {for (final task in await tasks.getTasks()) task.id: task};
        expect(map['a']!.completedAt, _time);
        expect(map['b']!.completedAt, later);
        await bulk.changeStatus({'a', 'b'}, TaskStatus.pending, later);
        expect(
          (await tasks.getTasks()).every(
            (task) =>
                task.status == TaskStatus.pending && task.completedAt == null,
          ),
          isTrue,
        );
        expect(events, 4);
      },
    );
    test('priority and due date changes preserve unrelated fields', () async {
      await bulk.addTasks([_task('a'), _task('b')]);
      await tasks.updateTask(_task('a').copyWith(title: 'Newest title'));
      await bulk.changePriority({'a'}, TaskPriority.high);
      await bulk.changeDueDate({'a', 'b'}, _time);
      final a = (await tasks.getTasks()).firstWhere((task) => task.id == 'a');
      expect(a.title, 'Newest title');
      expect(a.description, 'Details a');
      expect(a.createdAt, _time);
      expect(a.priority, TaskPriority.high);
      expect(a.dueDate, _time);
      await bulk.changeDueDate({'a'}, null);
      expect(
        (await tasks.getTasks()).firstWhere((task) => task.id == 'a').dueDate,
        isNull,
      );
      final lastA = (await outbox()).lastWhere((row) => row['task_id'] == 'a');
      expect(jsonDecode(lastA['payload'] as String)['title'], 'Newest title');
      expect(lastA['base_revision'], isNull);
    });
    test('no-op and empty selection do not queue or notify', () async {
      await bulk.addTasks([_task('a')]);
      expect(
        (await bulk.changePriority({'a'}, TaskPriority.medium)).changedCount,
        0,
      );
      expect(
        (await bulk.changeStatus(
          {'a'},
          TaskStatus.pending,
          _time,
        )).changedCount,
        0,
      );
      expect((await bulk.changeDueDate({'a'}, null)).changedCount, 0);
      expect((await bulk.deleteSelected({})).changedCount, 0);
      expect(await outbox(), hasLength(1));
      expect(events, 1);
    });
    test('missing selected task rejects entire update', () async {
      await bulk.addTasks([_task('a')]);
      await expectLater(
        bulk.changePriority({'a', 'missing'}, TaskPriority.high),
        throwsStateError,
      );
      expect((await tasks.getTasks()).single.priority, TaskPriority.medium);
      expect(await outbox(), hasLength(1));
      expect(events, 1);
    });
    test(
      'selected deletion leaves other task and preserves conflict chain',
      () async {
        await bulk.addTasks([_task('a'), _task('b')]);
        final queue = TaskSyncQueueRepository(databaseService: service);
        final head = (await queue.claimNext())!;
        expect(head.taskId, 'a');
        await queue.markConflict(mutation: head);
        await bulk.deleteSelected({'a'});
        expect((await tasks.getTasks()).single.id, 'b');
        final rows = await outbox();
        expect(rows.first['status'], 'conflict');
        expect(rows.last['operation'], 'delete');
        expect(rows.last['base_revision'], isNull);
        expect(events, 2);
      },
    );
    test(
      'delete all includes completed tasks and rejects stale confirmation',
      () async {
        await bulk.addTasks([_task('a'), _task('b')]);
        await bulk.changeStatus({'b'}, TaskStatus.completed, _time);
        await expectLater(bulk.deleteAll({'a'}), throwsStateError);
        expect(await tasks.getTasks(), hasLength(2));
        final result = await bulk.deleteAll({'a', 'b'});
        expect(result.deletedIds, {'a', 'b'});
        expect(await tasks.getTasks(), isEmpty);
        expect(
          (await outbox()).where((row) => row['operation'] == 'delete'),
          hasLength(2),
        );
        expect(events, 3);
      },
    );
    test('delete failure rolls back all deletions and queue entries', () async {
      await bulk.addTasks([_task('a'), _task('b')]);
      final db = await service.database;
      await db.execute(
        "CREATE TRIGGER fail_delete BEFORE INSERT ON task_sync_outbox WHEN NEW.operation = 'delete' AND NEW.task_id = 'b' BEGIN SELECT RAISE(ABORT, 'forced'); END",
      );
      await expectLater(
        bulk.deleteAll({'a', 'b'}),
        throwsA(isA<DatabaseException>()),
      );
      expect(await tasks.getTasks(), hasLength(2));
      expect(await outbox(), hasLength(2));
      expect(events, 1);
    });
    test('other account unaffected by delete all', () async {
      final other = DatabaseService.forUser('bulk_b');
      final otherTasks = TaskRepository(databaseService: other);
      try {
        await otherTasks.insertTask(_task('a'));
        await bulk.addTasks([_task('a')]);
        await bulk.deleteAll({'a'});
        expect(await tasks.getTasks(), isEmpty);
        expect((await otherTasks.getTasks()).single.id, 'a');
      } finally {
        await other.close();
      }
    });
    test('closed repository rejects new writes', () async {
      await bulk.close();
      await expectLater(bulk.addTasks([_task('a')]), throwsStateError);
      expect(await tasks.getTasks(), isEmpty);
    });
    test(
      'close during active write waits for safe rollback or commit',
      () async {
        final operation = bulk.addTasks([_task('a'), _task('b')]);
        // Attach the error handler before requesting closure.
        final settled = operation.then<int>(
          (value) => value.changedCount,
          onError: (Object error) => 0,
        );
        await bulk.close();
        final count = await settled;
        expect(count, anyOf(0, 2));
        expect(await tasks.getTasks(), hasLength(count));
        expect(await outbox(), hasLength(count));
        expect(events, count == 0 ? 0 : 1);
      },
    );
  });
}
