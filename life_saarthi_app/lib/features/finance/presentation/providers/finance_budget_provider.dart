import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_budget.dart';
import '../../data/repositories/finance_budget_repository.dart';
import 'finance_ledger_revision_provider.dart';
import 'finance_transaction_repository_provider.dart';

final financeBudgetRepositoryProvider = Provider<FinanceBudgetRepository>((
  ref,
) {
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceBudgetRepository(
    databaseService: ref.watch(databaseProvider),
    clock: ref.watch(financeTransactionClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});

final financeBudgetProgressProvider = FutureProvider.autoDispose
    .family<List<FinanceBudgetProgress>, DateTime>((ref, month) {
      ref.watch(
        financeLedgerRevisionProvider.select((revision) => revision.expenses),
      );
      return ref.watch(financeBudgetRepositoryProvider).getProgress(month);
    }, retry: (_, _) => null);
