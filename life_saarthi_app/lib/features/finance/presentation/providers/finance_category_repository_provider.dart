import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/time_service.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/finance_category_repository.dart';

final financeCategoryClockProvider = Provider<DateTime Function()>((ref) {
  return () => TimeService.instance.nowUtc;
});

final financeCategoryRepositoryProvider = Provider<FinanceCategoryRepository>((
  ref,
) {
  final database = ref.watch(databaseProvider);
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceCategoryRepository(
    databaseService: database,
    clock: ref.watch(financeCategoryClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});
