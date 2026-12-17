import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_budget.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_budget_provider.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_ui.dart';
import 'finance_budget_form_screen.dart';

enum _BudgetAction { edit, archive, restore }

class FinanceBudgetsScreen extends ConsumerStatefulWidget {
  const FinanceBudgetsScreen({super.key});

  @override
  ConsumerState<FinanceBudgetsScreen> createState() =>
      _FinanceBudgetsScreenState();
}

class _FinanceBudgetsScreenState extends ConsumerState<FinanceBudgetsScreen> {
  final _feedback = GlobalKey<ScaffoldMessengerState>();
  late DateTime _month;
  bool _busy = false;

  DateTime get _currentMonth => FinanceDateUtils.monthStart(
    ref.read(financeTransactionClockProvider)().toLocal(),
  );

  @override
  void initState() {
    super.initState();
    _month = _currentMonth;
  }

  void _stepMonth(int amount) {
    _feedback.currentState?.removeCurrentSnackBar();
    setState(() => _month = DateTime.utc(_month.year, _month.month + amount));
  }

  void _showFeedback(String message) {
    _feedback.currentState
      ?..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openForm({FinanceBudget? original}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing || _month != _currentMonth) return;
    setState(() => _busy = true);
    try {
      final saved = await Navigator.of(context).push<FinanceBudget>(
        MaterialPageRoute(
          builder: (_) =>
              FinanceBudgetFormScreen(month: _month, original: original),
        ),
      );
      if (saved == null || !mounted || lifecycle.isClosing) return;
      _showFeedback(original == null ? 'Budget added.' : 'Budget updated.');
      ref.invalidate(financeBudgetProgressProvider(saved.month));
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _busy = false);
    }
  }

  Future<void> _setArchived(
    FinanceBudget budget, {
    required bool archived,
  }) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing || _month != _currentMonth) return;
    setState(() => _busy = true);
    try {
      if (archived) {
        final confirmed = await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (dialog) => ResponsiveAlertDialog(
            title: const Text('Archive budget?'),
            content: const Text(
              'Its limit and spending history will remain available in this month.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialog).pop(true),
                child: const Text('Archive'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted || lifecycle.isClosing) return;
      }
      final saved = await ref
          .read(financeBudgetRepositoryProvider)
          .setArchived(
            budget.id,
            archived: archived,
            expectedUpdatedAt: budget.updatedAt,
          );
      if (!mounted || lifecycle.isClosing) return;
      _showFeedback(archived ? 'Budget archived.' : 'Budget restored.');
      ref.invalidate(financeBudgetProgressProvider(saved.month));
    } on FinanceBudgetError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      _showFeedback(
        !archived && error.issue == FinanceBudgetIssue.ineligibleCategory
            ? 'Restore the original expense category before restoring this budget.'
            : financeBudgetErrorMessage(error),
      );
      if (error.issue == FinanceBudgetIssue.stale ||
          error.issue == FinanceBudgetIssue.missing) {
        ref.invalidate(financeBudgetProgressProvider(budget.month));
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        _showFeedback('Could not change the budget. Try again.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = financeBudgetProgressProvider(_month);
    final result = ref.watch(provider);
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((state) => state.categories),
    );
    final categoryNames = {
      for (final category in categories)
        category.id: category.isArchived
            ? '${category.name} (archived)'
            : category.name,
    };
    String scope(FinanceBudget budget) => budget.isOverall
        ? 'Overall spending'
        : categoryNames[budget.categoryId] ?? 'Expense category';
    final theme = Theme.of(context);
    final current = _currentMonth;
    final editable = _month == current && !_busy && !result.isLoading;
    final items = <FinanceBudgetProgress>[...?result.value]
      ..sort((first, second) {
        if (first.budget.isOverall != second.budget.isOverall) {
          return first.budget.isOverall ? -1 : 1;
        }
        return scope(first.budget).compareTo(scope(second.budget));
      });
    final monthText = MaterialLocalizations.of(context).formatMonthYear(_month);
    final active = items.where((entry) => !entry.budget.isArchived);
    final archived = items.where((entry) => entry.budget.isArchived);
    Widget card(FinanceBudgetProgress item) => _BudgetCard(
      key: ValueKey(item.budget.id),
      item: item,
      scope: scope(item.budget),
      onAction: editable
          ? (action) => switch (action) {
              _BudgetAction.edit => _openForm(original: item.budget),
              _BudgetAction.archive => _setArchived(
                item.budget,
                archived: true,
              ),
              _BudgetAction.restore => _setArchived(
                item.budget,
                archived: false,
              ),
            }
          : null,
    );

    final scaffold = Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(FinanceSpacing.large),
              children: [
                FinanceSurface(
                  compact: true,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous month',
                        onPressed:
                            _busy || (_month.year == 1 && _month.month == 1)
                            ? null
                            : () => _stepMonth(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                monthText,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            const Text(
                              'All accounts',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next month',
                        onPressed: _busy || !_month.isBefore(current)
                            ? null
                            : () => _stepMonth(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: FinanceSpacing.small),
                if (_month == current)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: editable ? () => _openForm() : null,
                      icon: const Icon(Icons.add),
                      label: const Text('Add budget'),
                    ),
                  )
                else
                  const Text('Past month · Read-only budget limits'),
                if (result.isLoading && !result.hasValue)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Loading budgets',
                  )
                else if (result.hasError && items.isEmpty)
                  FinanceFeedback(
                    message: 'Could not load budgets for this month.',
                    actionLabel: 'Retry',
                    onAction: () => ref.invalidate(provider),
                  )
                else if (items.isEmpty)
                  const Text('No budgets for this month.'),
                for (final item in active)
                  Padding(
                    padding: const EdgeInsets.only(top: FinanceSpacing.small),
                    child: card(item),
                  ),
                if (archived.isNotEmpty) ...[
                  const SizedBox(height: FinanceSpacing.large),
                  Semantics(
                    header: true,
                    child: Text(
                      'Archived budgets',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  for (final item in archived)
                    Padding(
                      padding: const EdgeInsets.only(top: FinanceSpacing.small),
                      child: card(item),
                    ),
                ],
                if (result.hasError && items.isNotEmpty)
                  FinanceFeedback(
                    message: 'Could not load budgets for this month.',
                    actionLabel: 'Retry',
                    onAction: () => ref.invalidate(provider),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_busy,
      child: ScaffoldMessenger(key: _feedback, child: scaffold),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    super.key,
    required this.item,
    required this.scope,
    this.onAction,
  });

  final FinanceBudgetProgress item;
  final String scope;
  final ValueChanged<_BudgetAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final limit = MoneyUtils.formatPaise(item.budget.limitPaise);
    final spent = MoneyUtils.formatAggregatePaise(item.spentPaise);
    final remaining = item.remainingPaise;
    final remainingText = MoneyUtils.formatAggregatePaise(remaining.abs());
    final status = switch (item.status) {
      FinanceBudgetStatus.withinLimit => 'Within limit',
      FinanceBudgetStatus.nearLimit => 'Near limit',
      FinanceBudgetStatus.limitReached => 'Limit reached',
      FinanceBudgetStatus.overspent => 'Overspent',
    };
    final color = switch (item.status) {
      FinanceBudgetStatus.withinLimit => theme.colorScheme.primary,
      FinanceBudgetStatus.nearLimit ||
      FinanceBudgetStatus.limitReached => theme.colorScheme.tertiary,
      FinanceBudgetStatus.overspent => theme.colorScheme.error,
    };
    final progress = remaining <= BigInt.zero
        ? 1.0
        : (item.spentPaise *
                      BigInt.from(10000) ~/
                      BigInt.from(item.budget.limitPaise))
                  .toInt() /
              10000;
    return FinanceSurface(
      compact: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: FinanceSpacing.small,
        children: [
          Row(
            children: [
              Expanded(child: Text(scope, style: theme.textTheme.titleMedium)),
              if (onAction != null)
                PopupMenuButton<_BudgetAction>(
                  tooltip: 'Actions for $scope',
                  onSelected: onAction,
                  itemBuilder: (_) => item.budget.isArchived
                      ? const [
                          PopupMenuItem(
                            value: _BudgetAction.restore,
                            child: Text('Restore budget'),
                          ),
                        ]
                      : const [
                          PopupMenuItem(
                            value: _BudgetAction.edit,
                            child: Text('Edit budget'),
                          ),
                          PopupMenuItem(
                            value: _BudgetAction.archive,
                            child: Text('Archive budget'),
                          ),
                        ],
                ),
            ],
          ),
          Wrap(
            spacing: FinanceSpacing.medium,
            runSpacing: FinanceSpacing.small,
            children: [FinanceAmount('Spent $spent'), Text('Limit $limit')],
          ),
          ExcludeSemantics(
            child: LinearProgressIndicator(value: progress, color: color),
          ),
          Text(
            status,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            remaining.isNegative
                ? 'Over by $remainingText'
                : '$remainingText remaining',
          ),
        ],
      ),
    );
  }
}
