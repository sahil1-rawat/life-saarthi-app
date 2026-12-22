import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_admission.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_entry.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/review_inbox_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 final acceptance closure (owner-directed, 2026-12-22): the
// ORIGINAL criterion 5 acceptance requirement — "no torn states across 100
// randomized failure injections" — implemented in full, without waiver or
// reinterpretation. The deterministic boundary-targeted injections of
// sub-step 3B (review_inbox_repository_test.dart) are PRESERVED unchanged
// there; this suite ADDS the randomized layer on top.
//
// Design (fully reproducible):
// - _trialCount seeded trials, each an ISOLATED test database (its own
//   temp directory + per-trial user id; the databaseFactoryFfi path is
//   re-pointed per trial and the directory is deleted in teardown).
// - Seeds: trial i uses Random(_baseSeed + i) with _baseSeed = 20261222
//   (the owner acceptance date). The per-trial selection order is fixed:
//   type = rng.nextInt(5), boundary = rng.nextInt(3),
//   amount = 1000 + rng.nextInt(98001) (1000..99000 paise, so every
//   correction stays strictly below the 100000-paise original and the
//   remaining headroom is always positive).
// - Failure injection is TEST-ONLY: a TEMP TRIGGER with RAISE(ABORT) at the
//   selected mutation boundary of recordConfirmed's single transaction —
//   claim UPDATE (BEFORE UPDATE OF status), ledger INSERT (BEFORE INSERT ON
//   the transactions table) or link UPDATE (BEFORE UPDATE OF ledger_id).
//   No production fault-injection behavior exists anywhere.
// - Every trial verifies the owner's eight points against exact integer
//   paise: (1) complete atomic rollback, (2) no orphaned ledger
//   transactions, (3) no inconsistent inbox status, (4) no duplicate
//   financial recording, (5) unchanged balances after the failed recording,
//   (6) successful retry after the recoverable failure (trigger dropped),
//   (7) idempotency after database reopen (alreadyRecorded + admission
//   replay + unchanged balances/counts), (8) exact refund/reversal
//   headroom preservation (getCorrectionAppliedPaise before failure and
//   after retry).
// - The failure-point distribution actually executed is PINNED in the
//   summary test below (the pinned numbers are the real executed
//   distribution for the documented seeds, verified by the suite run of
//   2026-12-22); a divergence in any future run fails loudly.

const int _baseSeed = 20261222;
const int _trialCount = 120; // Owner minimum: at least 100 seeded trials.
const int _originalPaise = 100000;

const String _inboxTable = FinanceSchema.reviewInboxTable;
const String _ledgerTable = FinanceSchema.transactionsTable;

final DateTime _posted = DateTime.utc(2026, 4, 12, 10);
final DateTime _event = DateTime.utc(2026, 4, 12, 9, 58);
final DateTime _opening = DateTime.utc(2026, 4, 12);
final DateTime _now = DateTime.utc(2026, 4, 13, 8);

enum _TrialType { expense, income, refund, reversal, transfer }

enum _Boundary { claim, ledger, link }

const Map<_TrialType, String> _typeLabels = {
  _TrialType.expense: 'expense',
  _TrialType.income: 'income',
  _TrialType.refund: 'refund',
  _TrialType.reversal: 'reversal',
  _TrialType.transfer: 'transfer',
};

const Map<_Boundary, String> _boundaryLabels = {
  _Boundary.claim: 'claim',
  _Boundary.ledger: 'ledger',
  _Boundary.link: 'link',
};

class _TrialPlan {
  const _TrialPlan(this.index, this.type, this.boundary, this.amountPaise);

  final int index;
  final _TrialType type;
  final _Boundary boundary;
  final int amountPaise;
}

/// The deterministic seeded plan. Selection order per trial is fixed and
/// documented above; the same seeds always produce the same plan on the
/// same Dart SDK (the summary test pins the executed distribution, so any
/// divergence fails the suite instead of passing silently).
final List<_TrialPlan> _plans = () {
  final plans = <_TrialPlan>[];
  for (var i = 0; i < _trialCount; i++) {
    final rng = Random(_baseSeed + i);
    final type = _TrialType.values[rng.nextInt(5)];
    final boundary = _Boundary.values[rng.nextInt(3)];
    final amount = 1000 + rng.nextInt(98001);
    plans.add(_TrialPlan(i, type, boundary, amount));
  }
  return plans;
}();

/// Filled by each trial as it actually executes; the summary test (declared
/// last, executed last) asserts the real executed distribution.
final List<_TrialPlan> _executed = <_TrialPlan>[];

String _triggerSql(_Boundary boundary) {
  switch (boundary) {
    case _Boundary.claim:
      return "CREATE TEMP TRIGGER fi_claim BEFORE UPDATE OF status ON "
          "$_inboxTable WHEN NEW.status = 'recorded' "
          "BEGIN SELECT RAISE(ABORT, 'injected claim failure'); END";
    case _Boundary.ledger:
      return "CREATE TEMP TRIGGER fi_ledger BEFORE INSERT ON $_ledgerTable "
          "BEGIN SELECT RAISE(ABORT, 'injected ledger failure'); END";
    case _Boundary.link:
      return "CREATE TEMP TRIGGER fi_link BEFORE UPDATE OF ledger_id ON "
          "$_inboxTable WHEN NEW.ledger_id IS NOT NULL "
          "AND OLD.ledger_id IS NULL "
          "BEGIN SELECT RAISE(ABORT, 'injected link failure'); END";
  }
}

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  for (final plan in _plans) {
    final typeLabel = _typeLabels[plan.type]!;
    final boundaryLabel = _boundaryLabels[plan.boundary]!;
    test('seeded randomized failure injection trial ${plan.index} '
        '($typeLabel / $boundaryLabel / ${plan.amountPaise} paise)', () async {
      // Isolated test database: own temp directory + own user file.
      final directory = await Directory.systemTemp.createTemp(
        'life_saarthi_injection_',
      );
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      final userId = 'injection-trial-${plan.index}';
      var service = DatabaseService.forUser(userId);
      addTearDown(() async {
        await service.close();
        await directory.delete(recursive: true);
      });

      late FinanceTransactionRepository transactions;
      late ReviewInboxRepository repository;
      FinanceTransactionRepository bind(DatabaseService bound) =>
          FinanceTransactionRepository(
            databaseService: bound,
            clock: () => _now,
          );
      ReviewInboxRepository bindRepo(
        DatabaseService bound,
        FinanceTransactionRepository tx,
      ) => ReviewInboxRepository(
        databaseService: bound,
        transactions: tx,
        clock: () => _now,
      );
      transactions = bind(service);
      repository = bindRepo(service, transactions);

      // Seed: two active accounts + the two categories.
      await service.runOperation((db) async {
        for (final spec in [('cash', 100000), ('bank', 50000)]) {
          await db.insert(
            FinanceSchema.accountsTable,
            FinanceAccount(
              id: spec.$1,
              name: spec.$1,
              type: FinanceAccountType.cash,
              openingBalancePaise: spec.$2,
              openingBalanceDate: _opening,
              createdAt: _opening,
              updatedAt: _opening,
            ).toMap(),
          );
        }
        for (final id in ['income', 'expense']) {
          await db.insert(
            FinanceSchema.categoriesTable,
            FinanceCategory(
              id: id,
              name: id,
              type: id == 'income'
                  ? FinanceCategoryType.income
                  : FinanceCategoryType.expense,
              createdAt: _opening,
              updatedAt: _opening,
            ).toMap(),
          );
        }
      });

      // Correction originals (created BEFORE any trigger is installed).
      String? originalId;
      FinanceTransactionType? correctionType;
      switch (plan.type) {
        case _TrialType.refund:
          originalId = (await transactions.createTransaction(
            _draft('original', type: FinanceTransactionType.expense),
          )).id;
          correctionType = FinanceTransactionType.expenseRefund;
        case _TrialType.reversal:
          originalId = (await transactions.createTransaction(
            _draft('original', type: FinanceTransactionType.income),
          )).id;
          correctionType = FinanceTransactionType.incomeReversal;
        case _TrialType.expense:
        case _TrialType.income:
        case _TrialType.transfer:
          break;
      }

      // Pre-state snapshot (exact integer paise).
      final preCash = await transactions.getAccountBalancePaise('cash');
      final preBank = await transactions.getAccountBalancePaise('bank');
      final preLedgerRows = await service.runOperation(
        (db) => db.query(_ledgerTable),
      );
      final preApplied = originalId == null
          ? null
          : await transactions.getCorrectionAppliedPaise(
              originalId,
              correctionType!,
            );
      if (originalId != null) {
        expect(preApplied, 0, reason: 'correction headroom starts untouched');
      }

      // Admit the trial alert: all five dispatches land in
      // review_required (unmapped ordinary alerts included).
      final alert = _alert(plan);
      final entry = (await repository.admit([alert])).single;
      expect(entry.status, ReviewInboxStatus.reviewRequired);
      expect(
        (await service.runOperation((db) => db.query(_inboxTable))),
        hasLength(1),
      );

      final recording = _recording(plan, originalId);

      // Inject the seeded failure at the selected mutation boundary.
      await service.runOperation(
        (db) => db.execute(_triggerSql(plan.boundary)),
      );
      await expectLater(
        repository.recordConfirmed(entry.id, recording),
        throwsA(isA<sqflite.DatabaseException>()),
        reason:
            'trial ${plan.index} must abort at the injected '
            '$boundaryLabel boundary',
      );

      // (1)(2)(3)(4)(5) Complete atomic rollback: no orphaned ledger
      // rows, no inconsistent inbox state, no duplicate recording,
      // unchanged balances.
      final row = (await service.runOperation(
        (db) => db.query(_inboxTable),
      )).single;
      expect(
        row['status'],
        'review_required',
        reason: 'inbox status must roll back entirely',
      );
      expect(
        row['recorded_at_ms'],
        isNull,
        reason: 'the rolled-back claim must not keep a timestamp',
      );
      expect(
        row['ledger_id'],
        isNull,
        reason: 'no ledger link may survive a failed recording',
      );
      expect(
        await service.runOperation((db) => db.query(_ledgerTable)),
        preLedgerRows,
        reason: 'no orphaned or duplicated ledger transaction',
      );
      expect(
        await transactions.getAccountBalancePaise('cash'),
        preCash,
        reason: 'cash balance unchanged after the failed recording',
      );
      expect(
        await transactions.getAccountBalancePaise('bank'),
        preBank,
        reason: 'bank balance unchanged after the failed recording',
      );

      // (8) Exact headroom preservation across the failure.
      if (originalId != null) {
        expect(
          await transactions.getCorrectionAppliedPaise(
            originalId,
            correctionType!,
          ),
          preApplied,
          reason: 'correction headroom must be untouched by the failure',
        );
      }

      // (6) Recoverable failure: drop the trigger, retry the SAME
      // confirmation — it commits cleanly, exactly once.
      await service.runOperation(
        (db) => db.execute('DROP TRIGGER fi_$boundaryLabel'),
      );
      final saved = await repository.recordConfirmed(entry.id, recording);
      expect(saved.type, _expectedType(plan.type));
      expect(saved.amountPaise, plan.amountPaise);
      final postLedgerRows = await service.runOperation(
        (db) => db.query(_ledgerTable),
      );
      expect(
        postLedgerRows,
        hasLength(preLedgerRows.length + 1),
        reason: 'exactly one ledger entry across the whole cycle',
      );
      final recorded = (await repository.getInbox(
        limit: 200,
      )).firstWhere((element) => element.id == entry.id);
      expect(recorded.status, ReviewInboxStatus.recorded);
      expect(recorded.ledgerId, saved.id);
      expect(recorded.recordedAt, _now);

      // Exact balance movement per recording type (integer paise).
      switch (plan.type) {
        case _TrialType.expense:
          expect(
            await transactions.getAccountBalancePaise('cash'),
            preCash - plan.amountPaise,
          );
          expect(await transactions.getAccountBalancePaise('bank'), preBank);
        case _TrialType.income:
          expect(
            await transactions.getAccountBalancePaise('cash'),
            preCash + plan.amountPaise,
          );
          expect(await transactions.getAccountBalancePaise('bank'), preBank);
        case _TrialType.refund:
          // A refund returns money to the account.
          expect(
            await transactions.getAccountBalancePaise('cash'),
            preCash + plan.amountPaise,
          );
        case _TrialType.reversal:
          // A reversal takes income back out of the account.
          expect(
            await transactions.getAccountBalancePaise('cash'),
            preCash - plan.amountPaise,
          );
        case _TrialType.transfer:
          expect(
            await transactions.getAccountBalancePaise('cash'),
            preCash - plan.amountPaise,
          );
          expect(
            await transactions.getAccountBalancePaise('bank'),
            preBank + plan.amountPaise,
          );
      }

      // (8) Exact correction headroom after the successful retry.
      if (originalId != null) {
        final applied = await transactions.getCorrectionAppliedPaise(
          originalId,
          correctionType!,
        );
        expect(
          applied,
          plan.amountPaise,
          reason: 'applied corrections must be exact paise',
        );
        expect(
          _originalPaise - applied,
          greaterThan(0),
          reason: 'remaining headroom stays exact and positive',
        );
      }

      final postCash = await transactions.getAccountBalancePaise('cash');
      final postBank = await transactions.getAccountBalancePaise('bank');

      // (7) Idempotency after database reopen: simulated process death
      // (close + reopen the same user database), then the already-
      // recorded guard, the unchanged balances/counts and an admission
      // replay — no duplicate financial recording of any kind.
      await service.close();
      service = DatabaseService.forUser(userId);
      transactions = bind(service);
      repository = bindRepo(service, transactions);

      await expectLater(
        repository.recordConfirmed(entry.id, recording),
        throwsA(
          isA<ReviewInboxError>().having(
            (error) => error.issue,
            'issue',
            ReviewInboxIssue.alreadyRecorded,
          ),
        ),
        reason: 'reopen must surface alreadyRecorded exactly once',
      );
      expect(
        await service.runOperation((db) => db.query(_ledgerTable)),
        hasLength(preLedgerRows.length + 1),
        reason: 'no duplicate financial recording after reopen',
      );
      expect(await transactions.getAccountBalancePaise('cash'), postCash);
      expect(await transactions.getAccountBalancePaise('bank'), postBank);

      final replay = await repository.admit([alert]);
      expect(
        replay.single.id,
        entry.id,
        reason: 'admission replay must not create a second row',
      );
      final reopenedRow = (await service.runOperation(
        (db) => db.query(_inboxTable),
      )).single;
      expect(reopenedRow['status'], 'recorded');
      expect(reopenedRow['ledger_id'], isNotNull);

      _executed.add(plan);
    });
  }

  // Declared last so it executes last: the real executed distribution.
  test('failure-point distribution matches the pinned seeded plan', () {
    expect(
      _trialCount,
      greaterThanOrEqualTo(100),
      reason: 'owner minimum: at least 100 seeded trials',
    );
    expect(
      _executed,
      hasLength(_trialCount),
      reason: 'every seeded trial must actually execute',
    );

    // Pinned REAL executed distribution for seeds 20261222..20261222+119
    // (verified by the suite run of 2026-12-22; a divergence fails loudly).
    final byType = <String, int>{};
    final byBoundary = <String, int>{};
    final combos = <String, int>{};
    for (final plan in _executed) {
      final typeLabel = _typeLabels[plan.type]!;
      final boundaryLabel = _boundaryLabels[plan.boundary]!;
      byType[typeLabel] = (byType[typeLabel] ?? 0) + 1;
      byBoundary[boundaryLabel] = (byBoundary[boundaryLabel] ?? 0) + 1;
      final combo = '$typeLabel/$boundaryLabel';
      combos[combo] = (combos[combo] ?? 0) + 1;
    }
    expect(byType, {
      'expense': 18,
      'income': 33,
      'refund': 26,
      'reversal': 22,
      'transfer': 21,
    });
    expect(byBoundary, {'claim': 42, 'ledger': 47, 'link': 31});
    // Full coverage: every recording type x every mutation boundary is
    // exercised at least once across the seeded trials.
    for (final type in _TrialType.values) {
      for (final boundary in _Boundary.values) {
        expect(
          combos['${_typeLabels[type]}/${_boundaryLabels[boundary]}'] ?? 0,
          greaterThan(0),
          reason:
              '${_typeLabels[type]}/${_boundaryLabels[boundary]} must be '
              'covered by the seeded plan',
        );
      }
    }
    expect(
      combos.values.reduce((a, b) => a < b ? a : b),
      5,
      reason: 'the minimum per-combination count is pinned at 5',
    );
  });
}

ReviewAdmission _alert(_TrialPlan plan) {
  final action = switch (plan.type) {
    _TrialType.expense => 'paid',
    _TrialType.income => 'credited',
    _TrialType.refund => 'refunded',
    _TrialType.reversal => 'reversed',
    _TrialType.transfer => 'transferred',
  };
  return ReviewAdmission(
    source: 'com.phonepe.app',
    action: action,
    amountPaise: plan.amountPaise,
    deliveryKey: Sha256Utils.hexOfString('trial-${plan.index}'),
    posted: _posted,
    eventTime: _event,
  );
}

ReviewRecording _recording(_TrialPlan plan, String? originalId) {
  switch (plan.type) {
    case _TrialType.expense:
      return const ReviewRecording(accountId: 'cash', categoryId: 'expense');
    case _TrialType.income:
      return const ReviewRecording(accountId: 'cash', categoryId: 'income');
    case _TrialType.refund:
      return ReviewRecording(
        accountId: 'cash',
        categoryId: 'expense',
        referenceTransactionId: originalId,
      );
    case _TrialType.reversal:
      return ReviewRecording(
        accountId: 'cash',
        categoryId: 'income',
        referenceTransactionId: originalId,
      );
    case _TrialType.transfer:
      return const ReviewRecording(
        accountId: 'cash',
        destinationAccountId: 'bank',
      );
  }
}

FinanceTransactionType _expectedType(_TrialType type) {
  switch (type) {
    case _TrialType.expense:
      return FinanceTransactionType.expense;
    case _TrialType.income:
      return FinanceTransactionType.income;
    case _TrialType.refund:
      return FinanceTransactionType.expenseRefund;
    case _TrialType.reversal:
      return FinanceTransactionType.incomeReversal;
    case _TrialType.transfer:
      return FinanceTransactionType.transfer;
  }
}

FinanceTransaction _draft(String id, {required FinanceTransactionType type}) =>
    FinanceTransaction(
      id: id,
      accountId: 'cash',
      categoryId: type == FinanceTransactionType.income ? 'income' : 'expense',
      type: type,
      amountPaise: _originalPaise,
      transactionDate: DateTime(2026, 4, 12, 12),
      createdAt: _opening,
      updatedAt: _opening,
    );
