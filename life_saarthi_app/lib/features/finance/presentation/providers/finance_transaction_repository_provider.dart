import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/time_service.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/finance_transaction_repository.dart';

final financeTransactionClockProvider = Provider<DateTime Function()>((ref) {
  return () => TimeService.instance.nowUtc;
});

final financeTransactionRepositoryProvider =
    Provider<FinanceTransactionRepository>((ref) {
      final database = ref.watch(databaseProvider);
      final lifecycle = ref.watch(userSessionLifecycleProvider);
      return FinanceTransactionRepository(
        databaseService: database,
        clock: ref.watch(financeTransactionClockProvider),
        isSessionClosing: () => lifecycle.isClosing,
      );
    });
