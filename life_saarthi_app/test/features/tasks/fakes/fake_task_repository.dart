import 'dart:async';

import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';

class FakeTaskRepository implements TaskRepository {
  FakeTaskRepository({List<Task> initialTasks = const []})
    : _tasks = List<Task>.of(initialTasks);

  final List<Task> _tasks;
  bool shouldFailInsert = false;
  bool shouldFailGetTasks = false;
  bool shouldFailUpdate = false;

  // QA-C02: per-method call counters so tests can assert that a retry is
  // read-only and that repeated taps do not launch duplicate operations.
  int getTasksCalls = 0;
  int insertTaskCalls = 0;
  int updateTaskCalls = 0;
  int deleteTaskCalls = 0;

  // When true, a write paused at one of the gates below throws after the
  // gate completes. Used to simulate a genuine repository failure (for
  // example a database error at commit time) while the write is in flight.
  bool failGatedWrites = false;

  Completer<void>? getTasksGate;
  Completer<void>? insertTaskGate;
  Completer<void>? updateTaskGate;
  Completer<void>? deleteTaskGate;

  void _checkGatedWriteResult() {
    if (failGatedWrites) {
      throw Exception('Database write failed during shutdown');
    }
  }

  @override
  Future<List<Task>> getTasks() async {
    getTasksCalls++;

    if (shouldFailGetTasks) {
      throw Exception('Database read failed');
    }

    final snapshot = List<Task>.of(_tasks);

    final gate = getTasksGate;

    if (gate != null) {
      await gate.future;
    }

    return snapshot;
  }

  @override
  Future<void> insertTask(Task task) async {
    insertTaskCalls++;

    if (shouldFailInsert) {
      throw Exception('Database insert failed');
    }

    final insertGate = insertTaskGate;
    if (insertGate != null) {
      await insertGate.future;
      _checkGatedWriteResult();
    }

    final index = _tasks.indexWhere((item) => item.id == task.id);

    if (index == -1) {
      _tasks.add(task);
    } else {
      _tasks[index] = task;
    }
  }

  @override
  Future<void> updateTask(Task task) async {
    updateTaskCalls++;

    if (shouldFailUpdate) {
      throw Exception('Database update failed');
    }

    final updateGate = updateTaskGate;
    if (updateGate != null) {
      await updateGate.future;
      _checkGatedWriteResult();
    }

    final index = _tasks.indexWhere((item) => item.id == task.id);

    if (index != -1) {
      _tasks[index] = task;
    }
  }

  @override
  Future<void> deleteTask(String id) async {
    deleteTaskCalls++;

    final deleteGate = deleteTaskGate;
    if (deleteGate != null) {
      await deleteGate.future;
      _checkGatedWriteResult();
    }

    _tasks.removeWhere((task) => task.id == id);
  }
}
