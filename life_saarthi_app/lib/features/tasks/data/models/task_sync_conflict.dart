import 'task.dart';

enum TaskConflictOperation { upsert, delete }

class TaskSyncConflict {
  const TaskSyncConflict({
    required this.sequenceId,
    required this.mutationId,
    required this.taskId,
    required this.operation,
    required this.baseRevision,
    required this.createdAt,
    required this.localTaskTitle,
    required this.localTaskExists,
    required this.unresolvedOperationCount,
    this.lastError,
  });
  final int sequenceId;
  final String mutationId;
  final String taskId;
  final TaskConflictOperation operation;
  final int baseRevision;
  final DateTime createdAt;
  final String? localTaskTitle;
  final bool localTaskExists;
  final int unresolvedOperationCount;
  final String? lastError;
  bool get isLocalDeleted => !localTaskExists;
  bool get hasDependentOperations => unresolvedOperationCount > 1;
  int get dependentOperationCount =>
      unresolvedOperationCount > 0 ? unresolvedOperationCount - 1 : 0;
  bool get isUpsertConflict => operation == TaskConflictOperation.upsert;
  bool get isDeleteConflict => operation == TaskConflictOperation.delete;
  String get displayTitle {
    final title = localTaskTitle;
    if (title != null && title.trim().isNotEmpty) return title;
    return isLocalDeleted
        ? 'Locally deleted task'
        : 'Task synchronization conflict';
  }
}

class TaskLocalConflictSnapshot {
  const TaskLocalConflictSnapshot({
    required this.conflict,
    required this.localTask,
    required this.latestSequenceId,
    required this.latestMutationId,
  });
  final TaskSyncConflict conflict;
  final Task? localTask;
  final int latestSequenceId;
  final String latestMutationId;
  String get taskId => conflict.taskId;
  bool get isLocalDeleted => localTask == null;
  bool get hasLocalTask => localTask != null;
  int get unresolvedOperationCount => conflict.unresolvedOperationCount;

  // All normal local edits append a unique outbox mutation atomically.
  bool matches(TaskLocalConflictSnapshot other) =>
      taskId == other.taskId &&
      conflict.sequenceId == other.conflict.sequenceId &&
      conflict.mutationId == other.conflict.mutationId &&
      conflict.baseRevision == other.conflict.baseRevision &&
      conflict.operation == other.conflict.operation &&
      latestSequenceId == other.latestSequenceId &&
      latestMutationId == other.latestMutationId &&
      unresolvedOperationCount == other.unresolvedOperationCount &&
      isLocalDeleted == other.isLocalDeleted;
}
