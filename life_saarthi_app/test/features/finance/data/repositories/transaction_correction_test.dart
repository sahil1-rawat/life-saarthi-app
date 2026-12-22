import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 3 Phase 3A (D12, owner decision resolving proposal
// section 17 item 5): dedicated type-specific creation paths for expense
// refunds and income reversals. Balance adjustments remain explicit manual
// corrections with no public creation path. Existing ordinary and transfer
// behavior and the fail-closed balance semantics for genuinely unsupported
// states (balance adjustments) are preserved. Sub-step 3C (owner-directed
// 2026-12-21) then made refunds/reversals correction-aware across
// summaries, history, balances and reports with event-period semantics
// (proposal section 18); the tests below cover both layers. Isolated host
// test databases only.

final _date = DateTime(2026, 4, 12, 12);
final _opening = DateTime.utc(2026, 4, 12);
final _now = DateTime.utc(2026, 4, 13, 8, 2, 3, 456);

const _table = FinanceSchema.transactionsTable;

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amount = 125,
  DateTime? date,
  String? reference,
  BalanceAdjustmentDirection? direction,
  String? note,
}) => FinanceTransaction(
  id: id,
  accountId: account,
  categoryId: category ?? type.name,
  referenceTransactionId: reference,
  adjustmentDirection: direction,
  amountPaise: amount,
  type: type,
  transactionDate: date ?? _date,
  createdAt: _opening,
  updatedAt: _opening,
  note: note,
);

Matcher _issue(FinanceTransactionIssue issue) => throwsA(
  isA<FinanceTransactionError>().having((error) => error.issue, 'issue', issue),
);

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository repository;

  Future<void> seed() => service.runOperation((db) async {
    for (final spec in [
      ('cash', 100000, false, _opening),
      ('bank', 50000, false, _opening),
      ('archived', 0, true, _opening),
      ('later', 0, false, _opening.add(const Duration(days: 1))),
    ]) {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: spec.$1,
          name: spec.$1,
          type: FinanceAccountType.cash,
          openingBalancePaise: spec.$2,
          openingBalanceDate: spec.$4,
          isArchived: spec.$3,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
    for (final id in ['income', 'expense', 'archived-expense']) {
      await db.insert(
        FinanceSchema.categoriesTable,
        FinanceCategory(
          id: id,
          name: id,
          type: id == 'income'
              ? FinanceCategoryType.income
              : FinanceCategoryType.expense,
          isArchived: id == 'archived-expense',
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
  });

  Future<List<Map<String, Object?>>> rows() =>
      service.runOperation((db) => db.query(_table));

  Future<FinanceTransaction> createExpenseOriginal(
    String id, {
    int amount = 10000,
    String account = 'cash',
    DateTime? date,
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      type: FinanceTransactionType.expense,
      amount: amount,
      date: date,
    ),
  );

  Future<FinanceTransaction> createIncomeOriginal(
    String id, {
    int amount = 8000,
    String account = 'cash',
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      category: 'income',
      type: FinanceTransactionType.income,
      amount: amount,
    ),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_correction_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('correction-test');
    repository = FinanceTransactionRepository(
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
  // HAPPY PATHS
  // ==========================================

  test('refund creation commits a validated partial refund', () async {
    final original = await createExpenseOriginal('original', amount: 10000);

    final refund = await repository.createRefund(
      repository.newRefundDraft(
        accountId: original.accountId,
        categoryId: original.categoryId!,
        referenceTransactionId: original.id,
        amountPaise: 4000,
        transactionDate: _date,
        note: 'partial refund',
      ),
    );

    expect(refund.type, FinanceTransactionType.expenseRefund);
    expect(refund.referenceTransactionId, original.id);
    expect(refund.accountId, original.accountId);
    expect(refund.categoryId, original.categoryId);
    expect(refund.createdAt, _now);
    expect(refund.updatedAt, _now);

    final stored = (await rows()).firstWhere((row) => row['id'] == refund.id);

    expect(stored['transaction_type'], 'expenseRefund');
    expect(stored['reference_transaction_id'], original.id);
    expect(stored['amount_paise'], 4000);
    expect(stored['note'], 'partial refund');
    expect(
      await service.runOperation(
        (db) => db.rawQuery('PRAGMA foreign_key_check'),
      ),
      isEmpty,
    );
    // The referenced original is protected from deletion.
    expect(await repository.hasHistoricalDependents(original.id), isTrue);
  });

  test('reversal creation commits against an income original', () async {
    final original = await createIncomeOriginal('income-original');

    final reversal = await repository.createReversal(
      repository.newReversalDraft(
        accountId: original.accountId,
        categoryId: original.categoryId!,
        referenceTransactionId: original.id,
        amountPaise: 3000,
        transactionDate: _date,
      ),
    );

    expect(reversal.type, FinanceTransactionType.incomeReversal);
    expect(reversal.referenceTransactionId, original.id);

    final stored = (await rows()).firstWhere((row) => row['id'] == reversal.id);

    expect(stored['transaction_type'], 'incomeReversal');
    expect(stored['category_id'], 'income');
    expect(await repository.hasHistoricalDependents(original.id), isTrue);
  });

  test('draft factories pin the correction type and clock', () async {
    final refundDraft = repository.newRefundDraft(
      accountId: 'cash',
      categoryId: 'expense',
      referenceTransactionId: 'original',
      amountPaise: 100,
      transactionDate: _date,
    );
    final reversalDraft = repository.newReversalDraft(
      accountId: 'cash',
      categoryId: 'income',
      referenceTransactionId: 'original',
      amountPaise: 100,
      transactionDate: _date,
    );

    expect(refundDraft.type, FinanceTransactionType.expenseRefund);
    expect(reversalDraft.type, FinanceTransactionType.incomeReversal);
    expect(refundDraft.createdAt, _now);
    expect(refundDraft.updatedAt, _now);
    expect(reversalDraft.createdAt, _now);
    expect(refundDraft.id, isNot(reversalDraft.id));
  });

  // ==========================================
  // CUMULATIVE HEADROOM
  // ==========================================

  test(
    'multiple partial refunds may reach exactly the original amount',
    () async {
      final original = await createExpenseOriginal('original', amount: 10000);

      for (final amount in [4000, 3000, 3000]) {
        await repository.createRefund(
          repository.newRefundDraft(
            accountId: original.accountId,
            categoryId: original.categoryId!,
            referenceTransactionId: original.id,
            amountPaise: amount,
            transactionDate: _date,
          ),
        );
      }

      final refunds = (await rows())
          .where((row) => row['transaction_type'] == 'expenseRefund')
          .toList();

      expect(refunds, hasLength(3));

      // One paise beyond the eligible amount is rejected, writing nothing.
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: original.accountId,
            categoryId: original.categoryId!,
            referenceTransactionId: original.id,
            amountPaise: 1,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.correctionLimitExceeded),
      );
      expect(await rows(), hasLength(4));
    },
  );

  test('a single correction above the original amount is rejected', () async {
    final original = await createExpenseOriginal('original', amount: 10000);

    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 10001,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.correctionLimitExceeded),
    );
    // No partial write: only the original exists.
    expect(await rows(), hasLength(1));
  });

  test(
    'the correction headroom read mirrors the write-path liveness rule',
    () async {
      final original = await createExpenseOriginal('original', amount: 10000);
      final incomeOriginal = await createIncomeOriginal('income-original');

      // No corrections yet: nothing applied for either correction type.
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.expenseRefund,
        ),
        0,
      );
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.incomeReversal,
        ),
        0,
      );

      final first = await repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 4000,
          transactionDate: _date,
        ),
      );
      final second = await repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 3000,
          transactionDate: _date,
        ),
      );

      // Live refunds sum per correction type; the income original's future
      // reversal is counted there, never against the expense original.
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.expenseRefund,
        ),
        7000,
      );
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.incomeReversal,
        ),
        0,
      );
      await repository.createReversal(
        repository.newReversalDraft(
          accountId: incomeOriginal.accountId,
          categoryId: incomeOriginal.categoryId!,
          referenceTransactionId: incomeOriginal.id,
          amountPaise: 3000,
          transactionDate: _date,
        ),
      );
      expect(
        await repository.getCorrectionAppliedPaise(
          incomeOriginal.id,
          FinanceTransactionType.incomeReversal,
        ),
        3000,
      );
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.incomeReversal,
        ),
        0,
      );

      // A trashed correction frees its amount — the same liveness rule the
      // write path enforces — so the read never overstates headroom usage.
      await repository.deleteTransaction(
        second.id,
        expectedUpdatedAt: second.updatedAt,
      );
      expect(first.isDeleted, isFalse);
      expect(
        await repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.expenseRefund,
        ),
        4000,
      );

      // Guard rails: correction types only, non-blank original id.
      await expectLater(
        repository.getCorrectionAppliedPaise(
          original.id,
          FinanceTransactionType.expense,
        ),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
      await expectLater(
        repository.getCorrectionAppliedPaise(
          ' ',
          FinanceTransactionType.expenseRefund,
        ),
        throwsArgumentError,
      );
    },
  );

  test('concurrent corrections cannot exceed the eligible amount', () async {
    final original = await createExpenseOriginal('original', amount: 10000);

    FinanceTransaction refund(int amount) => repository.newRefundDraft(
      accountId: original.accountId,
      categoryId: original.categoryId!,
      referenceTransactionId: original.id,
      amountPaise: amount,
      transactionDate: _date,
    );

    // Serialized writers: exactly one 6000 refund commits; the other
    // would push the cumulative total past the original amount.
    final raced = await Future.wait([
      repository
          .createRefund(refund(6000))
          .then((saved) => 'saved', onError: (Object _) => 'failed'),
      repository
          .createRefund(refund(6000))
          .then((saved) => 'saved', onError: (Object _) => 'failed'),
    ]);

    expect(raced.where((outcome) => outcome == 'saved'), hasLength(1));
    expect(raced.where((outcome) => outcome == 'failed'), hasLength(1));

    final committed = (await rows())
        .where((row) => row['transaction_type'] == 'expenseRefund')
        .toList();

    expect(committed, hasLength(1));
    expect(committed.single['amount_paise'], 6000);

    // The remaining headroom (4000) still accepts a valid smaller refund.
    await repository.createRefund(
      repository.newRefundDraft(
        accountId: original.accountId,
        categoryId: original.categoryId!,
        referenceTransactionId: original.id,
        amountPaise: 4000,
        transactionDate: _date,
      ),
    );
    final total = (await rows())
        .where((row) => row['transaction_type'] == 'expenseRefund')
        .fold<int>(0, (sum, row) => sum + (row['amount_paise']! as int));

    expect(total, 10000);
    expect(await rows(), hasLength(3));
  });

  // ==========================================
  // ORIGINAL ELIGIBILITY AND DIRECTION
  // ==========================================

  test('direction is enforced against the original entry', () async {
    final income = await createIncomeOriginal('income-original');
    final expense = await createExpenseOriginal('expense-original');

    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: income.accountId,
          categoryId: 'income',
          referenceTransactionId: income.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.ineligibleOriginal),
    );
    await expectLater(
      repository.createReversal(
        repository.newReversalDraft(
          accountId: expense.accountId,
          categoryId: 'expense',
          referenceTransactionId: expense.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.ineligibleOriginal),
    );
    expect(await rows(), hasLength(2));
  });

  test(
    'transfer, adjustment and correction originals are ineligible',
    () async {
      final transfer = await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 5000,
          transactionDate: _date,
        ),
      );

      // Refunding a transfer stays review-only: the accounting semantics
      // are not defined for automatic correction (owner decision).
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: 'cash',
            categoryId: 'expense',
            referenceTransactionId: transfer.id,
            amountPaise: 100,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.ineligibleOriginal),
      );

      // A balance adjustment original (fixture: no public creation path).
      await service.runOperation(
        (db) => db.insert(_table, {
          'id': 'adjustment-original',
          'account_id': 'cash',
          'category_id': null,
          'reference_transaction_id': null,
          'transaction_type': 'balanceAdjustment',
          'amount_paise': 2000,
          'adjustment_direction': 'increase',
          'note': null,
          'transaction_date_ms': _date.millisecondsSinceEpoch,
          'created_at_ms': _now.millisecondsSinceEpoch,
          'updated_at_ms': _now.millisecondsSinceEpoch,
          'deleted_at_ms': null,
        }),
      );
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: 'cash',
            categoryId: 'expense',
            referenceTransactionId: 'adjustment-original',
            amountPaise: 100,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.ineligibleOriginal),
      );

      // Correction chains are impossible: a refund cannot reference another
      // correction.
      final expense = await createExpenseOriginal('expense-original');
      final refund = await repository.createRefund(
        repository.newRefundDraft(
          accountId: expense.accountId,
          categoryId: expense.categoryId!,
          referenceTransactionId: expense.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      );
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: refund.accountId,
            categoryId: refund.categoryId!,
            referenceTransactionId: refund.id,
            amountPaise: 50,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.ineligibleOriginal),
      );
      expect(await rows(), hasLength(4));
    },
  );

  test('self-references and missing originals are rejected', () async {
    // The model rejects a self-reference at construction; the schema
    // CHECK remains the durable backstop.
    expect(
      () => _draft(
        'self-ref',
        type: FinanceTransactionType.expenseRefund,
        reference: 'self-ref',
      ),
      throwsArgumentError,
    );

    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: 'cash',
          categoryId: 'expense',
          referenceTransactionId: 'missing-original',
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.missing),
    );
    expect(await rows(), isEmpty);
  });

  test(
    'deleted originals cannot receive corrections and restored ones can',
    () async {
      final original = await createExpenseOriginal('original');

      // Trash the original (no dependents yet), then attempt a refund.
      final trashed = await repository.deleteTransaction(
        original.id,
        expectedUpdatedAt: original.updatedAt,
      );
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: original.accountId,
            categoryId: original.categoryId!,
            referenceTransactionId: original.id,
            amountPaise: 100,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.deleted),
      );

      // Restoring the original makes it eligible again.
      final restored = await repository.restoreTransaction(
        trashed.id,
        expectedUpdatedAt: trashed.updatedAt,
      );
      final refund = await repository.createRefund(
        repository.newRefundDraft(
          accountId: restored.accountId,
          categoryId: restored.categoryId!,
          referenceTransactionId: restored.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      );

      expect(refund.referenceTransactionId, restored.id);

      // With a refund committed, the original can no longer be deleted.
      await expectLater(
        repository.deleteTransaction(
          restored.id,
          expectedUpdatedAt: restored.updatedAt,
        ),
        _issue(FinanceTransactionIssue.referenced),
      );
    },
  );

  test(
    'archived original accounts and ineligible categories are rejected',
    () async {
      final original = await createExpenseOriginal('original');
      final accounts = FinanceAccountRepository(databaseService: service);

      await accounts.archiveAccount('cash');
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: original.accountId,
            categoryId: original.categoryId!,
            referenceTransactionId: original.id,
            amountPaise: 100,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.accountArchived),
      );

      await accounts.restoreAccount('cash');

      // The original's category archived after creation blocks corrections.
      await service.runOperation(
        (db) => db.update(
          FinanceSchema.categoriesTable,
          {'is_archived': 1},
          where: 'id = ?',
          whereArgs: ['expense'],
        ),
      );
      await expectLater(
        repository.createRefund(
          repository.newRefundDraft(
            accountId: original.accountId,
            categoryId: original.categoryId!,
            referenceTransactionId: original.id,
            amountPaise: 100,
            transactionDate: _date,
          ),
        ),
        _issue(FinanceTransactionIssue.categoryArchived),
      );
      expect(await rows(), hasLength(1));
    },
  );

  test('category, account and date rules apply to corrections', () async {
    final original = await createExpenseOriginal('original');

    // Account compatibility: the correction stays on the original's account.
    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: 'bank',
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.accountMismatch),
    );

    // Category identity with the original entry.
    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: 'income',
          referenceTransactionId: original.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.categoryTypeMismatch),
    );

    // Opening-date rule on the original's account: the original sits on
    // the 'later' account's opening day, while the refund below predates
    // it. The date stays within the injected clock (not future).
    final laterOriginal = await createExpenseOriginal(
      'later-original',
      account: 'later',
      date: DateTime(2026, 4, 13, 6),
    );
    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: laterOriginal.accountId,
          categoryId: laterOriginal.categoryId!,
          referenceTransactionId: laterOriginal.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      ),
      _issue(FinanceTransactionIssue.beforeOpeningDate),
    );

    // Future-date rule.
    await expectLater(
      repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 100,
          transactionDate: DateTime(2026, 4, 20, 12),
        ),
      ),
      _issue(FinanceTransactionIssue.futureDate),
    );
    expect(await rows(), hasLength(2));
  });

  // ==========================================
  // RETRY IDEMPOTENCY AND IMMUTABILITY
  // ==========================================

  test('identical retries resolve to the committed row', () async {
    final original = await createExpenseOriginal('original');
    final draft = repository.newRefundDraft(
      accountId: original.accountId,
      categoryId: original.categoryId!,
      referenceTransactionId: original.id,
      amountPaise: 500,
      transactionDate: _date,
      note: 'retry',
    );

    final first = await repository.createRefund(draft);
    final retry = await repository.createRefund(draft);

    expect(retry.id, first.id);
    expect(await rows(), hasLength(2));

    // A conflicting retry with the same ID is a duplicate.
    await expectLater(
      repository.createRefund(
        FinanceTransaction(
          id: draft.id,
          accountId: draft.accountId,
          categoryId: draft.categoryId,
          referenceTransactionId: draft.referenceTransactionId,
          type: draft.type,
          amountPaise: draft.amountPaise + 1,
          transactionDate: draft.transactionDate,
          createdAt: draft.createdAt,
          updatedAt: draft.updatedAt,
          note: draft.note,
        ),
      ),
      _issue(FinanceTransactionIssue.duplicate),
    );
    expect(await rows(), hasLength(2));
  });

  test(
    'corrections cannot be edited and delete softly with a lifecycle',
    () async {
      final original = await createExpenseOriginal('original');
      final refund = await repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 100,
          transactionDate: _date,
        ),
      );

      // Corrections stay immutable through the edit API (unchanged).
      await expectLater(
        repository.updateTransaction(refund),
        _issue(FinanceTransactionIssue.unsupportedType),
      );

      // Sub-step 3C: corrections delete softly like ordinary rows. The
      // trashed row still references the original, so the original stays
      // protected until the correction is truly gone (fail-closed: the
      // trashed correction remains restorable and must never orphan).
      final trashed = await repository.deleteTransaction(
        refund.id,
        expectedUpdatedAt: refund.updatedAt,
      );
      expect(trashed.isDeleted, isTrue);
      await expectLater(
        repository.deleteTransaction(
          original.id,
          expectedUpdatedAt: original.updatedAt,
        ),
        _issue(FinanceTransactionIssue.referenced),
      );
      expect(await rows(), hasLength(2));
    },
  );

  // ==========================================
  // TYPE PINNING AND ADJUSTMENT BOUNDARY
  // ==========================================

  test('wrong correction types are pinned out of every path', () async {
    final original = await createExpenseOriginal('original');
    final refundDraft = _draft(
      'refund-draft',
      type: FinanceTransactionType.expenseRefund,
      reference: original.id,
    );

    // createRefund only accepts expense refunds; createReversal only
    // accepts income reversals.
    await expectLater(
      repository.createReversal(refundDraft),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    await expectLater(
      repository.createRefund(
        _draft(
          'reversal-draft',
          type: FinanceTransactionType.incomeReversal,
          reference: original.id,
          category: 'income',
        ),
      ),
      _issue(FinanceTransactionIssue.unsupportedType),
    );

    // Balance adjustments remain manual: no creation path accepts them.
    // Built directly because adjustments must not carry a category.
    final adjustment = FinanceTransaction(
      id: 'adjustment',
      accountId: 'cash',
      categoryId: null,
      adjustmentDirection: BalanceAdjustmentDirection.increase,
      amountPaise: 2000,
      type: FinanceTransactionType.balanceAdjustment,
      transactionDate: _date,
      createdAt: _opening,
      updatedAt: _opening,
    );
    await expectLater(
      repository.createRefund(adjustment),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => repository.insertCorrectionInTransaction(txn, adjustment),
        ),
      ),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    // The extracted correction helper also pins out ordinary drafts.
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => repository.insertCorrectionInTransaction(
            txn,
            _draft('plain-expense', amount: 10),
          ),
        ),
      ),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    expect(await rows(), hasLength(1));
  });

  // ==========================================
  // CALLER-TRANSACTION COMPOSITION (RECORDING READINESS)
  // ==========================================

  test(
    'correction insertion composes atomically inside caller transactions',
    () async {
      // Same-transaction original + refund commit together.
      await service.runOperation(
        (db) => db.transaction((txn) async {
          final original = await repository.insertInTransaction(
            txn,
            _draft('composed-original', amount: 9000),
          );
          final refund = await repository.insertCorrectionInTransaction(
            txn,
            _draft(
              'composed-refund',
              category: 'expense',
              type: FinanceTransactionType.expenseRefund,
              reference: original.id,
              amount: 4000,
            ),
          );
          expect(refund.referenceTransactionId, original.id);
        }),
      );

      final committed = await rows();

      expect(committed, hasLength(2));
      expect(
        committed.map((row) => row['transaction_type']),
        containsAll(['expense', 'expenseRefund']),
      );

      // A same-transaction over-cap correction rolls the whole transaction
      // back, including the earlier ordinary insertion.
      await expectLater(
        service.runOperation(
          (db) => db.transaction((txn) async {
            await repository.insertInTransaction(
              txn,
              _draft('rolled-original', amount: 5000),
            );
            await repository.insertCorrectionInTransaction(
              txn,
              _draft(
                'rolled-refund-1',
                category: 'expense',
                type: FinanceTransactionType.expenseRefund,
                reference: 'rolled-original',
                amount: 3000,
              ),
            );
            await repository.insertCorrectionInTransaction(
              txn,
              _draft(
                'rolled-refund-2',
                category: 'expense',
                type: FinanceTransactionType.expenseRefund,
                reference: 'rolled-original',
                amount: 3000,
              ),
            );
          }),
        ),
        _issue(FinanceTransactionIssue.correctionLimitExceeded),
      );
      expect(await rows(), hasLength(2));
    },
  );

  // ==========================================
  // CORRECTION-AWARE REPORTING AND BALANCES
  // ==========================================

  test(
    'corrections net into summaries, history, balances and reports',
    () async {
      final original = await createExpenseOriginal('original', amount: 10000);
      await repository.createRefund(
        repository.newRefundDraft(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
          amountPaise: 4000,
          transactionDate: _date,
        ),
      );

      // The refund reduces the period's eligible expenses and is never
      // ordinary income (proposal section 18 event-period semantics).
      expect(await repository.getSummary(), (
        incomePaise: 0,
        expensePaise: 6000,
      ));

      // History shows both rows and supports an explicit correction-type
      // filter (sub-step 3C supersedes the 3A exclusion behavior).
      final history = await repository.getHistory(accountId: 'cash');
      expect(history.entries, hasLength(2));
      final refunds = await repository.getHistory(
        type: FinanceTransactionType.expenseRefund,
      );
      expect(refunds.entries.single.type, FinanceTransactionType.expenseRefund);

      // Derived balances include the refund: 100000 - 10000 + 4000.
      expect(await repository.getAccountBalancePaise('cash'), 94000);

      // Reports count the correction as supported, so the derived closing
      // balance stays consistent with the account balance.
      final report =
          await FinanceReportRepository(
            databaseService: service,
            clock: () => _now,
          ).getReport((
            period: FinanceReportPeriod.containing(
              FinancePeriodKind.month,
              _date,
            ),
            accountId: 'cash',
          ));

      expect(report.unsupportedEntries, 0);
      expect(report.expensePaise, BigInt.from(6000));
      expect(report.closingBalancePaise, BigInt.from(94000));
      expect(report.entryCount, 2);
    },
  );

  // ==========================================
  // PUBLIC PATHS UNCHANGED
  // ==========================================

  test('public ordinary and transfer paths are unchanged', () async {
    final income = await repository.createTransaction(
      _draft(
        'public-income',
        category: 'income',
        type: FinanceTransactionType.income,
        amount: 700,
      ),
    );
    final transfer = await repository.createTransfer(
      repository.newTransferDraft(
        fromAccountId: 'cash',
        toAccountId: 'bank',
        amountPaise: 300,
        transactionDate: _date,
      ),
    );

    expect(income.type, FinanceTransactionType.income);
    expect(transfer.type, FinanceTransactionType.transfer);
    expect(await repository.getAccountBalancePaise('cash'), 100400);
    expect(await repository.getAccountBalancePaise('bank'), 50300);
    expect(await repository.getSummary(), (incomePaise: 700, expensePaise: 0));

    // The ordinary creation path still pins out correction drafts.
    final refundDraft = repository.newRefundDraft(
      accountId: 'cash',
      categoryId: 'expense',
      referenceTransactionId: income.id,
      amountPaise: 100,
      transactionDate: _date,
    );
    await expectLater(
      repository.createTransaction(refundDraft),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    await expectLater(
      repository.createTransfer(refundDraft),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    expect(await rows(), hasLength(2));
  });
}
