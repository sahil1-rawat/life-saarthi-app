import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_savings_goal.dart';
import '../../data/repositories/finance_savings_repository.dart';
import 'finance_transaction_repository_provider.dart';

final financeSavingsRepositoryProvider = Provider<FinanceSavingsRepository>((
  ref,
) {
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceSavingsRepository(
    databaseService: ref.watch(databaseProvider),
    clock: ref.watch(financeTransactionClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});

final financeSavingsGoalsProvider =
    FutureProvider.autoDispose<List<FinanceSavingsProgress>>(
      (ref) => ref.watch(financeSavingsRepositoryProvider).getGoals(),
      retry: (_, _) => null,
    );

final financeSavingsProgressProvider = FutureProvider.autoDispose
    .family<FinanceSavingsProgress, String>(
      (ref, id) => ref.watch(financeSavingsRepositoryProvider).getProgress(id),
      retry: (_, _) => null,
    );
