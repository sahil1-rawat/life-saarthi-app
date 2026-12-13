import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_savings_goal.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_savings_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  test(
    'ordinary totals, balances, budgets, analytics, and goals reconcile across the ledger lifecycle',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'life_saarthi_reconciliation_',
      );
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      final services = <DatabaseService>[];
      DatabaseService open(String user) {
        final service = DatabaseService.forUser(user);
        services.add(service);
        return service;
      }

      addTearDown(() async {
        for (final service in services.reversed) {
          await service.close();
        }
        await directory.delete(recursive: true);
      });
      final service = open('reconciliation');
      final today = DateTime(2026, 12, 13, 12);
      DateTime clock() => today;
      final accounts = FinanceAccountRepository(
        databaseService: service,
        clock: clock,
      );
      final categories = FinanceCategoryRepository(
        databaseService: service,
        clock: clock,
      );
      final ledger = FinanceTransactionRepository(
        databaseService: service,
        clock: clock,
      );
      final budgets = FinanceBudgetRepository(
        databaseService: service,
        clock: clock,
      );
      final reports = FinanceReportRepository(
        databaseService: service,
        clock: clock,
      );
      final analytics = FinanceAnalyticsRepository(
        reports: reports,
        budgets: budgets,
      );
      final savings = FinanceSavingsRepository(
        databaseService: service,
        clock: clock,
      );
      final period = FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        today,
      );
      final request = (period: period, accountId: null);
      const income = 20005;
      for (final (id, type, opening) in [
        ('bank', FinanceAccountType.savings, 20000),
        ('wallet', FinanceAccountType.wallet, 4000),
      ]) {
        await accounts.createAccount(
          FinanceAccount(
            id: id,
            name: id,
            type: type,
            openingBalancePaise: opening,
            openingBalanceDate: DateTime(2026, 11, 1),
            createdAt: today,
            updatedAt: today,
          ),
        );
      }
      for (final (id, type) in [
        ('pay', FinanceCategoryType.income),
        ('food', FinanceCategoryType.expense),
      ]) {
        await categories.createCategory(
          FinanceCategory(
            id: id,
            name: id,
            type: type,
            createdAt: today,
            updatedAt: today,
          ),
        );
      }
      await TaskRepository(databaseService: service).insertTask(
        Task(
          id: 'task',
          title: 'Unrelated task',
          priority: TaskPriority.high,
          status: TaskStatus.pending,
          createdAt: today,
        ),
      );
      final outboxBefore = await service.runOperation(
        (db) => db.query('task_sync_outbox'),
      );
      await budgets.createBudget(id: 'overall', month: today, limitPaise: 5000);
      await budgets.createBudget(
        id: 'food-budget',
        month: today,
        categoryId: 'food',
        limitPaise: 4000,
      );

      final payment = await ledger.createTransaction(
        ledger.newTransactionDraft(
          accountId: 'bank',
          categoryId: 'pay',
          type: FinanceTransactionType.income,
          amountPaise: income,
          transactionDate: today,
        ),
      );
      final expense = await ledger.createTransaction(
        ledger.newTransactionDraft(
          accountId: 'bank',
          categoryId: 'food',
          type: FinanceTransactionType.expense,
          amountPaise: 3129,
          transactionDate: today,
        ),
      );
      final transfer = await ledger.createTransfer(
        ledger.newTransferDraft(
          fromAccountId: 'bank',
          toAccountId: 'wallet',
          amountPaise: 5205,
          transactionDate: today,
        ),
      );

      Future<void> reconcile({
        required int expensePaise,
        required int transferPaise,
        required int bankPaise,
        required int walletPaise,
        required Set<String> ids,
      }) async {
        final history = await ledger.getHistory(
          includeTransfers: true,
          fromInclusive: period.fromInclusive,
          beforeExclusive: period.beforeExclusive,
        );
        expect(history.entries.map((item) => item.id).toSet(), ids);
        expect(
          await ledger.getSummary(
            fromInclusive: period.fromInclusive,
            beforeExclusive: period.beforeExclusive,
          ),
          (incomePaise: income, expensePaise: expensePaise),
        );
        expect(await ledger.getAccountBalancePaise('bank'), bankPaise);
        expect(await ledger.getAccountBalancePaise('wallet'), walletPaise);
        final report = await reports.getReport(request);
        expect(report.accountCount, 2);
        expect(report.openingBalancePaise, BigInt.from(24000));
        expect(
          report.closingBalancePaise,
          BigInt.from(bankPaise + walletPaise),
        );
        expect(report.incomingTransfersPaise, BigInt.from(transferPaise));
        expect(report.outgoingTransfersPaise, BigInt.from(transferPaise));
        expect(report.expensePaise, BigInt.from(expensePaise));
        final chart = await analytics.getAnalytics(request);
        expect(chart.incomePaise, report.incomePaise);
        expect(chart.savingsPaise, BigInt.from(income - expensePaise));
        if (expensePaise > 0) {
          expect(
            chart.spendingByCategory.single.amountPaise,
            BigInt.from(expensePaise),
          );
        } else {
          expect(chart.spendingByCategory, isEmpty);
        }
        expect(
          (await budgets.getProgress(today)).map((entry) => entry.spentPaise),
          everyElement(BigInt.from(expensePaise)),
        );
        expect(
          chart.budgets!.map((entry) => entry.spentPaise),
          everyElement(BigInt.from(expensePaise)),
        );
      }

      final ids = {payment.id, expense.id, transfer.id};
      await reconcile(
        expensePaise: 3129,
        transferPaise: 5205,
        bankPaise: 31671,
        walletPaise: 9205,
        ids: ids,
      );
      final moved = await ledger.updateTransaction(
        FinanceTransaction.fromMap({
          ...expense.toMap(),
          'account_id': 'wallet',
          'amount_paise': 4103,
        }),
      );
      final adjustedTransfer = await ledger.updateTransfer(
        FinanceTransaction.fromMap({...transfer.toMap(), 'amount_paise': 3350}),
      );
      await reconcile(
        expensePaise: 4103,
        transferPaise: 3350,
        bankPaise: 36655,
        walletPaise: 3247,
        ids: ids,
      );
      final deletedExpense = await ledger.deleteTransaction(
        moved.id,
        expectedUpdatedAt: moved.updatedAt,
      );
      final deletedTransfer = await ledger.deleteTransaction(
        adjustedTransfer.id,
        expectedUpdatedAt: adjustedTransfer.updatedAt,
      );
      await accounts.archiveAccount('wallet');
      await reconcile(
        expensePaise: 0,
        transferPaise: 0,
        bankPaise: 40005,
        walletPaise: 4000,
        ids: {payment.id},
      );
      expect(
        (await ledger.getDeletedHistory()).entries.map((row) => row.id).toSet(),
        {expense.id, transfer.id},
      );
      final restoredExpense = await ledger.restoreTransaction(
        deletedExpense.id,
        expectedUpdatedAt: deletedExpense.updatedAt,
      );
      final restoredTransfer = await ledger.restoreTransaction(
        deletedTransfer.id,
        expectedUpdatedAt: deletedTransfer.updatedAt,
      );
      expect(restoredExpense.createdAt, expense.createdAt);
      expect(restoredTransfer.createdAt, transfer.createdAt);
      expect((await accounts.getAccounts()).map((account) => account.id), [
        'bank',
      ]);
      expect((await ledger.getDeletedHistory()).entries, isEmpty);

      final goal = await savings.createGoal(
        id: 'virtual',
        name: 'Future trip',
        targetPaise: 1000,
      );
      await savings.addEvent(
        id: 'allocation',
        goalId: goal.id,
        type: FinanceSavingsEventType.contribution,
        deltaPaise: 1200,
        expectedUpdatedAt: goal.updatedAt,
      );
      expect(
        (await savings.getProgress(goal.id)).allocatedPaise,
        BigInt.from(1200),
      );
      await reconcile(
        expensePaise: 4103,
        transferPaise: 3350,
        bankPaise: 36655,
        walletPaise: 3247,
        ids: ids,
      );
      expect(
        await service.runOperation((db) => db.query('task_sync_outbox')),
        outboxBefore,
      );
      expect(
        await service.runOperation(
          (db) => db.rawQuery('PRAGMA foreign_key_check'),
        ),
        isEmpty,
      );
      await service.close();
      final reopened = open('reconciliation');
      expect(
        await reopened.runOperation(
          (db) => db.query(FinanceSchema.transactionsTable),
        ),
        hasLength(3),
      );
      expect(
        (await FinanceSavingsRepository(
          databaseService: reopened,
        ).getProgress(goal.id)).allocatedPaise,
        BigInt.from(1200),
      );
      final replacement = open('reconciliation-other-user');
      expect(
        await replacement.runOperation(
          (db) => db.query(FinanceSchema.transactionsTable),
        ),
        isEmpty,
      );
      expect(
        await FinanceSavingsRepository(databaseService: replacement).getGoals(),
        isEmpty,
      );
    },
  );
}
