import 'cloud_task_record.dart';
import 'task.dart';
import 'task_sync_conflict.dart';

enum TaskConflictCloudState { active, deleted, missing }

enum TaskConflictResolution {
  keepLocal,
  useCloud,
  keepBoth,
  saveLocalAsNew,
  confirmDeletion,
}

class TaskConflictComparison {
  const TaskConflictComparison({
    required this.localSnapshot,
    required this.cloudRecord,
    required this.fetchedAt,
  });
  final TaskLocalConflictSnapshot localSnapshot;
  final CloudTaskRecord? cloudRecord;
  final DateTime fetchedAt;
  String get taskId => localSnapshot.taskId;
  Task? get localTask => localSnapshot.localTask;
  bool get isLocalDeleted => localSnapshot.isLocalDeleted;
  int get baseRevision => localSnapshot.conflict.baseRevision;
  Task? get cloudTask => cloudRecord?.task;
  int? get cloudRevision => cloudRecord?.revision;
  TaskConflictCloudState get cloudState {
    final record = cloudRecord;
    if (record == null) return TaskConflictCloudState.missing;
    return record.isDeleted
        ? TaskConflictCloudState.deleted
        : TaskConflictCloudState.active;
  }

  bool get isCloudDeleted => cloudState == TaskConflictCloudState.deleted;
  bool get isCloudMissing => cloudState == TaskConflictCloudState.missing;
  bool get hasUnexpectedCloudRevision {
    final revision = cloudRevision;
    if (revision == null) return false;
    return revision < baseRevision ||
        (cloudState == TaskConflictCloudState.active &&
            revision == baseRevision);
  }

  List<TaskConflictResolution> get availableResolutions {
    if (isCloudMissing ||
        hasUnexpectedCloudRevision ||
        cloudRecord?.id != taskId) {
      return const [];
    }
    switch (cloudState) {
      case TaskConflictCloudState.active:
        return isLocalDeleted
            ? const [
                TaskConflictResolution.confirmDeletion,
                TaskConflictResolution.useCloud,
              ]
            : const [
                TaskConflictResolution.keepLocal,
                TaskConflictResolution.useCloud,
                TaskConflictResolution.keepBoth,
              ];
      case TaskConflictCloudState.deleted:
        return isLocalDeleted
            ? const [TaskConflictResolution.useCloud]
            : const [
                TaskConflictResolution.saveLocalAsNew,
                TaskConflictResolution.useCloud,
              ];
      case TaskConflictCloudState.missing:
        return const [];
    }
  }

  bool get canResolve => availableResolutions.isNotEmpty;
  bool allowsResolution(TaskConflictResolution resolution) =>
      availableResolutions.contains(resolution);
}
