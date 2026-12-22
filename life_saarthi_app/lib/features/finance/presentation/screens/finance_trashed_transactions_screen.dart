import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_figures_provider.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_ui.dart';

class FinanceTrashedTransactionsScreen extends ConsumerStatefulWidget {
  const FinanceTrashedTransactionsScreen({super.key});

  @override
  ConsumerState<FinanceTrashedTransactionsScreen> createState() =>
      _FinanceTrashedTransactionsScreenState();
}

class _FinanceTrashedTransactionsScreenState
    extends ConsumerState<FinanceTrashedTransactionsScreen> {
  FinanceTransactionCursor? _cursor;
  String? _restoring;
  String? _message;

  Future<void> _restore(FinanceTransaction entry) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_restoring != null || lifecycle.isClosing) return;
    setState(() {
      _restoring = entry.id;
      _message = null;
    });
    try {
      final restored = await ref
          .read(financeTransactionRepositoryProvider)
          .restoreTransaction(entry.id, expectedUpdatedAt: entry.updatedAt);
      if (!mounted || lifecycle.isClosing) return;
      setState(() {
        _cursor = null;
        _message = restored.isTransfer
            ? 'Transfer restored.'
            : 'Transaction restored.';
      });
      refreshAfterTransactionRecovery(ref, restored);
    } on FinanceTransactionError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      final changed =
          error.issue == FinanceTransactionIssue.stale ||
          error.issue == FinanceTransactionIssue.missing;
      setState(() {
        _message = switch (error.issue) {
          FinanceTransactionIssue.futureDate =>
            'You can restore this entry on or after its recorded date.',
          FinanceTransactionIssue.stale || FinanceTransactionIssue.missing =>
            'This entry changed. Review Recently Deleted before trying again.',
          _ =>
            'This entry could not be restored. Check its original accounts and category.',
        };
      });
      if (changed) ref.invalidate(financeDeletedHistoryProvider(_cursor));
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _message = 'Could not restore this entry. Try again.');
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _restoring = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = financeDeletedHistoryProvider(_cursor);
    final result = ref.watch(provider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((state) => state.accounts),
    );
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((state) => state.categories),
    );
    final names = {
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
    final date = MaterialLocalizations.of(context).formatShortDate;
    final theme = Theme.of(context);
    final page = result.hasError ? null : result.value;
    final canAct = _restoring == null && !result.isLoading;
    return PopScope(
      canPop: _restoring == null,
      child: Scaffold(
        appBar: AppBar(title: const Text('Recently Deleted')),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(FinanceSpacing.large),
                    children: [
                      Text('All accounts', style: theme.textTheme.titleMedium),
                      const SizedBox(height: FinanceSpacing.small),

                      if (result.isLoading && page == null)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Loading deleted entries',
                        )
                      else if (result.hasError)
                        FinanceFeedback(
                          message: 'Could not load Recently Deleted.',
                          actionLabel: 'Retry',
                          onAction: () => ref.invalidate(provider),
                        )
                      else if (page != null && page.entries.isEmpty)
                        const Text('No deleted transactions.'),
                      if (!result.hasError && page != null)
                        for (final entry in page.entries)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: FinanceSpacing.small,
                            ),
                            child: FinanceSurface(
                              key: ValueKey(entry.id),
                              compact: true,
                              child: Column(
                                spacing: 4,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.isTransfer
                                        ? 'Account transfer'
                                        : categoryNames[entry.categoryId] ??
                                              'Category unavailable',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  FinanceAmount(_entryAmount(entry)),
                                  Text(
                                    names[entry.accountId] ??
                                        'Account unavailable',
                                  ),
                                  if (entry.destinationAccountId
                                      case final destination?)
                                    Text(
                                      'To ${names[destination] ?? 'Account unavailable'}',
                                    ),
                                  Text(
                                    'Recorded ${date(entry.transactionDate.toLocal())}',
                                  ),
                                  Text(
                                    'Deleted ${date(entry.deletedAt!.toLocal())}',
                                  ),
                                  if (entry.note case final note?
                                      when note.isNotEmpty)
                                    Text(note),
                                  TextButton.icon(
                                    icon: const Icon(Icons.restore),
                                    onPressed: canAct
                                        ? () => _restore(entry)
                                        : null,
                                    label: Text(
                                      _restoring == entry.id
                                          ? 'Restoring…'
                                          : 'Restore',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      if (page != null)
                        Wrap(
                          spacing: FinanceSpacing.small,
                          children: [
                            if (_cursor != null)
                              TextButton(
                                onPressed: canAct
                                    ? () => setState(() => _cursor = null)
                                    : null,
                                child: const Text('First page'),
                              ),
                            if (page.next case final next?)
                              TextButton(
                                onPressed: canAct
                                    ? () => setState(() => _cursor = next)
                                    : null,
                                child: const Text('Next page'),
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (_message case final message?)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Material(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(message),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _entryAmount(FinanceTransaction entry) {
    // Corrections keep their proper labels and balance direction: a refund
    // returns money (+), a reversal takes income back (-). They are never
    // presented as ordinary income or expense (proposal section 18.2).
    final money = MoneyUtils.formatPaise(
      entry.type == FinanceTransactionType.expense ||
              entry.type == FinanceTransactionType.incomeReversal
          ? -entry.amountPaise
          : entry.amountPaise,
    );
    return switch (entry.type) {
      FinanceTransactionType.income => 'Income · +$money',
      FinanceTransactionType.expense => 'Expense · $money',
      FinanceTransactionType.expenseRefund => 'Expense refund · +$money',
      FinanceTransactionType.incomeReversal => 'Income reversal · $money',
      _ => money,
    };
  }
}
