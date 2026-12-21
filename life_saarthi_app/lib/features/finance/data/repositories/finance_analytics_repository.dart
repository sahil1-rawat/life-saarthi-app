import '../models/finance_budget.dart';
import '../models/finance_report.dart';
import '../models/finance_report_period.dart';
import 'finance_budget_repository.dart';
import 'finance_report_repository.dart';

typedef FinanceCategorySpending = ({String categoryId, BigInt amountPaise});

class FinanceAnalytics {
  const FinanceAnalytics({
    required this.period,
    required this.incomePaise,
    required this.expensePaise,
    required this.previous,
    required this.trend,
    required this.spendingByCategory,
    required this.budgets,
    required this.futureDatedEntries,
  });

  final FinanceReportPeriod period;
  final BigInt incomePaise;
  final BigInt expensePaise;
  final FinanceReport? previous;
  final List<FinanceReport> trend;
  final List<FinanceCategorySpending> spendingByCategory;
  final List<FinanceBudgetProgress>? budgets;
  final int futureDatedEntries;

  BigInt get savingsPaise => incomePaise - expensePaise;
}

class FinanceAnalyticsRepository {
  const FinanceAnalyticsRepository({
    required FinanceReportRepository reports,
    required FinanceBudgetRepository budgets,
  }) : _reports = reports,
       _budgets = budgets;

  final FinanceReportRepository _reports;
  final FinanceBudgetRepository _budgets;
  static const _maxBuckets = 12;

  Future<FinanceAnalytics> getAnalytics(FinanceReportRequest request) async {
    final period = request.period;
    final previous = period.previous;
    final reports = await _reports.getReports([
      ?previous,
      ..._buckets(period),
    ], accountId: request.accountId);
    final trend = previous == null ? reports : reports.skip(1);
    var income = BigInt.zero;
    var expense = BigInt.zero;
    var futureDated = 0;
    final distribution = <String, BigInt>{};
    for (final report in trend) {
      income += report.incomePaise;
      expense += report.expensePaise;
      futureDated += report.futureDatedEntries;
      for (final entry in report.expenseByCategory.entries) {
        distribution.update(
          entry.key,
          (spent) => spent + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }
    final categorySpending =
        [
          for (final entry in distribution.entries)
            (categoryId: entry.key, amountPaise: entry.value),
        ]..sort((a, b) {
          final amount = b.amountPaise.compareTo(a.amountPaise);
          return amount == 0 ? a.categoryId.compareTo(b.categoryId) : amount;
        });

    // Budget spending uses this report's exact expense snapshot. Fetch only
    // the saved limits, since both features use the same monthly expense
    // scope. Refunds net into the snapshot (section 18), so a refund-heavy
    // period can net negative; progress clamps at zero while the analytics
    // totals keep the exact netted figures.
    final budgetLimits =
        request.accountId == null && period.kind == FinancePeriodKind.month
        ? await _budgets.getBudgets(period.firstDate)
        : null;
    final budgetProgress = <FinanceBudgetProgress>[];
    if (budgetLimits != null) {
      for (final budget in budgetLimits) {
        final spent = budget.isOverall
            ? expense
            : distribution[budget.categoryId] ?? BigInt.zero;
        budgetProgress.add(
          FinanceBudgetProgress(
            budget: budget,
            spentPaise: spent.isNegative ? BigInt.zero : spent,
          ),
        );
      }
    }
    return FinanceAnalytics(
      period: period,
      incomePaise: income,
      expensePaise: expense,
      previous: previous == null ? null : reports.first,
      trend: List.unmodifiable(trend),
      spendingByCategory: List.unmodifiable(categorySpending),
      budgets: budgetLimits == null ? null : List.unmodifiable(budgetProgress),
      futureDatedEntries: futureDated,
    );
  }

  static List<FinanceReportPeriod> _buckets(FinanceReportPeriod period) {
    if (period.kind == FinancePeriodKind.year) {
      return [
        for (var month = 1; month <= _maxBuckets; month++)
          FinanceReportPeriod.containing(
            FinancePeriodKind.month,
            DateTime.utc(period.firstDate.year, month),
          ),
      ];
    }
    final lastDate = period.lastDate;
    final days = lastDate.difference(period.firstDate).inDays + 1;
    final bucketLength = Duration(
      days: (days + _maxBuckets - 1) ~/ _maxBuckets,
    );
    final buckets = <FinanceReportPeriod>[];
    for (
      var start = period.firstDate;
      !start.isAfter(lastDate);
      start = start.add(bucketLength)
    ) {
      final limit = start.add(bucketLength - const Duration(days: 1));
      final end = limit.isAfter(lastDate) ? lastDate : limit;
      buckets.add(
        start == end
            ? FinanceReportPeriod.containing(FinancePeriodKind.day, start)
            : FinanceReportPeriod.custom(start, end),
      );
    }
    return buckets;
  }
}
