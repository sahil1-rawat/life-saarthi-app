import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_enums.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import 'finance_transaction_repository_provider.dart';

final financeTransactionDependentsProvider = FutureProvider.autoDispose
    .family<bool, String>(
      (ref, id) => ref
          .watch(financeTransactionRepositoryProvider)
          .hasHistoricalDependents(id),
      retry: (_, _) => null,
    );

final financeDeletedHistoryProvider = FutureProvider.autoDispose
    .family<FinanceTransactionPage, FinanceTransactionCursor?>(
      (ref, cursor) => ref
          .watch(financeTransactionRepositoryProvider)
          .getDeletedHistory(after: cursor),
      retry: (_, _) => null,
    );

typedef FinanceTransactionHistoryFilters = ({
  String? accountId,
  String? categoryId,
  FinanceTransactionType? type,
  DateTime? fromInclusive,
  DateTime? beforeExclusive,
  String search,
});

typedef FinanceTransactionHistoryRequest = ({
  FinanceTransactionHistoryFilters filters,
  FinanceTransactionCursor? cursor,
});

final financeTransactionHistoryProvider = FutureProvider.autoDispose
    .family<FinanceTransactionPage, FinanceTransactionHistoryRequest>((
      ref,
      request,
    ) {
      return ref
          .watch(financeTransactionRepositoryProvider)
          .getHistory(
            accountId: request.filters.accountId,
            categoryId: request.filters.categoryId,
            type: request.filters.type,
            fromInclusive: request.filters.fromInclusive,
            beforeExclusive: request.filters.beforeExclusive,
            search: request.filters.search,
            after: request.cursor,
            includeTransfers: true,
          );
    }, retry: (_, _) => null);
