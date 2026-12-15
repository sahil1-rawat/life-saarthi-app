import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/data/models/cloud_task_record.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task_conflict_comparison.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task_sync_conflict.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_conflict_resolution_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_conflict_controller.dart';
import 'package:life_saarthi_app/features/tasks/presentation/screens/task_conflicts_screen.dart';

final _date = DateTime.utc(2026, 1, 1);
const _id = 'test-task';
const _mutation = '11111111111111111111111111111111';

Task _task(String title) => Task(
  id: _id,
  title: title,
  description: null,
  priority: TaskPriority.high,
  status: TaskStatus.pending,
  createdAt: _date,
  dueDate: null,
  completedAt: null,
);

class _Cloud implements CloudTaskRecord {
  @override
  Task get task => _task('Cloud test version');
  @override
  String get id => _id;
  @override
  int get revision => 2;
  @override
  String get mutationId => '22222222222222222222222222222222';
  @override
  DateTime get updatedAt => _date;
  @override
  int get schemaVersion => 1;
  @override
  bool get isDeleted => false;
}

class _FakeController implements TaskConflictController {
  bool resolved = false;
  bool failFetch = false;
  bool failResolve = false;
  int resolveCalls = 0;
  TaskConflictResolution? selected;
  Completer<TaskConflictComparison>? pendingFetch;

  final conflict = TaskSyncConflict(
    sequenceId: 1,
    mutationId: _mutation,
    taskId: _id,
    operation: TaskConflictOperation.upsert,
    baseRevision: 1,
    createdAt: _date,
    localTaskTitle: 'Local test version',
    localTaskExists: true,
    unresolvedOperationCount: 1,
  );

  TaskConflictComparison get comparison => TaskConflictComparison(
    localSnapshot: TaskLocalConflictSnapshot(
      conflict: conflict,
      localTask: _task('Local test version'),
      latestSequenceId: 1,
      latestMutationId: _mutation,
    ),
    cloudRecord: _Cloud(),
    fetchedAt: _date,
  );

  @override
  Future<List<TaskSyncConflict>> getConflicts() async =>
      resolved ? [] : [conflict];

  @override
  Future<TaskConflictComparison> fetchComparison(
    TaskSyncConflict conflict,
  ) async {
    if (failFetch) {
      throw StateError('Simulated network failure');
    }
    final pending = pendingFetch;
    if (pending != null) {
      return pending.future;
    }
    return comparison;
  }

  @override
  Future<TaskConflictResolutionResult> resolve(
    TaskConflictComparison reviewed,
    TaskConflictResolution resolution,
  ) async {
    resolveCalls++;
    selected = resolution;
    if (failResolve) {
      throw StateError('Simulated stale or offline resolution');
    }
    resolved = true;
    return TaskConflictResolutionResult(
      taskId: _id,
      resolution: resolution,
      queuedOperations: resolution == TaskConflictResolution.useCloud ? 0 : 1,
    );
  }

  @override
  Future<void> close() async {}
}

Future<void> _mount(WidgetTester tester, _FakeController controller) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [taskConflictControllerProvider.overrideWithValue(controller)],
      child: const MaterialApp(home: TaskConflictsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Local test version'));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  final button = find.widgetWithText(OutlinedButton, label);
  await tester.scrollUntilVisible(
    button,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('comparison displays reviewed local and cloud versions', (
    tester,
  ) async {
    final controller = _FakeController();
    await _mount(tester, controller);
    await _open(tester);
    expect(find.text('Local base revision: 1'), findsOneWidget);
    expect(find.text('Cloud revision: 2'), findsOneWidget);
    expect(find.text('Local test version'), findsOneWidget);
    // The second version may be below the initial viewport.
    await tester.scrollUntilVisible(
      find.text('Cloud test version'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cloud test version'), findsOneWidget);
    expect(controller.resolveCalls, 0);
  });

  testWidgets('cancel confirmation does not call resolution', (tester) async {
    final controller = _FakeController();
    await _mount(tester, controller);
    await _open(tester);
    await _choose(tester, 'Use cloud version');
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(controller.resolveCalls, 0);
    expect(controller.resolved, isFalse);
    expect(
      find.widgetWithText(OutlinedButton, 'Use cloud version'),
      findsOneWidget,
    );
  });

  testWidgets('failed comparison offers refresh and preserves conflict', (
    tester,
  ) async {
    final controller = _FakeController()..failFetch = true;
    await _mount(tester, controller);
    await _open(tester);
    expect(
      find.textContaining('Unable to load a current comparison'),
      findsOneWidget,
    );
    expect(controller.resolveCalls, 0);
    controller.failFetch = false;
    await tester.tap(find.byTooltip('Refresh conflicts'));
    await tester.pumpAndSettle();
    await _open(tester);
    expect(find.text('Cloud revision: 2'), findsOneWidget);
  });

  testWidgets('failed resolution requires fresh comparison', (tester) async {
    final controller = _FakeController()..failResolve = true;
    await _mount(tester, controller);
    await _open(tester);
    await _choose(tester, 'Keep my changes');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Resolution not completed'), findsOneWidget);
    expect(controller.resolveCalls, 1);
    expect(controller.resolved, isFalse);
    expect(
      find.widgetWithText(OutlinedButton, 'Keep my changes'),
      findsNothing,
    );
    await tester.tap(find.byTooltip('Refresh conflicts'));
    await tester.pumpAndSettle();
    expect(find.text('Local test version'), findsOneWidget);
  });

  testWidgets('successful resolution reloads conflict list', (tester) async {
    final controller = _FakeController();
    await _mount(tester, controller);
    await _open(tester);
    await _choose(tester, 'Use cloud version');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(controller.resolveCalls, 1);
    expect(controller.selected, TaskConflictResolution.useCloud);
    expect(find.text('No unresolved conflicts.'), findsOneWidget);
    expect(find.text('Cloud version accepted locally.'), findsOneWidget);
  });

  testWidgets('late comparison response after screen disposal is safe', (
    tester,
  ) async {
    final controller = _FakeController();
    await _mount(tester, controller);
    final pending = Completer<TaskConflictComparison>();
    controller.pendingFetch = pending;
    await tester.tap(find.text('Local test version'));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    pending.complete(controller.comparison);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(controller.resolveCalls, 0);
  });
}
