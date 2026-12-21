import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/time_service.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_figures_provider.dart';
import 'package:life_saarthi_app/app/app_shell.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/profile_providers.dart';
import 'package:life_saarthi_app/features/dashboard/presentation/dashboard_screen.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/add_finance_account_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/add_finance_category_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_categories_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_type_tile.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_icon_picker.dart';
import 'package:life_saarthi_app/features/insights/presentation/insights_screen.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insight_card.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insights_empty_state.dart';
import 'package:life_saarthi_app/features/more/presentation/more_screen.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_sync_queue_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_sync_engine.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_sync_session.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_controller.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_status_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/task_screen.dart';

import '../features/finance/data/repositories/finance_account_repository_test.dart'
    show makeAccount;
import '../features/tasks/fakes/fake_task_repository.dart';

class _AccountRepository extends Fake implements FinanceAccountRepository {
  _AccountRepository([Iterable<FinanceAccount> accounts = const []])
    : accounts = accounts.toList();

  final List<FinanceAccount> accounts;
  int reads = 0;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    reads++;
    return List.of(accounts);
  }

  @override
  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    accounts.add(account);
    return account;
  }
}

class _PendingTasks extends FakeTaskRepository {
  final initialRead = Completer<List<Task>>();

  @override
  Future<List<Task>> getTasks() => initialRead.future;
}

class _IdleTaskEngine extends Fake implements TaskSyncEngine {
  @override
  Duration get remainingRetryDelay => Duration.zero;
}

class _CategoryRepository extends Fake implements FinanceCategoryRepository {
  _CategoryRepository(this.name);

  final String name;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    FinanceCategory(
      id: 'shared-id',
      name: name,
      type: FinanceCategoryType.expense,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  ];

  @override
  Future<FinanceCategoryInitializationResult>
  initializeDefaultCategories() async =>
      FinanceCategoryInitializationResult({});
}

class _TestTaskSession extends Fake implements TaskSyncSession {
  @override
  final TaskSyncEngine engine = _IdleTaskEngine();
}

ProviderContainer _container(
  _AccountRepository accounts, {
  _CategoryRepository? categories,
  FakeTaskRepository? tasks,
  Future<int> Function(String)? readBalance,
}) => ProviderContainer.test(
  overrides: [
    taskRepositoryProvider.overrideWithValue(tasks ?? FakeTaskRepository()),
    profileAccountProvider.overrideWith((ref) => Stream.value(null)),
    taskSyncSessionProvider.overrideWithValue(_TestTaskSession()),
    taskSyncStatusProvider.overrideWith(
      (ref) async => const TaskSyncQueueSummary(
        pendingCount: 0,
        inFlightCount: 0,
        conflictCount: 0,
        blockedCount: 0,
        eligibleCount: 0,
      ),
    ),
    financeAccountRepositoryProvider.overrideWithValue(accounts),
    if (readBalance != null)
      financeCurrentBalanceProvider.overrideWith((_, id) => readBalance(id)),
    if (categories != null)
      financeCategoryRepositoryProvider.overrideWithValue(categories),
    financeAccountClockProvider.overrideWithValue(
      () => DateTime.utc(2026, 12, 8, 12),
    ),
  ],
);

Future<GlobalKey<NavigatorState>> _mount(
  WidgetTester tester,
  ProviderContainer container, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Future<void> Function()? onSignOut,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey(container),
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      // Match the authenticated scope's Navigator and back-button delegation.
      home: UncontrolledProviderScope(
        container: container,
        child: NavigatorPopHandler<Object?>(
          onPopWithResult: (result) => navigator.currentState?.maybePop(result),
          child: Navigator(
            key: navigator,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => AppShell(
                email: 'account@example.test',
                onSignOut: onSignOut ?? () async {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return navigator;
}

Finder _destination(String label) => find.byWidgetPredicate(
  (widget) => widget is NavigationDestination && widget.label == label,
);

String _selected(WidgetTester tester) {
  final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
  return (bar.destinations[bar.selectedIndex] as NavigationDestination).label;
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(_destination(label));
  await tester.pumpAndSettle();
  expect(_selected(tester), label);
}

Future<void> _openFinance(WidgetTester tester) async {
  final shortcut = find.text('Open Finance');
  await tester.scrollUntilVisible(
    shortcut,
    220,
    scrollable: find
        .descendant(
          of: find.byType(DashboardScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(shortcut);
  await tester.pumpAndSettle();
  expect(find.text('Note'), findsNothing);
  expect(find.text('Ask Saarthi'), findsNothing);
  expect(find.text('Your day, guided simply.'), findsNothing);
  expect(shortcut.hitTestable(), findsOneWidget);
  await tester.tap(shortcut);
  await tester.pumpAndSettle();
}

Future<void> _openAdd(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add Account'));
  await tester.pumpAndSettle();
  expect(find.byType(AddFinanceAccountScreen), findsOneWidget);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Insights waits for its first task read before showing empty state',
    (tester) async {
      final tasks = _PendingTasks();
      final container = _container(_AccountRepository(), tasks: tasks);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );

      expect(find.bySemanticsLabel('Loading insights'), findsOneWidget);
      expect(find.byType(InsightsEmptyState), findsNothing);
      tasks.initialRead.complete([]);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Loading insights'), findsNothing);
      expect(find.byType(InsightsEmptyState), findsOneWidget);
    },
  );
  testWidgets(
    'a replacement session resets category search and view preferences',
    (tester) async {
      Future<void> open(String name) async {
        final container = _container(
          _AccountRepository(),
          categories: _CategoryRepository(name),
        );
        await container
            .read(financeCategoryInitializationProvider.notifier)
            .retry();
        await _mount(tester, container);
        await _select(tester, 'Finance');
        await tester.tap(find.byTooltip('Categories'));
        await tester.pumpAndSettle();
      }

      await open('First private category');
      final list = find.byTooltip('List view');
      await tester.ensureVisible(list);
      await tester.tap(list);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Income (0)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Archived'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search categories'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search categories'),
        'first private',
      );
      await tester.pumpAndSettle();

      await open('Second private category');
      expect(find.text('first private'), findsNothing);
      expect(find.text('First private category'), findsNothing);
      expect(find.byTooltip('Clear search'), findsNothing);
      expect(find.text('Second private category'), findsOneWidget);
      for (final label in ['Grid view', 'Expenses (1)', 'Active']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(label)),
          isSemantics(isSelected: true),
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'session tabs share refreshed local tasks and More confirms sign-out',
    (tester) async {
      final now = DateTime.now();
      final today = Task(
        id: 'today',
        title: 'Today fixture task',
        priority: TaskPriority.medium,
        status: TaskStatus.pending,
        createdAt: now,
        dueDate: now,
      );
      final old = Task(
        id: 'older',
        title: 'Older fixture task',
        priority: TaskPriority.medium,
        status: TaskStatus.pending,
        createdAt: now.subtract(const Duration(days: 15)),
      );
      final tasks = FakeTaskRepository(initialTasks: [today, old]);
      final container = _container(_AccountRepository(), tasks: tasks);
      var signOuts = 0;
      final navigator = await _mount(
        tester,
        container,
        mode: ThemeMode.dark,
        onSignOut: () async {
          signOuts++;
        },
      );
      final focus = find.text(today.title);
      await tester.scrollUntilVisible(
        focus,
        180,
        scrollable: find
            .descendant(
              of: find.byType(DashboardScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(focus, findsOneWidget);

      await _select(tester, 'Tasks');
      expect(find.text(today.title), findsOneWidget);
      await tasks.updateTask(
        today.copyWith(status: TaskStatus.completed, completedAt: now),
      );
      await container.read(taskNotifierProvider.notifier).refreshTasks();
      await _select(tester, 'Insights');
      String metric(String label) => tester
          .widget<InsightCard>(
            find.byWidgetPredicate(
              (widget) => widget is InsightCard && widget.label == label,
            ),
          )
          .value;
      expect(metric('Total Tasks'), '1');
      expect(metric('Completed'), '1');
      await tester.tap(find.text('7 Days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 Days').last);
      await tester.pumpAndSettle();
      expect(metric('Total Tasks'), '2');
      expect(metric('Completed'), '1');

      await _select(tester, 'More');
      final signOut = find.text('Sign out');
      final moreScroll = find
          .descendant(
            of: find.byType(MoreScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> openSignOut() async {
        await tester.scrollUntilVisible(signOut, 160, scrollable: moreScroll);
        await tester.tap(signOut);
        await tester.pumpAndSettle();
      }

      await openSignOut();
      expect(
        Navigator.of(tester.element(find.text('Sign out?'))),
        same(navigator.currentState),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(signOuts, 0);
      await openSignOut();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(signOuts, 1);
    },
  );

  testWidgets(
    'search Back dismisses focus and Accounts round trip keeps only view preferences',
    (tester) async {
      final first = _container(
        _AccountRepository(),
        categories: _CategoryRepository('First category'),
      );
      await first.read(financeCategoryInitializationProvider.notifier).retry();
      await _mount(tester, first);
      await _select(tester, 'Finance');
      Future<void> open() async {
        await tester.tap(find.byTooltip('Categories'));
        await tester.pumpAndSettle();
      }

      await open();
      final list = find.byTooltip('List view');
      await tester.ensureVisible(list);
      await tester.tap(list);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search categories'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search categories');
      await tester.ensureVisible(search);
      await tester.enterText(search, 'first');
      await tester.pumpAndSettle();
      await _back(tester);
      expect(find.byType(FinanceCategoriesScreen), findsOneWidget);
      expect(find.text('first'), findsOneWidget);
      await _back(tester);
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
      await open();
      expect(find.byTooltip('Clear search'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('List view')),
        isSemantics(isSelected: true),
      );
    },
  );

  testWidgets(
    'Add Category and its modal routes use the authenticated Navigator',
    (tester) async {
      final container = _container(
        _AccountRepository(),
        categories: _CategoryRepository('Existing category'),
      );
      await container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      final navigator = await _mount(tester, container);
      await _select(tester, 'Finance');
      await tester.tap(find.byTooltip('Categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add Category'));
      await tester.pumpAndSettle();
      final form = tester.element(find.byType(AddFinanceCategoryScreen));
      expect(Navigator.of(form), same(navigator.currentState));
      expect(ProviderScope.containerOf(form, listen: false), same(container));
      await tester.tap(find.text('Choose icon'));
      await tester.pumpAndSettle();
      final picker = tester.element(find.byType(FinanceCategoryIconPicker));
      expect(Navigator.of(picker), same(navigator.currentState));
      expect(ProviderScope.containerOf(picker, listen: false), same(container));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Gifts'));
      await tester.pumpAndSettle();
      await _back(tester);
      final dialog = tester.element(find.text('Discard changes?'));
      expect(Navigator.of(dialog), same(navigator.currentState));
      await tester.tap(find.widgetWithText(FilledButton, 'Discard changes'));
      await tester.pumpAndSettle();
      expect(find.byType(FinanceCategoriesScreen), findsOneWidget);
      await _back(tester);
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Categories opens in the session Navigator and uses its categories',
    (tester) async {
      final accounts = _AccountRepository([makeAccount('wallet')]);
      final first = _container(
        accounts,
        categories: _CategoryRepository('First category'),
      );
      await first.read(financeCategoryInitializationProvider.notifier).retry();
      final navigator = await _mount(tester, first);
      await _select(tester, 'Finance');
      await tester.tap(find.byTooltip('Categories'));
      await tester.pumpAndSettle();
      final screen = tester.element(find.byType(FinanceCategoriesScreen));
      expect(Navigator.of(screen), same(navigator.currentState));
      expect(ProviderScope.containerOf(screen, listen: false), same(first));
      expect(find.text('First category'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
      expect(_selected(tester), 'Finance');
      expect(accounts.reads, 1);
      await _openAdd(tester);
      await _back(tester);
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);

      final second = _container(
        _AccountRepository(),
        categories: _CategoryRepository('Second category'),
      );
      await second.read(financeCategoryInitializationProvider.notifier).retry();
      await _mount(tester, second);
      await _select(tester, 'Finance');
      await tester.tap(find.byTooltip('Categories'));
      await tester.pumpAndSettle();
      expect(find.text('First category'), findsNothing);
      expect(find.text('Second category'), findsOneWidget);
      await _back(tester);
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
    },
  );

  testWidgets('all five destinations select the matching screen', (
    tester,
  ) async {
    await _mount(tester, _container(_AccountRepository()));
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.destinations.cast<NavigationDestination>().map((d) => d.label), [
      'Home',
      'Tasks',
      'Finance',
      'Insights',
      'More',
    ]);
    expect(_selected(tester), 'Home');
    expect(find.byType(DashboardScreen), findsOneWidget);

    for (final (label, screen) in [
      ('Tasks', TaskScreen),
      ('Finance', FinanceAccountsScreen),
      ('Insights', InsightsScreen),
      ('More', MoreScreen),
      ('Home', DashboardScreen),
    ]) {
      await _select(tester, label);
      expect(find.byType(screen), findsOneWidget);
      if (label == 'More') {
        expect(find.text('account@example.test'), findsOneWidget);
      }
    }
  });

  testWidgets('Home shortcut selects Finance without pushing another route', (
    tester,
  ) async {
    final navigator = await _mount(tester, _container(_AccountRepository()));
    await _openFinance(tester);
    expect(_selected(tester), 'Finance');
    expect(find.byType(FinanceAccountsScreen), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);

    await _back(tester);
    expect(_selected(tester), 'Home');
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('Finance reuses the loaded account state when changing tabs', (
    tester,
  ) async {
    final repository = _AccountRepository([
      makeAccount('first', name: 'Saved account'),
    ]);
    var balanceReads = 0;
    final container = _container(
      repository,
      readBalance: (_) async {
        balanceReads++;
        return 100;
      },
    );
    await _mount(tester, container);
    await _select(tester, 'Finance');
    final state = container.read(financeAccountNotifierProvider);
    expect(find.text('Saved account'), findsOneWidget);
    final screen = tester.state(find.byType(FinanceAccountsScreen));
    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(FinanceAccountsScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    await _select(tester, 'Tasks');
    await _select(tester, 'Finance');
    expect(tester.state(find.byType(FinanceAccountsScreen)), same(screen));
    expect(
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(FinanceAccountsScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position,
      same(position),
    );
    expect(container.read(financeAccountNotifierProvider), same(state));
    expect(repository.reads, 1);
    expect(balanceReads, 1);
    expect(find.text('Saved account'), findsOneWidget);
  });

  testWidgets('an ordinary clock tick leaves the Home scroll subtree intact', (
    tester,
  ) async {
    await _mount(tester, _container(_AccountRepository()));
    final homeScroll = find.descendant(
      of: find.byType(DashboardScreen),
      matching: find.byType(CustomScrollView),
    );
    final before = tester.widget<CustomScrollView>(homeScroll);
    // Emit the production clock signal without starting its global timer.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    TimeService.instance.notifyListeners();
    await tester.pump();
    expect(tester.widget<CustomScrollView>(homeScroll), same(before));
  });

  testWidgets('creates an account from Home using the session Navigator', (
    tester,
  ) async {
    final repository = _AccountRepository();
    final container = _container(repository);
    final navigator = await _mount(tester, container);
    await _openFinance(tester);
    await _openAdd(tester);
    final form = tester.element(find.byType(AddFinanceAccountScreen));
    expect(Navigator.of(form), same(navigator.currentState));
    expect(ProviderScope.containerOf(form, listen: false), same(container));
    await tester.enterText(
      find.widgetWithText(TextField, 'Account name'),
      'Navigation wallet',
    );
    final wallet = find.widgetWithText(FinanceAccountTypeTile, 'Wallet');
    await tester.ensureVisible(wallet);
    await tester.pumpAndSettle();
    await tester.tap(wallet);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Create Account');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.byType(AddFinanceAccountScreen), findsNothing);
    expect(_selected(tester), 'Finance');
    expect(find.text('Navigation wallet'), findsOneWidget);
    expect(repository.accounts.single.name, 'Navigation wallet');
    expect(find.text('Account added.'), findsOneWidget);
    AppToast.dismiss();
  });

  testWidgets('Android Back goes from Add Account to Finance and then Home', (
    tester,
  ) async {
    await _mount(tester, _container(_AccountRepository()));
    await _select(tester, 'Finance');
    await _openAdd(tester);
    await _back(tester);
    expect(find.byType(AddFinanceAccountScreen), findsNothing);
    expect(_selected(tester), 'Finance');

    await _back(tester);
    expect(_selected(tester), 'Home');
  });

  testWidgets('Home preserves the two-back exit rule', (tester) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _mount(tester, _container(_AccountRepository()));
    await _back(tester);
    expect(find.text('Press back again to exit'), findsOneWidget);
    expect(calls, isNot(contains('SystemNavigator.pop')));

    await _back(tester);
    expect(calls.where((call) => call == 'SystemNavigator.pop'), hasLength(1));
  });

  testWidgets(
    'a new authenticated container starts with its own Finance data',
    (tester) async {
      final first = _container(
        _AccountRepository([makeAccount('a', name: 'First account')]),
      );
      final second = _container(
        _AccountRepository([makeAccount('b', name: 'Second account')]),
      );
      await _mount(tester, first);
      await _select(tester, 'Finance');
      expect(find.text('First account'), findsOneWidget);

      await _mount(tester, second);
      expect(_selected(tester), 'Home');
      await _select(tester, 'Finance');
      expect(find.text('Second account'), findsOneWidget);
      expect(find.text('First account'), findsNothing);
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(FinanceAccountsScreen)),
          listen: false,
        ),
        same(second),
      );
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'the five destinations fit a 320px viewport in ${mode.name} mode',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 560);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _mount(tester, _container(_AccountRepository()), mode: mode);
        await _select(tester, 'Finance');
        expect(find.byType(NavigationDestination), findsNWidgets(5));
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );
        for (final label in ['Home', 'Tasks', 'Finance', 'Insights', 'More']) {
          final bounds = tester.getRect(_destination(label));
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(320));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'session routes respect cutouts and three-button navigation padding',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      const system = FakeViewPadding(left: 20, right: 24, top: 18, bottom: 48);
      tester.view.padding = system;
      tester.view.viewPadding = system;
      addTearDown(tester.view.reset);
      final accounts = _AccountRepository();
      await _mount(tester, _container(accounts), textScale: 2);

      for (final label in ['Tasks', 'Insights', 'More', 'Home', 'Finance']) {
        final destination = _destination(label);
        final bounds = tester.getRect(destination);
        expect(bounds.left, greaterThanOrEqualTo(20));
        expect(bounds.right, lessThanOrEqualTo(296));
        expect(bounds.bottom, lessThanOrEqualTo(552));
        expect(destination.hitTestable(), findsOneWidget);
        await _select(tester, label);
        expect(tester.takeException(), isNull, reason: label);
      }

      await _openAdd(tester);
      tester.view.physicalSize = const Size(500, 330);
      tester.view.padding = const FakeViewPadding(left: 20, right: 24, top: 18);
      tester.view.viewInsets = const FakeViewPadding(bottom: 136);
      await tester.pumpAndSettle();
      final form = find.byType(AddFinanceAccountScreen);
      final create = find.descendant(
        of: form,
        matching: find.widgetWithText(FilledButton, 'Create Account'),
      );
      final action = tester.getRect(create);
      expect(action.left, greaterThanOrEqualTo(20));
      expect(action.right, lessThanOrEqualTo(476));
      expect(action.bottom, lessThanOrEqualTo(194));
      expect(create.hitTestable(), findsOneWidget);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.text('Enter an account name.'), findsOneWidget);
      expect(accounts.accounts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
