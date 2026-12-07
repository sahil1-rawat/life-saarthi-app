import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/bulk_task_input.dart';
import '../models/task.dart';
import 'task_sync_outbox_repository.dart';

class TaskBulkResult {
  const TaskBulkResult({
    this.saved = const [],
    this.deletedIds = const {},
    this.refreshWarning = false,
  });
  final List<Task> saved;
  final Set<String> deletedIds;
  final bool refreshWarning;
  int get changedCount => saved.length + deletedIds.length;
  TaskBulkResult withRefreshWarning() => TaskBulkResult(
    saved: saved,
    deletedIds: deletedIds,
    refreshWarning: true,
  );
}

// All writes and outbox entries commit together. No remote requests here.
class TaskBulkRepository {
  TaskBulkRepository({
    required DatabaseService databaseService,
    void Function()? onLocalMutation,
  }) : _databaseService = databaseService,
       _onLocalMutation = onLocalMutation;
  final DatabaseService _databaseService;
  final void Function()? _onLocalMutation;
  final _outbox = const TaskSyncOutboxRepository();
  Future<TaskBulkResult>? _active;
  bool _closed = false;

  Future<void> close() async {
    _closed = true;
    final active = _active;
    if (active != null) {
      try {
        await active;
      } catch (_) {
        /* Caller receives the original error. */
      }
    }
  }

  Future<TaskBulkResult> _run(
    Future<TaskBulkResult> Function(Transaction) action,
  ) async {
    if (_closed || _active != null) {
      throw StateError('Bulk task operation unavailable.');
    }
    final operation = _transaction(action);
    _active = operation;
    try {
      return await operation;
    } finally {
      _active = null;
    }
  }

  Future<TaskBulkResult> _transaction(
    Future<TaskBulkResult> Function(Transaction) action,
  ) async {
    final db = await _databaseService.database;
    if (_closed) {
      throw StateError('Task session closed.');
    }
    final result = await db.transaction<TaskBulkResult>((txn) async {
      if (_closed) {
        throw StateError('Task session closed.');
      }
      final result = await action(txn);
      if (_closed) {
        throw StateError('Task session closed.');
      }
      return result;
    });
    if (result.changedCount > 0) {
      _onLocalMutation?.call();
    }
    return result;
  }

  Future<TaskBulkResult> addTasks(List<Task> tasks) {
    final items = List<Task>.of(tasks);
    final error = BulkTaskInput.validate(
      items.map((task) => task.title).toList(),
    );
    if (error != null) {
      throw ArgumentError(error);
    }
    if (items.map((task) => task.id).toSet().length != items.length ||
        items.any(
          (task) =>
              !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(task.id) ||
              task.status != TaskStatus.pending ||
              task.completedAt != null,
        )) {
      throw ArgumentError('Invalid new task batch.');
    }
    return _run((txn) async {
      for (final task in items) {
        // Never reuse an identity already known to the sync system.
        for (final table in ['task_sync_metadata', 'task_sync_outbox']) {
          if ((await txn.query(
            table,
            columns: ['task_id'],
            where: 'task_id = ?',
            whereArgs: [task.id],
            limit: 1,
          )).isNotEmpty) {
            throw StateError('Task identity already exists.');
          }
        }
        final data = _toDatabase(task);
        await txn.insert(
          'tasks',
          data,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
        await _outbox.enqueueUpsert(txn: txn, taskData: data);
      }
      return TaskBulkResult(saved: List.unmodifiable(items));
    });
  }

  Future<TaskBulkResult> changeStatus(
    Set<String> ids,
    TaskStatus status,
    DateTime now,
  ) => _update(ids, (task) {
    if (task.status == status) {
      return task;
    }
    return status == TaskStatus.completed
        ? task.copyWith(status: status, completedAt: now.toUtc())
        : task.copyWith(status: status, clearCompletedAt: true);
  });

  Future<TaskBulkResult> changePriority(
    Set<String> ids,
    TaskPriority priority,
  ) => _update(
    ids,
    (task) =>
        task.priority == priority ? task : task.copyWith(priority: priority),
  );

  Future<TaskBulkResult> changeDueDate(Set<String> ids, DateTime? date) =>
      _update(
        ids,
        (task) => task.dueDate == date?.toUtc()
            ? task
            : task.copyWith(dueDate: date, clearDueDate: date == null),
      );

  Future<TaskBulkResult> _update(Set<String> ids, Task Function(Task) change) {
    final selected = Set<String>.of(ids);
    return _run((txn) async {
      final rows = await _selectedRows(txn, selected);
      final saved = <Task>[];
      for (final row in rows) {
        final old = _fromDatabase(row);
        final updated = change(old);
        if (identical(old, updated)) {
          continue;
        }
        final data = _toDatabase(updated);
        final update = Map<String, Object?>.of(data)
          ..remove('id')
          ..remove('created_at');
        if (await txn.update(
              'tasks',
              update,
              where: 'id = ?',
              whereArgs: [old.id],
            ) !=
            1) {
          throw StateError('Task changed during update.');
        }
        // Use actual stored values, not a possibly stale UI snapshot.
        final actual = (await txn.query(
          'tasks',
          where: 'id = ?',
          whereArgs: [old.id],
          limit: 1,
        )).single;
        await _outbox.enqueueUpsert(txn: txn, taskData: actual);
        saved.add(_fromDatabase(actual));
      }
      return TaskBulkResult(saved: List.unmodifiable(saved));
    });
  }

  Future<TaskBulkResult> deleteSelected(Set<String> ids) =>
      _delete(Set<String>.of(ids), all: false);

  // Only delete the exact set the user reviewed, including hidden/completed tasks.
  Future<TaskBulkResult> deleteAll(Set<String> confirmedIds) =>
      _delete(Set<String>.of(confirmedIds), all: true);

  Future<TaskBulkResult> _delete(Set<String> ids, {required bool all}) => _run((
    txn,
  ) async {
    if (all) {
      final actual = (await txn.query(
        'tasks',
        columns: ['id'],
      )).map((row) => row['id'] as String).toSet();
      if (actual.length != ids.length || !actual.containsAll(ids)) {
        throw StateError('Task list changed. Review again.');
      }
    }
    final rows = await _selectedRows(txn, ids);
    final deleted = <String>{};
    for (final row in rows) {
      final id = row['id'] as String;
      if (await txn.delete('tasks', where: 'id = ?', whereArgs: [id]) != 1) {
        throw StateError('Task changed during deletion.');
      }
      await _outbox.enqueueDelete(txn: txn, taskId: id);
      deleted.add(id);
    }
    return TaskBulkResult(deletedIds: Set.unmodifiable(deleted));
  });

  Future<List<Map<String, Object?>>> _selectedRows(
    Transaction txn,
    Set<String> ids,
  ) async {
    final result = <Map<String, Object?>>[];
    // Individual lookups avoid SQLite variable-count limits for large selections.
    for (final id in ids) {
      final rows = await txn.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Task list changed. Review again.');
      }
      result.add(rows.single);
    }
    return result;
  }

  Map<String, Object?> _toDatabase(Task task) => {
    'id': task.id,
    'title': task.title,
    'description': task.description,
    'priority': task.priority.name,
    'status': task.status.name,
    'created_at': task.createdAt.toUtc().toIso8601String(),
    'due_date': task.dueDate?.toUtc().toIso8601String(),
    'completed_at': task.completedAt?.toUtc().toIso8601String(),
  };

  Task _fromDatabase(Map<String, Object?> row) => Task(
    id: row['id'] as String,
    title: row['title'] as String,
    description: row['description'] as String?,
    priority: TaskPriority.values.byName(row['priority'] as String),
    status: TaskStatus.values.byName(row['status'] as String),
    createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
    dueDate: row['due_date'] == null
        ? null
        : DateTime.parse(row['due_date'] as String).toUtc(),
    completedAt: row['completed_at'] == null
        ? null
        : DateTime.parse(row['completed_at'] as String).toUtc(),
  );
}
