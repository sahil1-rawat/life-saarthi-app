import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_bulk_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_bulk_actions.dart';

class _FakeNotifier extends TaskNotifier {
  Completer<void>? gate;
  int calls = 0;
  @override
  Future<List<Task>> build() async => [
    for (final id in ['Alpha', 'Beta'])
      Task(
        id: id,
        title: id,
        priority: TaskPriority.medium,
        status: TaskStatus.pending,
        createdAt: DateTime.utc(2026),
      ),
  ];
  @override
  Future<TaskBulkResult> runBulk(
    Future<TaskBulkResult> Function(TaskBulkRepository) action,
  ) async {
    calls++;
    await gate?.future;
    return const TaskBulkResult();
  }
}

Future<void> _mount(
  WidgetTester tester,
  _FakeNotifier notifier,
  Widget child,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [taskNotifierProvider.overrideWith(() => notifier)],
      child: MaterialApp(home: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('bulk progress preserves the selected task position', (
    tester,
  ) async {
    final notifier = _FakeNotifier()..gate = Completer<void>();
    await _mount(
      tester,
      notifier,
      const BulkTaskSelectionScreen(initialId: 'Alpha'),
    );
    final task = find.text('Alpha');
    final before = tester.getRect(task);
    await tester.tap(find.text('Update selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High priority'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.getRect(task), before);
    notifier.gate!.complete();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
  testWidgets('bulk add shows parsed count and enables valid input', (
    tester,
  ) async {
    final notifier = _FakeNotifier();
    await _mount(tester, notifier, const BulkAddTasksScreen());
    expect(find.text('0 tasks detected (max 100)'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('bulk-task-input')),
      'Alpha\n\n Beta',
    );
    await tester.pumpAndSettle();
    expect(find.text('2 tasks detected (max 100)'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Add 2 tasks');
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    expect(notifier.calls, 0);
  });
  testWidgets(
    'selection starts with long-pressed ID and search clears selection',
    (tester) async {
      final notifier = _FakeNotifier();
      await _mount(
        tester,
        notifier,
        const BulkTaskSelectionScreen(initialId: 'Alpha'),
      );
      expect(find.text('1 selected'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Beta');
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      await tester.tap(find.text('Select all shown'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(notifier.calls, 0);
    },
  );
  testWidgets('delete all confirmation cancellation performs no write', (
    tester,
  ) async {
    final notifier = _FakeNotifier();
    await _mount(tester, notifier, const Scaffold(body: DeleteAllTasksTile()));
    await tester.tap(find.text('Delete all tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all tasks?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(notifier.calls, 0);
    expect(find.text('Delete all tasks?'), findsNothing);
  });
}
