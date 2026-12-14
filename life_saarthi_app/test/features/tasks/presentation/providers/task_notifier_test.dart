import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';

import '../../fakes/fake_task_repository.dart';

Task createTask({
  required String id,
  String title = 'Test task',
  TaskStatus status = TaskStatus.pending,
  DateTime? completedAt,
}) {
  return Task(
    id: id,
    title: title,
    priority: TaskPriority.medium,
    status: status,
    createdAt: DateTime.utc(2026, 11, 24),
    completedAt: completedAt,
  );
}

void main() {
  group('TaskNotifier', () {
    late FakeTaskRepository repository;
    late ProviderContainer container;

    setUp(() {
      repository = FakeTaskRepository();

      container = ProviderContainer(
        overrides: [taskRepositoryProvider.overrideWithValue(repository)],
      );

      addTearDown(container.dispose);
    });

    TaskNotifier notifier() {
      return container.read(taskNotifierProvider.notifier);
    }

    List<Task> currentTasks() {
      return container.read(taskNotifierProvider).requireValue;
    }

    // TEST 1: Empty repository
    test('Should load an empty task list', () async {
      final tasks = await container.read(taskNotifierProvider.future);

      expect(tasks, isEmpty);
      expect(container.read(taskNotifierProvider).hasValue, isTrue);
    });

    // TEST 2: Existing tasks
    test('Should load existing tasks', () async {
      await repository.insertTask(createTask(id: 'A'));
      await repository.insertTask(createTask(id: 'B'));

      final tasks = await container.read(taskNotifierProvider.future);

      expect(tasks, hasLength(2));
      expect(tasks.map((task) => task.id), unorderedEquals(['A', 'B']));
    });

    // TEST 3: Add task
    test('Should add a new task', () async {
      await container.read(taskNotifierProvider.future);

      final task = createTask(id: 'A');

      await notifier().addTask(task);

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.id, 'A');

      final savedTasks = await repository.getTasks();

      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'A');
    });

    // TEST 4: Update task
    test('Should update an existing task', () async {
      final task = createTask(id: 'A');

      await repository.insertTask(task);
      await container.read(taskNotifierProvider.future);

      final updatedTask = task.copyWith(
        title: 'Updated task',
        priority: TaskPriority.high,
      );

      await notifier().updateTask(updatedTask);

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.title, 'Updated task');
      expect(currentTasks().single.priority, TaskPriority.high);

      final savedTasks = await repository.getTasks();

      expect(savedTasks.single.title, 'Updated task');
      expect(savedTasks.single.priority, TaskPriority.high);
    });

    // TEST 5: Complete task
    test('Should complete a pending task', () async {
      final task = createTask(id: 'A');

      await repository.insertTask(task);
      await container.read(taskNotifierProvider.future);

      await notifier().toggleTask(task);

      final completedTask = currentTasks().single;

      expect(completedTask.status, TaskStatus.completed);
      expect(completedTask.completedAt, isNotNull);
      expect(completedTask.completedAt!.isUtc, isTrue);

      final savedTasks = await repository.getTasks();

      expect(savedTasks.single.status, TaskStatus.completed);
      expect(savedTasks.single.completedAt, completedTask.completedAt);
    });

    // TEST 6: Reopen task
    test('Should reopen a completed task', () async {
      final task = createTask(
        id: 'A',
        status: TaskStatus.completed,
        completedAt: DateTime.utc(2026, 11, 24),
      );

      await repository.insertTask(task);
      await container.read(taskNotifierProvider.future);

      await notifier().toggleTask(task);

      final reopenedTask = currentTasks().single;

      expect(reopenedTask.status, TaskStatus.pending);
      expect(reopenedTask.completedAt, isNull);

      final savedTasks = await repository.getTasks();

      expect(savedTasks.single.status, TaskStatus.pending);
      expect(savedTasks.single.completedAt, isNull);
    });

    // TEST 7: Delete task
    test('Should delete the selected task', () async {
      await repository.insertTask(createTask(id: 'A'));
      await repository.insertTask(createTask(id: 'B'));

      await container.read(taskNotifierProvider.future);

      await notifier().deleteTask('A');

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.id, 'B');

      final savedTasks = await repository.getTasks();

      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'B');
    });

    // TEST 8: Refresh tasks
    test('Should refresh tasks from repository', () async {
      await repository.insertTask(createTask(id: 'A'));

      await container.read(taskNotifierProvider.future);

      expect(currentTasks(), hasLength(1));

      await repository.insertTask(createTask(id: 'B'));

      await notifier().refreshTasks();

      expect(currentTasks(), hasLength(2));
      expect(
        currentTasks().map((task) => task.id),
        unorderedEquals(['A', 'B']),
      );
    });
    test('Should preserve tasks during concurrent additions', () async {
      // Arrange
      await repository.insertTask(createTask(id: 'A'));

      await container.read(taskNotifierProvider.future);

      final taskB = createTask(id: 'B');
      final taskC = createTask(id: 'C');

      // Act
      await Future.wait([notifier().addTask(taskB), notifier().addTask(taskC)]);

      // Assert repository data
      final savedTasks = await repository.getTasks();

      expect(
        savedTasks.map((task) => task.id),
        unorderedEquals(['A', 'B', 'C']),
      );

      // Assert Riverpod state
      expect(
        currentTasks().map((task) => task.id),
        unorderedEquals(['A', 'B', 'C']),
      );
    });
    test('Should preserve concurrent task updates', () async {
      final taskA = createTask(id: 'A');
      final taskB = createTask(id: 'B');

      await repository.insertTask(taskA);
      await repository.insertTask(taskB);

      await container.read(taskNotifierProvider.future);

      await Future.wait([
        notifier().updateTask(taskA.copyWith(title: 'Updated A')),
        notifier().updateTask(taskB.copyWith(title: 'Updated B')),
      ]);

      expect(
        currentTasks().map((task) => task.title),
        unorderedEquals(['Updated A', 'Updated B']),
      );
    });
    test('Should preserve concurrent task completions', () async {
      final taskA = createTask(id: 'A');
      final taskB = createTask(id: 'B');

      await repository.insertTask(taskA);
      await repository.insertTask(taskB);

      await container.read(taskNotifierProvider.future);

      await Future.wait([
        notifier().toggleTask(taskA),
        notifier().toggleTask(taskB),
      ]);

      expect(currentTasks(), hasLength(2));

      expect(currentTasks().every((task) => task.isCompleted), isTrue);

      expect(currentTasks().every((task) => task.completedAt != null), isTrue);
    });
    test('Should preserve concurrent task deletions', () async {
      await repository.insertTask(createTask(id: 'A'));
      await repository.insertTask(createTask(id: 'B'));
      await repository.insertTask(createTask(id: 'C'));

      await container.read(taskNotifierProvider.future);

      await Future.wait([
        notifier().deleteTask('A'),
        notifier().deleteTask('B'),
      ]);

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.id, 'C');

      final savedTasks = await repository.getTasks();

      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'C');
    });
    test('Should preserve existing tasks when insertion fails', () async {
      // Arrange
      await repository.insertTask(createTask(id: 'A'));

      await container.read(taskNotifierProvider.future);

      repository.shouldFailInsert = true;

      // Act and assert
      await expectLater(
        notifier().addTask(createTask(id: 'B')),
        throwsA(isA<Exception>()),
      );

      // Verify existing state
      expect(container.read(taskNotifierProvider).hasError, isFalse);

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.id, 'A');

      // Verify repository data
      final savedTasks = await repository.getTasks();

      expect(savedTasks, hasLength(1));
      expect(savedTasks.single.id, 'A');
    });
    test('Should preserve new tasks during refresh', () async {
      // Arrange
      await repository.insertTask(createTask(id: 'A'));

      await container.read(taskNotifierProvider.future);

      final gate = Completer<void>();
      repository.getTasksGate = gate;

      // Start refresh with old snapshot
      final refreshFuture = notifier().refreshTasks();

      try {
        // Add a new task while refresh is paused
        await notifier().addTask(createTask(id: 'B'));

        expect(currentTasks(), hasLength(2));
      } finally {
        // Allow refresh to finish
        repository.getTasksGate = null;
        gate.complete();
        await refreshFuture;
      }

      // Verify repository
      final savedTasks = await repository.getTasks();

      expect(savedTasks.map((task) => task.id), unorderedEquals(['A', 'B']));

      // Verify notifier state
      expect(
        currentTasks().map((task) => task.id),
        unorderedEquals(['A', 'B']),
      );
    });
    test('Should preserve existing tasks when refresh fails', () async {
      // Arrange
      await repository.insertTask(createTask(id: 'A'));

      await container.read(taskNotifierProvider.future);

      repository.shouldFailGetTasks = true;

      // Act
      await expectLater(notifier().refreshTasks(), throwsA(isA<Exception>()));

      // Assert
      expect(container.read(taskNotifierProvider).hasError, isFalse);

      expect(currentTasks(), hasLength(1));
      expect(currentTasks().single.id, 'A');
    });
  });

  // QA-C01: Task mutation shutdown safety.
  //
  // Each regression pauses an accepted repository write, disposes the
  // session container mid-write to simulate sign-out, then releases the
  // write. The committed row must survive in the repository, and the
  // caller's Future must complete without a StateError. A post-disposal
  // StateError means the notifier published state or reset the per-task
  // mutation flag after the container was torn down.
  group('TaskNotifier shutdown safety (QA-C01)', () {
    ({FakeTaskRepository repository, ProviderContainer container})
    createSession() {
      final repository = FakeTaskRepository();
      final container = ProviderContainer(
        overrides: [taskRepositoryProvider.overrideWithValue(repository)],
      );
      return (repository: repository, container: container);
    }

    test('committed toggle survives disposal without caller error', () async {
      final session = createSession();
      final repository = session.repository;
      final container = session.container;

      final task = createTask(id: 'A');
      await repository.insertTask(task);
      await container.read(taskNotifierProvider.future);

      final writeGate = Completer<void>();
      repository.updateTaskGate = writeGate;

      final toggle = container
          .read(taskNotifierProvider.notifier)
          .toggleTask(task);

      // Let the accepted write reach the paused repository call.
      await Future<void>.delayed(Duration.zero);

      // Sign-out disposes the session container while the write is in flight.
      container.dispose();

      // Release the accepted write; the repository commits the completed task.
      writeGate.complete();

      // The caller must not receive a StateError: the write already committed.
      await expectLater(toggle, completes);

      // The committed write survives persistence.
      final saved = await repository.getTasks();
      expect(saved.single.status, TaskStatus.completed);
      expect(saved.single.completedAt, isNotNull);
    });

    test('committed update survives disposal without caller error', () async {
      final session = createSession();
      final repository = session.repository;
      final container = session.container;

      final task = createTask(id: 'A');
      await repository.insertTask(task);
      await container.read(taskNotifierProvider.future);

      final writeGate = Completer<void>();
      repository.updateTaskGate = writeGate;

      final updated = task.copyWith(title: 'Renamed before sign-out');
      final update = container
          .read(taskNotifierProvider.notifier)
          .updateTask(updated);

      await Future<void>.delayed(Duration.zero);
      container.dispose();
      writeGate.complete();

      await expectLater(update, completes);

      final saved = await repository.getTasks();
      expect(saved.single.title, 'Renamed before sign-out');
    });

    test('committed delete survives disposal without caller error', () async {
      final session = createSession();
      final repository = session.repository;
      final container = session.container;

      await repository.insertTask(createTask(id: 'A'));
      await repository.insertTask(createTask(id: 'B'));
      await container.read(taskNotifierProvider.future);

      final writeGate = Completer<void>();
      repository.deleteTaskGate = writeGate;

      final delete = container
          .read(taskNotifierProvider.notifier)
          .deleteTask('A');

      await Future<void>.delayed(Duration.zero);
      container.dispose();
      writeGate.complete();

      await expectLater(delete, completes);

      final saved = await repository.getTasks();
      expect(saved.map((item) => item.id).toList(), ['B']);
    });

    test('committed add survives disposal without caller error', () async {
      final session = createSession();
      final repository = session.repository;
      final container = session.container;

      await container.read(taskNotifierProvider.future);

      final writeGate = Completer<void>();
      repository.insertTaskGate = writeGate;

      final task = createTask(id: 'A');
      final add = container.read(taskNotifierProvider.notifier).addTask(task);

      await Future<void>.delayed(Duration.zero);
      container.dispose();
      writeGate.complete();

      await expectLater(add, completes);

      final saved = await repository.getTasks();
      expect(saved.map((item) => item.id).toList(), ['A']);
    });

    test(
      'genuine repository failure during disposal reaches the caller without StateError',
      () async {
        final session = createSession();
        final repository = session.repository;
        final container = session.container;

        final task = createTask(id: 'A');
        await repository.insertTask(task);
        await container.read(taskNotifierProvider.future);

        final writeGate = Completer<void>();
        repository.updateTaskGate = writeGate;

        final toggle = container
            .read(taskNotifierProvider.notifier)
            .toggleTask(task);

        // Let the accepted write reach the paused repository call.
        await Future<void>.delayed(Duration.zero);

        // Sign-out disposes the session container while the write is in flight.
        container.dispose();

        // The database then fails the write at commit time. The caller must
        // receive the genuine repository error, never a disposed-state
        // StateError, and the task must remain unchanged.
        repository.failGatedWrites = true;
        writeGate.complete();

        await expectLater(toggle, throwsA(isA<Exception>()));

        final saved = await repository.getTasks();
        expect(saved.single.status, TaskStatus.pending);
        expect(saved.single.completedAt, isNull);
      },
    );

    test(
      'failed toggle while mounted resets the mutation flag and preserves state',
      () async {
        final session = createSession();
        final repository = session.repository;
        final container = session.container;

        final task = createTask(id: 'A');
        await repository.insertTask(task);
        await container.read(taskNotifierProvider.future);

        repository.shouldFailUpdate = true;

        await expectLater(
          container.read(taskNotifierProvider.notifier).toggleTask(task),
          throwsA(isA<Exception>()),
        );

        // The live-session finally clause must still reset the per-task
        // mutation flag so a later retry is not blocked.
        expect(container.read(taskMutationProvider('A')), isFalse);

        // Published state and persistence both keep the original task.
        expect(container.read(taskNotifierProvider).hasError, isFalse);
        expect(
          container.read(taskNotifierProvider).requireValue.single.status,
          TaskStatus.pending,
        );

        final saved = await repository.getTasks();
        expect(saved.single.status, TaskStatus.pending);
      },
    );

    test(
      'a disposed session write cannot leak into a replacement session',
      () async {
        final previous = createSession();
        final previousRepository = previous.repository;

        final task = createTask(id: 'A');
        await previousRepository.insertTask(task);
        await previous.container.read(taskNotifierProvider.future);

        final writeGate = Completer<void>();
        previousRepository.updateTaskGate = writeGate;

        final toggle = previous.container
            .read(taskNotifierProvider.notifier)
            .toggleTask(task);

        await Future<void>.delayed(Duration.zero);

        // Sign-out disposes the first session container.
        previous.container.dispose();

        // A replacement session signs in with its own container and storage.
        final replacement = createSession();
        await replacement.repository.insertTask(createTask(id: 'B'));
        final replacementTasks = await replacement.container.read(
          taskNotifierProvider.future,
        );

        // The replacement session is unaffected by the disposed session.
        expect(replacementTasks.map((item) => item.id).toList(), ['B']);

        // Release the old session's write; it commits only in the old storage.
        writeGate.complete();
        await expectLater(toggle, completes);

        final oldSaved = await previousRepository.getTasks();
        expect(oldSaved.single.status, TaskStatus.completed);

        final replacementSaved = await replacement.repository.getTasks();
        expect(replacementSaved.map((item) => item.id).toList(), ['B']);

        replacement.container.dispose();
      },
    );
  });
}
