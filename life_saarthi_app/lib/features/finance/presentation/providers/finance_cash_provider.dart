import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/finance_cash_repository.dart';
import '../../data/models/finance_cash.dart';

final financeCashRepositoryProvider = Provider<FinanceCashRepository>((ref) {
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceCashRepository(
    ref.watch(databaseProvider),
    () => lifecycle.isClosing,
  );
});
final cashDenominationsProvider =
    FutureProvider.autoDispose<List<CashDenomination>>(
      (ref) => ref.watch(financeCashRepositoryProvider).denominations(),
      retry: (_, _) => null,
    );
