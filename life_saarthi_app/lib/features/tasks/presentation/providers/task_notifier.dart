import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../core/services/time_service.dart';
import '../../data/models/task.dart';
import '../../data/repositories/task_repository.dart';
import 'task_repository_provider.dart';
import 'task_bulk_repository_provider.dart';
import '../../data/repositories/task_bulk_repository.dart';

final taskNotifierProvider = AsyncNotifierProvider<TaskNotifier, List<Task>>(
  TaskNotifier.new,
);

// Per-task mutation state.
final taskMutationProvider = StateProvider.family<bool, String>(
  (ref, taskId) => false,
);

class TaskNotifier extends AsyncNotifier<List<Task>> {
  TaskRepository get _repository => ref.read(taskRepositoryProvider);
  int _stateRevision = 0;
  int _refreshRequestId = 0;
  bool _bulkRunning = false;
  int _singleOperations = 0;

  Future<void> _runSingle(Future<void> Function() action) async {
    if (_bulkRunning) {
      throw StateError('Bulk task operation in progress.');
    }
    _singleOperations++;
    try {
      await action();
    } finally {
      _singleOperations--;
    }
  }

  Future<TaskBulkResult> runBulk(
    Future<TaskBulkResult> Function(TaskBulkRepository) action,
  ) async {
    if (!ref.mounted ||
        !state.hasValue ||
        _bulkRunning ||
        _singleOperations > 0) {
      throw StateError('Another task operation is in progress.');
    }
    _bulkRunning = true;
    try {
      final result = await action(ref.read(taskBulkRepositoryProvider));
      if (!ref.mounted || result.changedCount == 0) {
        return result;
      }
      // Merge the committed changes immediately. Invalidate older refreshes.
      final current = state.value;
      if (current != null) {
        final saved = {for (final task in result.saved) task.id: task};
        _setTasks([
          for (final task in current)
            if (!result.deletedIds.contains(task.id))
              saved.remove(task.id) ?? task,
          ...saved.values,
        ]);
      }
      // Refresh after commit to incorporate concurrent cloud downloads.
      // A failed refresh does not mean the bulk write failed.
      try {
        await refreshTasks();
      } catch (_) {
        return result.withRefreshWarning();
      }
      return result;
    } finally {
      _bulkRunning = false;
    }
  }

  @override
  Future<List<Task>> build() async {
    final repository = ref.watch(taskRepositoryProvider);

    return repository.getTasks();
  }

  // CHANGED:
  // Reload tasks from SQLite without recreating the provider.
  //
  // This is used by pull-to-refresh and other places
  // that need the latest local database state.
  void _setTasks(List<Task> tasks) {
    _stateRevision++;
    state = AsyncData(tasks);
  }

  Future<void> refreshTasks() async {
    final revision = _stateRevision;
    final requestId = ++_refreshRequestId;

    try {
      final tasks = await _repository.getTasks();

      if (!ref.mounted ||
          revision != _stateRevision ||
          requestId != _refreshRequestId) {
        return;
      }

      _setTasks(tasks);
    } catch (error, stackTrace) {
      if (ref.mounted &&
          revision == _stateRevision &&
          requestId == _refreshRequestId &&
          !state.hasValue) {
        state = AsyncError(error, stackTrace);
      }

      rethrow;
    }
  }

  Future<void> addTask(Task task) => _runSingle(() => _addTask(task));

  Future<void> _addTask(Task task) async {
    await _repository.insertTask(task);

    // The write committed. If the session was disposed while the write was
    // in flight, stop before touching provider state (QA-C01).
    if (!ref.mounted) return;

    final currentTasks = state.requireValue;

    _setTasks([...currentTasks, task]);
  }

  Future<void> updateTask(Task updatedTask) =>
      _runSingle(() => _updateTask(updatedTask));

  Future<void> _updateTask(Task updatedTask) async {
    final mutationState = ref.read(
      taskMutationProvider(updatedTask.id).notifier,
    );

    if (mutationState.state) return;

    mutationState.state = true;

    try {
      await _repository.updateTask(updatedTask);

      // The write committed. If the session was disposed while the write was
      // in flight, stop before touching provider state (QA-C01).
      if (!ref.mounted) return;

      final currentTasks = state.requireValue;

      _setTasks(
        currentTasks.map((task) {
          return task.id == updatedTask.id ? updatedTask : task;
        }).toList(),
      );
    } finally {
      // Only reset the mutation flag while the session is alive; the flag's
      // element is disposed together with the container (QA-C01).
      if (ref.mounted) {
        mutationState.state = false;
      }
    }
  }

  Future<void> toggleTask(Task task) => _runSingle(() => _toggleTask(task));

  Future<void> _toggleTask(Task task) async {
    final mutationState = ref.read(taskMutationProvider(task.id).notifier);

    if (mutationState.state) return;

    final updatedTask = task.isCompleted
        ? task.copyWith(status: TaskStatus.pending, clearCompletedAt: true)
        : task.copyWith(
            status: TaskStatus.completed,
            completedAt: TimeService.instance.nowUtc,
          );

    mutationState.state = true;

    try {
      await _repository.updateTask(updatedTask);

      // The write committed. If the session was disposed while the write was
      // in flight, stop before touching provider state (QA-C01).
      if (!ref.mounted) return;

      final currentTasks = state.requireValue;

      _setTasks(
        currentTasks.map((item) {
          return item.id == updatedTask.id ? updatedTask : item;
        }).toList(),
      );
    } finally {
      // Only reset the mutation flag while the session is alive; the flag's
      // element is disposed together with the container (QA-C01).
      if (ref.mounted) {
        mutationState.state = false;
      }
    }
  }

  Future<void> deleteTask(String id) => _runSingle(() => _deleteTask(id));

  Future<void> _deleteTask(String id) async {
    final mutationState = ref.read(taskMutationProvider(id).notifier);

    if (mutationState.state) return;

    mutationState.state = true;

    try {
      await _repository.deleteTask(id);

      // The write committed. If the session was disposed while the write was
      // in flight, stop before touching provider state (QA-C01).
      if (!ref.mounted) return;

      final currentTasks = state.requireValue;

      _setTasks(currentTasks.where((task) => task.id != id).toList());
    } finally {
      // Only reset the mutation flag while the session is alive; the flag's
      // element is disposed together with the container (QA-C01).
      if (ref.mounted) {
        mutationState.state = false;
      }
    }
  }
}
