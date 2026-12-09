import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/time_service.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/finance_account_repository.dart';

final financeAccountClockProvider = Provider<DateTime Function()>((ref) {
  return () => TimeService.instance.nowUtc;
});

final financeAccountRepositoryProvider = Provider<FinanceAccountRepository>((
  ref,
) {
  final database = ref.watch(databaseProvider);
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceAccountRepository(
    databaseService: database,
    clock: ref.watch(financeAccountClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});
