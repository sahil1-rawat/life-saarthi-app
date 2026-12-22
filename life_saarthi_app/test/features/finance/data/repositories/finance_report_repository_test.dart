import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CountingReports extends FinanceReportRepository {
  _CountingReports({required super.databaseService, required super.clock});

  int reads = 0;

  @override
  Future<List<FinanceReport>> getReports(
    List<FinanceReportPeriod> periods, {
    String? accountId,
  }) {
    reads++;
    return super.getReports(periods, accountId: accountId);
  }
}

class _CountingBudgetLimits extends FinanceBudgetRepository {
  _CountingBudgetLimits({required super.databaseService, required super.clock});

  int reads = 0;

  @override
  Future<List<FinanceBudget>> getBudgets(DateTime month) {
    reads++;
    return super.getBudgets(month);
  }

  @override
  Future<List<FinanceBudgetProgress>> getProgress(DateTime month) {
    throw StateError('Analytics must reuse the report expense snapshot.');
  }
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  final now = DateTime(2026, 12, 13, 12);
  final december = FinanceReportPeriod.containing(FinancePeriodKind.month, now);
  late Directory directory;
  late DatabaseService service;
  late FinanceAccountRepository accounts;
  late FinanceTransactionRepository ledger;
  late FinanceReportRepository reports;
  late bool closing;

  Future<FinanceAccount> account(String id, int amount, DateTime opening) =>
      accounts.createAccount(
        FinanceAccount(
          id: id,
          name: id,
          type: FinanceAccountType.cash,
          openingBalancePaise: amount,
          openingBalanceDate: opening,
          createdAt: now,
          updatedAt: now,
        ),
      );

  Future<FinanceTransaction> record(
    String id,
    int amount,
    DateTime date, {
    FinanceTransactionType type = FinanceTransactionType.expense,
  }) => ledger.createTransaction(
    ledger.newTransactionDraft(
      accountId: id,
      categoryId: type == FinanceTransactionType.expense ? 'food' : 'salary',
      type: type,
      amountPaise: amount,
      transactionDate: date,
    ),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('life_saarthi_reports_');
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('reports');
    closing = false;
    accounts = FinanceAccountRepository(
      databaseService: service,
      clock: () => DateTime(2027, 2),
    );
    ledger = FinanceTransactionRepository(
      databaseService: service,
      clock: () => DateTime(2027, 2),
    );
    reports = FinanceReportRepository(
      databaseService: service,
      clock: () => now,
      isSessionClosing: () => closing,
    );
    final categories = FinanceCategoryRepository(databaseService: service);
    for (final (id, type) in [
      ('food', FinanceCategoryType.expense),
      ('salary', FinanceCategoryType.income),
    ]) {
      await categories.createCategory(
        FinanceCategory(
          id: id,
          name: id,
          type: type,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  test(
    'reports reconcile all accounts, archived accounts and each transfer direction',
    () async {
      await account('bank', 1000, DateTime(2026, 11));
      await account('wallet', 500, DateTime(2026, 12, 2));
      await account('next', 700, DateTime(2027));
      await record('bank', 30, DateTime(2026, 11, 20));
      await record(
        'bank',
        1000,
        DateTime(2026, 12, 8),
        type: FinanceTransactionType.income,
      );
      await record('bank', 220, DateTime(2026, 12, 9));
      await record('wallet', 180, DateTime(2026, 12, 9));
      await ledger.createTransfer(
        ledger.newTransferDraft(
          fromAccountId: 'bank',
          toAccountId: 'wallet',
          amountPaise: 250,
          transactionDate: DateTime(2026, 12, 10),
        ),
      );
      final deleted = await record('bank', 99, DateTime(2026, 12, 11));
      await ledger.deleteTransaction(
        deleted.id,
        expectedUpdatedAt: deleted.updatedAt,
      );
      await record('bank', 100, DateTime(2026, 12, 24));
      await record(
        'next',
        71,
        december.beforeExclusive,
        type: FinanceTransactionType.income,
      );
      await accounts.archiveAccount('wallet');

      final [previous, report] = await reports.getReports([
        december,
        december.previous!,
      ]);
      expect(previous.closingBalancePaise, BigInt.from(970));
      expect(report.accountCount, 3);
      expect(report.openingBalancePaise, BigInt.from(970));
      expect(report.openingCapitalPaise, BigInt.from(500));
      expect(report.incomePaise, BigInt.from(1000));
      expect(report.expensePaise, BigInt.from(500));
      expect(report.incomingTransfersPaise, BigInt.from(250));
      expect(report.outgoingTransfersPaise, BigInt.from(250));
      expect(report.closingBalancePaise, BigInt.from(1970));
      expect(report.expenseByCategory, {'food': BigInt.from(500)});
      expect(report.savingsRateHundredths, BigInt.from(5000));
      expect(report.futureDatedEntries, 1);
      expect(report.entryCount, 5);
      final summary = await ledger.getSummary(
        fromInclusive: december.fromInclusive,
        beforeExclusive: december.beforeExclusive,
      );
      expect(report.incomePaise.toInt(), summary.incomePaise);
      expect(report.expensePaise.toInt(), summary.expensePaise);

      final wallet = await reports.getReport((
        period: december,
        accountId: 'wallet',
      ));
      expect(wallet.openingBalancePaise, BigInt.zero);
      expect(wallet.openingCapitalPaise, BigInt.from(500));
      expect(wallet.incomingTransfersPaise, BigInt.from(250));
      expect(wallet.outgoingTransfersPaise, BigInt.zero);
      expect(wallet.closingBalancePaise, BigInt.from(570));
      expect(wallet.savingsRateHundredths, isNull);
      final bank = await reports.getReport((
        period: december,
        accountId: 'bank',
      ));
      expect(bank.incomingTransfersPaise, BigInt.zero);
      expect(bank.outgoingTransfersPaise, BigInt.from(250));
      expect(bank.closingBalancePaise, BigInt.from(1400));
    },
  );

  test(
    'legacy ledger movements make affected balances explicitly unavailable',
    () async {
      await account('bank', 1000, DateTime(2026, 11));
      await account('wallet', 500, DateTime(2026, 11));
      await record('wallet', 80, now);
      await record('bank', 55, now);
      final legacy = FinanceTransaction(
        id: 'legacy',
        accountId: 'bank',
        type: FinanceTransactionType.balanceAdjustment,
        amountPaise: 100,
        transactionDate: now,
        createdAt: now,
        updatedAt: now,
        adjustmentDirection: BalanceAdjustmentDirection.increase,
      );
      await service.runOperation(
        (db) => db.insert(FinanceSchema.transactionsTable, legacy.toMap()),
      );
      final january = FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        DateTime(2027, 1),
      );
      final [current, next] = await reports.getReports([december, january]);
      expect(current.openingBalancePaise, BigInt.from(1500));
      expect(current.closingBalancePaise, isNull);
      expect(current.unsupportedEntries, 1);
      expect(current.expensePaise, BigInt.from(135));
      expect(next.openingBalancePaise, isNull);
      expect(next.closingBalancePaise, isNull);
      expect(next.unsupportedEntries, 0);
      final unaffected = await reports.getReport((
        period: december,
        accountId: 'wallet',
      ));
      expect(unaffected.closingBalancePaise, BigInt.from(420));
    },
  );

  test(
    'exact totals and a preceding gap remain accurate across disjoint periods',
    () async {
      await account('bank', MoneyUtils.maxAbsPaise, DateTime(2026, 10));
      await record(
        'bank',
        MoneyUtils.maxAbsPaise,
        DateTime(2026, 10, 14),
        type: FinanceTransactionType.income,
      );
      await record('bank', 10, DateTime(2026, 11, 14));
      await record(
        'bank',
        MoneyUtils.maxAbsPaise,
        now,
        type: FinanceTransactionType.income,
      );
      final october = FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        DateTime(2026, 10),
      );
      final [first, last] = await reports.getReports([october, december]);
      final max = BigInt.from(MoneyUtils.maxAbsPaise);
      // D14 (owner-approved 2026-12-22): the exact flow totals stay
      // accurate across disjoint periods, but derived balances beyond the
      // supported range fail closed to null — October's closing (2x max)
      // and December's opening/closing (2x max - 10 / 3x max - 10) are
      // unsupported: never exact beyond the range, never clamped and
      // never a genuine zero. The flow-based savings rate is unchanged.
      expect(first.incomePaise, max);
      expect(first.closingBalancePaise, isNull);
      expect(last.incomePaise, max);
      expect(last.openingBalancePaise, isNull);
      expect(last.closingBalancePaise, isNull);
      expect(last.savingsRateHundredths, BigInt.from(10000));
      await expectLater(
        reports.getReports([december, december]),
        throwsArgumentError,
      );
      await expectLater(
        reports.getReport((period: december, accountId: 'missing')),
        throwsStateError,
      );
    },
  );

  test(
    'analytics reconciles bounded series, category totals and budget limits',
    () async {
      await account('bank', 100000, DateTime(2026, 9));
      await account('wallet', 25000, DateTime(2026, 9));
      await record('bank', 30, DateTime(2026, 11, 30, 12));
      await record('bank', 129, DateTime(2026, 12, 2, 12));
      await record('wallet', 375, DateTime(2026, 12, 19, 12));
      await record(
        'wallet',
        1250,
        DateTime(2026, 12, 4, 12),
        type: FinanceTransactionType.income,
      );
      final removed = await record('bank', 290, DateTime(2026, 12, 7, 12));
      await ledger.deleteTransaction(
        removed.id,
        expectedUpdatedAt: removed.updatedAt,
      );
      await ledger.createTransfer(
        ledger.newTransferDraft(
          fromAccountId: 'bank',
          toAccountId: 'wallet',
          amountPaise: 500,
          transactionDate: DateTime(2026, 12, 5),
        ),
      );
      await accounts.archiveAccount('wallet');
      final budgets = FinanceBudgetRepository(
        databaseService: service,
        clock: () => now,
      );
      await budgets.createBudget(
        id: 'monthly',
        month: december.firstDate,
        limitPaise: 1000,
      );
      await budgets.createBudget(
        id: 'food',
        month: december.firstDate,
        categoryId: 'food',
        limitPaise: 600,
      );
      final countedReports = _CountingReports(
        databaseService: service,
        clock: () => now,
      );
      final countedLimits = _CountingBudgetLimits(
        databaseService: service,
        clock: () => now,
      );
      final repo = FinanceAnalyticsRepository(
        reports: countedReports,
        budgets: countedLimits,
      );
      final request = (period: december, accountId: null);
      final source = await reports.getReport(request);
      final analytics = await repo.getAnalytics(request);
      expect(countedReports.reads, 1);
      expect(countedLimits.reads, 1);
      expect(analytics.incomePaise, source.incomePaise);
      expect(analytics.expensePaise, source.expensePaise);
      expect(analytics.savingsPaise, source.ordinarySurplusPaise);
      expect(analytics.previous?.expensePaise, BigInt.from(30));
      expect(analytics.futureDatedEntries, 1);
      expect(analytics.spendingByCategory, [
        (categoryId: 'food', amountPaise: BigInt.from(504)),
      ]);
      expect(analytics.trend, hasLength(11));
      expect(analytics.trend.first.period.firstDate, december.firstDate);
      expect(analytics.trend.last.period.lastDate, december.lastDate);
      final seriesTotal = analytics.trend.fold(
        BigInt.zero,
        (sum, point) => sum + point.expensePaise,
      );
      expect(seriesTotal, BigInt.from(504));
      final actuals = await budgets.getProgress(december.firstDate);
      expect(
        analytics.budgets!.map((budget) => budget.spentPaise),
        actuals.map((budget) => budget.spentPaise),
      );

      final wallet = await repo.getAnalytics((
        period: december,
        accountId: 'wallet',
      ));
      expect(wallet.expensePaise, BigInt.from(375));
      expect(wallet.budgets, isNull);
      final year = FinanceReportPeriod.containing(FinancePeriodKind.year, now);
      final annual = await repo.getAnalytics((period: year, accountId: null));
      expect(annual.trend, hasLength(12));
      expect(annual.trend.last.period.firstDate, december.firstDate);
      expect(annual.expensePaise, BigInt.from(534));
      expect(annual.budgets, isNull);
      expect(countedReports.reads, 3);
      expect(countedLimits.reads, 1);
    },
  );

  test(
    'reports close with their session and never read another user database',
    () async {
      await account('bank', 1000, DateTime(2026, 11));
      closing = true;
      await expectLater(
        reports.getReport((period: december, accountId: null)),
        throwsStateError,
      );
      final next = DatabaseService.forUser('reports-other');
      try {
        final isolated = FinanceReportRepository(
          databaseService: next,
          clock: () => now,
        );
        final report = await isolated.getReport((
          period: december,
          accountId: null,
        ));
        expect(report.accountCount, 0);
        expect(report.entryCount, 0);
        expect(report.openingBalancePaise, BigInt.zero);
        expect(report.closingBalancePaise, BigInt.zero);
      } finally {
        await next.close();
      }
    },
  );
}
