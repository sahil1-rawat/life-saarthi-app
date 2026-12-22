import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_report_period.dart';
import '../../data/repositories/finance_analytics_repository.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_analytics_provider.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_period_controls.dart';
import '../widgets/finance_ui.dart';
import 'finance_transactions_screen.dart';

class FinanceAnalyticsScreen extends ConsumerStatefulWidget {
  const FinanceAnalyticsScreen({super.key});

  @override
  ConsumerState<FinanceAnalyticsScreen> createState() =>
      _FinanceAnalyticsScreenState();
}

class _FinanceAnalyticsScreenState
    extends ConsumerState<FinanceAnalyticsScreen> {
  late FinanceReportPeriod _period;
  bool _showSavings = false;
  bool _openingHistory = false;
  static const _visibleCategories = 6;

  @override
  void initState() {
    super.initState();
    final clock = ref.read(financeTransactionClockProvider);
    _period = FinanceReportPeriod.containing(
      FinancePeriodKind.month,
      FinanceDateUtils.localDate(clock()),
    );
  }

  Future<void> _viewExpenses(
    FinanceReportPeriod period, {
    String? categoryId,
  }) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingHistory || lifecycle.isClosing) return;
    setState(() => _openingHistory = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => FinanceTransactionsScreen(
            initialDateRange: financePeriodRange(period),
            initialCategoryId: categoryId,
            initialType: FinanceTransactionType.expense,
          ),
        ),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingHistory = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = financeAnalyticsProvider((
      period: _period,
      accountId: null,
    ));
    final result = ref.watch(provider);
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((state) => state.categories),
    );
    final names = {
      for (final category in categories)
        category.id: category.isArchived
            ? '${category.name} (archived)'
            : category.name,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Spending analytics')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(FinanceSpacing.large),
              children: [
                FinanceSurface(
                  compact: true,
                  child: Column(
                    spacing: FinanceSpacing.small,
                    children: [
                      FinancePeriodControls(
                        period: _period,
                        enabled: !_openingHistory,
                        onChanged: (period) => setState(() => _period = period),
                      ),
                      const Text('All accounts, including archived'),
                    ],
                  ),
                ),
                const SizedBox(height: FinanceSpacing.medium),
                ...result.when(
                  skipLoadingOnReload: true,
                  loading: () => [
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading analytics',
                    ),
                  ],
                  error: (_, _) => [
                    FinanceFeedback(
                      message: 'Could not load spending analytics.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(provider),
                    ),
                  ],
                  data: (analytics) => _sections(context, analytics, names),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    FinanceAnalytics analytics,
    Map<String, String> names,
  ) {
    String name(String id) => names[id] ?? 'Expense category';
    final distribution = analytics.spendingByCategory;
    Widget trendRow(FinanceReportPeriod period, BigInt value, BigInt largest) =>
        _AmountBar(
          label: financePeriodLabel(context, period),
          value: value,
          largest: largest,
          onTap: _showSavings || _openingHistory
              ? null
              : () => _viewExpenses(period),
        );
    final trendAmounts = [
      for (final item in analytics.trend)
        _showSavings ? item.ordinarySurplusPaise : item.expensePaise,
    ];
    final largestTrend = trendAmounts.fold(
      BigInt.zero,
      (largest, amount) => amount.abs() > largest ? amount.abs() : largest,
    );
    // Category-bar denominator: largest magnitude, mirroring largestTrend.
    // A refund-netted (all-negative) distribution previously passed the
    // signed first amount, so every bar compared against a negative limit
    // and rendered full-width error red. Purely visual: exact nets stay
    // displayed, negative values stay error-colored, and no netting,
    // clamping or total semantics change (proposal section 18).
    final largestCategoryMagnitude = distribution.fold(
      BigInt.zero,
      (largest, category) => category.amountPaise.abs() > largest
          ? category.amountPaise.abs()
          : largest,
    );
    final budgets = analytics.budgets;
    return [
      if (analytics.futureDatedEntries > 0)
        Text(
          'Includes ${analytics.futureDatedEntries} future-dated ${analytics.futureDatedEntries == 1 ? 'entry' : 'entries'}.',
        ),
      _section(context, 'Spending by category', [
        if (distribution.isEmpty)
          const Text(
            'No expenses in this period. Choose another period to explore spending.',
          ),
        for (final category in distribution.take(_visibleCategories))
          _AmountBar(
            label: name(category.categoryId),
            value: category.amountPaise,
            largest: largestCategoryMagnitude,
            onTap: _openingHistory
                ? null
                : () => _viewExpenses(
                    analytics.period,
                    categoryId: category.categoryId,
                  ),
          ),
        if (distribution.length > _visibleCategories)
          ExpansionTile(
            title: const Text('More categories'),
            children: [
              for (final category in distribution.skip(_visibleCategories))
                ListTile(
                  title: Text(name(category.categoryId)),
                  subtitle: Text(
                    MoneyUtils.formatAggregatePaise(category.amountPaise),
                  ),
                  onTap: _openingHistory
                      ? null
                      : () => _viewExpenses(
                          analytics.period,
                          categoryId: category.categoryId,
                        ),
                ),
            ],
          ),
      ]),
      _section(context, 'Trends', [
        Wrap(
          spacing: FinanceSpacing.small,
          runSpacing: 4,
          children: [
            ChoiceChip(
              showCheckmark: false,
              label: const Text('Spending'),
              selected: !_showSavings,
              onSelected: (_) => setState(() => _showSavings = false),
            ),
            ChoiceChip(
              showCheckmark: false,
              label: const Text('Savings'),
              selected: _showSavings,
              onSelected: (_) => setState(() => _showSavings = true),
            ),
          ],
        ),
        for (final (index, item) in analytics.trend.indexed)
          trendRow(item.period, trendAmounts[index], largestTrend),
      ]),
      if (analytics.previous case final previous?)
        _section(context, 'Previous period', [
          Text(financePeriodLabel(context, previous.period)),
          _comparison('Income', analytics.incomePaise, previous.incomePaise),
          _comparison(
            'Expenses',
            analytics.expensePaise,
            previous.expensePaise,
          ),
          _comparison(
            'Savings',
            analytics.savingsPaise,
            previous.ordinarySurplusPaise,
          ),
        ]),
      _section(context, 'Budget vs actual', [
        if (budgets == null)
          const Text('Choose Month to compare spending with budget limits.')
        else if (budgets.isEmpty)
          const Text('No budgets for this month.')
        else
          for (final item in budgets)
            _AmountBar(
              label: [
                item.budget.isOverall
                    ? 'Overall spending'
                    : name(item.budget.categoryId!),
                if (item.budget.isArchived) 'Archived budget',
              ].join(' · '),
              value: item.spentPaise,
              largest: BigInt.from(item.budget.limitPaise),
              detail: 'Limit ${MoneyUtils.formatPaise(item.budget.limitPaise)}',
              onTap: _openingHistory
                  ? null
                  : () => _viewExpenses(
                      analytics.period,
                      categoryId: item.budget.categoryId,
                    ),
            ),
      ]),
    ];
  }

  static Widget _section(
    BuildContext context,
    String label,
    List<Widget> children,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: FinanceSpacing.medium),
    child: FinanceSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: FinanceSpacing.small,
        children: [
          Semantics(
            header: true,
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          ...children,
        ],
      ),
    ),
  );

  static Widget _comparison(String label, BigInt current, BigInt previous) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          Wrap(
            spacing: FinanceSpacing.small,
            children: [
              Text('Current ${MoneyUtils.formatAggregatePaise(current)}'),
              Text('Previous ${MoneyUtils.formatAggregatePaise(previous)}'),
            ],
          ),
        ],
      );
}

class _AmountBar extends StatelessWidget {
  const _AmountBar({
    required this.label,
    required this.value,
    required this.largest,
    this.detail,
    this.onTap,
  });

  final String label;
  final BigInt value;
  final BigInt largest;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final magnitude = value.abs();
    final progress = largest == BigInt.zero
        ? 0.0
        : magnitude >= largest
        ? 1.0
        : (magnitude * BigInt.from(10000) ~/ largest).toInt() / 10000;
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: FinanceSpacing.small),
      child: Column(
        spacing: 4,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              if (onTap != null)
                const ExcludeSemantics(
                  child: Icon(Icons.chevron_right, size: 18),
                ),
            ],
          ),
          Wrap(
            spacing: FinanceSpacing.small,
            children: [
              FinanceAmount(MoneyUtils.formatAggregatePaise(value)),
              if (detail case final text?) Text(text),
            ],
          ),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: progress,
              color: value.isNegative ? colors.error : colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? body
        : Semantics(
            button: true,
            child: InkWell(onTap: onTap, child: body),
          );
  }
}
