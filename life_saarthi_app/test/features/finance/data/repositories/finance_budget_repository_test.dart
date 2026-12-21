import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/finance_date_utils.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Matcher issue(FinanceBudgetIssue expected) => throwsA(
  isA<FinanceBudgetError>().having((error) => error.issue, 'issue', expected),
);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  late Directory directory;
  late List<DatabaseService> services;
  late DatabaseService service;
  late FinanceBudgetRepository budgets;
  late DateTime now;
  late bool closing;
  final month = DateTime.utc(2026, 12);

  DatabaseService open(String user) {
    final database = DatabaseService.forUser(user);
    services.add(database);
    return database;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('life_saarthi_budgets_');
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    services = [];
    service = open('budget-fixture');
    now = DateTime(2026, 12, 13, 12);
    closing = false;
    budgets = FinanceBudgetRepository(
      databaseService: service,
      clock: () => now,
      isSessionClosing: () => closing,
    );
    final categories = FinanceCategoryRepository(databaseService: service);
    for (final (id, type) in [
      ('groceries', FinanceCategoryType.expense),
      ('transport', FinanceCategoryType.expense),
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
    for (final service in services) {
      await service.close();
    }
    await directory.delete(recursive: true);
  });

  test(
    'overall and expense category slots are unique even when archived',
    () async {
      final overall = await budgets.createBudget(
        id: 'overall',
        month: month,
        limitPaise: 90000,
      );
      final category = await budgets.createBudget(
        id: 'food',
        month: month,
        categoryId: 'groceries',
        limitPaise: 35000,
      );
      final repeat = await budgets.createBudget(
        id: overall.id,
        month: month,
        limitPaise: 90000,
      );
      expect(repeat.updatedAt, overall.updatedAt);
      await expectLater(
        budgets.createBudget(id: overall.id, month: month, limitPaise: 250),
        issue(FinanceBudgetIssue.duplicateId),
      );
      final archived = await budgets.setArchived(
        category.id,
        archived: true,
        expectedUpdatedAt: category.updatedAt,
      );
      await expectLater(
        budgets.createBudget(
          id: 'new-food',
          month: month,
          categoryId: 'groceries',
          limitPaise: 250,
        ),
        issue(FinanceBudgetIssue.duplicateSlot),
      );
      await expectLater(
        budgets.createBudget(
          id: 'second-overall',
          month: month,
          limitPaise: 250,
        ),
        issue(FinanceBudgetIssue.duplicateSlot),
      );

      // Archived category history remains readable but the active scope cannot be restored yet.
      final categories = FinanceCategoryRepository(databaseService: service);
      await categories.archiveCategory('groceries');
      await expectLater(
        budgets.setArchived(
          archived.id,
          archived: false,
          expectedUpdatedAt: archived.updatedAt,
        ),
        issue(FinanceBudgetIssue.ineligibleCategory),
      );
      expect((await budgets.getBudgets(month)).first.categoryId, 'groceries');
      await categories.restoreCategory('groceries');
      final restored = await budgets.setArchived(
        archived.id,
        archived: false,
        expectedUpdatedAt: archived.updatedAt,
      );
      expect(restored.id, category.id);
      expect(restored.month, month);
      expect(restored.categoryId, 'groceries');
      expect(restored.createdAt, category.createdAt);
      expect(restored.limitPaise, 35000);
      expect(restored.isArchived, isFalse);
    },
  );

  test(
    'validates exact input, category identity and the editable local month',
    () async {
      for (final amount in [0, -1, MoneyUtils.maxAbsPaise + 1]) {
        await expectLater(
          budgets.createBudget(id: 'bad', month: month, limitPaise: amount),
          issue(FinanceBudgetIssue.invalidLimit),
        );
      }
      for (final id in ['salary', 'missing']) {
        await expectLater(
          budgets.createBudget(
            id: id,
            month: month,
            categoryId: id,
            limitPaise: 5,
          ),
          issue(FinanceBudgetIssue.ineligibleCategory),
        );
      }
      now = DateTime(2026, 12, 31, 23, 59, 59);
      final december = await budgets.createBudget(
        id: 'dec',
        month: DateTime(2026, 12, 31),
        limitPaise: MoneyUtils.maxAbsPaise,
      );
      now = DateTime(2027, 1, 1);
      await expectLater(
        budgets.updateLimit(
          december.id,
          limitPaise: 1000,
          expectedUpdatedAt: december.updatedAt,
        ),
        issue(FinanceBudgetIssue.readOnlyMonth),
      );
      await expectLater(
        budgets.setArchived(
          december.id,
          archived: true,
          expectedUpdatedAt: december.updatedAt,
        ),
        issue(FinanceBudgetIssue.readOnlyMonth),
      );
      final january = await budgets.createBudget(
        id: 'jan',
        month: now,
        limitPaise: 300,
      );
      expect(january.month, DateTime.utc(2027, 1));
      final saved = (await budgets.getBudgets(month)).single;
      expect(saved.id, december.id);
      expect(saved.limitPaise, MoneyUtils.maxAbsPaise);
      expect(await budgets.getBudgets(DateTime(2027, 2)), isEmpty);
    },
  );

  test(
    'no-op edits do not write and concurrent versions admit one mutation',
    () async {
      final original = await budgets.createBudget(
        id: 'personal',
        month: month,
        limitPaise: 800,
      );
      await service.runOperation(
        (db) => db.execute('''
      CREATE TRIGGER reject_budget_write BEFORE UPDATE ON finance_budgets
      BEGIN SELECT RAISE(ABORT, 'unexpected budget write'); END
    '''),
      );
      final unchanged = await budgets.updateLimit(
        original.id,
        limitPaise: 800,
        expectedUpdatedAt: original.updatedAt,
      );
      expect(unchanged.updatedAt, original.updatedAt);
      await service.runOperation(
        (db) => db.execute('DROP TRIGGER reject_budget_write'),
      );
      Future<Object> revise(int amount) async {
        try {
          return await budgets.updateLimit(
            original.id,
            limitPaise: amount,
            expectedUpdatedAt: original.updatedAt,
          );
        } on FinanceBudgetError catch (error) {
          return error.issue;
        }
      }

      final result = await Future.wait([revise(700), revise(900)]);
      expect(result.whereType<FinanceBudget>(), hasLength(1));
      expect(
        result.whereType<FinanceBudgetIssue>().single,
        FinanceBudgetIssue.stale,
      );
      final updated = (await budgets.getBudgets(month)).single;
      expect(updated.createdAt, original.createdAt);
      expect(
        updated.updatedAt.millisecondsSinceEpoch,
        original.updatedAt.millisecondsSinceEpoch + 1,
      );
    },
  );

  test('monthly progress matches live expense history and recovery', () async {
    final ledger = FinanceTransactionRepository(
      databaseService: service,
      clock: () => DateTime(2027, 2, 1),
    );
    final accountRepository = FinanceAccountRepository(
      databaseService: service,
    );
    for (final id in ['bank', 'cash']) {
      await accountRepository.createAccount(
        FinanceAccount(
          id: id,
          name: id,
          type: FinanceAccountType.cash,
          openingBalancePaise: 0,
          openingBalanceDate: DateTime(2026, 1),
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await budgets.createBudget(id: 'overall', month: month, limitPaise: 1000);
    final grocery = await budgets.createBudget(
      id: 'groceries',
      month: month,
      limitPaise: 1000,
      categoryId: 'groceries',
    );
    final archived = await budgets.setArchived(
      grocery.id,
      archived: true,
      expectedUpdatedAt: grocery.updatedAt,
    );
    final bounds = FinanceDateUtils.localMonthBounds(month);
    Future<FinanceTransaction> record(
      String category,
      int amount,
      DateTime date, {
      FinanceTransactionType type = FinanceTransactionType.expense,
    }) => ledger.createTransaction(
      ledger.newTransactionDraft(
        accountId: 'bank',
        categoryId: category,
        type: type,
        amountPaise: amount,
        transactionDate: date,
      ),
    );
    final first = await record('groceries', 799, bounds.fromInclusive);
    final extra = await record(
      'groceries',
      1,
      bounds.beforeExclusive.subtract(const Duration(milliseconds: 1)),
    );
    await record('transport', 130, bounds.fromInclusive);
    await record(
      'groceries',
      900,
      bounds.fromInclusive.subtract(const Duration(milliseconds: 1)),
    );
    await record('groceries', 400, bounds.beforeExclusive);
    await record(
      'salary',
      500,
      bounds.fromInclusive,
      type: FinanceTransactionType.income,
    );
    await ledger.createTransfer(
      ledger.newTransferDraft(
        fromAccountId: 'bank',
        toAccountId: 'cash',
        amountPaise: 900,
        transactionDate: bounds.fromInclusive,
      ),
    );
    final historicalRefund = FinanceTransaction(
      id: 'historical-refund',
      accountId: 'bank',
      categoryId: 'groceries',
      type: FinanceTransactionType.expenseRefund,
      referenceTransactionId: first.id,
      amountPaise: 75,
      transactionDate: bounds.fromInclusive,
      createdAt: now,
      updatedAt: now,
    );
    await service.runOperation(
      (db) =>
          db.insert(FinanceSchema.transactionsTable, historicalRefund.toMap()),
    );
    final categories = FinanceCategoryRepository(databaseService: service);
    await categories.archiveCategory('groceries');

    Future<(FinanceBudgetProgress, FinanceBudgetProgress)> figures() async {
      final progress = await budgets.getProgress(month);
      final total = progress.singleWhere((row) => row.budget.isOverall);
      final specific = progress.singleWhere((row) => !row.budget.isOverall);
      // The default summary nets corrections event-period style (section
      // 18), matching the correction-aware budget snapshot exactly.
      final summary = await ledger.getSummary(
        fromInclusive: bounds.fromInclusive,
        beforeExclusive: bounds.beforeExclusive,
      );
      expect(total.spentPaise.toInt(), summary.expensePaise);
      expect(specific.budget.updatedAt, archived.updatedAt);
      expect(specific.budget.isArchived, isTrue);
      return (total, specific);
    }

    final (all, food) = await figures();
    // 930 gross expenses minus the 75-paise groceries refund.
    expect(all.spentPaise, BigInt.from(855));
    expect(food.spentPaise, BigInt.from(725));
    expect(food.status, FinanceBudgetStatus.withinLimit);
    final removed = await ledger.deleteTransaction(
      extra.id,
      expectedUpdatedAt: extra.updatedAt,
    );
    final (reduced, reducedFood) = await figures();
    expect(reduced.spentPaise, BigInt.from(854));
    expect(reducedFood.status, FinanceBudgetStatus.withinLimit);
    await ledger.restoreTransaction(
      removed.id,
      expectedUpdatedAt: removed.updatedAt,
    );
    expect((await figures()).$2.spentPaise, BigInt.from(725));
    expect(await budgets.getProgress(DateTime(2027, 1)), isEmpty);
  });

  test(
    'progress handles every threshold and totals beyond SQLite integer range',
    () async {
      final original = await budgets.createBudget(
        id: 'overall',
        month: month,
        limitPaise: 1000,
      );
      for (final (spent, status) in [
        (799, FinanceBudgetStatus.withinLimit),
        (800, FinanceBudgetStatus.nearLimit),
        (999, FinanceBudgetStatus.nearLimit),
        (1000, FinanceBudgetStatus.limitReached),
        (1001, FinanceBudgetStatus.overspent),
      ]) {
        final progress = FinanceBudgetProgress(
          budget: original,
          spentPaise: BigInt.from(spent),
        );
        expect(progress.status, status);
        expect(progress.remainingPaise, BigInt.from(1000 - spent));
      }
      final accountRepository = FinanceAccountRepository(
        databaseService: service,
      );
      await accountRepository.createAccount(
        FinanceAccount(
          id: 'cash',
          name: 'Cash',
          type: FinanceAccountType.cash,
          openingBalancePaise: 0,
          openingBalanceDate: DateTime(2026, 1),
          createdAt: now,
          updatedAt: now,
        ),
      );
      final fixture = FinanceTransaction(
        id: 'fixture',
        accountId: 'cash',
        categoryId: 'groceries',
        type: FinanceTransactionType.expense,
        amountPaise: MoneyUtils.maxAbsPaise,
        transactionDate: now,
        createdAt: now,
        updatedAt: now,
      );
      await service.runOperation((db) async {
        final batch = db.batch();
        final row = fixture.toMap();
        for (var index = 0; index < 1025; index++) {
          batch.insert(FinanceSchema.transactionsTable, {
            ...row,
            'id': 'large-$index',
          });
        }
        await batch.commit(noResult: true);
      });
      final exact = (await budgets.getProgress(month)).single;
      expect(
        exact.spentPaise,
        BigInt.from(MoneyUtils.maxAbsPaise) * BigInt.from(1025),
      );
      expect(exact.status, FinanceBudgetStatus.overspent);
      expect(
        MoneyUtils.formatAggregatePaise(BigInt.parse('9223372036854775808')),
        '₹92,23,37,20,36,85,47,758.08',
      );
    },
  );

  test(
    'SQLite constraints, reopen and separate user files preserve slots',
    () async {
      final original = await budgets.createBudget(
        id: 'monthly',
        month: month,
        limitPaise: 350,
      );
      await service.runOperation((db) async {
        final row = (await db.query(FinanceSchema.budgetsTable)).single;
        for (final change in <Map<String, Object?>>[
          {},
          {'month_start': '2026-13-01'},
          {'month_start': '2026-12-02'},
          {'month_start': '2027-01-01', 'limit_paise': 0},
          {'category_id': 'missing'},
        ]) {
          await expectLater(
            db.insert(FinanceSchema.budgetsTable, {
              ...row,
              'id': 'other',
              ...change,
            }),
            throwsA(isA<sqflite.DatabaseException>()),
          );
        }
      });
      closing = true;
      await expectLater(budgets.getBudgets(month), throwsStateError);
      await service.close();

      final other = FinanceBudgetRepository(
        databaseService: open('budget-other'),
      );
      expect(await other.getBudgets(month), isEmpty);
      final reopened = FinanceBudgetRepository(
        databaseService: open('budget-fixture'),
      );
      final persisted = (await reopened.getBudgets(month)).single;
      expect(persisted.id, original.id);
      expect(persisted.limitPaise, 350);
      expect(persisted.updatedAt, original.updatedAt);
    },
  );
}
