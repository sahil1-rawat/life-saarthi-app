import 'package:sqflite/sqflite.dart';
import '../../../../core/services/database_service.dart';
import '../models/task.dart';
import '../models/task_sync_conflict.dart';

class TaskSyncConflictRepository {
  TaskSyncConflictRepository({
    required DatabaseService databaseService,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _isSessionClosing = isSessionClosing,
       _openDatabase = (() => databaseService.database);

  // Allows isolated in-memory SQLite integration tests.
  const TaskSyncConflictRepository.withDatabase(this._openDatabase)
    : _databaseService = null,
      _isSessionClosing = null;

  final DatabaseService? _databaseService;
  final bool Function()? _isSessionClosing;
  final Future<Database> Function() _openDatabase;
  Future<Database> get database => _openDatabase();

  // Admits the operation at the session shutdown boundary and lets
  // DatabaseService drain tracked work at session close (QA-C09 Phase 2,
  // mirroring the QA-C01.02 contract). Conflict resolution keeps its
  // ensureActive abort-on-close semantics (OD-2): an admitted resolution
  // interrupted by shutdown rolls back instead of committing. The
  // withDatabase constructor has no session; isolated tests run directly.
  Future<T> runConflictOperation<T>(
    Future<T> Function(Database db) operation,
  ) async {
    final service = _databaseService;

    if (service == null) {
      return operation(await _openDatabase());
    }

    if (_isSessionClosing?.call() ?? false) {
      throw StateError('Database session is closed.');
    }

    return service.runOperation(operation);
  }

  Future<List<TaskSyncConflict>> getConflicts() async {
    final rows = await runConflictOperation(
      (db) => db.rawQuery('''
      SELECT conflict.sequence_id, conflict.mutation_id, conflict.task_id,
        conflict.operation, conflict.base_revision, conflict.created_at,
        conflict.last_error, task.title AS local_task_title,
        CASE WHEN task.id IS NULL THEN 0 ELSE 1 END AS local_task_exists,
        (SELECT COUNT(*) FROM task_sync_outbox AS unresolved
          WHERE unresolved.task_id = conflict.task_id) AS unresolved_operation_count
      FROM task_sync_outbox AS conflict
      LEFT JOIN tasks AS task ON task.id = conflict.task_id
      WHERE conflict.status = 'conflict'
      ORDER BY conflict.sequence_id ASC
    '''),
    );
    return rows.map(_fromDatabase).toList(growable: false);
  }

  Future<int> getConflictCount() async {
    final rows = await runConflictOperation(
      (db) => db.rawQuery(
        "SELECT COUNT(*) AS conflict_count FROM task_sync_outbox WHERE status = 'conflict'",
      ),
    );
    return rows.first['conflict_count'] as int;
  }

  Future<TaskLocalConflictSnapshot> getLocalSnapshot({
    required String taskId,
    required String expectedMutationId,
  }) {
    return runConflictOperation(
      (db) => db.transaction(
        (txn) => readSnapshotInTransaction(
          txn,
          taskId: taskId,
          expectedMutationId: expectedMutationId,
        ),
      ),
    );
  }

  // Reused by the resolution transaction to avoid a read/write race.
  Future<TaskLocalConflictSnapshot> readSnapshotInTransaction(
    Transaction txn, {
    required String taskId,
    required String expectedMutationId,
  }) async {
    final mutations = await txn.query(
      'task_sync_outbox',
      where: 'task_id = ?',
      whereArgs: [taskId],
      orderBy: 'sequence_id ASC',
    );
    if (mutations.isEmpty) throw StateError('Task conflict no longer exists.');
    final first = mutations.first;
    final latest = mutations.last;
    if (first['status'] != 'conflict' ||
        first['mutation_id'] != expectedMutationId) {
      throw StateError('Conflict identity changed. Refresh and try again.');
    }
    for (final mutation in mutations.skip(1)) {
      if (mutation['status'] != 'pending' ||
          mutation['base_revision'] != null) {
        throw StateError('Unexpected dependent mutation state.');
      }
    }
    final rows = await txn.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [taskId],
      limit: 1,
    );
    final task = rows.isEmpty ? null : _taskFromDatabase(rows.first);
    final operation = TaskConflictOperation.values.byName(
      latest['operation'] as String,
    );
    if ((operation == TaskConflictOperation.upsert) != (task != null)) {
      throw StateError('Latest mutation disagrees with local task state.');
    }
    final conflict = _fromDatabase({
      ...first,
      'local_task_title': task?.title,
      'local_task_exists': task == null ? 0 : 1,
      'unresolved_operation_count': mutations.length,
    });
    return TaskLocalConflictSnapshot(
      conflict: conflict,
      localTask: task,
      latestSequenceId: latest['sequence_id'] as int,
      latestMutationId: latest['mutation_id'] as String,
    );
  }

  TaskSyncConflict _fromDatabase(Map<String, Object?> row) {
    final base = row['base_revision'] as int?;
    final count = row['unresolved_operation_count'] as int;
    if (base == null || base < 0 || count < 1) {
      throw StateError('Invalid conflict metadata.');
    }
    return TaskSyncConflict(
      sequenceId: row['sequence_id'] as int,
      mutationId: row['mutation_id'] as String,
      taskId: row['task_id'] as String,
      operation: TaskConflictOperation.values.byName(
        row['operation'] as String,
      ),
      baseRevision: base,
      createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
      localTaskTitle: row['local_task_title'] as String?,
      localTaskExists: row['local_task_exists'] == 1,
      unresolvedOperationCount: count,
      lastError: row['last_error'] as String?,
    );
  }

  Task _taskFromDatabase(Map<String, Object?> row) => Task(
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
