import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_transaction.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import 'finance_ledger_revision_provider.dart';
import 'finance_transaction_history_provider.dart';
import 'finance_transaction_repository_provider.dart';

final financeCurrentBalanceProvider = FutureProvider.autoDispose
    .family<int, String>(
      (ref, accountId) => ref
          .watch(financeTransactionRepositoryProvider)
          .getAccountBalancePaise(accountId),
      retry: (_, _) => null,
    );

final financeTransactionSummaryProvider = FutureProvider.autoDispose
    .family<FinanceTransactionTotals, FinanceTransactionHistoryFilters>(
      (ref, filters) => ref
          .watch(financeTransactionRepositoryProvider)
          .getSummary(
            accountId: filters.accountId,
            categoryId: filters.categoryId,
            type: filters.type,
            fromInclusive: filters.fromInclusive,
            beforeExclusive: filters.beforeExclusive,
            search: filters.search,
          ),
      retry: (_, _) => null,
    );

void refreshAfterTransactionRecovery(WidgetRef ref, FinanceTransaction entry) {
  ref.read(financeLedgerRevisionProvider.notifier).recordChange(entry.type);
  ref.invalidate(financeTransactionHistoryProvider);
  ref.invalidate(financeDeletedHistoryProvider);
  if (!entry.isTransfer) ref.invalidate(financeTransactionSummaryProvider);
  ref.invalidate(financeCurrentBalanceProvider(entry.accountId));
  if (entry.destinationAccountId case final destination?) {
    ref.invalidate(financeCurrentBalanceProvider(destination));
  }
}

/// Notifier-side twin of [refreshAfterTransactionRecovery] for controller-
/// driven recording (AT-06 sub-step 4). Keeps the identical invalidation set
/// so a user-confirmed review recording refreshes exactly the same Finance
/// consumers as an ordinary screen commit: the ledger revision (reports,
/// analytics and budgets), history, deleted history, the non-transfer
/// summary and both affected account balances. Call ONLY after a successful
/// transaction commit — a failed or rolled-back recording must not publish
/// refreshed financial state.
void refreshFinanceAfterRecordedTransaction(Ref ref, FinanceTransaction entry) {
  ref.read(financeLedgerRevisionProvider.notifier).recordChange(entry.type);
  ref.invalidate(financeTransactionHistoryProvider);
  ref.invalidate(financeDeletedHistoryProvider);
  if (!entry.isTransfer) ref.invalidate(financeTransactionSummaryProvider);
  ref.invalidate(financeCurrentBalanceProvider(entry.accountId));
  if (entry.destinationAccountId case final destination?) {
    ref.invalidate(financeCurrentBalanceProvider(destination));
  }
}
