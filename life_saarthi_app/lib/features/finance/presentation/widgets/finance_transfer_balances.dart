import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_transaction.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_transaction_figures_provider.dart';
import 'finance_ui.dart';

class FinanceTransferBalances extends ConsumerWidget {
  const FinanceTransferBalances({
    super.key,
    required this.fromId,
    required this.toId,
    required this.amount,
    this.original,
  });

  final String fromId;
  final String toId;
  final TextEditingController amount;
  final FinanceTransaction? original;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fromBalance = ref.watch(financeCurrentBalanceProvider(fromId));
    final toBalance = ref.watch(financeCurrentBalanceProvider(toId));
    if ((fromBalance.isLoading && !fromBalance.hasValue) ||
        (toBalance.isLoading && !toBalance.hasValue)) {
      return const LinearProgressIndicator(
        semanticsLabel: 'Loading transfer balances',
      );
    }
    final from = fromBalance.hasError ? null : fromBalance.value;
    final to = toBalance.hasError ? null : toBalance.value;
    if (from == null || to == null) {
      return const FinanceFeedback(
        message: 'Transfer balance estimate unavailable.',
      );
    }
    return FinanceSurface(
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: amount,
        builder: (_, value, _) {
          final paise = MoneyUtils.tryParseRupees(value.text, allowZero: false);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('From current · ${MoneyUtils.formatPaise(from)}'),
              Text('To current · ${MoneyUtils.formatPaise(to)}'),
              if (paise != null) ...[
                const Divider(),
                const Text('Estimated balances after saving'),
                Text('From · ${_project(fromId, from, -paise)}'),
                Text('To · ${_project(toId, to, paise)}'),
              ],
            ],
          );
        },
      ),
    );
  }

  String _project(String accountId, int current, int proposed) {
    final saved = original;
    final removePrevious = switch (saved) {
      null => 0,
      _ when saved.accountId == accountId => saved.amountPaise,
      _ when saved.destinationAccountId == accountId => -saved.amountPaise,
      _ => 0,
    };
    final projected =
        BigInt.from(current) +
        BigInt.from(removePrevious) +
        BigInt.from(proposed);
    return projected.abs() > BigInt.from(MoneyUtils.maxAbsPaise)
        ? 'Outside supported range'
        : MoneyUtils.formatPaise(projected.toInt());
  }
}
