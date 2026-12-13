import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_report.dart';
import '../../data/models/finance_report_period.dart';
import '../../data/repositories/finance_report_repository.dart';
import 'finance_ledger_revision_provider.dart';
import 'finance_transaction_repository_provider.dart';

final financeReportRepositoryProvider = Provider<FinanceReportRepository>((
  ref,
) {
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return FinanceReportRepository(
    databaseService: ref.watch(databaseProvider),
    clock: ref.watch(financeTransactionClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});

typedef FinanceReportComparison = ({
  FinanceReport current,
  FinanceReport? previous,
});

final financeReportComparisonProvider = FutureProvider.autoDispose
    .family<FinanceReportComparison, FinanceReportRequest>((
      ref,
      request,
    ) async {
      ref.watch(
        financeLedgerRevisionProvider.select((revision) => revision.all),
      );
      final previous = request.period.previous;
      final reports = await ref
          .watch(financeReportRepositoryProvider)
          .getReports([
            ?previous,
            request.period,
          ], accountId: request.accountId);
      return (
        current: reports.last,
        previous: previous == null ? null : reports.first,
      );
    }, retry: (_, _) => null);
