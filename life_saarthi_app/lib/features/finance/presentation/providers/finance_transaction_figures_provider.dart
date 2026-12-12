import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/finance_transaction_repository.dart';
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
