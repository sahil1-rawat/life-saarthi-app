import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/cloud_task_record.dart';
import '../models/task.dart';
import '../models/task_conflict_comparison.dart';
import 'task_sync_conflict_repository.dart';
import 'task_sync_outbox_repository.dart';

class TaskConflictResolutionResult {
  const TaskConflictResolutionResult({
    required this.taskId,
    required this.resolution,
    required this.queuedOperations,
    this.newTaskId,
  });
  final String taskId;
  final TaskConflictResolution resolution;
  final int queuedOperations;
  final String? newTaskId;
}

class TaskConflictResolutionRepository {
  const TaskConflictResolutionRepository({
    required TaskSyncConflictRepository conflictRepository,
  }) : _conflicts = conflictRepository;
  final TaskSyncConflictRepository _conflicts;
  final TaskSyncOutboxRepository _outbox = const TaskSyncOutboxRepository();

  // freshCloud must be obtained from a server-only read immediately before
  // calling this method. The remote revision is not a distributed lock.
  Future<TaskConflictResolutionResult> resolve({
    required TaskConflictComparison reviewed,
    required TaskConflictResolution resolution,
    required CloudTaskRecord? freshCloud,
    required void Function() ensureActive,
  }) async {
    ensureActive();
    final old = reviewed.cloudRecord;
    if (!reviewed.allowsResolution(resolution) ||
        old == null ||
        freshCloud == null ||
        freshCloud.id != reviewed.taskId ||
        freshCloud.id != old.id ||
        freshCloud.revision != old.revision ||
        freshCloud.mutationId != old.mutationId ||
        freshCloud.isDeleted != old.isDeleted ||
        freshCloud.schemaVersion != old.schemaVersion ||
        freshCloud.updatedAt != old.updatedAt) {
      throw StateError(
        'Cloud version changed or resolution is not allowed. Refresh and try again.',
      );
    }
    final cloud = freshCloud;
    ensureActive();
    // The resolution transaction runs under the conflict repository's
    // lifecycle admission and drain tracking (QA-C09 Phase 2). The
    // ensureActive checks below keep the approved abort-on-close semantics
    // (OD-2): an interrupted resolution rolls back instead of committing.
    return _conflicts.runConflictOperation(
      (db) => db.transaction<TaskConflictResolutionResult>((txn) async {
        ensureActive();
        final id = reviewed.taskId;
        final current = await _conflicts.readSnapshotInTransaction(
          txn,
          taskId: id,
          expectedMutationId: reviewed.localSnapshot.conflict.mutationId,
        );
        if (!reviewed.localSnapshot.matches(current)) {
          throw StateError('Local version changed. Refresh and try again.');
        }
        final comparison = TaskConflictComparison(
          localSnapshot: current,
          cloudRecord: cloud,
          fetchedAt: reviewed.fetchedAt,
        );
        if (!comparison.allowsResolution(resolution)) {
          throw StateError('Resolution is no longer allowed.');
        }
        final metaRows = await txn.query(
          'task_sync_metadata',
          where: 'task_id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (metaRows.length != 1) throw StateError('Missing sync metadata.');
        final meta = metaRows.single;
        final revision = meta['cloud_revision'] as int;
        if (revision != current.conflict.baseRevision ||
            revision > cloud.revision ||
            (meta['is_deleted'] == 1 && !cloud.isDeleted) ||
            (revision == cloud.revision &&
                (meta['cloud_mutation_id'] != cloud.mutationId ||
                    (meta['is_deleted'] == 1) != cloud.isDeleted))) {
          throw StateError('Local sync metadata is inconsistent.');
        }
        ensureActive();

        // The conflicting head prevents sync from claiming or downloading this
        // task until this transaction commits. Only this task's queue is removed.
        final removed = await txn.delete(
          'task_sync_outbox',
          where: 'task_id = ?',
          whereArgs: [id],
        );
        if (removed != current.unresolvedOperationCount) {
          throw StateError('Outbox changed.');
        }
        final changed = await txn.update(
          'task_sync_metadata',
          {
            'cloud_revision': cloud.revision,
            'cloud_updated_at': cloud.updatedAt.toUtc().toIso8601String(),
            'cloud_mutation_id': cloud.mutationId,
            'is_deleted': cloud.isDeleted ? 1 : 0,
          },
          where: 'task_id = ? AND cloud_revision = ?',
          whereArgs: [id, revision],
        );
        if (changed != 1) throw StateError('Sync metadata changed.');

        int queued = 0;
        String? newId;
        switch (resolution) {
          case TaskConflictResolution.keepLocal:
            // Existing Firestore createdAt is immutable. Keep all other local fields.
            final data = _taskData(
              current.localTask!,
              createdAt: cloud.task!.createdAt,
            );
            await _saveTask(txn, data);
            await _outbox.enqueueUpsert(txn: txn, taskData: data);
            queued = 1;
            break;
          case TaskConflictResolution.confirmDeletion:
            await txn.delete('tasks', where: 'id = ?', whereArgs: [id]);
            await _outbox.enqueueDelete(txn: txn, taskId: id);
            queued = 1;
            break;
          case TaskConflictResolution.useCloud:
            await _applyCloud(txn, cloud);
            break;
          case TaskConflictResolution.keepBoth:
          case TaskConflictResolution.saveLocalAsNew:
            await _applyCloud(txn, cloud);
            final copyId = const Uuid().v4();
            final existing = await txn.query(
              'task_sync_metadata',
              where: 'task_id = ?',
              whereArgs: [copyId],
              limit: 1,
            );
            final existingQueue = await txn.query(
              'task_sync_outbox',
              where: 'task_id = ?',
              whereArgs: [copyId],
              limit: 1,
            );
            if (existing.isNotEmpty || existingQueue.isNotEmpty) {
              throw StateError('New task identity collision.');
            }
            final data = _taskData(current.localTask!, id: copyId);
            await txn.insert(
              'tasks',
              data,
              conflictAlgorithm: ConflictAlgorithm.abort,
            );
            await _outbox.enqueueUpsert(txn: txn, taskData: data);
            newId = copyId;
            queued = 1;
            break;
        }
        ensureActive(); // Throwing here rolls back all SQLite writes.
        return TaskConflictResolutionResult(
          taskId: id,
          resolution: resolution,
          queuedOperations: queued,
          newTaskId: newId,
        );
      }),
    );
  }

  Future<void> _applyCloud(Transaction txn, CloudTaskRecord cloud) async {
    if (cloud.isDeleted) {
      await txn.delete('tasks', where: 'id = ?', whereArgs: [cloud.id]);
    } else {
      await _saveTask(txn, _taskData(cloud.task!));
    }
  }

  Future<void> _saveTask(Transaction txn, Map<String, Object?> data) async {
    final updated = await txn.update(
      'tasks',
      data,
      where: 'id = ?',
      whereArgs: [data['id']],
    );
    if (updated == 0) {
      await txn.insert(
        'tasks',
        data,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
  }

  Map<String, Object?> _taskData(
    Task task, {
    String? id,
    DateTime? createdAt,
  }) => {
    'id': id ?? task.id,
    'title': task.title,
    'description': task.description,
    'priority': task.priority.name,
    'status': task.status.name,
    'created_at': (createdAt ?? task.createdAt).toUtc().toIso8601String(),
    'due_date': task.dueDate?.toUtc().toIso8601String(),
    'completed_at': task.completedAt?.toUtc().toIso8601String(),
  };
}
