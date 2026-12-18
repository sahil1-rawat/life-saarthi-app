import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'finance_transaction_repository_provider.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/finance_cash_repository.dart';
import '../../data/models/finance_cash.dart';

final financeCashRepositoryProvider = Provider<FinanceCashRepository>((ref) {
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceCashRepository(
    ref.watch(databaseProvider),
    () => lifecycle.isClosing,
    clock: ref.watch(financeTransactionClockProvider),
  );
});
final cashDenominationsProvider =
    FutureProvider.autoDispose<List<CashDenomination>>(
      (ref) => ref.watch(financeCashRepositoryProvider).denominations(),
      retry: (_, _) => null,
    );

final cashHistoryProvider = FutureProvider.autoDispose
    .family<List<CashCount>, ({String account, int page})>(
      (ref, request) => ref
          .watch(financeCashRepositoryProvider)
          .history(request.account, page: request.page),
      retry: (_, _) => null,
    );
final cashLinesProvider = FutureProvider.autoDispose
    .family<List<({CashKind kind, int value, int quantity})>, int>(
      (ref, id) => ref.watch(financeCashRepositoryProvider).lines(id),
      retry: (_, _) => null,
    );
