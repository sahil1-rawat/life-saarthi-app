import 'dart:convert';

import 'package:sqflite/sqflite.dart';

class TaskSyncOutboxRepository {
  const TaskSyncOutboxRepository();

  Future<void> enqueueUpsert({
    required Transaction txn,
    required Map<String, Object?> taskData,
  }) async {
    await _enqueue(
      txn: txn,
      taskId: taskData['id'] as String,
      operation: 'upsert',
      payload: jsonEncode(taskData),
    );
  }

  Future<void> enqueueDelete({
    required Transaction txn,
    required String taskId,
  }) async {
    await _enqueue(
      txn: txn,
      taskId: taskId,
      operation: 'delete',
      payload: null,
    );
  }

  Future<void> _enqueue({
    required Transaction txn,
    required String taskId,
    required String operation,
    required String? payload,
  }) async {
    // Initialize metadata if this is a new local task.
    await txn.insert('task_sync_metadata', {
      'task_id': taskId,
      'cloud_revision': 0,
      'is_deleted': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    final metadataRows = await txn.query(
      'task_sync_metadata',
      where: 'task_id = ?',
      whereArgs: [taskId],
      limit: 1,
    );

    final metadata = metadataRows.first;

    final cloudRevision = metadata['cloud_revision'] as int;

    // Check whether this task already has an
    // unresolved synchronization operation.
    final pendingRows = await txn.query(
      'task_sync_outbox',
      columns: ['sequence_id'],
      where: 'task_id = ?',
      whereArgs: [taskId],
      limit: 1,
    );

    // Dependent operations receive their revision
    // after the preceding mutation is acknowledged.
    final int? baseRevision = pendingRows.isEmpty ? cloudRevision : null;

    final mutationRows = await txn.rawQuery(
      'SELECT lower(hex(randomblob(16))) AS mutation_id',
    );

    final mutationId = mutationRows.first['mutation_id'] as String;

    await txn.insert('task_sync_outbox', {
      'mutation_id': mutationId,
      'task_id': taskId,
      'operation': operation,
      'payload': payload,
      'base_revision': baseRevision,
      'status': 'pending',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'retry_count': 0,
      'last_error': null,
    });
  }
}
