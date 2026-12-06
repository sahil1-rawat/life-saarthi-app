import '../models/task_conflict_comparison.dart';
import '../repositories/remote_task_repository.dart';
import '../repositories/task_sync_conflict_repository.dart';

class TaskConflictComparisonService {
  const TaskConflictComparisonService({
    required TaskSyncConflictRepository conflictRepository,
    required RemoteTaskRepository remoteRepository,
  }) : _conflictRepository = conflictRepository,
       _remoteRepository = remoteRepository;
  final TaskSyncConflictRepository _conflictRepository;
  final RemoteTaskRepository _remoteRepository;

  Future<TaskConflictComparison> fetchComparison({
    required String taskId,
    required String expectedMutationId,
  }) async {
    final initial = await _conflictRepository.getLocalSnapshot(
      taskId: taskId,
      expectedMutationId: expectedMutationId,
    );
    final cloud = await _remoteRepository.fetchTask(taskId);
    final fetchedAt = DateTime.now().toUtc();
    if (cloud != null && cloud.id != taskId) {
      throw StateError('Cloud task identity mismatch.');
    }
    final current = await _conflictRepository.getLocalSnapshot(
      taskId: taskId,
      expectedMutationId: expectedMutationId,
    );
    if (!initial.matches(current)) {
      throw StateError('Local task changed. Refresh the comparison.');
    }
    return TaskConflictComparison(
      localSnapshot: current,
      cloudRecord: cloud,
      fetchedAt: fetchedAt,
    );
  }
}
