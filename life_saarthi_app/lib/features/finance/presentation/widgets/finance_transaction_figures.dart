import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_account.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../providers/finance_transaction_figures_provider.dart';

class FinanceTransactionFigures extends ConsumerWidget {
  const FinanceTransactionFigures({
    super.key,
    required this.filters,
    this.account,
  });

  final FinanceTransactionHistoryFilters filters;
  final FinanceAccount? account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryProvider = financeTransactionSummaryProvider(filters);
    final totals = filters.type == FinanceTransactionType.transfer
        ? null
        : ref.watch(summaryProvider);
    final selected = account;
    final balanceProvider = selected == null
        ? null
        : financeCurrentBalanceProvider(selected.id);
    final balance = balanceProvider == null ? null : ref.watch(balanceProvider);
    final style = Theme.of(context).textTheme.titleSmall;

    if (totals == null && balance == null) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          spacing: 4,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selected != null && balance != null) ...[
              Text('Current balance', style: style),
              balance.when(
                skipLoadingOnRefresh: false,
                data: (paise) => Text(MoneyUtils.formatPaise(paise)),
                loading: () => const LinearProgressIndicator(
                  semanticsLabel: 'Loading current balance',
                ),
                error: (error, _) => _FigureError(
                  message: switch (error) {
                    FinanceTransactionError(
                      issue: FinanceTransactionIssue.balanceOutOfRange,
                    ) =>
                      'Current balance is outside the supported range.',
                    FinanceTransactionError(
                      issue: FinanceTransactionIssue.balanceUnavailable,
                    ) =>
                      'Current balance unavailable for this account.',
                    _ => 'Unable to load current balance.',
                  },
                  onRetry: () => ref.invalidate(
                    financeCurrentBalanceProvider(selected.id),
                  ),
                  retryLabel: 'Retry balance',
                ),
              ),
              Text(
                'Opening balance · ${MoneyUtils.formatPaise(selected.openingBalancePaise)}',
              ),
              if (totals != null) const Divider(),
            ],
            if (totals != null) ...[
              Text('Filtered totals', style: style),
              totals.when(
                skipLoadingOnRefresh: false,
                data: (summary) => Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text('Income · ${_total(summary.incomePaise)}'),
                    Text('Expense · ${_total(summary.expensePaise)}'),
                  ],
                ),
                loading: () => const LinearProgressIndicator(
                  semanticsLabel: 'Loading filtered totals',
                ),
                error: (_, _) => _FigureError(
                  message: 'Unable to load filtered totals.',
                  onRetry: () => ref.invalidate(summaryProvider),
                  retryLabel: 'Retry totals',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _total(int? paise) =>
      paise == null ? 'Outside supported range' : MoneyUtils.formatPaise(paise);
}

class _FigureError extends StatelessWidget {
  const _FigureError({
    required this.message,
    required this.onRetry,
    required this.retryLabel,
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(message),
      TextButton(onPressed: onRetry, child: Text(retryLabel)),
    ],
  );
}
