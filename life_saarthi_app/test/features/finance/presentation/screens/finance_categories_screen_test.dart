import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_categories_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_card.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_summary.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_dashboard_colors.dart';

final _time = DateTime.utc(2026);
final _defaults = DefaultFinanceCategories.all
    .map((definition) => definition.toCategory(timestamp: _time))
    .toList();

FinanceCategory _custom(
  String id, {
  String? name,
  FinanceCategoryType type = FinanceCategoryType.expense,
  bool archived = false,
}) => FinanceCategory(
  id: id,
  name: name ?? id,
  type: type,
  isArchived: archived,
  createdAt: _time,
  updatedAt: _time,
);

class _CategoriesRepository extends Fake implements FinanceCategoryRepository {
  _CategoriesRepository([this.rows = const []]);

  List<FinanceCategory> rows;
  int reads = 0;
  int seeds = 0;
  Future<List<FinanceCategory>> Function()? nextRead;
  Future<FinanceCategoryInitializationResult> Function()? nextSeed;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async {
    expect(filter, FinanceCategoryFilter.all);
    expect(type, isNull);
    reads++;
    final read = nextRead;
    nextRead = null;
    return read == null ? List.of(rows) : await read();
  }

  @override
  Future<FinanceCategoryInitializationResult>
  initializeDefaultCategories() async {
    seeds++;
    final seed = nextSeed;
    nextSeed = null;
    return seed == null
        ? FinanceCategoryInitializationResult({})
        : await seed();
  }

  @override
  Future<FinanceCategory> createCategory(FinanceCategory category) async {
    rows = [...rows, category];
    return category;
  }
}

ProviderContainer _container(_CategoriesRepository repository) =>
    ProviderContainer.test(
      overrides: [
        financeCategoryRepositoryProvider.overrideWithValue(repository),
      ],
    );

Future<void> _seed(ProviderContainer container) =>
    container.read(financeCategoryInitializationProvider.notifier).retry();

Future<void> _mount(
  WidgetTester tester,
  ProviderContainer container, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1,
  bool reduceMotion = false,
}) => tester.pumpWidget(
  UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: const FinanceCategoriesScreen(),
    ),
  ),
);

Finder _card(FinanceCategory category) => find.byKey(ValueKey(category.id));
Finder get _summary => find.byType(FinanceCategorySummary);
Finder get _scroller => find.byType(Scrollable);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, -100, scrollable: _scroller);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _expectSelected(WidgetTester tester, String label) {
  expect(
    tester.getSemantics(find.bySemanticsLabel(label)),
    isSemantics(isSelected: true, isButton: true, hasTapAction: true),
  );
}

void main() {
  testWidgets('shows all default categories and their live counts in Grid', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = _CategoriesRepository(_defaults);
    final container = _container(repository);
    await _seed(container);
    await _mount(tester, container);
    await tester.pumpAndSettle();

    final summary = tester.widget<FinanceCategorySummary>(_summary);
    expect(summary.activeIncomeCount, 8);
    expect(summary.activeExpenseCount, 14);
    expect(summary.archivedCount, 0);
    _expectSelected(tester, 'Expenses (14)');
    _expectSelected(tester, 'Grid view');
    _expectSelected(tester, 'Active');
    await _tap(tester, find.text('Expenses (14)'));
    await _tap(tester, find.byTooltip('Grid view'));
    await _tap(tester, find.widgetWithText(TextButton, 'Active'));
    expect(tester.widget<FinanceCategorySummary>(_summary), same(summary));
    expect(find.text('14 categories'), findsOneWidget);
    expect(find.text('Default category'), findsWidgets);
    expect(find.text('Custom category'), findsNothing);
    expect(find.byTooltip('Add Category'), findsNothing);
    expect(find.byType(PopupMenuButton), findsNothing);
    expect(find.byType(TextField), findsNothing);

    final expenses = _defaults.where(
      (row) => row.type == FinanceCategoryType.expense,
    );
    for (final row in expenses) {
      await tester.scrollUntilVisible(_card(row), 95, scrollable: _scroller);
      await tester.pumpAndSettle();
      expect(_card(row).hitTestable(), findsOneWidget);
    }
    await tester.drag(_scroller, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Income (8)'));
    expect(find.text('8 categories'), findsOneWidget);
    final income = _defaults.where(
      (row) => row.type == FinanceCategoryType.income,
    );
    for (final row in income) {
      await tester.scrollUntilVisible(_card(row), 95, scrollable: _scroller);
      await tester.pumpAndSettle();
      expect(_card(row).hitTestable(), findsOneWidget);
    }
    expect(repository.reads, 1);
    expect(repository.seeds, 1);
  });

  testWidgets('combines filters and keeps archived rows out of active totals', (
    tester,
  ) async {
    final expense = _custom('Taxi');
    final archivedIncome = _custom(
      'Former job',
      type: FinanceCategoryType.income,
      archived: true,
    );
    final repository = _CategoriesRepository([expense, archivedIncome]);
    final container = _container(repository);
    await _seed(container);
    await _mount(tester, container);
    await tester.pumpAndSettle();

    expect(_card(expense), findsOneWidget);
    expect(find.text('Custom category'), findsOneWidget);
    final summary = tester.widget<FinanceCategorySummary>(_summary);
    expect(summary.activeIncomeCount, 0);
    expect(summary.activeExpenseCount, 1);
    expect(summary.archivedCount, 1);
    await _tap(tester, find.text('Archived'));
    expect(find.text('No archived expense categories.'), findsOneWidget);
    await _tap(tester, find.text('Income (0)'));
    expect(_card(expense), findsNothing);
    expect(_card(archivedIncome), findsOneWidget);
    expect(
      find.descendant(
        of: _card(archivedIncome),
        matching: find.text('Archived'),
      ),
      findsOneWidget,
    );
    expect(find.text('1 category'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Active'));
    expect(find.text('No active income categories.'), findsOneWidget);
    expect(repository.reads, 1);
  });

  for (final (size, scale, mode, insets, twoColumns) in [
    (
      const Size(320, 540),
      2.0,
      ThemeMode.dark,
      const EdgeInsets.fromLTRB(10, 24, 8, 48),
      false,
    ),
    (
      const Size(360, 720),
      1.0,
      ThemeMode.light,
      const EdgeInsets.fromLTRB(0, 24, 0, 24),
      true,
    ),
    (
      const Size(390, 680),
      1.0,
      ThemeMode.dark,
      const EdgeInsets.only(bottom: 28),
      true,
    ),
    (
      const Size(700, 320),
      2.0,
      ThemeMode.light,
      const EdgeInsets.fromLTRB(22, 10, 28, 32),
      true,
    ),
    (const Size(900, 920), 1.0, ThemeMode.dark, EdgeInsets.zero, true),
  ]) {
    testWidgets(
      'Grid and List remain usable at ${size.width}×${size.height}, $scale× text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.view.padding = FakeViewPadding(
          left: insets.left,
          top: insets.top,
          right: insets.right,
          bottom: insets.bottom,
        );
        addTearDown(tester.view.reset);
        final long = _custom(
          'long',
          name:
              'Local travel and transportation expenses with a very long category name',
        );
        final next = _custom('Household');
        final container = _container(_CategoriesRepository([long, next]));
        await _seed(container);
        await _mount(
          tester,
          container,
          textScale: scale,
          themeMode: mode,
          reduceMotion: true,
        );
        await tester.pumpAndSettle();
        final screen = tester.element(find.byType(FinanceCategoriesScreen));
        final colors = FinanceDashboardColors.of(screen);
        expect(
          Theme.of(screen).brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.page,
        );
        final back = tester.getRect(find.byType(BackButton));
        expect(back.top, greaterThanOrEqualTo(insets.top));
        expect(back.left, greaterThanOrEqualTo(insets.left));
        expect(back.width, greaterThanOrEqualTo(48));

        final listToggle = find.byTooltip('List view');
        await tester.ensureVisible(listToggle);
        await tester.pumpAndSettle();
        final toggleRect = tester.getRect(listToggle);
        expect(
          toggleRect.bottom,
          lessThanOrEqualTo(size.height - insets.bottom),
        );
        expect(toggleRect.right, lessThanOrEqualTo(size.width - insets.right));
        expect(toggleRect.height, greaterThanOrEqualTo(48));
        final button = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.view_agenda_outlined),
        );
        expect(button.style?.animationDuration, Duration.zero);
        await tester.scrollUntilVisible(_card(long), 80, scrollable: _scroller);
        await tester.ensureVisible(find.text(long.name));
        await tester.pumpAndSettle();
        expect(find.text(long.name).hitTestable(), findsOneWidget);
        expect(
          tester.widget<FinanceCategoryCard>(_card(long)).layout,
          twoColumns ? FinanceCategoryLayout.grid : FinanceCategoryLayout.list,
        );
        if (twoColumns) {
          final first = tester.getRect(_card(long));
          final other = tester.getRect(_card(next));
          expect(first.top, other.top);
          expect(first.height, other.height);
        }

        await _tap(tester, listToggle);
        for (final category in [long, next]) {
          await tester.scrollUntilVisible(
            _card(category),
            80,
            scrollable: _scroller,
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<FinanceCategoryCard>(_card(category)).layout,
            FinanceCategoryLayout.list,
          );
          expect(_card(category).hitTestable(), findsOneWidget);
        }
        await _tap(tester, find.byTooltip('Grid view'));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'pending initialization preserves loaded rows without empty feedback',
    (tester) async {
      final initial = Completer<FinanceCategoryInitializationResult>();
      final repository = _CategoriesRepository([_custom('Current')])
        ..nextSeed = () => initial.future;
      final container = _container(repository);
      final pending = _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      expect(find.text('Preparing your categories…'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      await _tap(tester, find.text('Income (0)'));
      expect(find.text('No active income categories.'), findsNothing);
      expect(repository.seeds, 1);

      initial.complete(FinanceCategoryInitializationResult({}));
      await pending;
      await tester.pumpAndSettle();
      expect(find.text('Preparing your categories…'), findsNothing);
      expect(find.text('No active income categories.'), findsOneWidget);
    },
  );

  testWidgets(
    'idle provider is observed and reopening UI never starts seeding',
    (tester) async {
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      expect(find.text('Preparing your categories…'), findsOneWidget);
      expect(_summary, findsNothing);
      expect(find.text('No active expense categories.'), findsNothing);
      await _mount(tester, container, themeMode: ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(repository.seeds, 0);
      expect(repository.reads, 1);
    },
  );

  testWidgets('conflict and seed failure actions recheck defaults only', (
    tester,
  ) async {
    final existing = _custom('Existing');
    final repository = _CategoriesRepository([existing])
      ..nextSeed = () async => FinanceCategoryInitializationResult({
        'internal-id': FinanceCategoryInitializationOutcome.activeNameConflict,
      });
    final container = _container(repository);
    await _seed(container);
    await _mount(tester, container);
    await tester.pumpAndSettle();
    expect(find.text('Some defaults could not be added'), findsOneWidget);
    expect(find.textContaining('internal-id'), findsNothing);
    expect(_card(existing), findsOneWidget);

    repository.nextSeed = () async => throw StateError('private details');
    await _tap(tester, find.text('Recheck defaults'));
    expect(repository.seeds, 2);
    expect(repository.reads, 1);
    expect(find.text('Unable to prepare default categories.'), findsOneWidget);
    expect(find.textContaining('private details'), findsNothing);
    expect(_card(existing), findsOneWidget);

    final request = Completer<FinanceCategoryInitializationResult>();
    repository.nextSeed = () => request.future;
    final retry = find.widgetWithText(TextButton, 'Retry defaults');
    final callback = tester.widget<TextButton>(retry).onPressed!;
    callback();
    callback();
    await tester.pumpAndSettle();
    expect(repository.seeds, 3);
    expect(find.text('Preparing your categories…'), findsOneWidget);
    final finishing = _seed(container);
    request.complete(FinanceCategoryInitializationResult({}));
    await finishing;
    await tester.pumpAndSettle();
    expect(find.text('Unable to prepare default categories.'), findsNothing);
    expect(find.text('Preparing your categories…'), findsNothing);
    expect(_card(existing), findsOneWidget);
    expect(repository.seeds, 3);
    expect(repository.reads, 2);
  });

  testWidgets(
    'initial load failure retries loading and can resolve to a valid empty list',
    (tester) async {
      final pending = Completer<List<FinanceCategory>>();
      final repository = _CategoriesRepository()
        ..nextRead = () => pending.future;
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pump();
      expect(find.text('Loading categories…'), findsOneWidget);
      expect(_summary, findsNothing);
      pending.completeError(StateError('private details'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to load categories.'), findsOneWidget);
      expect(find.text('No active expense categories.'), findsNothing);
      await _tap(tester, find.text('Retry loading categories'));
      expect(find.text('No active expense categories.'), findsOneWidget);
      expect(
        tester.widget<FinanceCategorySummary>(_summary).activeExpenseCount,
        0,
      );
      expect(repository.seeds, 1);
      expect(repository.reads, 2);
    },
  );

  testWidgets(
    'a committed seed with a failed refresh keeps the prior snapshot',
    (tester) async {
      final existing = _custom('Current');
      final repository = _CategoriesRepository([existing])
        ..nextSeed = () async => throw StateError('seed failed');
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();

      final newCategory = _custom('New');
      repository.rows = [existing, newCategory];
      repository.nextRead = () async => throw StateError('refresh failed');
      await _tap(tester, find.text('Retry defaults'));
      expect(find.text('Unable to prepare default categories.'), findsNothing);
      expect(find.text('Unable to refresh categories.'), findsOneWidget);
      expect(_card(existing), findsOneWidget);
      expect(
        tester.widget<FinanceCategorySummary>(_summary).activeExpenseCount,
        1,
      );
      final reload = Completer<List<FinanceCategory>>();
      repository.nextRead = () => reload.future;
      final retry = tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Retry loading categories'),
          )
          .onPressed!;
      retry();
      retry();
      await tester.pumpAndSettle();
      expect(find.text('Refreshing categories…'), findsOneWidget);
      expect(repository.reads, 3);
      reload.complete(repository.rows);
      await tester.pumpAndSettle();
      expect(_card(newCategory), findsOneWidget);
      expect(
        tester.widget<FinanceCategorySummary>(_summary).activeExpenseCount,
        2,
      );
      expect(repository.seeds, 2);

      await tester.drag(_scroller, const Offset(0, 360));
      await tester.pumpAndSettle();
      expect(repository.reads, 4);
      expect(repository.seeds, 2);
    },
  );

  testWidgets('partial data stays visible while totals and match counts wait', (
    tester,
  ) async {
    final repository = _CategoriesRepository()
      ..nextRead = () async => throw StateError('initial load failed');
    final container = _container(repository);
    await _seed(container);
    await _mount(tester, container);
    await tester.pumpAndSettle();

    final partial = _custom('Committed independently');
    repository.nextRead = () async => throw StateError('reload failed');
    await container
        .read(financeCategoryNotifierProvider.notifier)
        .createCategory(partial);
    await tester.pumpAndSettle();
    expect(_card(partial), findsOneWidget);
    expect(_summary, findsNothing);
    expect(find.text('Expenses'), findsOneWidget);
    expect(find.text('1 category'), findsNothing);
    expect(
      find.text(
        'Showing available categories. Totals will appear after a successful load.',
      ),
      findsOneWidget,
    );
    expect(find.text('No active expense categories.'), findsNothing);
  });
}
