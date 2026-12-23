import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../models/task.dart';
import 'remote_task_repository.dart';

enum TaskSyncOperation { upsert, delete }

// Represents a claimed synchronization operation.
class TaskSyncMutation {
  const TaskSyncMutation({
    required this.sequenceId,
    required this.mutationId,
    required this.taskId,
    required this.operation,
    required this.baseRevision,
    required this.task,
  });

  final int sequenceId;
  final String mutationId;
  final String taskId;
  final TaskSyncOperation operation;
  final int baseRevision;
  final Task? task;

  factory TaskSyncMutation.fromDatabase(Map<String, Object?> row) {
    final taskId = row['task_id'] as String;

    final operation = TaskSyncOperation.values.byName(
      row['operation'] as String,
    );

    final Task? task;

    if (operation == TaskSyncOperation.upsert) {
      final payload =
          jsonDecode(row['payload'] as String) as Map<String, dynamic>;

      if (payload['id'] != taskId) {
        throw const FormatException('Task payload ID does not match mutation.');
      }

      task = Task(
        id: taskId,
        title: payload['title'] as String,
        description: payload['description'] as String?,
        priority: TaskPriority.values.byName(payload['priority'] as String),
        status: TaskStatus.values.byName(payload['status'] as String),
        createdAt: DateTime.parse(payload['created_at'] as String).toUtc(),
        dueDate: _parseDate(payload['due_date']),
        completedAt: _parseDate(payload['completed_at']),
      );
    } else {
      task = null;
    }

    return TaskSyncMutation(
      sequenceId: row['sequence_id'] as int,
      mutationId: row['mutation_id'] as String,
      taskId: taskId,
      operation: operation,
      baseRevision: row['base_revision'] as int,
      task: task,
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;

    return DateTime.parse(value as String).toUtc();
  }
}

class TaskSyncQueueSummary {
  const TaskSyncQueueSummary({
    required this.pendingCount,
    required this.inFlightCount,
    required this.conflictCount,
    required this.blockedCount,
    required this.eligibleCount,
  });

  final int pendingCount;
  final int inFlightCount;
  final int conflictCount;
  final int blockedCount;

  // Operations that can be claimed immediately.
  final int eligibleCount;

  int get totalCount => pendingCount + inFlightCount + conflictCount;

  bool get hasPendingChanges => totalCount > 0;

  bool get hasConflicts => conflictCount > 0;

  bool get hasEligibleOperations => eligibleCount > 0;

  bool get isEmpty => totalCount == 0;
}

class TaskSyncQueueRepository {
  TaskSyncQueueRepository({
    required DatabaseService databaseService,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _databaseService;

  // Signals shutdown while the session still owns an open database. New
  // operations are rejected at admission; accepted work drains (QA-C09 Phase
  // 1, mirroring the QA-C01.02 TaskRepository contract).
  final bool Function()? _isSessionClosing;

  // Admits the operation before yielding so DatabaseService drains accepted
  // work at session shutdown. The rejection contract matches DatabaseService.
  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) async {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('Database session is closed.');
    }

    return _databaseService.runOperation(operation);
  }

  // =========================================
  // RECOVER INTERRUPTED OPERATIONS
  // =========================================

  Future<void> recoverInterruptedOperations() async {
    await _runOperation(
      (db) => db.update(
        'task_sync_outbox',
        {'status': 'pending'},
        where: 'status = ?',
        whereArgs: ['in_flight'],
      ),
    );
  }

  // =========================================
  // CLAIM NEXT ELIGIBLE MUTATION
  // =========================================

  Future<TaskSyncMutation?> claimNext() {
    return _runOperation(
      (db) => db.transaction<TaskSyncMutation?>((txn) async {
        final rows = await txn.rawQuery('''
          SELECT current.*
          FROM task_sync_outbox AS current

          WHERE current.status = 'pending'

            AND current.base_revision IS NOT NULL

            AND NOT EXISTS (
              SELECT 1
              FROM task_sync_outbox AS previous

              WHERE previous.task_id = current.task_id

                AND previous.sequence_id
                    < current.sequence_id
            )

          ORDER BY current.sequence_id ASC

          LIMIT 1
        ''');

        if (rows.isEmpty) return null;

        final mutation = TaskSyncMutation.fromDatabase(rows.first);

        final affectedRows = await txn.update(
          'task_sync_outbox',
          {'status': 'in_flight'},
          where: 'sequence_id = ? AND status = ?',
          whereArgs: [mutation.sequenceId, 'pending'],
        );

        if (affectedRows != 1) {
          throw StateError('Unable to claim synchronization mutation.');
        }

        return mutation;
      }),
    );
  }

  // =========================================
  // ACKNOWLEDGE SUCCESSFUL CLOUD MUTATION
  // =========================================

  Future<void> acknowledge({
    required TaskSyncMutation mutation,
    required RemoteMutationResult result,
  }) async {
    if (!result.isSuccessful) {
      throw ArgumentError('Cannot acknowledge an unsuccessful mutation.');
    }

    final nothingToDelete =
        result.status == RemoteMutationStatus.nothingToDelete;

    if (nothingToDelete &&
        (mutation.operation != TaskSyncOperation.delete ||
            mutation.baseRevision != 0)) {
      throw StateError('Invalid deletion acknowledgement.');
    }

    final expectedRevision = nothingToDelete ? 0 : mutation.baseRevision + 1;

    if (result.cloudRevision != expectedRevision) {
      throw StateError('Unexpected acknowledged cloud revision.');
    }

    await _runOperation(
      (db) => db.transaction((txn) async {
        await _requireClaimedMutation(txn, mutation);

        final cloudRecord = result.cloudRecord;

        if (cloudRecord != null &&
            (cloudRecord.id != mutation.taskId ||
                cloudRecord.revision != result.cloudRevision ||
                cloudRecord.mutationId != mutation.mutationId ||
                cloudRecord.isDeleted !=
                    (mutation.operation == TaskSyncOperation.delete))) {
          throw StateError('Cloud acknowledgement does not match mutation.');
        }

        // Update the last acknowledged cloud state.
        final updatedMetadata = await txn.update(
          'task_sync_metadata',
          {
            'cloud_revision': result.cloudRevision,

            'cloud_mutation_id': nothingToDelete ? null : mutation.mutationId,

            // A fresh transaction result may not contain
            // the committed server timestamp yet.
            'cloud_updated_at': cloudRecord?.updatedAt
                .toUtc()
                .toIso8601String(),

            'is_deleted':
                mutation.operation == TaskSyncOperation.delete &&
                    !nothingToDelete
                ? 1
                : 0,
          },
          where: 'task_id = ? AND cloud_revision = ?',
          whereArgs: [mutation.taskId, mutation.baseRevision],
        );

        if (updatedMetadata != 1) {
          throw StateError('Synchronization metadata revision mismatch.');
        }

        // Remove only the acknowledged mutation.
        await txn.delete(
          'task_sync_outbox',
          where: 'sequence_id = ? AND mutation_id = ?',
          whereArgs: [mutation.sequenceId, mutation.mutationId],
        );

        // Find the next dependent operation for this task.
        final nextRows = await txn.query(
          'task_sync_outbox',
          where: 'task_id = ?',
          whereArgs: [mutation.taskId],
          orderBy: 'sequence_id ASC',
          limit: 1,
        );

        if (nextRows.isNotEmpty) {
          final nextMutation = nextRows.first;

          if (nextMutation['base_revision'] != null ||
              nextMutation['status'] != 'pending') {
            throw StateError('Invalid dependent mutation state.');
          }

          await txn.update(
            'task_sync_outbox',
            {'base_revision': result.cloudRevision},
            where: 'sequence_id = ?',
            whereArgs: [nextMutation['sequence_id']],
          );
        }
      }),
    );
  }

  // =========================================
  // HANDLE FAILED MUTATION
  // =========================================

  Future<void> markFailed({
    required TaskSyncMutation mutation,
    required String errorCode,
  }) async {
    await _runOperation(
      (db) => db.transaction((txn) async {
        await _requireClaimedMutation(txn, mutation);

        await txn.rawUpdate(
          '''
        UPDATE task_sync_outbox

        SET status = 'pending',
            retry_count = retry_count + 1,
            last_error = ?

        WHERE sequence_id = ?
          AND mutation_id = ?
        ''',
          [errorCode, mutation.sequenceId, mutation.mutationId],
        );
      }),
    );
  }

  // =========================================
  // HANDLE CONFLICT
  // =========================================

  Future<void> markConflict({required TaskSyncMutation mutation}) async {
    await _runOperation(
      (db) => db.transaction((txn) async {
        await _requireClaimedMutation(txn, mutation);

        await txn.update(
          'task_sync_outbox',
          {'status': 'conflict', 'last_error': 'cloud_revision_conflict'},
          where: 'sequence_id = ? AND mutation_id = ?',
          whereArgs: [mutation.sequenceId, mutation.mutationId],
        );
      }),
    );
  }

  Future<TaskSyncQueueSummary> getQueueSummary() async {
    final rows = await _runOperation(
      (db) => db.rawQuery('''
    SELECT

      COUNT(
        CASE WHEN current.status = 'pending'
        THEN 1 END
      ) AS pending_count,

      COUNT(
        CASE WHEN current.status = 'in_flight'
        THEN 1 END
      ) AS in_flight_count,

      COUNT(
        CASE WHEN current.status = 'conflict'
        THEN 1 END
      ) AS conflict_count,

      COUNT(
        CASE WHEN current.status = 'pending'
          AND EXISTS (
            SELECT 1
            FROM task_sync_outbox AS previous
            WHERE previous.task_id = current.task_id
              AND previous.sequence_id
                  < current.sequence_id
              AND previous.status = 'conflict'
          )
        THEN 1 END
      ) AS blocked_count,

      COUNT(
        CASE WHEN current.status = 'pending'
          AND current.base_revision IS NOT NULL
          AND NOT EXISTS (
            SELECT 1
            FROM task_sync_outbox AS previous
            WHERE previous.task_id = current.task_id
              AND previous.sequence_id
                  < current.sequence_id
          )
        THEN 1 END
      ) AS eligible_count

    FROM task_sync_outbox AS current
  '''),
    );

    final row = rows.first;

    return TaskSyncQueueSummary(
      pendingCount: row['pending_count'] as int,
      inFlightCount: row['in_flight_count'] as int,
      conflictCount: row['conflict_count'] as int,
      blockedCount: row['blocked_count'] as int,
      eligibleCount: row['eligible_count'] as int,
    );
  }

  // =========================================
  // QUEUE COUNTS
  // =========================================

  Future<int> getPendingCount() async {
    final rows = await _runOperation(
      (db) => db.rawQuery('''
      SELECT COUNT(*) AS total
      FROM task_sync_outbox

      WHERE status IN ('pending', 'in_flight')
    '''),
    );

    return rows.first['total'] as int;
  }

  Future<int> getConflictCount() async {
    final rows = await _runOperation(
      (db) => db.rawQuery('''
      SELECT COUNT(*) AS total
      FROM task_sync_outbox

      WHERE status = 'conflict'
    '''),
    );

    return rows.first['total'] as int;
  }

  // =========================================
  // INTERNAL VALIDATION
  // =========================================

  Future<void> _requireClaimedMutation(
    Transaction txn,
    TaskSyncMutation mutation,
  ) async {
    final rows = await txn.query(
      'task_sync_outbox',
      columns: ['sequence_id'],
      where: '''
        sequence_id = ?
        AND mutation_id = ?
        AND task_id = ?
        AND base_revision = ?
        AND status = ?
      ''',
      whereArgs: [
        mutation.sequenceId,
        mutation.mutationId,
        mutation.taskId,
        mutation.baseRevision,
        'in_flight',
      ],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw StateError('Mutation is no longer claimed.');
    }
  }
}
