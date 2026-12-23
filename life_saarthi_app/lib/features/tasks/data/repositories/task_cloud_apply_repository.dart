import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../models/cloud_task_record.dart';
import '../models/task.dart';

enum CloudApplyStatus { inserted, updated, deleted, unchanged, stale, deferred }

class CloudApplyResult {
  const CloudApplyResult({
    required this.inserted,
    required this.updated,
    required this.deleted,
    required this.unchanged,
    required this.stale,
    required this.deferred,
  });

  final int inserted;
  final int updated;
  final int deleted;
  final int unchanged;
  final int stale;
  final int deferred;

  int get changedCount => inserted + updated + deleted;

  bool get hasChanges => changedCount > 0;
}

class TaskCloudApplyRepository {
  TaskCloudApplyRepository({
    required DatabaseService databaseService,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _databaseService;

  // Signals shutdown while the session still owns an open database. New
  // operations are rejected at admission; accepted work drains (QA-C09
  // Phase 1, mirroring the QA-C01.02 TaskRepository contract).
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
  // APPLY CLOUD RECORDS
  // =========================================

  Future<CloudApplyResult> applyRecords(
    List<CloudTaskRecord> records, {
    bool trackDeferred = false,
  }) {
    return _runOperation(
      (db) => db.transaction<CloudApplyResult>((txn) async {
        final counts = <CloudApplyStatus, int>{
          for (final status in CloudApplyStatus.values) status: 0,
        };

        for (final record in records) {
          final status = await _applyRecord(txn, record);

          if (trackDeferred) {
            if (status == CloudApplyStatus.deferred) {
              await txn.insert('task_sync_deferred', {
                'task_id': record.id,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            } else {
              await txn.delete(
                'task_sync_deferred',
                where: 'task_id = ?',
                whereArgs: [record.id],
              );
            }
          }
          counts[status] = counts[status]! + 1;
        }

        return CloudApplyResult(
          inserted: counts[CloudApplyStatus.inserted]!,
          updated: counts[CloudApplyStatus.updated]!,
          deleted: counts[CloudApplyStatus.deleted]!,
          unchanged: counts[CloudApplyStatus.unchanged]!,
          stale: counts[CloudApplyStatus.stale]!,
          deferred: counts[CloudApplyStatus.deferred]!,
        );
      }),
    );
  }

  // =========================================
  // APPLY INDIVIDUAL RECORD
  // =========================================

  Future<CloudApplyStatus> _applyRecord(
    Transaction txn,
    CloudTaskRecord record,
  ) async {
    // Never overwrite unresolved local mutations.
    final pendingRows = await txn.query(
      'task_sync_outbox',
      columns: ['sequence_id'],
      where: 'task_id = ?',
      whereArgs: [record.id],
      limit: 1,
    );

    if (pendingRows.isNotEmpty) {
      return CloudApplyStatus.deferred;
    }

    // Read the last acknowledged cloud revision.
    final metadataRows = await txn.query(
      'task_sync_metadata',
      where: 'task_id = ?',
      whereArgs: [record.id],
      limit: 1,
    );

    final metadata = metadataRows.isEmpty ? null : metadataRows.first;

    final localRevision = (metadata?['cloud_revision'] as int?) ?? 0;

    // Ignore an outdated cloud snapshot.
    if (record.revision < localRevision) {
      return CloudApplyStatus.stale;
    }

    // The same revision must represent the
    // same committed cloud mutation.
    if (metadata != null && record.revision == localRevision) {
      if (metadata['cloud_mutation_id'] != record.mutationId ||
          metadata['is_deleted'] != (record.isDeleted ? 1 : 0)) {
        throw StateError('Inconsistent cloud revision metadata.');
      }
    }

    // Deleted cloud tasks must not reappear
    // with the same identifier.
    if (metadata?['is_deleted'] == 1 && !record.isDeleted) {
      throw StateError('Unexpected cloud task resurrection.');
    }

    // Read the existing local task, if any.
    final localRows = await txn.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [record.id],
      limit: 1,
    );

    final localTask = localRows.isEmpty ? null : localRows.first;

    // Protect unexpected unsynchronized local data.
    if (localTask != null && localRevision == 0) {
      throw StateError('Unsynchronized local task has no outbox entry.');
    }

    final CloudApplyStatus result;

    if (record.isDeleted) {
      // Apply the cloud tombstone locally.
      final affectedRows = await txn.delete(
        'tasks',
        where: 'id = ?',
        whereArgs: [record.id],
      );

      result = affectedRows > 0
          ? CloudApplyStatus.deleted
          : CloudApplyStatus.unchanged;
    } else {
      final task = record.task!;

      if (task.id != record.id) {
        throw StateError('Cloud task identifier mismatch.');
      }

      final taskData = _toDatabase(task);

      if (localTask == null) {
        // Task created on another device.
        await txn.insert(
          'tasks',
          taskData,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );

        result = CloudApplyStatus.inserted;
      } else if (_hasDifferentValues(localTask, taskData)) {
        // Task modified on another device.
        await txn.update(
          'tasks',
          taskData,
          where: 'id = ?',
          whereArgs: [record.id],
        );

        result = CloudApplyStatus.updated;
      } else {
        result = CloudApplyStatus.unchanged;
      }
    }

    // Save the committed cloud metadata in the
    // same transaction as the task changes.
    await _saveMetadata(txn, record, metadata);

    return result;
  }

  // =========================================
  // CLOUD METADATA
  // =========================================

  Future<void> _saveMetadata(
    Transaction txn,
    CloudTaskRecord record,
    Map<String, Object?>? existingMetadata,
  ) async {
    final data = <String, Object?>{
      'task_id': record.id,
      'cloud_revision': record.revision,
      'cloud_updated_at': record.updatedAt.toUtc().toIso8601String(),
      'cloud_mutation_id': record.mutationId,
      'is_deleted': record.isDeleted ? 1 : 0,
    };

    if (existingMetadata == null) {
      await txn.insert(
        'task_sync_metadata',
        data,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      return;
    }

    if (!_hasDifferentValues(existingMetadata, data)) {
      return;
    }

    await txn.update(
      'task_sync_metadata',
      data,
      where: 'task_id = ?',
      whereArgs: [record.id],
    );
  }

  // =========================================
  // CHANGE DETECTION
  // =========================================

  bool _hasDifferentValues(
    Map<String, Object?> existing,
    Map<String, Object?> incoming,
  ) {
    return incoming.entries.any((entry) => existing[entry.key] != entry.value);
  }

  // =========================================
  // TASK SERIALIZATION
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
}
