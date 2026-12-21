import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 3C (owner-directed 2026-12-21): correction-aware financial
// integrity. Expense refunds reduce eligible expenses and income reversals
// reduce eligible income with event-period semantics (proposal section 18):
// a correction belongs to the period of its own transaction date, so
// historical reporting never changes retroactively. Balance adjustments stay
// fail-closed everywhere (unchanged). The examples below use exact paise
// figures and double as the calculation evidence for the completion report.
// Isolated host test databases only.

final _opening = DateTime.utc(2025, 12, 1);
final _now = DateTime.utc(2026, 3, 15, 8);

const _table = FinanceSchema.transactionsTable;

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amount = 1000,
  DateTime? date,
  String? reference,
  BalanceAdjustmentDirection? direction,
}) {
  // The model pins the category rules: transfers and adjustments never
  // carry a category; income, expense and corrections always do.
  final categoryRequired =
      type == FinanceTransactionType.income ||
      type == FinanceTransactionType.expense ||
      type == FinanceTransactionType.expenseRefund ||
      type == FinanceTransactionType.incomeReversal;
  return FinanceTransaction(
    id: id,
    accountId: account,
    categoryId: category ?? (categoryRequired ? type.name : null),
    referenceTransactionId: reference,
    adjustmentDirection: direction,
    amountPaise: amount,
    type: type,
    transactionDate: date ?? DateTime(2026, 2, 10, 12),
    createdAt: _opening,
    updatedAt: _opening,
  );
}

Matcher _issue(FinanceTransactionIssue issue) => throwsA(
  isA<FinanceTransactionError>().having((error) => error.issue, 'issue', issue),
);

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository repository;
  late FinanceReportRepository reports;
  late FinanceBudgetRepository budgets;

  Future<void> seed() => service.runOperation((db) async {
    for (final spec in [
      ('cash', 100000, false),
      ('bank', 50000, false),
      ('archived', 0, true),
    ]) {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: spec.$1,
          name: spec.$1,
          type: FinanceAccountType.cash,
          openingBalancePaise: spec.$2,
          openingBalanceDate: DateTime.utc(2025, 12, 1),
          isArchived: spec.$3,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
    for (final (id, type) in [
      ('income', FinanceCategoryType.income),
      ('expense', FinanceCategoryType.expense),
      ('food', FinanceCategoryType.expense),
      ('transport', FinanceCategoryType.expense),
    ]) {
      await db.insert(
        FinanceSchema.categoriesTable,
        FinanceCategory(
          id: id,
          name: id,
          type: type,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
  });

  Future<FinanceTransaction> expense(
    String id, {
    int amount = 10000,
    String account = 'cash',
    String category = 'expense',
    DateTime? date,
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      amount: amount,
      category: category,
      date: date ?? DateTime(2026, 2, 10, 12),
    ),
  );

  Future<FinanceTransaction> income(
    String id, {
    int amount = 8000,
    String account = 'cash',
    DateTime? date,
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      category: 'income',
      type: FinanceTransactionType.income,
      amount: amount,
      date: date ?? DateTime(2026, 2, 10, 12),
    ),
  );

  Future<FinanceTransaction> refund(
    FinanceTransaction original,
    int amount, {
    DateTime? date,
  }) => repository.createRefund(
    repository.newRefundDraft(
      accountId: original.accountId,
      categoryId: original.categoryId!,
      referenceTransactionId: original.id,
      amountPaise: amount,
      transactionDate: date ?? DateTime(2026, 3, 5, 12),
    ),
  );

  Future<FinanceTransaction> reversal(
    FinanceTransaction original,
    int amount, {
    DateTime? date,
  }) => repository.createReversal(
    repository.newReversalDraft(
      accountId: original.accountId,
      categoryId: original.categoryId!,
      referenceTransactionId: original.id,
      amountPaise: amount,
      transactionDate: date ?? DateTime(2026, 3, 5, 12),
    ),
  );

  Future<FinanceReport> reportFor(DateTime date, {String? accountId}) =>
      reports.getReport((
        period: FinanceReportPeriod.containing(FinancePeriodKind.month, date),
        accountId: accountId,
      ));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_correction_calc_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('correction-calc-test');
    repository = FinanceTransactionRepository(
      databaseService: service,
      clock: () => _now,
    );
    reports = FinanceReportRepository(
      databaseService: service,
      clock: () => _now,
    );
    budgets = FinanceBudgetRepository(
      databaseService: service,
      clock: () => _now,
    );
    await seed();
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  // ==========================================
  // ACCOUNT BALANCES
  // ==========================================

  test(
    'partial, multiple and full refunds restore exact paise to the balance',
    () async {
      final original = await expense('original', amount: 10000);
      expect(await repository.getAccountBalancePaise('cash'), 90000);

      // 100000 - 10000 + 4000 = 94000.
      await refund(original, 4000);
      expect(await repository.getAccountBalancePaise('cash'), 94000);

      // Multiple partial refunds: 94000 + 3000 = 97000.
      await refund(original, 3000);
      expect(await repository.getAccountBalancePaise('cash'), 97000);

      // The full correction returns the account to its pre-expense balance.
      await refund(original, 3000);
      expect(await repository.getAccountBalancePaise('cash'), 100000);

      // One paise beyond the original stays rejected (3A invariant).
      await expectLater(
        refund(original, 1),
        _issue(FinanceTransactionIssue.correctionLimitExceeded),
      );
      expect(await repository.getAccountBalancePaise('cash'), 100000);
    },
  );

  test(
    'an income reversal takes exact paise back without becoming an expense',
    () async {
      final salary = await income('salary', amount: 8000);
      expect(await repository.getAccountBalancePaise('cash'), 108000);

      await reversal(salary, 3000);
      expect(await repository.getAccountBalancePaise('cash'), 105000);

      // The reversal reduces income; it is never ordinary expense.
      expect(await repository.getSummary(), (
        incomePaise: 5000,
        expensePaise: 0,
      ));
    },
  );

  test(
    'corrections never touch other accounts and transfers stay separate',
    () async {
      final original = await expense('original', amount: 10000);
      await refund(original, 4000);

      // The refund lives on the original's account only.
      expect(await repository.getAccountBalancePaise('bank'), 50000);

      await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 2000,
          transactionDate: DateTime(2026, 3, 6, 12),
        ),
      );
      // cash: 100000 - 10000 + 4000 - 2000; bank: 50000 + 2000.
      expect(await repository.getAccountBalancePaise('cash'), 92000);
      expect(await repository.getAccountBalancePaise('bank'), 52000);

      // Transfer and refund amounts never enter the income/expense totals.
      expect(await repository.getSummary(), (
        incomePaise: 0,
        expensePaise: 6000,
      ));
    },
  );

  test(
    'adjustments stay fail-closed and summary totals stay within range',
    () async {
      // A raw-seeded adjustment keeps the derived balance fail-closed
      // (balance adjustments are unchanged by sub-step 3C).
      await service.runOperation(
        (db) => db.insert(
          _table,
          _draft(
            'adjustment',
            type: FinanceTransactionType.balanceAdjustment,
            amount: 5,
            direction: BalanceAdjustmentDirection.increase,
          ).toMap(),
        ),
      );
      await expectLater(
        repository.getAccountBalancePaise('cash'),
        _issue(FinanceTransactionIssue.balanceUnavailable),
      );
      await expectLater(
        repository.getSummary(type: FinanceTransactionType.balanceAdjustment),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
      await service.runOperation(
        (db) => db.delete(_table, where: 'id = ?', whereArgs: ['adjustment']),
      );

      // Cross-window netting: refunds of two maxAbsPaise originals in one
      // month net beyond the display range and must surface as null, not
      // wrap. The full-range total nets back to zero.
      final cashOriginal = await expense(
        'cash-original',
        amount: MoneyUtils.maxAbsPaise,
      );
      final bankOriginal = await expense(
        'bank-original',
        account: 'bank',
        amount: MoneyUtils.maxAbsPaise,
      );
      await refund(cashOriginal, MoneyUtils.maxAbsPaise);
      await refund(bankOriginal, MoneyUtils.maxAbsPaise);

      final march = await repository.getSummary(
        fromInclusive: DateTime(2026, 3, 1),
        beforeExclusive: DateTime(2026, 4, 1),
      );
      expect(march.expensePaise, isNull);
      final everything = await repository.getSummary();
      expect(everything.expensePaise, 0);
    },
  );

  // ==========================================
  // SUMMARY NETTING (INCOME / EXPENSE / NET CASH FLOW)
  // ==========================================

  test(
    'summary nets refunds into expenses and reversals into income',
    () async {
      final salary = await income('salary', amount: 8000);
      final groceries = await expense('groceries', amount: 10000);
      await refund(groceries, 4000);
      await reversal(salary, 3000);

      // Full range: income 8000 - 3000; expenses 10000 - 4000.
      expect(await repository.getSummary(), (
        incomePaise: 5000,
        expensePaise: 6000,
      ));

      // Event-period semantics: the corrections net in their own month.
      final march = await repository.getSummary(
        fromInclusive: DateTime(2026, 3, 1),
        beforeExclusive: DateTime(2026, 4, 1),
      );
      expect(march, (incomePaise: -3000, expensePaise: -4000));
    },
  );

  test('filtered summaries net only the selected correction types', () async {
    final salary = await income('salary', amount: 8000);
    final groceries = await expense('groceries', amount: 10000);
    await refund(groceries, 4000);
    await reversal(salary, 3000);

    // A correction-filtered summary reports the netted effect of exactly
    // that type (negative when only offsets are present).
    expect(
      await repository.getSummary(type: FinanceTransactionType.expenseRefund),
      (incomePaise: 0, expensePaise: -4000),
    );
    expect(
      await repository.getSummary(type: FinanceTransactionType.incomeReversal),
      (incomePaise: -3000, expensePaise: 0),
    );

    // Ordinary filters are unchanged.
    expect(await repository.getSummary(type: FinanceTransactionType.expense), (
      incomePaise: 0,
      expensePaise: 10000,
    ));
  });

  // ==========================================
  // TRANSACTION HISTORY
  // ==========================================

  test(
    'history exposes corrections, filters them and keeps adjustments out',
    () async {
      final groceries = await expense('groceries', amount: 10000);
      final refundEntry = await refund(groceries, 4000);

      final all = await repository.getHistory();
      expect(
        all.entries.map((entry) => entry.id),
        containsAll(['groceries', refundEntry.id]),
      );

      final refunds = await repository.getHistory(
        type: FinanceTransactionType.expenseRefund,
      );
      expect(refunds.entries, hasLength(1));
      expect(refunds.entries.single.isReversal, isTrue);

      // Balance adjustments stay rejected everywhere (fail-closed).
      await expectLater(
        repository.getHistory(type: FinanceTransactionType.balanceAdjustment),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
    },
  );

  test(
    'deleted corrections leave live history and return through restore',
    () async {
      final groceries = await expense('groceries', amount: 10000);
      final refundEntry = await refund(groceries, 4000);
      expect(await repository.getAccountBalancePaise('cash'), 94000);

      final trashed = await repository.deleteTransaction(
        refundEntry.id,
        expectedUpdatedAt: refundEntry.updatedAt,
      );
      expect(trashed.isDeleted, isTrue);

      // The trashed refund stops netting into the balance.
      expect(await repository.getAccountBalancePaise('cash'), 90000);
      final live = await repository.getHistory();
      expect(
        live.entries.map((entry) => entry.id),
        isNot(contains(refundEntry.id)),
      );

      // It stays visible and restorable in the deleted history.
      final deleted = await repository.getDeletedHistory();
      expect(
        deleted.entries.map((entry) => entry.id),
        contains(refundEntry.id),
      );

      final restored = await repository.restoreTransaction(
        trashed.id,
        expectedUpdatedAt: trashed.updatedAt,
      );
      expect(restored.isDeleted, isFalse);
      expect(await repository.getAccountBalancePaise('cash'), 94000);
    },
  );

  // ==========================================
  // REPORTING-PERIOD SEMANTICS (SECTION 18)
  // ==========================================

  test(
    'a cross-month refund reduces the refund month, never the original month',
    () async {
      final original = await expense('original', amount: 10000);
      await refund(original, 4000);

      // February is untouched by the later refund (historical integrity).
      final feb = await reportFor(DateTime(2026, 2, 10, 12), accountId: 'cash');
      expect(feb.expensePaise, BigInt.from(10000));
      expect(feb.closingBalancePaise, BigInt.from(90000));
      expect(feb.unsupportedEntries, 0);

      // March carries the exact netted figure and a consistent closing.
      final mar = await reportFor(DateTime(2026, 3, 5, 12), accountId: 'cash');
      expect(mar.expensePaise, BigInt.from(-4000));
      expect(mar.closingBalancePaise, BigInt.from(94000));
      expect(mar.unsupportedEntries, 0);

      expect(await repository.getAccountBalancePaise('cash'), 94000);
    },
  );

  test('a cross-year reversal reduces the reversal year', () async {
    final salary = await income(
      'salary',
      amount: 8000,
      date: DateTime(2025, 12, 20, 12),
    );
    await reversal(salary, 3000, date: DateTime(2026, 1, 10, 12));

    final dec = await reportFor(DateTime(2025, 12, 20, 12), accountId: 'cash');
    expect(dec.incomePaise, BigInt.from(8000));
    expect(dec.closingBalancePaise, BigInt.from(108000));

    final jan = await reportFor(DateTime(2026, 1, 10, 12), accountId: 'cash');
    expect(jan.incomePaise, BigInt.from(-3000));
    expect(jan.closingBalancePaise, BigInt.from(105000));
  });

  test('category subtotals net refunds per category', () async {
    final foodOriginal = await expense(
      'food-original',
      category: 'food',
      amount: 5000,
    );
    await refund(foodOriginal, 2000, date: DateTime(2026, 2, 20, 12));

    final feb = await reportFor(DateTime(2026, 2, 10, 12), accountId: 'cash');
    expect(feb.expensePaise, BigInt.from(3000));
    expect(feb.expenseByCategory['food'], BigInt.from(3000));

    // A refund-only month shows the exact negative net in reports (the
    // documented figure budgets clamp at zero).
    final transportOriginal = await expense(
      'transport-original',
      category: 'transport',
      amount: 1000,
      date: DateTime(2026, 2, 11, 12),
    );
    await refund(transportOriginal, 1000);

    final mar = await reportFor(DateTime(2026, 3, 5, 12), accountId: 'cash');
    expect(mar.expenseByCategory['transport'], BigInt.from(-1000));
    expect(mar.expensePaise, BigInt.from(-1000));
  });

  test('adjustments keep reports fail-closed', () async {
    await service.runOperation(
      (db) => db.insert(
        _table,
        _draft(
          'adjustment',
          type: FinanceTransactionType.balanceAdjustment,
          amount: 500,
          direction: BalanceAdjustmentDirection.increase,
        ).toMap(),
      ),
    );

    final feb = await reportFor(DateTime(2026, 2, 10, 12), accountId: 'cash');
    expect(feb.unsupportedEntries, 1);
    expect(feb.closingBalancePaise, isNull);
    await expectLater(
      repository.getAccountBalancePaise('cash'),
      _issue(FinanceTransactionIssue.balanceUnavailable),
    );
  });

  // ==========================================
  // BUDGETS AND ANALYTICS
  // ==========================================

  test('budget consumption nets refunds within the budget month', () async {
    await budgets.createBudget(id: 'overall', month: _now, limitPaise: 10000);
    await budgets.createBudget(
      id: 'food',
      month: _now,
      limitPaise: 6000,
      categoryId: 'food',
    );

    final marchExpense = await expense(
      'march-expense',
      category: 'food',
      amount: 8000,
      date: DateTime(2026, 3, 2, 12),
    );
    await refund(marchExpense, 3000, date: DateTime(2026, 3, 9, 12));

    final progress = await budgets.getProgress(_now);
    final overall = progress.singleWhere((row) => row.budget.isOverall);
    final foodBudget = progress.singleWhere((row) => row.budget.id == 'food');
    // 8000 - 3000 = 5000 for both the overall and the category budget.
    expect(overall.spentPaise, BigInt.from(5000));
    expect(foodBudget.spentPaise, BigInt.from(5000));
  });

  test('over-refund clamps budget progress at zero', () async {
    await budgets.createBudget(id: 'overall', month: _now, limitPaise: 5000);

    // The original lives in February; the full refund lands in March. The
    // March net (-6000) clamps to zero instead of negative spending.
    final febOriginal = await expense(
      'feb-original',
      amount: 6000,
      date: DateTime(2026, 2, 20, 12),
    );
    await refund(febOriginal, 6000, date: DateTime(2026, 3, 9, 12));

    final progress = await budgets.getProgress(_now);
    expect(progress.single.spentPaise, BigInt.zero);

    // February (the original month) keeps its exact historical figure.
    final febProgress = await budgets.getProgress(DateTime(2026, 2, 15));
    expect(febProgress, isEmpty); // No budget was set for February.
  });

  test('analytics nets corrections and clamps budget progress', () async {
    await budgets.createBudget(id: 'overall', month: _now, limitPaise: 10000);
    await budgets.createBudget(
      id: 'food',
      month: _now,
      limitPaise: 6000,
      categoryId: 'food',
    );

    final febOriginal = await expense(
      'feb-original',
      amount: 6000,
      date: DateTime(2026, 2, 20, 12),
    );
    final marchExpense = await expense(
      'march-expense',
      category: 'food',
      amount: 8000,
      date: DateTime(2026, 3, 2, 12),
    );
    await refund(marchExpense, 3000, date: DateTime(2026, 3, 9, 12));
    await refund(febOriginal, 6000, date: DateTime(2026, 3, 10, 12));

    final analytics = FinanceAnalyticsRepository(
      reports: reports,
      budgets: budgets,
    );
    final result = await analytics.getAnalytics((
      period: FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        DateTime(2026, 3, 9, 12),
      ),
      accountId: null,
    ));

    // March netted expenses: 8000 - 3000 - 6000 = -1000.
    expect(result.expensePaise, BigInt.from(-1000));
    expect(result.incomePaise, BigInt.zero);
    // Net cash flow (savings) stays derived from the netted figures.
    expect(result.savingsPaise, BigInt.from(1000));

    // Budget progress clamps the negative net at zero; the category budget
    // keeps its exact netted figure.
    final overall = result.budgets!.singleWhere((row) => row.budget.isOverall);
    final foodBudget = result.budgets!.singleWhere(
      (row) => !row.budget.isOverall,
    );
    expect(overall.spentPaise, BigInt.zero);
    expect(foodBudget.spentPaise, BigInt.from(5000));

    final foodSpending = result.spendingByCategory.singleWhere(
      (row) => row.categoryId == 'food',
    );
    expect(foodSpending.amountPaise, BigInt.from(5000));
  });

  // ==========================================
  // DATA-INTEGRITY LIFECYCLE (DELETE / RESTORE / HEADROOM)
  // ==========================================

  test(
    'trash frees headroom and restore re-checks the cumulative cap',
    () async {
      final original = await expense('original', amount: 10000);
      final first = await refund(
        original,
        6000,
        date: DateTime(2026, 2, 10, 12),
      );
      // The second refund completes the cap: 6000 + 4000 = 10000.
      await refund(original, 4000, date: DateTime(2026, 2, 11, 12));

      // One paise beyond the cap is rejected.
      await expectLater(
        refund(original, 1, date: DateTime(2026, 2, 12, 12)),
        _issue(FinanceTransactionIssue.correctionLimitExceeded),
      );

      // Trashing the first refund frees its headroom.
      final trashedFirst = await repository.deleteTransaction(
        first.id,
        expectedUpdatedAt: first.updatedAt,
      );
      final replacement = await refund(
        original,
        6000,
        date: DateTime(2026, 2, 12, 12),
      );
      expect(replacement.referenceTransactionId, original.id);

      // Restoring the trashed refund would exceed the cap: fail-closed.
      await expectLater(
        repository.restoreTransaction(
          trashedFirst.id,
          expectedUpdatedAt: trashedFirst.updatedAt,
        ),
        _issue(FinanceTransactionIssue.correctionLimitExceeded),
      );

      // Trash the replacement, then the original refund restores cleanly
      // (live corrections: 6000 + 4000 = 10000, exactly the cap).
      await repository.deleteTransaction(
        replacement.id,
        expectedUpdatedAt: replacement.updatedAt,
      );
      final restored = await repository.restoreTransaction(
        trashedFirst.id,
        expectedUpdatedAt: trashedFirst.updatedAt,
      );
      expect(restored.isDeleted, isFalse);
      expect(await repository.getAccountBalancePaise('cash'), 100000);
    },
  );

  test('restore is fail-closed against broken original states', () async {
    // A correction whose original was soft-deleted cannot be restored.
    final original = await expense('original', amount: 10000);
    final correction = _draft(
      'orphan-candidate',
      category: 'expense',
      type: FinanceTransactionType.expenseRefund,
      amount: 100,
      reference: original.id,
      date: DateTime(2026, 2, 12, 12),
    );
    await service.runOperation((db) => db.insert(_table, correction.toMap()));
    final trashed = await repository.deleteTransaction(
      correction.id,
      expectedUpdatedAt: correction.updatedAt,
    );
    await service.runOperation(
      (db) => db.update(
        _table,
        {'deleted_at_ms': _now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [original.id],
      ),
    );
    await expectLater(
      repository.restoreTransaction(
        trashed.id,
        expectedUpdatedAt: trashed.updatedAt,
      ),
      _issue(FinanceTransactionIssue.deleted),
    );

    // A reversal against an expense original is direction-ineligible.
    final otherOriginal = await expense(
      'other-original',
      amount: 10000,
      date: DateTime(2026, 2, 11, 12),
    );
    final wrongDirection = _draft(
      'wrong-direction',
      category: 'income',
      type: FinanceTransactionType.incomeReversal,
      amount: 100,
      reference: otherOriginal.id,
      date: DateTime(2026, 2, 12, 12),
    );
    await service.runOperation(
      (db) => db.insert(_table, wrongDirection.toMap()),
    );
    final trashedWrong = await repository.deleteTransaction(
      wrongDirection.id,
      expectedUpdatedAt: wrongDirection.updatedAt,
    );
    await expectLater(
      repository.restoreTransaction(
        trashedWrong.id,
        expectedUpdatedAt: trashedWrong.updatedAt,
      ),
      _issue(FinanceTransactionIssue.ineligibleOriginal),
    );
  });

  test(
    'restore tolerates archived accounts and categories like ordinary restores',
    () async {
      final accounts = FinanceAccountRepository(databaseService: service);
      final categories = FinanceCategoryRepository(databaseService: service);

      final original = await expense('original', amount: 10000);
      final correction = await refund(original, 4000);
      final trashed = await repository.deleteTransaction(
        correction.id,
        expectedUpdatedAt: correction.updatedAt,
      );

      // Archived account and archived category must not block the restore
      // (consistent with the existing ordinary restore semantics).
      await accounts.archiveAccount('cash');
      await categories.archiveCategory('expense');

      final restored = await repository.restoreTransaction(
        trashed.id,
        expectedUpdatedAt: trashed.updatedAt,
      );
      expect(restored.isDeleted, isFalse);
      expect(await repository.getAccountBalancePaise('cash'), 94000);
    },
  );

  test('corrections keep integer-paise precision end to end', () async {
    final tiny = await expense(
      'tiny-original',
      amount: 125,
      date: DateTime(2026, 2, 10, 12),
    );
    await refund(tiny, 1);

    // 100000 - 125 + 1 = 99876, exactly, with no floating-point drift.
    expect(await repository.getAccountBalancePaise('cash'), 99876);
    expect(await repository.getSummary(), (incomePaise: 0, expensePaise: 124));
    final march = await reportFor(DateTime(2026, 3, 5, 12), accountId: 'cash');
    expect(march.expensePaise, BigInt.from(-1));
    expect(march.closingBalancePaise, BigInt.from(99876));
  });
}
