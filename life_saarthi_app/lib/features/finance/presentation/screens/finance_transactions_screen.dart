import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../widgets/finance_dashboard_colors.dart';

class FinanceTransactionsScreen extends ConsumerStatefulWidget {
  const FinanceTransactionsScreen({super.key, this.accountId});

  final String? accountId;

  @override
  ConsumerState<FinanceTransactionsScreen> createState() =>
      _FinanceTransactionsScreenState();
}

class _FinanceTransactionsScreenState
    extends ConsumerState<FinanceTransactionsScreen> {
  FinanceTransactionCursor? _cursor;

  @override
  Widget build(BuildContext context) {
    final request = (accountId: widget.accountId, cursor: _cursor);
    final provider = financeTransactionHistoryProvider(request);
    final result = ref.watch(provider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((s) => s.accounts),
    );
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((s) => s.categories),
    );
    final accountNames = {
      for (final account in accounts)
        account.id: account.isArchived
            ? '${account.name} (archived)'
            : account.name,
    };
    final categoryNames = {
      for (final category in categories)
        category.id: category.isArchived
            ? '${category.name} (archived)'
            : category.name,
    };
    final colors = FinanceDashboardColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Transactions')),
      backgroundColor: colors.page,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.accountId != null)
                  Text(
                    accountNames[widget.accountId] ?? 'Selected account',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ...result.when(
                  skipLoadingOnRefresh: false,
                  loading: () => [
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading transactions',
                    ),
                  ],
                  error: (_, _) => [
                    const Text('Unable to load transactions.'),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => ref.invalidate(provider),
                        child: const Text('Retry'),
                      ),
                    ),
                  ],
                  data: (page) => [
                    if (page.entries.isEmpty)
                      const Text('No transactions found'),
                    for (final entry in page.entries)
                      _TransactionRow(
                        key: ValueKey(entry.id),
                        transaction: entry,
                        account:
                            accountNames[entry.accountId] ??
                            'Account unavailable',
                        category:
                            categoryNames[entry.categoryId] ??
                            'Category unavailable',
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (_cursor != null)
                          TextButton(
                            onPressed: () => setState(() => _cursor = null),
                            child: const Text('First page'),
                          ),
                        if (page.next != null)
                          TextButton(
                            onPressed: () =>
                                setState(() => _cursor = page.next),
                            child: const Text('Next page'),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    super.key,
    required this.transaction,
    required this.account,
    required this.category,
  });

  final FinanceTransaction transaction;
  final String account;
  final String category;

  @override
  Widget build(BuildContext context) {
    final type = transaction.type == FinanceTransactionType.income
        ? 'Income'
        : 'Expense';
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(transaction.transactionDate.toLocal());
    final note = transaction.note;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              '$type · ${MoneyUtils.formatPaise(transaction.amountPaise)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(account),
            Text(category),
            Text(date),
            if (note != null && note.isNotEmpty) Text(note),
          ],
        ),
      ),
    );
  }
}
