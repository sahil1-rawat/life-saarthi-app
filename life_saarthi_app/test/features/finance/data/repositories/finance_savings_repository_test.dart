import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_savings_goal.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_savings_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Matcher _issue(FinanceSavingsIssue issue) => throwsA(
  isA<FinanceSavingsError>().having((error) => error.issue, 'issue', issue),
);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  late Directory directory;
  late DatabaseService service;
  late FinanceSavingsRepository savings;
  late DateTime now;
  late bool closing;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_goal_history_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('goal-fixture');
    now = DateTime(2026, 12, 13, 12);
    closing = false;
    savings = FinanceSavingsRepository(
      databaseService: service,
      clock: () => now,
      isSessionClosing: () => closing,
    );
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  test(
    'virtual savings can exceed the target without changing the ledger, budget or report',
    () async {
      final accounts = FinanceAccountRepository(
        databaseService: service,
        clock: () => now,
      );
      await accounts.createAccount(
        FinanceAccount(
          id: 'bank',
          name: 'Bank',
          type: FinanceAccountType.savings,
          openingBalancePaise: 10000,
          openingBalanceDate: DateTime(2026, 11),
          createdAt: now,
          updatedAt: now,
        ),
      );
      final categories = FinanceCategoryRepository(databaseService: service);
      await categories.createCategory(
        FinanceCategory(
          id: 'food',
          name: 'Food',
          type: FinanceCategoryType.expense,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final ledger = FinanceTransactionRepository(
        databaseService: service,
        clock: () => now,
      );
      await ledger.createTransaction(
        ledger.newTransactionDraft(
          accountId: 'bank',
          categoryId: 'food',
          type: FinanceTransactionType.expense,
          amountPaise: 200,
          transactionDate: now,
        ),
      );
      final budgets = FinanceBudgetRepository(
        databaseService: service,
        clock: () => now,
      );
      await budgets.createBudget(id: 'monthly', month: now, limitPaise: 1000);
      final reports = FinanceReportRepository(
        databaseService: service,
        clock: () => now,
      );
      final report = (
        period: FinanceReportPeriod.containing(FinancePeriodKind.month, now),
        accountId: null,
      );

      final goal = await savings.createGoal(
        id: 'holiday',
        name: ' Holiday ',
        targetPaise: 4000,
        targetDate: DateTime(2027, 3, 1),
      );
      expect(goal.name, 'Holiday');
      final contribution = await savings.addEvent(
        id: 'contribution',
        goalId: goal.id,
        type: FinanceSavingsEventType.contribution,
        deltaPaise: 5000,
        expectedUpdatedAt: goal.updatedAt,
      );
      final exceeded = await savings.getProgress(goal.id);
      expect(exceeded.allocatedPaise, BigInt.from(5000));
      expect(exceeded.remainingPaise, BigInt.zero);
      final replay = await savings.addEvent(
        id: contribution.id,
        goalId: goal.id,
        type: contribution.type,
        deltaPaise: contribution.deltaPaise,
        expectedUpdatedAt: goal.updatedAt,
      );
      expect(replay.recordedAt, contribution.recordedAt);
      await savings.addEvent(
        id: 'release',
        goalId: goal.id,
        type: FinanceSavingsEventType.release,
        deltaPaise: -1700,
        expectedUpdatedAt: exceeded.goal.updatedAt,
      );
      final reduced = await savings.getProgress(goal.id);
      expect(reduced.allocatedPaise, BigInt.from(3300));
      expect(reduced.remainingPaise, BigInt.from(700));
      expect(await ledger.getAccountBalancePaise('bank'), 9800);
      expect(
        (await budgets.getProgress(now)).single.spentPaise,
        BigInt.from(200),
      );
      final financial = await reports.getReport(report);
      expect(financial.closingBalancePaise, BigInt.from(9800));
      expect(financial.expensePaise, BigInt.from(200));
      expect(
        await service.runOperation(
          (db) => db.query(FinanceSchema.transactionsTable),
        ),
        hasLength(1),
      );
    },
  );

  test(
    'a stale event cannot overwrite an allocation and negative totals roll back',
    () async {
      final goal = await savings.createGoal(
        id: 'emergency',
        name: 'Emergency',
        targetPaise: 10000,
      );
      Future<Object> contribute(String id) async {
        try {
          return await savings.addEvent(
            id: id,
            goalId: goal.id,
            type: FinanceSavingsEventType.contribution,
            deltaPaise: 600,
            expectedUpdatedAt: goal.updatedAt,
          );
        } on FinanceSavingsError catch (error) {
          return error.issue;
        }
      }

      final concurrent = await Future.wait([contribute('a'), contribute('b')]);
      expect(concurrent.whereType<FinanceSavingsEvent>(), hasLength(1));
      expect(
        concurrent.whereType<FinanceSavingsIssue>().single,
        FinanceSavingsIssue.stale,
      );
      final current = await savings.getProgress(goal.id);
      expect(current.allocatedPaise, BigInt.from(600));
      await expectLater(
        savings.addEvent(
          id: 'too-much',
          goalId: goal.id,
          type: FinanceSavingsEventType.correction,
          deltaPaise: -601,
          expectedUpdatedAt: current.goal.updatedAt,
        ),
        _issue(FinanceSavingsIssue.negativeAllocation),
      );
      await expectLater(
        savings.addEvent(
          id: 'wrong-sign',
          goalId: goal.id,
          type: FinanceSavingsEventType.release,
          deltaPaise: 1,
          expectedUpdatedAt: current.goal.updatedAt,
        ),
        _issue(FinanceSavingsIssue.invalidEvent),
      );
      expect(
        (await savings.getProgress(goal.id)).goal.updatedAt,
        current.goal.updatedAt,
      );
      expect((await savings.getEvents(goal.id)).entries, hasLength(1));
      await savings.addEvent(
        id: 'correct',
        goalId: goal.id,
        type: FinanceSavingsEventType.correction,
        deltaPaise: -600,
        expectedUpdatedAt: current.goal.updatedAt,
      );
      expect((await savings.getProgress(goal.id)).allocatedPaise, BigInt.zero);
      expect((await savings.getEvents(goal.id)).entries, hasLength(2));
    },
  );

  test(
    'archived goals retain paged events through reopen and stay isolated',
    () async {
      final created = await savings.createGoal(
        id: 'travel',
        name: 'Travel',
        targetPaise: 100,
      );
      var version = created.updatedAt;
      for (final id in ['a', 'b', 'c']) {
        await savings.addEvent(
          id: id,
          goalId: created.id,
          type: FinanceSavingsEventType.contribution,
          deltaPaise: 25,
          expectedUpdatedAt: version,
        );
        version = (await savings.getProgress(created.id)).goal.updatedAt;
      }
      final archived = await savings.archiveGoal(
        created.id,
        expectedUpdatedAt: version,
      );
      await expectLater(
        savings.addEvent(
          id: 'new',
          goalId: created.id,
          type: FinanceSavingsEventType.contribution,
          deltaPaise: 25,
          expectedUpdatedAt: archived.updatedAt,
        ),
        _issue(FinanceSavingsIssue.archived),
      );
      await expectLater(
        savings.updateGoal(
          created.id,
          name: 'Rename',
          targetPaise: 200,
          targetDate: null,
          expectedUpdatedAt: archived.updatedAt,
        ),
        _issue(FinanceSavingsIssue.archived),
      );
      closing = true;
      await expectLater(savings.getEvents(created.id), throwsStateError);
      await service.close();
      final reopened = DatabaseService.forUser('goal-fixture');
      final other = DatabaseService.forUser('goal-other');
      try {
        final persistent = FinanceSavingsRepository(databaseService: reopened);
        final first = await persistent.getEvents(created.id, limit: 2);
        final next = await persistent.getEvents(
          created.id,
          limit: 2,
          after: first.next,
        );
        expect(first.entries.map((event) => event.id), ['c', 'b']);
        expect(next.entries.single.id, 'a');
        expect(next.next, isNull);
        final goal = (await persistent.getGoals()).single;
        expect(goal.goal.isArchived, isTrue);
        expect(goal.allocatedPaise, BigInt.from(75));
        expect(
          await FinanceSavingsRepository(databaseService: other).getGoals(),
          isEmpty,
        );
      } finally {
        await reopened.close();
        await other.close();
      }
    },
  );

  test(
    'an event and its goal version roll back together when the update fails',
    () async {
      final goal = await savings.createGoal(
        id: 'rollback',
        name: 'Travel',
        targetPaise: 100,
      );
      await service.runOperation(
        (db) => db.execute('''
      CREATE TRIGGER force_savings_fixture_failure BEFORE UPDATE
      ON ${FinanceSchema.savingsGoalsTable}
      BEGIN SELECT RAISE(ABORT, 'Synthetic version update failure'); END
    '''),
      );
      Future<FinanceSavingsEvent> record(int amount) => savings.addEvent(
        id: 'stable-id',
        goalId: goal.id,
        type: FinanceSavingsEventType.contribution,
        deltaPaise: amount,
        expectedUpdatedAt: goal.updatedAt,
      );
      await expectLater(record(20), throwsA(isA<sqflite.DatabaseException>()));
      expect((await savings.getEvents(goal.id)).entries, isEmpty);
      expect(
        (await savings.getProgress(goal.id)).goal.updatedAt,
        goal.updatedAt,
      );
      await service.runOperation(
        (db) => db.execute('DROP TRIGGER force_savings_fixture_failure'),
      );
      await record(20);
      await record(20);
      await expectLater(record(30), _issue(FinanceSavingsIssue.duplicateId));
      expect((await savings.getEvents(goal.id)).entries.single.deltaPaise, 20);
    },
  );

  test('allocations beyond SQLite aggregate range remain exact', () async {
    final goal = await savings.createGoal(
      id: 'large',
      name: 'Large goal',
      targetPaise: MoneyUtils.maxAbsPaise,
    );
    const entries = 1100;
    await service.runOperation((db) async {
      final batch = db.batch();
      for (var index = 0; index < entries; index++) {
        batch.insert(FinanceSchema.savingsEventsTable, {
          'id': 'import-$index',
          'goal_id': goal.id,
          'event_type': 'contribution',
          'delta_paise': MoneyUtils.maxAbsPaise,
          'recorded_at_ms': index,
        });
      }
      await batch.commit(noResult: true);
    });
    final expected = BigInt.from(MoneyUtils.maxAbsPaise) * BigInt.from(entries);
    expect(expected, greaterThan(BigInt.from(0x7fffffffffffffff)));
    expect((await savings.getProgress(goal.id)).allocatedPaise, expected);
    expect((await savings.getGoals()).single.remainingPaise, BigInt.zero);
    await savings.addEvent(
      id: 'release',
      goalId: goal.id,
      type: FinanceSavingsEventType.release,
      deltaPaise: -1,
      expectedUpdatedAt: goal.updatedAt,
    );
    expect(
      (await savings.getProgress(goal.id)).allocatedPaise,
      expected - BigInt.one,
    );
  });

  test('goal metadata validates dates and skips an unchanged write', () async {
    final start = DateTime(2026, 12, 14);
    await expectLater(
      savings.createGoal(
        id: 'started',
        name: 'Travel',
        targetPaise: 100,
        targetDate: DateTime(2026, 12, 12),
      ),
      _issue(FinanceSavingsIssue.invalidDate),
    );
    final goal = await savings.createGoal(
      id: 'started',
      name: 'Travel',
      targetPaise: 100,
      targetDate: start,
    );
    final unchanged = await savings.updateGoal(
      goal.id,
      name: 'Travel',
      targetPaise: 100,
      targetDate: start,
      expectedUpdatedAt: goal.updatedAt,
    );
    expect(unchanged.updatedAt, goal.updatedAt);
    now = DateTime(2026, 12, 15);
    final renamed = await savings.updateGoal(
      goal.id,
      name: 'Family travel',
      targetPaise: 100,
      targetDate: start,
      expectedUpdatedAt: goal.updatedAt,
    );
    expect(renamed.name, 'Family travel');
    expect(renamed.targetDate, DateTime.utc(2026, 12, 14));
    expect(renamed.createdAt, goal.createdAt);
  });
}
