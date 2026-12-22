import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_analytics_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_analytics_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_ui.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

// AT-06 sub-step 5 (5.8): the analytics category-bar denominator fix. A
// refund-netted (all-negative) distribution previously passed the signed
// first amount as the bar limit, so every bar compared against a negative
// limit and rendered full-width error red. The denominator is now the
// largest magnitude (mirroring largestTrend) — purely visual: exact nets
// stay displayed, negative values stay error-colored, and no netting,
// clamping or total semantics change (proposal section 18).
//
// These tests run the real analytics repository (netting + sorting) over
// fake report/budget repositories and assert the rendered bar geometry,
// color and exact net amounts.

final _today = DateTime(2026, 12, 22, 10);

FinanceCategory _category(String id, FinanceCategoryType type) =>
    FinanceCategory(
      id: id,
      name: id,
      type: type,
      createdAt: _today,
      updatedAt: _today,
    );

FinanceReport _report(
  FinanceReportPeriod period, {
  required Map<String, BigInt> expenseByCategory,
  BigInt? income,
}) => FinanceReport(
  period: period,
  accountId: null,
  accountCount: 1,
  openingBalancePaise: null,
  openingCapitalPaise: BigInt.zero,
  incomePaise: income ?? BigInt.zero,
  expensePaise: expenseByCategory.values.fold(
    BigInt.zero,
    (sum, value) => sum + value,
  ),
  incomingTransfersPaise: BigInt.zero,
  outgoingTransfersPaise: BigInt.zero,
  closingBalancePaise: null,
  expenseByCategory: expenseByCategory,
  entryCount: expenseByCategory.length,
  futureDatedEntries: 0,
  unsupportedEntries: 0,
);

class _Reports extends Fake implements FinanceReportRepository {
  _Reports(this.reports);

  final List<FinanceReport> reports;

  @override
  Future<List<FinanceReport>> getReports(
    List<FinanceReportPeriod> periods, {
    String? accountId,
  }) async => reports;
}

class _Budgets extends Fake implements FinanceBudgetRepository {
  @override
  Future<List<FinanceBudget>> getBudgets(DateTime month) async => [];
}

class _Categories extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    _category('Groceries', FinanceCategoryType.expense),
    _category('Transport', FinanceCategoryType.expense),
    _category('Dining', FinanceCategoryType.expense),
    _category('Salary', FinanceCategoryType.income),
  ];
}

void main() {
  late FinanceReportPeriod period;

  setUp(() {
    period = FinanceReportPeriod.containing(FinancePeriodKind.month, _today);
  });

  Future<void> mount(WidgetTester tester, _Reports reports) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financeAnalyticsRepositoryProvider.overrideWithValue(
            FinanceAnalyticsRepository(reports: reports, budgets: _Budgets()),
          ),
          financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
          financeTransactionClockProvider.overrideWithValue(() => _today),
        ],
        child: MaterialApp(home: FinanceAnalyticsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder sectionBars(String label) => find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byType(FinanceSurface),
    ),
    matching: find.byType(LinearProgressIndicator),
  );

  ColorScheme schemeOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(FinanceAnalyticsScreen))).colorScheme;

  testWidgets(
    'all-negative category distribution renders proportional error-colored '
    'bars instead of full-width red',
    (tester) async {
      // Refund-netted month: both categories net negative. Sorted by net
      // amount descending, Transport (-10,000) renders before Groceries
      // (-30,000).
      final reports = _Reports([
        _report(
          period.previous!,
          expenseByCategory: {'Groceries': BigInt.from(80000)},
        ),
        _report(
          period,
          expenseByCategory: {
            'Groceries': BigInt.from(-30000),
            'Transport': BigInt.from(-10000),
          },
        ),
      ]);
      await mount(tester, reports);

      final bars = sectionBars('Spending by category');
      expect(bars, findsNWidgets(2));
      final transport = tester.widget<LinearProgressIndicator>(bars.at(0));
      final groceries = tester.widget<LinearProgressIndicator>(bars.at(1));

      // Regression pin: the denominator is the largest magnitude, not the
      // signed first amount. Under the old denominator both bars compared
      // against -10,000 and rendered full width; now Transport is exactly
      // one third and Groceries (the largest magnitude) is full width.
      expect(transport.value, closeTo(1 / 3, 0.0001));
      expect(groceries.value, 1.0);

      // Negative nets stay error-colored.
      final scheme = schemeOf(tester);
      expect(transport.color, scheme.error);
      expect(groceries.color, scheme.error);

      // Exact nets stay displayed — no clamping, no netting into zero, and
      // the totals keep the exact netted figures.
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(-30000))),
        findsOneWidget,
      );
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(-10000))),
        findsOneWidget,
      );
      // Nothing was clamped to a genuine zero display.
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.zero)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'positive distribution is unchanged: proportional primary-colored bars',
    (tester) async {
      final reports = _Reports([
        _report(
          period.previous!,
          expenseByCategory: {'Groceries': BigInt.from(10000)},
        ),
        _report(
          period,
          expenseByCategory: {
            'Groceries': BigInt.from(50000),
            'Transport': BigInt.from(25000),
          },
        ),
      ]);
      await mount(tester, reports);

      final bars = sectionBars('Spending by category');
      expect(bars, findsNWidgets(2));
      final groceries = tester.widget<LinearProgressIndicator>(bars.at(0));
      final transport = tester.widget<LinearProgressIndicator>(bars.at(1));

      expect(groceries.value, 1.0);
      expect(transport.value, closeTo(0.5, 0.0001));

      final scheme = schemeOf(tester);
      expect(groceries.color, scheme.primary);
      expect(transport.color, scheme.primary);

      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(50000))),
        findsOneWidget,
      );
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(25000))),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mixed distribution keeps exact nets per bar and leaves trend semantics '
    'untouched',
    (tester) async {
      // Groceries nets positive, Dining nets negative from refund-heavy
      // history: the shared magnitude denominator scales both against
      // Groceries, each keeps its own color, and the trend bar (exact net
      // total) stays primary.
      final reports = _Reports([
        _report(
          period.previous!,
          expenseByCategory: {'Groceries': BigInt.from(5000)},
        ),
        _report(
          period,
          expenseByCategory: {
            'Groceries': BigInt.from(60000),
            'Dining': BigInt.from(-20000),
          },
        ),
      ]);
      await mount(tester, reports);

      final bars = sectionBars('Spending by category');
      expect(bars, findsNWidgets(2));
      final groceries = tester.widget<LinearProgressIndicator>(bars.at(0));
      final dining = tester.widget<LinearProgressIndicator>(bars.at(1));

      expect(groceries.value, 1.0);
      expect(dining.value, closeTo(1 / 3, 0.0001));

      final scheme = schemeOf(tester);
      expect(groceries.color, scheme.primary);
      expect(dining.color, scheme.error);

      // Exact nets displayed per category — no netting across categories.
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(60000))),
        findsOneWidget,
      );
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.from(-20000))),
        findsOneWidget,
      );

      // The trend section consumes the exact net total (60,000 - 20,000 =
      // 40,000, positive) and is unaffected by the negative category bar.
      final trendBars = sectionBars('Trends');
      expect(trendBars, findsOneWidget);
      final trend = tester.widget<LinearProgressIndicator>(trendBars);
      expect(trend.value, 1.0);
      expect(trend.color, scheme.primary);
      expect(tester.takeException(), isNull);
    },
  );
}
