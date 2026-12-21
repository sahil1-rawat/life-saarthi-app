import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/login_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/registration_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/widgets/profile_name_widgets.dart';
import 'package:life_saarthi_app/features/insights/presentation/insights_screen.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insight_card.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/task_details_screen.dart';
import 'package:life_saarthi_app/features/tasks/presentation/task_screen.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_bulk_actions.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_filter_bottom_sheet.dart';
import 'package:life_saarthi_app/features/tasks/utils/task_date_utils.dart';
import 'package:life_saarthi_app/features/tasks/utils/task_sort_utils.dart';

import '../features/tasks/fakes/fake_task_repository.dart';

final _longTask = Task(
  id: 'long-task',
  title: 'Prepare a responsive layout',
  description: List.filled(
    18,
    'Keep all task information readable while the final action stays reachable.',
  ).join('\n\n'),
  priority: TaskPriority.high,
  status: TaskStatus.pending,
  createdAt: DateTime.utc(2026, 12, 8),
);

void _setViewport(
  WidgetTester tester,
  Size size, {
  EdgeInsets system = EdgeInsets.zero,
  double keyboard = 0,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = FakeViewPadding(
    left: system.left,
    right: system.right,
    top: system.top,
    bottom: system.bottom,
  );
  tester.view.padding = FakeViewPadding(
    left: system.left,
    right: system.right,
    top: system.top,
    bottom: math.max(0, system.bottom - keyboard),
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
}

Future<void> _mount(
  WidgetTester tester,
  Widget home, {
  required FakeTaskRepository repository,
  double textScale = 2,
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [taskRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.darkTheme
            : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectReachable(WidgetTester tester, Finder action) {
  expect(action.hitTestable(), findsOneWidget);
  final rect = tester.getRect(action);
  final view = tester.view;
  expect(rect.left, greaterThanOrEqualTo(view.padding.left));
  expect(
    rect.right,
    lessThanOrEqualTo(view.physicalSize.width - view.padding.right),
  );
  expect(rect.top, greaterThanOrEqualTo(view.padding.top));
  expect(
    rect.bottom,
    lessThanOrEqualTo(
      view.physicalSize.height -
          math.max(view.padding.bottom, view.viewInsets.bottom),
    ),
  );
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  for (final bottom in [0.0, 24.0, 48.0]) {
    testWidgets(
      'task details toggles both statuses with a $bottom bottom inset',
      (tester) async {
        const size = Size(320, 580);
        _setViewport(
          tester,
          size,
          system: EdgeInsets.fromLTRB(24, 18, 28, bottom),
        );
        final repository = FakeTaskRepository(initialTasks: [_longTask]);
        await _mount(
          tester,
          TaskDetailsScreen(task: _longTask),
          repository: repository,
          brightness: bottom == 48 ? Brightness.dark : Brightness.light,
        );
        final description = find.text('Description');
        await tester.scrollUntilVisible(description.hitTestable(), 120);
        expect(description.hitTestable(), findsOneWidget);
        for (final (label, expectedStatus) in [
          ('Mark as Complete', TaskStatus.completed),
          ('Mark as Pending', TaskStatus.pending),
        ]) {
          final action = find.widgetWithText(FilledButton, label);
          await tester.scrollUntilVisible(action, 350);
          await tester.pumpAndSettle();
          _expectReachable(tester, action);
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect((await repository.getTasks()).single.status, expectedStatus);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('filter actions fit above system bars in short landscape', (
    tester,
  ) async {
    _setViewport(
      tester,
      const Size(480, 270),
      system: const EdgeInsets.fromLTRB(24, 12, 32, 24),
    );
    await _mount(
      tester,
      const TaskScreen(),
      repository: FakeTaskRepository(initialTasks: [_longTask]),
    );
    await tester.tap(find.byTooltip('Filter tasks'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final clear = find.widgetWithText(OutlinedButton, 'Clear all');
    final apply = find.widgetWithText(FilledButton, 'Apply');
    _expectReachable(tester, clear);
    _expectReachable(tester, apply);
    await tester.tap(clear);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.byType(TaskFilterBottomSheet), findsNothing);
  });

  testWidgets('edit sheet saves a task above the keyboard in landscape', (
    tester,
  ) async {
    _setViewport(
      tester,
      const Size(480, 320),
      system: const EdgeInsets.fromLTRB(24, 12, 32, 48),
      keyboard: 136,
    );
    final repository = FakeTaskRepository(initialTasks: [_longTask]);
    await _mount(
      tester,
      TaskDetailsScreen(task: _longTask),
      repository: repository,
    );
    await tester.tap(find.byTooltip('Edit task'));
    await tester.pumpAndSettle();
    final title = _field('Task title');
    await tester.ensureVisible(title);
    await tester.enterText(title, 'Updated task');
    await tester.pumpAndSettle();
    _expectReachable(tester, title);
    final save = find.widgetWithText(FilledButton, 'Save Changes');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    _expectReachable(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect((await repository.getTasks()).single.title, 'Updated task');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bulk selection can reach its delete action with a short keyboard viewport',
    (tester) async {
      _setViewport(
        tester,
        const Size(480, 300),
        system: const EdgeInsets.fromLTRB(24, 12, 32, 24),
        keyboard: 150,
      );
      await _mount(
        tester,
        BulkTaskSelectionScreen(initialId: _longTask.id),
        repository: FakeTaskRepository(initialTasks: [_longTask]),
      );
      expect(tester.takeException(), isNull);
      final delete = find.widgetWithText(FilledButton, 'Delete');
      await tester.scrollUntilVisible(
        delete,
        64,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      _expectReachable(tester, delete);
      await tester.tap(delete);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      await tester.ensureVisible(cancel);
      await tester.pump();
      _expectReachable(tester, cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'insight cards display complete labels at 320 pixels and 2× text',
    (tester) async {
      _setViewport(
        tester,
        const Size(320, 580),
        system: const EdgeInsets.fromLTRB(24, 18, 28, 48),
      );
      await _mount(
        tester,
        const InsightsScreen(),
        repository: FakeTaskRepository(initialTasks: [_longTask]),
      );
      expect(tester.takeException(), isNull);
      final label = find.text('Total Tasks');
      expect(
        find.ancestor(of: label, matching: find.byType(InsightCard)),
        findsOneWidget,
      );
      final paragraph = tester.widget<Text>(label);
      expect(paragraph.maxLines, isNull);
      expect(tester.getRect(label).left, greaterThan(24));
    },
  );

  testWidgets('task list and Add Task menu stay reachable with system bars', (
    tester,
  ) async {
    const size = Size(320, 580);
    const system = EdgeInsets.fromLTRB(24, 18, 28, 48);
    _setViewport(tester, size, system: system);
    final tasks = [
      for (var i = 0; i < 5; i++)
        Task(
          id: 'task-$i',
          title: 'Task $i',
          priority: TaskPriority.low,
          status: TaskStatus.pending,
          createdAt: _longTask.createdAt.subtract(Duration(days: i)),
          dueDate: _longTask.createdAt.add(Duration(days: i)),
        ),
    ];
    final repository = FakeTaskRepository(initialTasks: tasks);
    await _mount(tester, const TaskScreen(), repository: repository);
    final list = find.byType(Scrollable);
    final last = TaskSortUtils.sortSmart(tasks).last;
    final lastTile = find.widgetWithText(ListTile, last.title);
    await tester.scrollUntilVisible(lastTile, 160, scrollable: list);
    final scrollPosition = tester.state<ScrollableState>(list).position;
    scrollPosition.jumpTo(scrollPosition.maxScrollExtent);
    await tester.pumpAndSettle();
    final add = find.byType(FloatingActionButton);
    _expectReachable(tester, lastTile);
    _expectReachable(tester, add);
    expect(tester.getRect(lastTile).bottom, lessThan(tester.getRect(add).top));
    final date = find.descendant(
      of: lastTile,
      matching: find.text(TaskDateUtils.formatTaskDueDate(last)),
    );
    expect(tester.widget<Text>(date).maxLines, isNull);
    final toggle = find.descendant(
      of: lastTile,
      matching: find.byTooltip('Mark complete'),
    );
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.tap(lastTile);
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(add);
    await tester.pumpAndSettle();
    final single = find.widgetWithText(ListTile, 'Add single task');
    _expectReachable(tester, single);
    await tester.tap(single);
    await tester.pumpAndSettle();
    _setViewport(tester, size, system: system, keyboard: 210);
    final title = _field('Task title');
    await tester.enterText(title, 'Added from the sheet');
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Add Task');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    _expectReachable(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect((await repository.getTasks()).last.title, 'Added from the sheet');
    expect(tester.takeException(), isNull);
  });

  testWidgets('task details error retry stays tappable in short landscape', (
    tester,
  ) async {
    _setViewport(
      tester,
      const Size(480, 230),
      system: const EdgeInsets.fromLTRB(24, 12, 32, 48),
    );
    final repository = FakeTaskRepository(initialTasks: [_longTask])
      ..shouldFailGetTasks = true;
    await _mount(
      tester,
      TaskDetailsScreen(task: _longTask),
      repository: repository,
    );
    final retry = find.widgetWithText(OutlinedButton, 'Try Again');
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    _expectReachable(tester, retry);
    repository.shouldFailGetTasks = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text(_longTask.title), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-out routes can scroll to their actions with large text', (
    tester,
  ) async {
    _setViewport(
      tester,
      const Size(320, 560),
      system: const EdgeInsets.fromLTRB(24, 18, 28, 48),
      keyboard: 200,
    );
    var navigations = 0;
    void navigate() => navigations++;
    final repository = FakeTaskRepository();
    for (final (screen, label) in [
      (
        LoginScreen(onCreateAccount: navigate, onForgotPassword: navigate),
        'Forgot password?',
      ),
      (RegistrationScreen(onSignIn: navigate), 'Sign in'),
      (ForgotPasswordScreen(onSignIn: navigate), 'Back to sign in'),
      (const EmailVerificationScreen(email: 'person@example.test'), 'Sign out'),
    ]) {
      await _mount(tester, screen, repository: repository);
      final action = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((widget) => widget is TextButton),
      );
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      _expectReachable(tester, action);
      if (screen is! EmailVerificationScreen) {
        await tester.tap(action);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }
    expect(navigations, 3);
  });

  testWidgets('profile dialog saves above the keyboard in landscape', (
    tester,
  ) async {
    const size = Size(520, 336);
    const system = EdgeInsets.fromLTRB(24, 12, 32, 48);
    _setViewport(tester, size, system: system);
    String? saved;
    await _mount(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ProfileNameEditor(
                  initialName: 'Existing Name',
                  onSave: (value) async => saved = value,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
      repository: FakeTaskRepository(),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final name = _field('Full name');
    await tester.ensureVisible(name);
    await tester.enterText(name, 'New Name');
    _setViewport(tester, size, system: system, keyboard: 144);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    final save = find.widgetWithText(FilledButton, 'Save name');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    _expectReachable(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, 'New Name');
    expect(tester.takeException(), isNull);
  });
}
