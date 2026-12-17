import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_budget_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_ledger_revision_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_budgets_screen.dart';

final _now = DateTime(2026, 12, 13, 12);
final _month = DateTime.utc(2026, 12);

class _Categories extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    FinanceCategory(
      id: 'groceries',
      name: 'Household groceries',
      type: FinanceCategoryType.expense,
      createdAt: _now,
      updatedAt: _now,
    ),
    FinanceCategory(
      id: 'salary',
      name: 'Salary',
      type: FinanceCategoryType.income,
      createdAt: _now,
      updatedAt: _now,
    ),
  ];
}

class _Budgets extends Fake implements FinanceBudgetRepository {
  final rows = <FinanceBudgetProgress>[];
  final draftIds = <String>[];
  int reads = 0;
  int archiveWrites = 0;
  final limitWrites = <int>[];
  bool failSave = false;
  bool failRead = false;
  bool failAfterSave = false;
  Completer<void>? gate;

  @override
  Future<List<FinanceBudgetProgress>> getProgress(DateTime month) async {
    reads++;
    if (failRead) throw StateError('fixture read failure');
    return rows.where((row) => row.budget.month == month).toList();
  }

  @override
  Future<FinanceBudget> createBudget({
    required String id,
    required DateTime month,
    required int limitPaise,
    String? categoryId,
  }) async {
    draftIds.add(id);
    await gate?.future;
    if (failSave) throw StateError('fixture save failure');
    final budget = FinanceBudget(
      id: id,
      month: month,
      categoryId: categoryId,
      limitPaise: limitPaise,
      isArchived: false,
      createdAt: _now,
      updatedAt: _now,
    );
    rows.add(FinanceBudgetProgress(budget: budget, spentPaise: BigInt.zero));
    if (failAfterSave) failRead = true;
    return budget;
  }

  @override
  Future<FinanceBudget> updateLimit(
    String id, {
    required int limitPaise,
    required DateTime expectedUpdatedAt,
  }) async {
    final index = rows.indexWhere((entry) => entry.budget.id == id);
    final row = rows[index];
    final original = row.budget;
    if (original.updatedAt != expectedUpdatedAt) {
      throw const FinanceBudgetError(FinanceBudgetIssue.stale);
    }
    limitWrites.add(limitPaise);
    final updated = FinanceBudget(
      id: id,
      month: original.month,
      categoryId: original.categoryId,
      limitPaise: limitPaise,
      isArchived: original.isArchived,
      createdAt: original.createdAt,
      updatedAt: original.updatedAt.add(const Duration(milliseconds: 1)),
    );
    rows[index] = FinanceBudgetProgress(
      budget: updated,
      spentPaise: row.spentPaise,
    );
    return updated;
  }

  @override
  Future<FinanceBudget> setArchived(
    String id, {
    required bool archived,
    required DateTime expectedUpdatedAt,
  }) async {
    archiveWrites++;
    final index = rows.indexWhere((entry) => entry.budget.id == id);
    final row = rows[index];
    final original = row.budget;
    expect(original.updatedAt, expectedUpdatedAt);
    final updated = FinanceBudget(
      id: original.id,
      month: original.month,
      categoryId: original.categoryId,
      limitPaise: original.limitPaise,
      isArchived: archived,
      createdAt: original.createdAt,
      updatedAt: original.updatedAt.add(const Duration(milliseconds: 1)),
    );
    rows[index] = FinanceBudgetProgress(
      budget: updated,
      spentPaise: row.spentPaise,
    );
    return updated;
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Budgets repo, {
  bool narrow = false,
}) async {
  if (narrow) {
    tester.view.physicalSize = const Size(340, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        financeBudgetRepositoryProvider.overrideWithValue(repo),
        financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
        financeTransactionClockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp(
        theme: narrow ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(narrow ? 2 : 1)),
          child: child!,
        ),
        home: const FinanceBudgetsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('only expense ledger changes reload a visible month', (
    tester,
  ) async {
    final repo = _Budgets();
    await repo.createBudget(id: 'overall', month: _month, limitPaise: 1000);
    await _mount(tester, repo);
    final screen = tester.element(find.byType(FinanceBudgetsScreen));
    final revision = ProviderScope.containerOf(
      screen,
    ).read(financeLedgerRevisionProvider.notifier);
    final reads = repo.reads;
    revision.recordChange(FinanceTransactionType.income);
    revision.recordChange(FinanceTransactionType.transfer);
    await tester.pumpAndSettle();
    expect(repo.reads, reads);
    final original = repo.rows.single.budget;
    repo.rows[0] = FinanceBudgetProgress(
      budget: original,
      spentPaise: BigInt.from(1001),
    );
    revision.recordChange(FinanceTransactionType.expense);
    await tester.pumpAndSettle();
    expect(repo.reads, reads + 1);
    expect(find.text('Overspent'), findsOneWidget);
    expect(find.text('Over by ₹0.01'), findsOneWidget);
    final card = find.text('Over by ₹0.01');
    final before = tester.getRect(card);
    repo.failRead = true;
    revision.recordChange(FinanceTransactionType.expense);
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.getRect(card), before);
    repo.failRead = false;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets(
    'budget draft keeps its scope and ID after error and retry only rereads a committed row',
    (tester) async {
      final repo = _Budgets()..failSave = true;
      await _mount(tester, repo);
      await _tap(tester, find.text('Add budget'));
      final save = find.widgetWithText(FilledButton, 'Save budget');
      await _tap(tester, save);
      expect(
        find.text('Enter a positive limit with up to two decimal places.'),
        findsOneWidget,
      );
      final readsBeforeDraft = repo.reads;
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Expense category'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      expect(find.text('Salary'), findsNothing);
      await _tap(tester, find.text('Household groceries').last);
      final amount = find.byType(TextFormField);
      await tester.enterText(amount, '10.29');
      await tester.pump();
      expect(repo.reads, readsBeforeDraft);
      repo.gate = Completer<void>();
      await tester.tap(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.draftIds, hasLength(1));
      repo.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Could not save the budget. Try again.'),
        findsOneWidget,
      );
      expect(find.text('10.29'), findsOneWidget);
      expect(find.text('Household groceries'), findsOneWidget);

      repo.failSave = false;
      repo.failAfterSave = true;
      await _tap(tester, save);
      expect(find.text('Budget added.'), findsOneWidget);
      expect(
        find.text('Could not load budgets for this month.'),
        findsOneWidget,
      );
      repo.failRead = false;
      await _tap(tester, find.text('Retry'));
      expect(find.text('Household groceries'), findsOneWidget);
      expect(find.text('Limit ₹10.29'), findsOneWidget);
      expect(repo.draftIds, hasLength(2));
      expect(repo.draftIds.toSet(), hasLength(1));
      expect(repo.rows.single.budget.categoryId, 'groceries');
    },
  );

  testWidgets(
    'editing a budget keeps its scope and saves above a landscape keyboard',
    (tester) async {
      final repo = _Budgets();
      await repo.createBudget(
        id: 'food',
        month: _month,
        categoryId: 'groceries',
        limitPaise: 6700,
      );
      await _mount(tester, repo, narrow: true);
      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Actions for Household groceries'));
      await _tap(tester, find.text('Edit budget'));
      final save = find.widgetWithText(FilledButton, 'Save budget');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final reads = repo.reads;
      await tester.enterText(find.byType(TextFormField), '68.25');
      await tester.pumpAndSettle();
      expect(repo.reads, reads);
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(240));
      await _tap(tester, save);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(repo.limitWrites, [6825]);
      expect(repo.rows.single.budget.categoryId, 'groceries');
      expect(find.text('Budget updated.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a stale save preserves the draft and a reopen loads the refreshed limit',
    (tester) async {
      final repo = _Budgets();
      final budget = await repo.createBudget(
        id: 'all',
        month: _month,
        limitPaise: 6700,
      );
      await _mount(tester, repo);
      await _tap(tester, find.byTooltip('Actions for Overall spending'));
      await _tap(tester, find.text('Edit budget'));
      await tester.enterText(find.byType(TextFormField), '68.25');
      await tester.pumpAndSettle();
      await repo.updateLimit(
        budget.id,
        limitPaise: 5500,
        expectedUpdatedAt: budget.updatedAt,
      );
      final reads = repo.reads;
      await _tap(tester, find.text('Save budget'));
      expect(
        find.text(
          'The budget changed. Reopen it to review the latest version.',
        ),
        findsOneWidget,
      );
      expect(find.text('68.25'), findsOneWidget);
      await _tap(tester, find.byTooltip('Back'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Discard'));
      expect(repo.reads, reads + 1);
      expect(find.text('Limit ₹55.00'), findsOneWidget);
      await _tap(tester, find.byTooltip('Actions for Overall spending'));
      await _tap(tester, find.text('Edit budget'));
      expect(find.text('55.00'), findsOneWidget);
      expect(repo.limitWrites, [5500]);
    },
  );

  testWidgets(
    'past limits are read-only and archive and restore retain spent and limit at 2× text',
    (tester) async {
      final repo = _Budgets();
      await repo.createBudget(id: 'overall', month: _month, limitPaise: 6700);
      final original = repo.rows.single.budget;
      repo.rows[0] = FinanceBudgetProgress(
        budget: original,
        spentPaise: BigInt.from(6010),
      );
      await _mount(tester, repo, narrow: true);
      await _tap(tester, find.byTooltip('Previous month'));
      expect(find.text('Past month · Read-only budget limits'), findsOneWidget);
      expect(find.text('Add budget'), findsNothing);
      await _tap(tester, find.byTooltip('Next month'));
      expect(find.text('Near limit'), findsOneWidget);
      final status = find.text('Near limit');
      expect(
        tester.widget<Text>(status).style?.color,
        Theme.of(tester.element(status)).colorScheme.onSurface,
      );
      await _tap(tester, find.byTooltip('Actions for Overall spending'));
      await _tap(tester, find.text('Archive budget'));
      await _tap(tester, find.text('Cancel'));
      expect(repo.archiveWrites, 0);
      await _tap(tester, find.byTooltip('Actions for Overall spending'));
      await _tap(tester, find.text('Archive budget'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Archive'));
      expect(find.text('Archived budgets'), findsOneWidget);
      expect(find.text('Spent ₹60.10'), findsOneWidget);
      await _tap(tester, find.byTooltip('Actions for Overall spending'));
      expect(find.text('Edit budget'), findsNothing);
      await _tap(tester, find.text('Restore budget'));
      expect(find.text('Budget restored.'), findsOneWidget);
      expect(find.text('Archived budgets'), findsNothing);
      expect(repo.rows.single.budget.id, original.id);
      expect(repo.rows.single.budget.limitPaise, original.limitPaise);
      expect(repo.archiveWrites, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
