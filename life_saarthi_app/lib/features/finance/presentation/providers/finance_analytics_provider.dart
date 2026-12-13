import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_report_period.dart';
import '../../data/repositories/finance_analytics_repository.dart';
import 'finance_budget_provider.dart';
import 'finance_ledger_revision_provider.dart';
import 'finance_report_provider.dart';

final financeAnalyticsRepositoryProvider = Provider<FinanceAnalyticsRepository>(
  (ref) => FinanceAnalyticsRepository(
    reports: ref.watch(financeReportRepositoryProvider),
    budgets: ref.watch(financeBudgetRepositoryProvider),
  ),
);

final financeAnalyticsProvider = FutureProvider.autoDispose
    .family<FinanceAnalytics, FinanceReportRequest>((ref, request) {
      ref.watch(
        financeLedgerRevisionProvider.select((revision) => revision.all),
      );
      return ref
          .watch(financeAnalyticsRepositoryProvider)
          .getAnalytics(request);
    }, retry: (_, _) => null);
