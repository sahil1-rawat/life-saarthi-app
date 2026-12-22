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
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 6 Phase 6A (owner-approved 2026-12-22, decision D14): the
// report's derived opening/closing balances follow the same supported-range
// policy as getSummary and readLedgerBalance — exact BigInt arithmetic
// first, then the abs() <= maxAbsPaise check on the derived value; overflow
// fails closed to null (the existing Unavailable path), never to a genuine
// zero and never by clamping, truncating or wrapping. Event-period
// accounting, refund/reversal netting and transfer calculations are
// unchanged; flow totals and category subtotals stay exact BigInts.
// Isolated host test databases only.

final _opening = DateTime.utc(2025, 12, 1);
final _now = DateTime.utc(2026, 3, 15, 8);

final _max = BigInt.from(MoneyUtils.maxAbsPaise);
const _maxInt = MoneyUtils.maxAbsPaise;

final _january = DateTime(2026, 1, 15, 12);
final _february = DateTime(2026, 2, 10, 12);
final _march = DateTime(2026, 3, 5, 12);
final _april = DateTime(2026, 4, 10, 12);

const _table = FinanceSchema.transactionsTable;

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  String? destination,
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
    destinationAccountId: destination,
    referenceTransactionId: reference,
    adjustmentDirection: direction,
    amountPaise: amount,
    type: type,
    transactionDate: date ?? _february,
    createdAt: _opening,
    updatedAt: _opening,
  );
}

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository repository;
  late FinanceReportRepository reports;

  Future<void> seed({
    int opening = 0,
    List<(String, int)> extraAccounts = const [],
  }) => service.runOperation((db) async {
    for (final (id, balance) in [('cash', opening), ...extraAccounts]) {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: id,
          name: id,
          type: FinanceAccountType.cash,
          openingBalancePaise: balance,
          openingBalanceDate: _opening,
          isArchived: false,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
    for (final (id, type) in [
      ('income', FinanceCategoryType.income),
      ('expense', FinanceCategoryType.expense),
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

  Future<FinanceTransaction> income(
    String id, {
    required int amount,
    String account = 'cash',
    DateTime? date,
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      category: 'income',
      type: FinanceTransactionType.income,
      amount: amount,
      date: date ?? _february,
    ),
  );

  Future<FinanceTransaction> expense(
    String id, {
    required int amount,
    String account = 'cash',
    DateTime? date,
  }) => repository.createTransaction(
    _draft(
      id,
      account: account,
      category: 'expense',
      type: FinanceTransactionType.expense,
      amount: amount,
      date: date ?? _february,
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
      transactionDate: date ?? _february,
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
      transactionDate: date ?? _february,
    ),
  );

  Future<FinanceTransaction> transfer(
    String id, {
    required String from,
    required String to,
    required int amount,
    DateTime? date,
  }) => repository.createTransfer(
    _draft(
      id,
      account: from,
      destination: to,
      type: FinanceTransactionType.transfer,
      amount: amount,
      date: date ?? _march,
    ),
  );

  Future<FinanceReport> reportFor(DateTime date, {String? accountId}) =>
      reports.getReport((
        period: FinanceReportPeriod.containing(FinancePeriodKind.month, date),
        accountId: accountId,
      ));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_report_overflow_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('report-overflow-test');
    repository = FinanceTransactionRepository(
      databaseService: service,
      clock: () => _now,
    );
    reports = FinanceReportRepository(
      databaseService: service,
      clock: () => _now,
    );
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  test(
    'derived openings and closings stay exact at both supported-range boundaries',
    () async {
      await seed(
        opening: _maxInt,
        extraAccounts: [('neg', -_maxInt), ('plain', 0)],
      );
      // Opening capital alone reaches exactly +maxAbsPaise (schema allows
      // -maxAbsPaise..+maxAbsPaise openings, so the negative boundary too).
      final pos = await reportFor(_march, accountId: 'cash');
      expect(pos.openingBalancePaise, _max);
      expect(pos.closingBalancePaise, _max);
      final neg = await reportFor(_march, accountId: 'neg');
      expect(neg.openingBalancePaise, -_max);
      expect(neg.closingBalancePaise, -_max);
      // An expense of exactly maxAbsPaise closes at exactly -maxAbsPaise.
      await expense(
        'big-expense',
        amount: _maxInt,
        account: 'plain',
        date: _march,
      );
      final closed = await reportFor(_march, accountId: 'plain');
      expect(closed.openingBalancePaise, BigInt.zero);
      expect(closed.closingBalancePaise, -_max);
    },
  );

  test(
    'one paise beyond either boundary fails the derived balances closed',
    () async {
      await seed(extraAccounts: [('below', 0)]);
      await income('i1', amount: _maxInt, date: _march);
      await income('i2', amount: 1, date: _march);
      final pos = await reportFor(_march);
      expect(pos.openingBalancePaise, BigInt.zero);
      // maxAbsPaise + 1 is unsupported: null (Unavailable), never a zero.
      expect(pos.closingBalancePaise, isNull);

      await expense('e1', amount: _maxInt, account: 'below', date: _march);
      await expense('e2', amount: 1, account: 'below', date: _march);
      final neg = await reportFor(_march, accountId: 'below');
      expect(neg.openingBalancePaise, BigInt.zero);
      expect(neg.closingBalancePaise, isNull);
    },
  );

  test(
    'a mid-period overflow that returns to range keeps exact derived values',
    () async {
      await seed();
      await income('i0', amount: _maxInt, date: _january);
      await income('i1', amount: _maxInt, date: _february);
      await expense('e1', amount: _maxInt, date: _february);
      final jan = await reportFor(_january);
      expect(jan.openingBalancePaise, BigInt.zero);
      expect(jan.closingBalancePaise, _max);
      // The running balance passes 2x maxAbsPaise inside February (the
      // accumulator is exact BigInt, never truncated) ...
      final feb = await reportFor(_february);
      // ... but every derived value is in range and stays exact.
      expect(feb.openingBalancePaise, _max);
      expect(feb.incomePaise, _max);
      expect(feb.expensePaise, _max);
      expect(feb.closingBalancePaise, _max);
    },
  );

  test(
    'refund overflow fails closed while the exact negative net stays visible',
    () async {
      await seed();
      // January spends 2x maxAbsPaise: its closing fails closed.
      final e1 = await expense('e1', amount: _maxInt, date: _january);
      final e2 = await expense('e2', amount: _maxInt, date: _january);
      final jan = await reportFor(_january);
      expect(jan.openingBalancePaise, BigInt.zero);
      expect(jan.closingBalancePaise, isNull); // -(2x max) unsupported.
      // February refunds both originals: the opening fails closed, the
      // closing follows it, and the exact negative expense net (never
      // clamped to zero) stays visible.
      await refund(e1, _maxInt);
      await refund(e2, _maxInt);
      final feb = await reportFor(_february);
      expect(feb.openingBalancePaise, isNull); // -2x max at February start.
      expect(feb.closingBalancePaise, isNull);
      expect(feb.expensePaise, -_max * BigInt.two);
      expect(feb.expenseByCategory['expense'], -_max * BigInt.two);
      // The running balance is back to exactly zero by April: the derived
      // values are valid again and render as a genuine zero.
      final apr = await reportFor(_april);
      expect(apr.openingBalancePaise, BigInt.zero);
      expect(apr.closingBalancePaise, BigInt.zero);
    },
  );

  test('reversal nets stay exact in range and fail closed beyond it', () async {
    await seed(extraAccounts: [('rev2', 0)]);
    // In-range reversal: event-period netting is unchanged.
    final original = await income(
      'r0',
      amount: 100000,
      account: 'rev2',
      date: _january,
    );
    await reversal(original, 40000);
    final jan = await reportFor(_january, accountId: 'rev2');
    expect(jan.incomePaise, BigInt.from(100000));
    expect(jan.closingBalancePaise, BigInt.from(100000));
    final feb = await reportFor(_february, accountId: 'rev2');
    expect(feb.openingBalancePaise, BigInt.from(100000));
    expect(feb.incomePaise, -BigInt.from(40000));
    expect(feb.closingBalancePaise, BigInt.from(60000));

    // Beyond the range: 2x maxAbsPaise of income, then 2x reversed.
    // All assertions below stay scoped to 'cash' so the in-range rev2
    // account above cannot leak into the all-accounts view.
    final o1 = await income('o1', amount: _maxInt, date: _january);
    final o2 = await income('o2', amount: _maxInt, date: _january);
    final cashJan = await reportFor(_january, accountId: 'cash');
    expect(cashJan.closingBalancePaise, isNull); // 2x max unsupported.
    await reversal(o1, _maxInt);
    await reversal(o2, _maxInt);
    final cashFeb = await reportFor(_february, accountId: 'cash');
    expect(cashFeb.openingBalancePaise, isNull); // 2x max at start.
    expect(cashFeb.incomePaise, -_max * BigInt.two); // exact negative net.
    expect(cashFeb.closingBalancePaise, isNull);
    // Recovery to exactly zero renders a genuine zero, not Unavailable.
    final apr = await reportFor(_april, accountId: 'cash');
    expect(apr.openingBalancePaise, BigInt.zero);
    expect(apr.closingBalancePaise, BigInt.zero);
  });

  test(
    'transfer calculations stay exact and fail closed only beyond the range',
    () async {
      await seed(opening: _maxInt, extraAccounts: [('dst', 0), ('src2', 0)]);
      // In range: a single maxAbsPaise transfer empties the source exactly.
      await transfer('t1', from: 'cash', to: 'dst', amount: _maxInt);
      final src = await reportFor(_march, accountId: 'cash');
      expect(src.openingBalancePaise, _max);
      expect(src.outgoingTransfersPaise, _max);
      expect(src.closingBalancePaise, BigInt.zero); // genuine zero.
      final dst = await reportFor(_march, accountId: 'dst');
      expect(dst.incomingTransfersPaise, _max);
      expect(dst.closingBalancePaise, _max);
      // The all-accounts view nets the transfer out of the identity.
      final all = await reportFor(_march);
      expect(all.incomingTransfersPaise, _max);
      expect(all.outgoingTransfersPaise, _max);
      expect(all.closingBalancePaise, _max);
      // Beyond the range: three maxAbsPaise transfers out of src2.
      await transfer('t2', from: 'src2', to: 'dst', amount: _maxInt);
      await transfer('t3', from: 'src2', to: 'dst', amount: _maxInt);
      await transfer('t4', from: 'src2', to: 'dst', amount: _maxInt);
      final src2 = await reportFor(_march, accountId: 'src2');
      expect(src2.openingBalancePaise, BigInt.zero);
      expect(
        src2.outgoingTransfersPaise,
        _max * BigInt.from(3),
      ); // exact flow total.
      expect(src2.closingBalancePaise, isNull); // -3x max unsupported.
    },
  );

  test(
    'ordinary report behavior, the closing identity and adjustments are unchanged',
    () async {
      await seed(opening: 50000);
      await income('inc', amount: 20000, date: _february);
      await expense('exp', amount: 8000, date: _february);
      final feb = await reportFor(_february);
      expect(feb.openingBalancePaise, BigInt.from(50000));
      expect(feb.incomePaise, BigInt.from(20000));
      expect(feb.expensePaise, BigInt.from(8000));
      // The closing identity: opening + income - expense, exact.
      expect(feb.closingBalancePaise, BigInt.from(62000));
      expect(feb.ordinarySurplusPaise, BigInt.from(12000));
      final mar = await reportFor(_march);
      expect(mar.openingBalancePaise, BigInt.from(62000));
      expect(mar.closingBalancePaise, BigInt.from(62000));

      // A raw-seeded adjustment keeps the fail-closed reconciliation path
      // unchanged: the opening stays derived, the closing fails closed
      // through the legacy/unsupported path.
      await service.runOperation(
        (db) => db.insert(
          _table,
          _draft(
            'adjustment',
            type: FinanceTransactionType.balanceAdjustment,
            amount: 5,
            direction: BalanceAdjustmentDirection.increase,
            date: _march,
          ).toMap(),
        ),
      );
      final marAdjusted = await reportFor(_march);
      expect(marAdjusted.unsupportedEntries, 1);
      expect(marAdjusted.openingBalancePaise, BigInt.from(62000));
      expect(marAdjusted.closingBalancePaise, isNull);
    },
  );

  test(
    'aggregate openings fail closed beyond the range per account scope',
    () async {
      await seed(opening: _maxInt, extraAccounts: [('agg2', _maxInt)]);
      // All-accounts view: two maxAbsPaise openings aggregate beyond the
      // supported range, so the derived values fail closed.
      final all = await reportFor(_march);
      expect(all.accountCount, 2);
      expect(all.openingBalancePaise, isNull);
      expect(all.closingBalancePaise, isNull);
      // Each single-account view stays exact.
      final one = await reportFor(_march, accountId: 'cash');
      expect(one.openingBalancePaise, _max);
      expect(one.closingBalancePaise, _max);
    },
  );
}
