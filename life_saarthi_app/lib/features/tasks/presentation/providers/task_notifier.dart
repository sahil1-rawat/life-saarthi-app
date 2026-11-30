import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../core/services/time_service.dart';
import '../../data/models/task.dart';
import '../../data/repositories/task_repository.dart';
import 'task_repository_provider.dart';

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

      if (revision != _stateRevision || requestId != _refreshRequestId) {
        return;
      }

      _setTasks(tasks);
    } catch (error, stackTrace) {
      if (revision == _stateRevision &&
          requestId == _refreshRequestId &&
          !state.hasValue) {
        state = AsyncError(error, stackTrace);
      }

      rethrow;
    }
  }

  Future<void> addTask(Task task) async {
    await _repository.insertTask(task);

    final currentTasks = state.requireValue;

    _setTasks([...currentTasks, task]);
  }

  Future<void> updateTask(Task updatedTask) async {
    final mutationState = ref.read(
      taskMutationProvider(updatedTask.id).notifier,
    );

    if (mutationState.state) return;

    mutationState.state = true;

    try {
      await _repository.updateTask(updatedTask);

      final currentTasks = state.requireValue;

      _setTasks(
        currentTasks.map((task) {
          return task.id == updatedTask.id ? updatedTask : task;
        }).toList(),
      );
    } finally {
      mutationState.state = false;
    }
  }

  Future<void> toggleTask(Task task) async {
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

      final currentTasks = state.requireValue;

      _setTasks(
        currentTasks.map((item) {
          return item.id == updatedTask.id ? updatedTask : item;
        }).toList(),
      );
    } finally {
      mutationState.state = false;
    }
  }

  Future<void> deleteTask(String id) async {
    final mutationState = ref.read(taskMutationProvider(id).notifier);

    if (mutationState.state) return;

    mutationState.state = true;

    try {
      await _repository.deleteTask(id);

      final currentTasks = state.requireValue;

      _setTasks(currentTasks.where((task) => task.id != id).toList());
    } finally {
      mutationState.state = false;
    }
  }
}
