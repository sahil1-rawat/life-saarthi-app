import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/cloud_task_record.dart';
import '../models/task.dart';
import '../models/task_cloud_page.dart';

// Result of a remote synchronization operation.
enum RemoteMutationStatus { applied, alreadyApplied, conflict, nothingToDelete }

class RemoteMutationResult {
  const RemoteMutationResult({
    required this.status,
    required this.cloudRevision,
    this.cloudRecord,
  });

  final RemoteMutationStatus status;

  final int cloudRevision;

  // Available when the transaction reads an
  // existing committed cloud record.
  final CloudTaskRecord? cloudRecord;

  bool get isConflict => status == RemoteMutationStatus.conflict;

  bool get isSuccessful =>
      status == RemoteMutationStatus.applied ||
      status == RemoteMutationStatus.alreadyApplied ||
      status == RemoteMutationStatus.nothingToDelete;
}

class RemoteTaskRepository {
  RemoteTaskRepository({
    required String userId,
    required FirebaseFirestore firestore,
  }) : _userId = userId,
       _firestore = firestore {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(userId)) {
      throw ArgumentError('Invalid user ID.');
    }
  }

  final String _userId;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _tasksCollection {
    return _firestore.collection('users').doc(_userId).collection('tasks');
  }

  // =========================================
  // READ ALL CLOUD RECORDS
  // =========================================

  Future<List<CloudTaskRecord>> fetchTasks() async {
    final snapshot = await _tasksCollection.get(
      const GetOptions(source: Source.server),
    );

    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Cloud task snapshot is not committed.');
    }

    return snapshot.docs
        .map(CloudTaskRecord.fromDocument)
        .toList(growable: false);
  }

  // Incremental server-only page. The explicit document ID order makes
  // pagination deterministic when timestamps are identical.
  Future<TaskCloudPage> fetchTasksPage({
    Timestamp? fromInclusive,
    TaskCloudCursor? after,
    required int pageSize,
  }) async {
    if (pageSize < 1 || pageSize > 500) {
      throw ArgumentError.value(pageSize, 'pageSize');
    }
    Query<Map<String, dynamic>> query = _tasksCollection;
    if (fromInclusive != null) {
      query = query.where('updatedAt', isGreaterThanOrEqualTo: fromInclusive);
    }
    query = query.orderBy('updatedAt').orderBy(FieldPath.documentId);
    if (after != null) {
      query = query.startAfter([after.updatedAt, after.id]);
    }
    final snapshot = await query
        .limit(pageSize)
        .get(const GetOptions(source: Source.server));
    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Cloud task snapshot is not committed.');
    }
    final docs = snapshot.docs;
    return TaskCloudPage(
      records: docs.map(CloudTaskRecord.fromDocument).toList(growable: false),
      lastCursor: docs.isEmpty
          ? null
          : TaskCloudCursor(
              updatedAt: docs.last.data()['updatedAt'] as Timestamp,
              id: docs.last.id,
            ),
    );
  }

  // =========================================
  // READ A SINGLE CLOUD RECORD
  // =========================================

  Future<CloudTaskRecord?> fetchTask(String taskId) async {
    _validateTaskId(taskId);

    final snapshot = await _tasksCollection
        .doc(taskId)
        .get(const GetOptions(source: Source.server));

    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Cloud task snapshot is not committed.');
    }

    if (!snapshot.exists) return null;

    return CloudTaskRecord.fromDocument(snapshot);
  }

  // =========================================
  // CREATE OR UPDATE
  // =========================================

  Future<RemoteMutationResult> upsertTask({
    required Task task,
    required int baseRevision,
    required String mutationId,
  }) async {
    _validateMutation(
      taskId: task.id,
      baseRevision: baseRevision,
      mutationId: mutationId,
    );

    final document = _tasksCollection.doc(task.id);

    return _firestore.runTransaction<RemoteMutationResult>((transaction) async {
      final snapshot = await transaction.get(document);

      final CloudTaskRecord? existingRecord = snapshot.exists
          ? CloudTaskRecord.fromDocument(snapshot)
          : null;

      final currentRevision = existingRecord?.revision ?? 0;

      // A previous attempt may have succeeded
      // before its response reached the device.
      if (existingRecord != null && existingRecord.mutationId == mutationId) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.alreadyApplied,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      // Deleted tasks cannot be resurrected.
      if (existingRecord?.isDeleted == true) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.conflict,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      // Prevent overwriting newer cloud changes.
      if (currentRevision != baseRevision) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.conflict,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      final nextRevision = currentRevision + 1;

      final data = CloudTaskRecord.activeTaskData(
        task: task,
        revision: nextRevision,
        mutationId: mutationId,
      );

      // Preserve the original cloud creation time.
      if (snapshot.exists) {
        data['createdAt'] = snapshot.data()!['createdAt'];
      }

      transaction.set(document, data);

      return RemoteMutationResult(
        status: RemoteMutationStatus.applied,
        cloudRevision: nextRevision,
      );
    });
  }

  // =========================================
  // SOFT DELETE
  // =========================================

  Future<RemoteMutationResult> deleteTask({
    required String taskId,
    required int baseRevision,
    required String mutationId,
  }) async {
    _validateMutation(
      taskId: taskId,
      baseRevision: baseRevision,
      mutationId: mutationId,
    );

    final document = _tasksCollection.doc(taskId);

    return _firestore.runTransaction<RemoteMutationResult>((transaction) async {
      final snapshot = await transaction.get(document);

      // No cloud document exists.
      if (!snapshot.exists) {
        return RemoteMutationResult(
          status: baseRevision == 0
              ? RemoteMutationStatus.nothingToDelete
              : RemoteMutationStatus.conflict,
          cloudRevision: 0,
        );
      }

      final existingRecord = CloudTaskRecord.fromDocument(snapshot);

      final currentRevision = existingRecord.revision;

      if (existingRecord.mutationId == mutationId) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.alreadyApplied,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      if (existingRecord.isDeleted) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.conflict,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      if (currentRevision != baseRevision) {
        return RemoteMutationResult(
          status: RemoteMutationStatus.conflict,
          cloudRevision: currentRevision,
          cloudRecord: existingRecord,
        );
      }

      final nextRevision = currentRevision + 1;

      final data = CloudTaskRecord.deletedTaskData(
        revision: nextRevision,
        mutationId: mutationId,
      );

      // Full replacement removes task content.
      // Do not use merge: true here.
      transaction.set(document, data);

      return RemoteMutationResult(
        status: RemoteMutationStatus.applied,
        cloudRevision: nextRevision,
      );
    });
  }

  // =========================================
  // INPUT VALIDATION
  // =========================================

  void _validateTaskId(String taskId) {
    // Supports legacy timestamp IDs and UUID v4.
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(taskId)) {
      throw ArgumentError('Invalid task ID.');
    }
  }

  void _validateMutation({
    required String taskId,
    required int baseRevision,
    required String mutationId,
  }) {
    _validateTaskId(taskId);

    if (baseRevision < 0) {
      throw ArgumentError('Base revision cannot be negative.');
    }

    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(mutationId)) {
      throw ArgumentError('Invalid mutation ID.');
    }
  }
}
