import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/finance_transaction_repository.dart';
import 'finance_transaction_repository_provider.dart';

final financeTransactionDependentsProvider = FutureProvider.autoDispose
    .family<bool, String>(
      (ref, id) => ref
          .watch(financeTransactionRepositoryProvider)
          .hasHistoricalDependents(id),
    );

typedef FinanceTransactionHistoryRequest = ({
  String? accountId,
  FinanceTransactionCursor? cursor,
});

final financeTransactionHistoryProvider = FutureProvider.autoDispose
    .family<FinanceTransactionPage, FinanceTransactionHistoryRequest>((
      ref,
      request,
    ) {
      return ref
          .watch(financeTransactionRepositoryProvider)
          .getHistory(accountId: request.accountId, after: request.cursor);
    });
