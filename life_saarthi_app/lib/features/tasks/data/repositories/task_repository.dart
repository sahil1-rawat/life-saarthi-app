import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../models/task.dart';
import 'task_sync_outbox_repository.dart';

class TaskRepository {
  TaskRepository({
    required DatabaseService databaseService,
    void Function()? onLocalMutation,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _onLocalMutation = onLocalMutation,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _databaseService;

  final void Function()? _onLocalMutation;

  // Signals shutdown while the session still owns an open database. New
  // operations are rejected at admission; accepted work drains (QA-C01.02).
  final bool Function()? _isSessionClosing;

  final TaskSyncOutboxRepository _outboxRepository =
      const TaskSyncOutboxRepository();

  // Admits the operation before yielding so DatabaseService drains accepted
  // work at session shutdown. The rejection contract matches DatabaseService.
  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) async {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('Database session is closed.');
    }

    return _databaseService.runOperation(operation);
  }

  // =========================================
  // CREATE
  // =========================================

  Future<void> insertTask(Task task) async {
    await _runOperation(
      (db) => db.transaction((txn) async {
        final taskData = _toDatabase(task);

        // Save task locally.
        await txn.insert(
          'tasks',
          taskData,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );

        // Queue cloud synchronization.
        await _outboxRepository.enqueueUpsert(txn: txn, taskData: taskData);
      }),
    );

    // Notify only after successful transaction commit.
    _onLocalMutation?.call();
  }

  // =========================================
  // READ
  // =========================================

  Future<List<Task>> getTasks() async {
    final rows = await _runOperation(
      (db) => db.query('tasks', orderBy: 'created_at DESC'),
    );

    return rows.map(_fromDatabase).toList();
  }

  // =========================================
  // UPDATE
  // =========================================

  Future<void> updateTask(Task task) async {
    await _runOperation(
      (db) => db.transaction((txn) async {
        final taskData = _toDatabase(task);

        final updateData = Map<String, Object?>.from(taskData)
          ..remove('id')
          ..remove('created_at');

        final affectedRows = await txn.update(
          'tasks',
          updateData,
          where: 'id = ?',
          whereArgs: [task.id],
        );

        if (affectedRows == 0) {
          throw StateError('Task does not exist.');
        }

        // Read the actual saved record.
        // This preserves the original created_at value.
        final savedRows = await txn.query(
          'tasks',
          where: 'id = ?',
          whereArgs: [task.id],
          limit: 1,
        );

        await _outboxRepository.enqueueUpsert(
          txn: txn,
          taskData: savedRows.first,
        );
      }),
    );

    // Notify only after successful transaction commit.
    _onLocalMutation?.call();
  }

  // =========================================
  // DELETE
  // =========================================

  Future<void> deleteTask(String id) async {
    final wasDeleted = await _runOperation(
      (db) => db.transaction<bool>((txn) async {
        final affectedRows = await txn.delete(
          'tasks',
          where: 'id = ?',
          whereArgs: [id],
        );

        // Nothing changed, so no new mutation is needed.
        if (affectedRows == 0) {
          return false;
        }

        // Preserve deletion operation for cloud sync.
        await _outboxRepository.enqueueDelete(txn: txn, taskId: id);

        return true;
      }),
    );

    // Notify only when a task was actually deleted.
    if (wasDeleted) {
      _onLocalMutation?.call();
    }
  }

  // =========================================
  // DATABASE SERIALIZATION
  // =========================================

  Map<String, Object?> _toDatabase(Task task) {
    return {
      'id': task.id,
      'title': task.title,
      'description': task.description,
      'priority': task.priority.name,
      'status': task.status.name,
      'created_at': task.createdAt.toUtc().toIso8601String(),
      'due_date': task.dueDate?.toUtc().toIso8601String(),
      'completed_at': task.completedAt?.toUtc().toIso8601String(),
    };
  }

  // =========================================
  // DATABASE DESERIALIZATION
  // =========================================

  Task _fromDatabase(Map<String, dynamic> row) {
    return Task(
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
}
