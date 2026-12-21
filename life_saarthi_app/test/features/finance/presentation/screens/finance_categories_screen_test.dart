import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/add_finance_category_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_categories_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_card.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_icon_picker.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_icons.dart';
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
  int writes = 0;
  int detailReads = 0;
  Future<void> Function()? nextWrite;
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
    writes++;
    final write = nextWrite;
    nextWrite = null;
    await write?.call();
    rows = [...rows, category];
    return category;
  }

  @override
  Future<FinanceCategory?> getCategoryById(String id) async {
    detailReads++;
    return rows.where((row) => row.id == id).firstOrNull;
  }

  @override
  Future<FinanceCategory> updateCategory(FinanceCategory category) async {
    writes++;
    final current = rows.singleWhere((row) => row.id == category.id);
    if (current.updatedAt != category.updatedAt) {
      throw FinanceCategoryUpdateError(FinanceCategoryUpdateIssue.stale);
    }
    final write = nextWrite;
    nextWrite = null;
    await write?.call();
    final saved = category.copyWith(
      updatedAt: current.updatedAt.add(const Duration(milliseconds: 1)),
    );
    rows = [for (final row in rows) row.id == saved.id ? saved : row];
    return saved;
  }

  @override
  Future<FinanceCategory> archiveCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _setArchived(id, true, expectedUpdatedAt);

  @override
  Future<FinanceCategory> restoreCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _setArchived(id, false, expectedUpdatedAt);

  Future<FinanceCategory> _setArchived(
    String id,
    bool archived,
    DateTime? expectedUpdatedAt,
  ) async {
    writes++;
    final current = rows.singleWhere((row) => row.id == id);
    if (current.updatedAt != expectedUpdatedAt) {
      throw FinanceCategoryUpdateError(FinanceCategoryUpdateIssue.stale);
    }
    final write = nextWrite;
    nextWrite = null;
    await write?.call();
    final saved = current.copyWith(
      isArchived: archived,
      updatedAt: current.updatedAt.add(const Duration(milliseconds: 1)),
    );
    rows = [for (final row in rows) row.id == id ? saved : row];
    return saved;
  }
}

ProviderContainer _container(_CategoriesRepository repository) =>
    ProviderContainer.test(
      overrides: [
        financeCategoryRepositoryProvider.overrideWithValue(repository),
        financeCategoryClockProvider.overrideWithValue(() => _time),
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
Finder get _scroller => find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down,
);
Finder get _add => find.byTooltip('Add Category');
Finder get _formScreen => find.byType(AddFinanceCategoryScreen);
Finder get _name => find.byType(TextFormField);
Finder get _save => find.widgetWithText(FilledButton, 'Save Category');
Finder get _chooseIcon => find.widgetWithText(FilledButton, 'Choose icon');
Finder get _picker => find.byType(FinanceCategoryIconPicker);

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

/// PF-03: the bounds that must not move across refresh/mutation cycles —
/// every visible card plus the summary, both filter tracks and the view
/// toggles. Captured as real widget rects, never presence-only.
Map<String, Rect> _pinnedBounds(
  WidgetTester tester,
  List<FinanceCategory> categories,
) {
  Rect rect(Finder finder) => tester.getRect(finder);
  return {
    for (final category in categories)
      'card:${category.id}': rect(_card(category)),
    'summary': rect(_summary),
    'filter:active': rect(find.widgetWithText(TextButton, 'Active')),
    'filter:archived': rect(find.widgetWithText(TextButton, 'Archived')),
    'toggle:list': rect(find.byTooltip('List view')),
    'toggle:grid': rect(find.byTooltip('Grid view')),
  };
}

double _scrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

void main() {
  testWidgets(
    'category search and Clear stay reachable at 2× text above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 540);
      tester.view.padding = const FakeViewPadding(top: 20, bottom: 24);
      addTearDown(tester.view.reset);
      final repository = _CategoriesRepository([_custom('Keyboard fixture')]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container, themeMode: ThemeMode.dark, textScale: 2);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Search categories'));
      final search = find.widgetWithText(TextField, 'Search categories');
      await tester.enterText(search, 'keyboard');
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      await tester.ensureVisible(search);
      await tester.pumpAndSettle();
      final clear = find.byTooltip('Clear search').hitTestable();
      expect(clear, findsOneWidget);
      expect(tester.getRect(clear).bottom, lessThanOrEqualTo(540 - 220));
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text('keyboard'), findsNothing);
      expect(repository.reads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search intersects both filters without changing summary counts or querying',
    (tester) async {
      final active = _custom('active', name: 'Garden Expense');
      final archived = _custom(
        'archived',
        name: 'Garden Income',
        type: FinanceCategoryType.income,
        archived: true,
      );
      final unrelated = _custom('other', name: 'Local transport');
      final repository = _CategoriesRepository([active, archived, unrelated]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Search categories'));
      final search = find.widgetWithText(TextField, 'Search categories');
      await tester.enterText(search, '  gArDeN  ');
      await tester.pumpAndSettle();
      expect(find.text('1 match'), findsOneWidget);
      expect(_card(active), findsOneWidget);
      final tile = tester.getRect(_card(active));
      expect(tile.contains(tester.getCenter(find.text(active.name))), isTrue);
      expect(
        tile.contains(
          tester.getCenter(find.byTooltip('Actions for ${active.name}')),
        ),
        isTrue,
      );
      expect(_card(unrelated), findsNothing);
      expect(
        tester.widget<FinanceCategorySummary>(_summary).activeExpenseCount,
        2,
      );
      expect(find.text('Expenses (2)'), findsOneWidget);
      await _tap(tester, find.byTooltip('List view'));
      expect(
        tester.widget<FinanceCategoryCard>(_card(active)).layout,
        FinanceCategoryLayout.list,
      );
      await _tap(tester, find.text('Income (0)'));
      expect(find.text('No matching categories'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Archived'));
      expect(_card(archived), findsOneWidget);
      expect(find.text('1 match'), findsOneWidget);
      await _tap(tester, find.byTooltip('Clear search'));
      expect(find.text('1 category'), findsOneWidget);
      expect(repository.reads, 1);
      expect(repository.writes, 0);
    },
  );

  testWidgets(
    'edit re-evaluates the search and Add clears a term that would hide its result',
    (tester) async {
      final row = _custom('old', name: 'Garden');
      final repository = _CategoriesRepository([row]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Search categories'));
      final search = find.widgetWithText(TextField, 'Search categories');
      await tester.enterText(search, 'garden');
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Actions for Garden'));
      await _tap(tester, find.text('Edit category'));
      await tester.enterText(_name, 'Flowers');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save Changes'));
      expect(find.text('garden'), findsOneWidget);
      expect(find.text('No matching categories'), findsOneWidget);
      await _tap(tester, _add);
      await tester.enterText(_name, 'New expense');
      await _tap(tester, _save);
      expect(find.byTooltip('Clear search'), findsNothing);
      expect(find.text('New expense'), findsOneWidget);
      expect(repository.writes, 2);
      expect(repository.reads, 3);
    },
  );

  for (final layout in FinanceCategoryLayout.values) {
    testWidgets(
      'archives and restores in ${layout.name} without repeating a committed mutation',
      (tester) async {
        final original = layout == FinanceCategoryLayout.grid
            ? _defaults.firstWhere(
                (row) => row.type == FinanceCategoryType.expense,
              )
            : _custom('Local expense');
        final repository = _CategoriesRepository([original]);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();
        if (layout == FinanceCategoryLayout.list) {
          await _tap(tester, find.byTooltip('List view'));
        }
        final menu = find.byTooltip('Actions for ${original.name}');
        await _tap(tester, menu);
        await _tap(tester, find.text('Archive category'));
        await _tap(tester, find.text('Cancel'));
        expect(repository.writes, 0);
        await _tap(tester, menu);
        await _tap(tester, find.text('Archive category'));
        final confirm = tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Archive category'),
            )
            .onPressed!;
        repository.nextRead = () async =>
            throw StateError('private read failure');
        confirm();
        confirm();
        await tester.pumpAndSettle();
        expect(repository.writes, 1);
        expect(repository.rows.single.isArchived, isTrue);
        expect(_card(original), findsNothing);
        expect(find.text('Unable to refresh categories.'), findsOneWidget);
        expect(find.text('Expenses (0)'), findsOneWidget);
        expect(
          tester.widget<FinanceCategorySummary>(_summary).archivedCount,
          1,
        );
        await _tap(tester, find.widgetWithText(TextButton, 'Archived'));
        expect(
          tester.widget<FinanceCategoryCard>(_card(original)).layout,
          layout,
        );
        await _tap(tester, menu);
        expect(find.text('Edit category'), findsNothing);
        await _tap(tester, find.text('Restore category'));
        repository.nextRead = () async =>
            throw StateError('private read failure');
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Restore category'),
        );
        expect(_card(original), findsNothing);
        expect(
          tester.widget<FinanceCategorySummary>(_summary).archivedCount,
          0,
        );
        expect(repository.writes, 2);
        expect(repository.rows.single.isArchived, isFalse);
        await _tap(tester, find.text('Retry loading categories'));
        expect(repository.writes, 2);
        await _tap(tester, find.widgetWithText(TextButton, 'Active'));
        expect(
          tester.widget<FinanceCategoryCard>(_card(original)).layout,
          layout,
        );
        expect(find.text('Expenses (1)'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a pending archive finishes without publishing into a replacement session',
    (tester) async {
      final row = _custom('First account expense');
      final repository = _CategoriesRepository([row]);
      final first = _container(repository);
      await _seed(first);
      await _mount(tester, first);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Actions for First account expense'));
      await _tap(tester, find.text('Archive category'));
      final pending = Completer<void>();
      repository.nextWrite = () => pending.future;
      await _tap(tester, find.widgetWithText(FilledButton, 'Archive category'));
      expect(repository.writes, 1);
      first.read(userSessionLifecycleProvider).beginClose();
      await tester.pumpWidget(const SizedBox());
      first.dispose();

      final other = _CategoriesRepository([_custom('Second account expense')]);
      final second = _container(other);
      await _seed(second);
      await _mount(tester, second);
      pending.complete();
      await tester.pumpAndSettle();
      expect(repository.rows.single.isArchived, isTrue);
      expect(find.text('First account expense'), findsNothing);
      expect(find.text('Second account expense'), findsOneWidget);
      expect(other.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stale archive and restore conflict leave the row in its original view',
    (tester) async {
      final active = _custom('Active expense');
      final archived = _custom('Archived expense', archived: true);
      final repository = _CategoriesRepository([active, archived]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Actions for Active expense'));
      await _tap(tester, find.text('Archive category'));
      repository.rows = [
        active.copyWith(updatedAt: _time.add(const Duration(seconds: 1))),
        archived,
      ];
      await _tap(tester, find.widgetWithText(FilledButton, 'Archive category'));
      expect(
        find.text('This category changed. Refresh categories and try again.'),
        findsOneWidget,
      );
      expect(_card(active), findsOneWidget);
      expect(repository.writes, 1);

      await _tap(tester, find.widgetWithText(TextButton, 'Archived'));
      await _tap(tester, find.byTooltip('Actions for Archived expense'));
      await _tap(tester, find.text('Restore category'));
      repository.nextWrite = () async =>
          throw FinanceCategoryValidationError.duplicateNameAndType;
      await _tap(tester, find.widgetWithText(FilledButton, 'Restore category'));
      expect(
        find.text('An active category of this type already uses this name.'),
        findsOneWidget,
      );
      expect(_card(archived), findsOneWidget);
      expect(repository.rows.last.isArchived, isTrue);
      expect(repository.writes, 2);
    },
  );

  for (final size in [const Size(320, 620), const Size(640, 340)]) {
    testWidgets('category actions and edit keyboard fit $size at 2× text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(
        top: 18,
        bottom: 24,
        left: 12,
        right: 14,
      );
      addTearDown(tester.view.reset);
      final row = _custom(
        'long',
        name: 'A long household category name that wraps across several lines',
      );
      final repository = _CategoriesRepository([row]);
      final container = _container(repository);
      await _seed(container);
      await _mount(
        tester,
        container,
        themeMode: size.width == 320 ? ThemeMode.dark : ThemeMode.light,
        textScale: 2,
        reduceMotion: true,
      );
      await tester.pumpAndSettle();
      final menu = find.byTooltip('Actions for ${row.name}');
      await tester.scrollUntilVisible(menu, 85, scrollable: _scroller);
      await _tap(tester, menu);
      await _tap(tester, find.text('Archive category'));
      await _tap(tester, find.text('Cancel'));
      await _tap(tester, menu);
      await _tap(tester, find.text('Edit category'));
      await tester.enterText(_name, 'New category name');
      tester.view.viewInsets = const FakeViewPadding(bottom: 110);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Save Changes');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(size.height - 110));
      await _tap(tester, save);
      expect(repository.rows.single.name, 'New category name');
      expect(tester.takeException(), isNull);
    });
  }

  for (final layout in FinanceCategoryLayout.values) {
    testWidgets(
      'edits an active category in ${layout.name} and preserves immutable fields',
      (tester) async {
        final original =
            (layout == FinanceCategoryLayout.grid
                    ? _defaults.firstWhere(
                        (row) => row.type == FinanceCategoryType.expense,
                      )
                    : _custom('legacy'))
                .copyWith(iconKey: '');
        final repository = _CategoriesRepository([original]);
        final container = _container(repository);
        await _seed(container);
        await _mount(
          tester,
          container,
          themeMode: layout == FinanceCategoryLayout.list
              ? ThemeMode.dark
              : ThemeMode.light,
        );
        await tester.pumpAndSettle();
        if (layout == FinanceCategoryLayout.list) {
          await _tap(tester, find.byTooltip('List view'));
        }
        await _tap(tester, find.byTooltip('Actions for ${original.name}'));
        await _tap(tester, find.text('Edit category'));
        expect(find.text(original.name), findsOneWidget);
        expect(find.text('Expense'), findsOneWidget);
        expect(find.byType(SegmentedButton<FinanceCategoryType>), findsNothing);
        final save = find.widgetWithText(FilledButton, 'Save Changes');
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        await tester.enterText(_name, 'Draft');
        await tester.enterText(_name, original.name);
        await tester.pump();
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        expect(repository.writes, 0);
        await tester.enterText(_name, 'Renamed');
        repository.nextRead = () async =>
            throw StateError('read failed after commit');
        await _tap(tester, save);
        final saved = repository.rows.single;
        expect(
          saved.toMap(),
          original
              .copyWith(
                name: 'Renamed',
                updatedAt: original.updatedAt.add(
                  const Duration(milliseconds: 1),
                ),
              )
              .toMap(),
        );
        expect(tester.widget<FinanceCategoryCard>(_card(saved)).layout, layout);
        expect(find.text('Unable to refresh categories.'), findsOneWidget);
        expect(repository.writes, 1);
        expect(repository.detailReads, 0);
      },
    );
  }

  testWidgets(
    'stale edit retains the draft, requires explicit reload and uses the reloaded version',
    (tester) async {
      final original = _custom('Original');
      final repository = _CategoriesRepository([original]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Actions for Original'));
      await _tap(tester, find.text('Edit category'));
      await tester.enterText(_name, 'My draft');
      final latest = original.copyWith(
        name: 'Newer',
        updatedAt: _time.add(const Duration(seconds: 1)),
      );
      repository.rows = [latest];
      final save = find.widgetWithText(FilledButton, 'Save Changes');
      await _tap(tester, save);
      expect(find.text('My draft'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(repository.detailReads, 0);
      await _tap(tester, find.text('Reload latest'));
      await _tap(tester, find.text('Keep editing'));
      expect(find.text('My draft'), findsOneWidget);
      expect(repository.detailReads, 0);
      await _tap(tester, find.text('Reload latest'));
      await _tap(tester, find.text('Discard and reload'));
      expect(find.text('Newer'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await _tap(tester, _chooseIcon);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Gifts'));
      await _tap(tester, save);
      expect(repository.detailReads, 1);
      expect(repository.writes, 2);
      expect(repository.rows.single.iconKey, 'gifts');
      expect(repository.rows.single.name, 'Newer');
    },
  );

  testWidgets(
    'creates once, returns to matching Active List and preserves a committed save after read failure',
    (tester) async {
      final repository = _CategoriesRepository([
        _custom('Archived expense', archived: true),
      ]);
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('List view'));
      await _tap(tester, find.widgetWithText(TextButton, 'Archived'));
      await tester.ensureVisible(_add);
      await tester.pumpAndSettle();
      final open = tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.add_rounded),
          )
          .onPressed!;
      open();
      open();
      await tester.pumpAndSettle();
      expect(_formScreen, findsOneWidget);
      expect(
        tester
            .widget<SegmentedButton<FinanceCategoryType>>(
              find.byType(SegmentedButton<FinanceCategoryType>),
            )
            .selected,
        {FinanceCategoryType.expense},
      );
      await tester.enterText(_name, '  My income  ');
      await _tap(tester, find.text('Income'));

      final pick = tester.widget<FilledButton>(_chooseIcon).onPressed!;
      pick();
      pick();
      await tester.pumpAndSettle();
      expect(_picker, findsOneWidget);
      expect(
        find.byType(ChoiceChip),
        findsNWidgets(FinanceCategoryIcons.byKey.length + 1),
      );
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'General category'),
            )
            .selected,
        isTrue,
      );
      final choose = tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Gifts'))
          .onSelected!;
      choose(true);
      choose(true);
      await tester.pumpAndSettle();
      expect(_picker, findsNothing);
      expect(find.text('Gifts'), findsOneWidget);
      expect(repository.reads, 1);
      expect(repository.writes, 0);

      repository.nextRead = () async =>
          throw StateError('Read failed after commit');
      await _tap(tester, _save);
      expect(_formScreen, findsNothing);
      expect(find.text('Discard changes?'), findsNothing);
      expect(
        find.text('Could not save the category. Try again.'),
        findsNothing,
      );
      expect(find.text('Unable to refresh categories.'), findsOneWidget);
      final saved = repository.rows.singleWhere(
        (row) => row.name == 'My income',
      );
      expect(saved.type, FinanceCategoryType.income);
      expect(saved.iconKey, 'gifts');
      expect(saved.isSystem || saved.isArchived, isFalse);
      expect(
        tester.widget<FinanceCategoryCard>(_card(saved)).layout,
        FinanceCategoryLayout.list,
      );
      expect(find.text('Income (1)'), findsOneWidget);
      expect(find.text('Archived expense'), findsNothing);
      expect(find.text('Custom category'), findsOneWidget);
      expect(repository.writes, 1);
      expect(repository.reads, 2);
      expect(repository.seeds, 1);
    },
  );

  testWidgets(
    'Back leaves an unchanged or reverted draft without confirmation',
    (tester) async {
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await _tap(tester, find.byType(BackButton));
      expect(_formScreen, findsNothing);
      expect(find.text('Discard changes?'), findsNothing);
      await _tap(tester, _add);
      await tester.enterText(_name, 'temporary');
      await tester.enterText(_name, '');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_formScreen, findsNothing);
      expect(find.text('Discard changes?'), findsNothing);
      expect(repository.writes, 0);
    },
  );

  testWidgets(
    'dirty draft confirms on header and system Back, and picker cancellation preserves its value',
    (tester) async {
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await tester.enterText(_name, 'Keep this draft');
      await _tap(tester, find.text('Income'));
      await _tap(tester, _chooseIcon);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Gifts'));
      await _tap(tester, _chooseIcon);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Gifts'))
            .selected,
        isTrue,
      );
      await _tap(tester, find.byType(CloseButton));
      expect(find.text('Gifts'), findsOneWidget);

      await _tap(tester, find.byType(BackButton));
      expect(find.text('Discard changes?'), findsOneWidget);
      await _tap(tester, find.text('Keep editing'));
      expect(find.text('Keep this draft'), findsOneWidget);
      expect(find.text('Gifts'), findsOneWidget);
      expect(
        tester
            .widget<SegmentedButton<FinanceCategoryType>>(
              find.byType(SegmentedButton<FinanceCategoryType>),
            )
            .selected,
        {FinanceCategoryType.income},
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await _tap(tester, find.widgetWithText(FilledButton, 'Discard changes'));
      expect(_formScreen, findsNothing);
      expect(repository.writes, 0);
    },
  );

  for (final (error, message) in [
    (
      FinanceCategoryValidationError.duplicateNameAndType,
      'An active category already has this name and type.',
    ),
    (
      FinanceCategoryValidationError.archivedDuplicateNameAndType,
      'An archived category already has this name and type.',
    ),
  ]) {
    testWidgets('rejects blank input and retains draft after ${error.name}', (
      tester,
    ) async {
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await tester.enterText(_name, '  ');
      await _tap(tester, _save);
      expect(find.text('Enter a category name.'), findsOneWidget);
      expect(repository.writes, 0);
      await tester.enterText(_name, 'Taken');
      await _tap(tester, _chooseIcon);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Gifts'));
      repository.nextWrite = () async => throw error;
      await _tap(tester, _save);
      expect(find.text(message), findsOneWidget);
      expect(find.text('Taken'), findsOneWidget);
      expect(find.text('Gifts'), findsOneWidget);
      expect(repository.rows, isEmpty);

      await _tap(tester, find.text('Income'));
      expect(find.text(message), findsNothing);
      await _tap(tester, _save);
      expect(repository.rows.single.type, FinanceCategoryType.income);
      expect(repository.rows.single.iconKey, 'gifts');
    });
  }

  testWidgets(
    'a pending save blocks repeat taps and user Back, and failure permits retry',
    (tester) async {
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _seed(container);
      await _mount(tester, container);
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await tester.enterText(_name, 'Retry me');
      final pending = Completer<void>();
      repository.nextWrite = () => pending.future;
      final save = tester.widget<FilledButton>(_save).onPressed!;
      save();
      save();
      await tester.pumpAndSettle();
      expect(repository.writes, 1);
      expect(find.text('Saving category…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, find.byType(BackButton));
      expect(_formScreen, findsOneWidget);
      expect(find.text('Discard changes?'), findsNothing);

      pending.completeError(StateError('Private storage detail'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not save the category. Try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('Private storage detail'), findsNothing);
      expect(find.text('Retry me'), findsOneWidget);
      expect(find.text('General category'), findsOneWidget);
      await _tap(tester, _save);
      expect(repository.writes, 2);
      expect(repository.rows.single.name, 'Retry me');
      expect(repository.rows.single.iconKey, FinanceCategoryIcons.genericKey);
      expect(_formScreen, findsNothing);
    },
  );

  testWidgets(
    'session replacement during save suppresses stale form completion',
    (tester) async {
      final repository = _CategoriesRepository();
      final first = _container(repository);
      await _seed(first);
      await _mount(tester, first);
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await tester.enterText(_name, 'Private first category');
      final pending = Completer<void>();
      repository.nextWrite = () => pending.future;
      await _tap(tester, _save);
      first.read(userSessionLifecycleProvider).beginClose();
      await tester.pumpWidget(const SizedBox());
      first.dispose();

      final secondRepository = _CategoriesRepository([
        _custom('Second category'),
      ]);
      final second = _container(secondRepository);
      await _seed(second);
      await _mount(tester, second);
      pending.complete();
      await tester.pumpAndSettle();
      expect(_formScreen, findsNothing);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Private first category'), findsNothing);
      expect(find.text('Second category'), findsOneWidget);
      expect(secondRepository.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(320, 600), const Size(640, 340)]) {
    testWidgets('form and picker fit $size with 2× text and system insets', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(
        top: 20,
        bottom: 32,
        left: 24,
        right: 20,
      );
      addTearDown(tester.view.reset);
      final repository = _CategoriesRepository();
      final container = _container(repository);
      await _seed(container);
      await _mount(
        tester,
        container,
        themeMode: ThemeMode.dark,
        textScale: 2,
        reduceMotion: true,
      );
      await tester.pumpAndSettle();
      await _tap(tester, _add);
      await tester.enterText(
        _name,
        'A long category name for responsive validation',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 114);
      await tester.pumpAndSettle();
      await tester.ensureVisible(_save);
      await tester.pumpAndSettle();
      expect(_save.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(_save).bottom,
        lessThanOrEqualTo(size.height - 114),
      );

      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      await _tap(tester, _chooseIcon);
      final last = find.widgetWithText(ChoiceChip, 'Other expenses');
      await _tap(tester, last);
      expect(find.text('Other expenses'), findsOneWidget);
      await _tap(tester, _save);
      expect(repository.rows.single.iconKey, 'other_expenses');
      expect(tester.takeException(), isNull);
    });
  }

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
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.add_rounded),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.byType(PopupMenuButton<FinanceCategoryAction>), findsWidgets);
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
        matching: find.text('Archived category'),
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

  group('PF-03 refresh displacement stability', () {
    testWidgets(
      'manual refresh cycle keeps every bound and the scroll offset pinned',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [
          _custom('Alpha'),
          _custom('Bravo'),
          _custom('Charlie'),
          _custom('Delta'),
        ];
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);
        final offset = _scrollOffset(tester);

        final gate = Completer<List<FinanceCategory>>();
        repository.nextRead = () => gate.future;
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pump();

        // The refreshing notice is perceivable, but it floats above the
        // content: no bound, and no empty/loading state over valid data.
        expect(find.text('Refreshing categories…'), findsOneWidget);
        expect(find.text('No active expense categories.'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(_scrollOffset(tester), offset);

        gate.complete(rows);
        await tester.pumpAndSettle();

        expect(find.text('Refreshing categories…'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(_scrollOffset(tester), offset);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'a refresh appending a category leaves existing bounds untouched',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [
          _custom('Alpha'),
          _custom('Bravo'),
          _custom('Charlie'),
          _custom('Delta'),
        ];
        final appended = _custom('Zulu');
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);

        final gate = Completer<List<FinanceCategory>>();
        repository.nextRead = () => gate.future;
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pump();
        expect(find.text('Refreshing categories…'), findsOneWidget);
        expect(_pinnedBounds(tester, rows), baseline);

        gate.complete([...rows, appended]);
        await tester.pumpAndSettle();

        // The appended card appears at the end; everything above keeps its
        // exact bounds through the whole cycle.
        expect(_card(appended), findsOneWidget);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'failed refresh pins bounds, keeps retry reachable and attempts single-flight',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [_custom('Alpha'), _custom('Bravo'), _custom('Charlie')];
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);
        final offset = _scrollOffset(tester);

        repository.nextRead = () async => throw StateError('refresh failed');
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pumpAndSettle();

        // The failure notice is reachable (its retry action is tappable) and
        // still displaces nothing.
        expect(find.text('Unable to refresh categories.'), findsOneWidget);
        expect(find.text('Retry loading categories'), findsOneWidget);
        expect(
          find.byTooltip('Refresh categories').hitTestable(),
          findsOneWidget,
        );
        expect(find.byTooltip('Dismiss category notice'), findsOneWidget);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(_scrollOffset(tester), offset);

        final gate = Completer<List<FinanceCategory>>();
        repository.nextRead = () => gate.future;
        final retry = tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Retry loading categories'),
            )
            .onPressed!;
        retry();
        retry();
        await tester.pumpAndSettle();

        // Single flight: exactly one of the two retry attempts issued a read
        // (the in-flight guard rejects the second), the refreshing notice is
        // perceivable while the failure notice yields to it, and bounds and
        // scroll offset stay pinned.
        expect(find.text('Refreshing categories…'), findsOneWidget);
        expect(find.text('Unable to refresh categories.'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(_scrollOffset(tester), offset);
        expect(repository.reads, 3);

        gate.complete(rows);
        await tester.pumpAndSettle();

        expect(find.text('Refreshing categories…'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(repository.reads, 3);
        repository.nextRead = () async =>
            throw StateError('refresh failed again');
        await _tap(tester, find.byTooltip('Refresh categories'));
        await _tap(tester, find.byTooltip('Dismiss category notice'));
        await tester.pumpAndSettle();
        expect(find.text('Unable to refresh categories.'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(repository.reads, 4);
      },
    );
    testWidgets(
      'archiving the last card keeps the remaining bounds pinned through the post-mutation reload',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [
          _custom('Alpha'),
          _custom('Bravo'),
          _custom('Charlie'),
          _custom('Delta'),
        ];
        final archived = rows[3];
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);
        final expectedRemaining = {
          for (final entry in baseline.entries)
            if (entry.key != 'card:${archived.id}') entry.key: entry.value,
        };
        final writeGate = Completer<void>();
        final readGate = Completer<List<FinanceCategory>>();
        repository.nextWrite = () => writeGate.future;
        repository.nextRead = () => readGate.future;

        await _tap(tester, find.byTooltip('Actions for ${archived.name}'));
        await _tap(tester, find.text('Archive category'));
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Archive category'),
        );
        await tester.pump();

        // The committed write is pending: nothing moves, no notice flashes.
        expect(repository.writes, 1);
        expect(find.text('Refreshing categories…'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);

        writeGate.complete();
        await tester.pumpAndSettle();

        // The post-mutation reload runs with the archived card removed from
        // this view; the survivors keep their exact bounds.
        expect(find.text('Refreshing categories…'), findsOneWidget);
        expect(_card(archived), findsNothing);
        final remaining = rows.sublist(0, 3);
        expect(_pinnedBounds(tester, remaining), expectedRemaining);

        readGate.complete(repository.rows);
        await tester.pumpAndSettle();

        expect(find.text('Refreshing categories…'), findsNothing);
        expect(
          tester.widget<FinanceCategorySummary>(_summary).archivedCount,
          1,
        );
        expect(_pinnedBounds(tester, remaining), expectedRemaining);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'creating a category keeps existing bounds pinned through the post-mutation reload',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [_custom('Alpha'), _custom('Bravo'), _custom('Charlie')];
        final created = _custom('Zulu');
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);

        // A direct notifier call from the test body must be awaited: running
        // the mutation in the background across guarded pumps makes the
        // repository fixture's filter assertions run in the test-body zone and
        // trip TestAsyncUtils' guard-scope check (the UI-triggered archive test
        // above runs its callback in a compatible zone). The transient
        // refreshing-notice stability is covered by the refresh tests above;
        // this pins that create neither displaces the existing cards nor loses
        // the committed row across the post-mutation reload.
        final pending = container
            .read(financeCategoryNotifierProvider.notifier)
            .createCategory(created);
        await pending;
        await tester.pumpAndSettle();

        expect(_pinnedBounds(tester, rows), baseline);
        expect(_card(created), findsOneWidget);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'editing a category keeps its bounds and its neighbours pinned through the reload',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final rows = [_custom('Alpha'), _custom('Bravo'), _custom('Charlie')];
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);

        // Same rationale as the create test above: the direct notifier call is
        // awaited so the fixture's filter assertions never run inside a
        // guarded pump's scope. The rename commits and the post-mutation
        // reload runs to completion.
        final pending = container
            .read(financeCategoryNotifierProvider.notifier)
            .updateCategory(rows[1].copyWith(name: 'Bravo2'));
        await pending;
        await tester.pumpAndSettle();

        // The renamed card holds its slot (same id, same bounds), the old name
        // is gone, and the card and its neighbours stay pinned.
        expect(find.text('Bravo2'), findsOneWidget);
        expect(find.text('Bravo'), findsNothing);
        expect(_pinnedBounds(tester, rows), baseline);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'navigating away and back preserves selection, data and the visible notice',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final expense = _custom('Alpha');
        final income = _custom('Beta', type: FinanceCategoryType.income);
        final repository = _CategoriesRepository([expense, income]);
        final container = _container(repository);
        await _seed(container);
        await _mount(tester, container);
        await tester.pumpAndSettle();

        await _tap(tester, find.text('Income (1)'));
        await _tap(tester, find.byTooltip('List view'));
        await tester.pumpAndSettle();

        repository.nextRead = () async => throw StateError('refresh failed');
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pumpAndSettle();
        expect(find.text('Unable to refresh categories.'), findsOneWidget);

        final baseline = _pinnedBounds(tester, [income]);
        final offset = _scrollOffset(tester);

        final navigator = Navigator.of(
          tester.element(find.byType(FinanceCategoriesScreen)),
        );
        unawaited(
          navigator.push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Center(child: Text('Away'))),
            ),
          ),
        );
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();

        // Provider-scoped selection, the loaded data, the failure notice and
        // every bound survive the round trip unchanged.
        expect(find.text('Unable to refresh categories.'), findsOneWidget);
        _expectSelected(tester, 'Income (1)');
        expect(
          tester.widget<FinanceCategoryCard>(_card(income)).layout,
          FinanceCategoryLayout.list,
        );
        expect(_pinnedBounds(tester, [income]), baseline);
        expect(_scrollOffset(tester), offset);
        expect(repository.reads, 2);
      },
    );

    testWidgets(
      'a failed-refresh notice never leaks into a replacement session',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 1000);
        addTearDown(tester.view.reset);
        final repository = _CategoriesRepository([_custom('Alpha')]);
        final first = _container(repository);
        await _seed(first);
        await _mount(tester, first);
        await tester.pumpAndSettle();

        repository.nextRead = () async => throw StateError('refresh failed');
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pumpAndSettle();
        expect(find.text('Unable to refresh categories.'), findsOneWidget);

        first.read(userSessionLifecycleProvider).beginClose();
        await tester.pumpWidget(const SizedBox());
        first.dispose();

        final other = _CategoriesRepository([_custom('Bravo')]);
        final second = _container(other);
        await _seed(second);
        await _mount(tester, second);
        await tester.pumpAndSettle();

        expect(find.text('Unable to refresh categories.'), findsNothing);
        expect(find.text('Alpha'), findsNothing);
        expect(find.text('Bravo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'bounds stay pinned and paired cards stay equal-height at 2× text in the grid',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        // Tall enough that the 2x-text content fits with no scroll extent, so
        // the _tap helper's ensureVisible cannot scroll the list. That scroll
        // (20-24px when the content overflows) is a harness artifact that would
        // otherwise masquerade as refresh displacement; the status area
        // below the viewport never reflows the scroll content. The narrow 640
        // width, dark theme and 2x scale still exercise the two-column grid.
        tester.view.physicalSize = const Size(640, 1650);
        addTearDown(tester.view.reset);
        final rows = [
          _custom('Alpha'),
          _custom('Bravo'),
          _custom(
            'Charlie',
            name:
                'A very long category name that wraps across several lines at double text scale',
          ),
          _custom('Delta'),
        ];
        final repository = _CategoriesRepository(rows);
        final container = _container(repository);
        await _seed(container);
        await _mount(
          tester,
          container,
          themeMode: ThemeMode.dark,
          textScale: 2,
        );
        await tester.pumpAndSettle();

        final baseline = _pinnedBounds(tester, rows);
        // Each grid pair shares one measured height at 2× text — the long
        // name card and its short neighbour are equal, proving _TwinRow's
        // stretch replaced the IntrinsicHeight rows without fixed heights.
        expect(
          tester.getRect(_card(rows[0])).height,
          tester.getRect(_card(rows[1])).height,
        );
        expect(
          tester.getRect(_card(rows[2])).height,
          tester.getRect(_card(rows[3])).height,
        );

        final gate = Completer<List<FinanceCategory>>();
        repository.nextRead = () => gate.future;
        await _tap(tester, find.byTooltip('Refresh categories'));
        await tester.pump();

        expect(find.text('Refreshing categories…'), findsOneWidget);
        expect(_pinnedBounds(tester, rows), baseline);

        gate.complete(rows);
        await tester.pumpAndSettle();

        expect(_pinnedBounds(tester, rows), baseline);
        expect(repository.reads, 2);
      },
    );
  });
}
