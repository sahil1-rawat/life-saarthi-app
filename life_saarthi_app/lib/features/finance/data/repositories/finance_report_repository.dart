import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_enums.dart';
import '../models/finance_report.dart';
import '../models/finance_report_period.dart';

class FinanceReportRepository {
  FinanceReportRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _database = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _database;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  Future<FinanceReport> getReport(FinanceReportRequest request) async {
    final reports = await getReports([
      request.period,
    ], accountId: request.accountId);
    return reports.single;
  }

  /// Reads chronological, disjoint periods from one consistent ledger snapshot.
  /// The running ledger is reused for each opening balance.
  Future<List<FinanceReport>> getReports(
    List<FinanceReportPeriod> periods, {
    String? accountId,
  }) async {
    RangeError.checkValueInInterval(periods.length, 1, 24, 'periods.length');
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('The Finance reporting session has ended.');
    }
    final ordered = [...periods]
      ..sort((a, b) => a.firstDate.compareTo(b.firstDate));
    for (var index = 1; index < ordered.length; index++) {
      if (!ordered[index].firstDate.isAfter(ordered[index - 1].lastDate)) {
        throw ArgumentError('Report periods must not overlap.');
      }
    }
    final today = _clock().toLocal();
    final tomorrowMs = DateTime(
      today.year,
      today.month,
      today.day + 1,
    ).millisecondsSinceEpoch;
    final bounds = FinanceSchema.transactionDateBounds(
      beforeExclusive: ordered.last.beforeExclusive,
    );
    return _database.runOperation(
      (db) => db.transaction((txn) async {
        final accounts = await txn.query(
          FinanceSchema.accountsTable,
          columns: ['opening_balance_paise', 'opening_balance_date'],
          where: accountId == null ? null : 'id = ?',
          whereArgs: accountId == null ? null : [accountId],
        );
        if (accountId != null && accounts.isEmpty) {
          throw StateError('The selected Finance account is unavailable.');
        }
        final accumulators = [
          for (final period in ordered)
            _ReportAccumulator(
              period,
              accountId: accountId,
              accounts: accounts,
            ),
        ];
        final results = <FinanceReport>[];
        if (accounts.isEmpty) {
          return List.unmodifiable(
            accumulators.map((period) => period.finish(BigInt.zero, 0)),
          );
        }
        final cursor = await txn.queryCursor(
          FinanceSchema.transactionsTable,
          columns: [
            'transaction_type',
            'account_id',
            'destination_account_id',
            'category_id',
            'amount_paise',
            'transaction_date_ms',
          ],
          where: [
            FinanceSchema.liveTransactions,
            if (accountId != null)
              '(account_id = ? OR destination_account_id = ?)',
            ...bounds.conditions,
          ].join(' AND '),
          whereArgs: [
            if (accountId != null) ...[accountId, accountId],
            ...bounds.arguments,
          ],
          orderBy: 'transaction_date_ms ASC',
          bufferSize: 128,
        );
        var ledgerBalance = BigInt.zero;
        var unsupported = 0;
        var index = 0;
        try {
          while (await cursor.moveNext()) {
            final row = cursor.current;
            final timestamp = row['transaction_date_ms'] as int;
            while (index < accumulators.length &&
                timestamp >= accumulators[index].endMs) {
              results.add(
                accumulators[index].finish(ledgerBalance, unsupported),
              );
              index++;
            }
            if (index == accumulators.length) break;
            final window = accumulators[index];
            final current = timestamp >= window.startMs ? window : null;
            if (current != null) {
              current.open(ledgerBalance, unsupported);
              current.entryCount++;
              if (timestamp >= tomorrowMs) current.futureDatedEntries++;
            }
            final type = FinanceTransactionType.values.byName(
              row['transaction_type'] as String,
            );
            final amount = BigInt.from(row['amount_paise'] as int);
            switch (type) {
              case FinanceTransactionType.income:
                ledgerBalance += amount;
                current?.income += amount;
              case FinanceTransactionType.expense:
                ledgerBalance -= amount;
                current?.addExpense(row['category_id'] as String, amount);
              case FinanceTransactionType.transfer:
                final incoming =
                    accountId == null ||
                    accountId == row['destination_account_id'];
                final outgoing =
                    accountId == null || accountId == row['account_id'];
                if (incoming) current?.incoming += amount;
                if (outgoing) current?.outgoing += amount;
                if (incoming != outgoing) {
                  ledgerBalance += incoming ? amount : -amount;
                }
              // Event-period netting (proposal section 18): a refund
              // returns money to the account and reduces the period's
              // eligible expenses in the correction's own category; a
              // reversal takes income back. Neither becomes ordinary
              // income or expense, and the closing identity
              // opening + capital + income - expense + incoming - outgoing
              // stays consistent because both totals are netted. Balance
              // adjustments remain unsupported (fail-closed, unchanged).
              case FinanceTransactionType.expenseRefund:
                ledgerBalance += amount;
                current?.reduceExpense(row['category_id'] as String, amount);
              case FinanceTransactionType.incomeReversal:
                ledgerBalance -= amount;
                if (current != null) current.income -= amount;
              case FinanceTransactionType.balanceAdjustment:
                unsupported++;
                if (current != null) current.unsupportedEntries++;
            }
          }
        } finally {
          await cursor.close();
        }
        while (index < accumulators.length) {
          results.add(accumulators[index].finish(ledgerBalance, unsupported));
          index++;
        }
        return List.unmodifiable(results);
      }),
    );
  }
}

class _ReportAccumulator {
  _ReportAccumulator(
    this.period, {
    required this.accountId,
    required List<Map<String, Object?>> accounts,
  }) : accountCount = accounts.length,
       startMs = period.fromInclusive.millisecondsSinceEpoch,
       endMs = period.beforeExclusive.millisecondsSinceEpoch {
    final lastDate = period.lastDate;
    for (final account in accounts) {
      final date = FinanceDateUtils.decodeDate(
        account['opening_balance_date'] as String,
      );
      final amount = BigInt.from(account['opening_balance_paise'] as int);
      if (date.isBefore(period.firstDate)) {
        _capitalBefore += amount;
      } else if (!date.isAfter(lastDate)) {
        openingCapital += amount;
      }
    }
  }

  final FinanceReportPeriod period;
  final String? accountId;
  final int accountCount;
  final int startMs;
  final int endMs;
  var _capitalBefore = BigInt.zero;
  var openingCapital = BigInt.zero;
  var income = BigInt.zero;
  var expense = BigInt.zero;
  var incoming = BigInt.zero;
  var outgoing = BigInt.zero;
  BigInt? _opening;
  bool _opened = false;
  final _expenseByCategory = <String, BigInt>{};
  int entryCount = 0;
  int futureDatedEntries = 0;
  int unsupportedEntries = 0;

  /// The supported magnitude shared by getSummary and readLedgerBalance
  /// (decision D14): derived report balances fail closed to null beyond it.
  static final _supportedLimit = BigInt.from(MoneyUtils.maxAbsPaise);

  void open(BigInt ledgerBalance, int unsupported) {
    if (_opened) return;
    _opened = true;
    if (unsupported == 0) {
      // Supported-range policy (owner-approved 2026-12-22, decision D14;
      // consistent with getSummary/readLedgerBalance): exact BigInt
      // arithmetic first, then the supported-range check on the derived
      // value. An opening beyond abs() <= maxAbsPaise fails closed to
      // null so the UI renders Unavailable — never a genuine zero and
      // never a clamped, truncated or wrapped figure. The running
      // accumulator itself stays exact, so a period whose balance passes
      // beyond the range mid-stream and returns still reports its valid
      // derived values.
      final derived = _capitalBefore + ledgerBalance;
      if (derived.abs() <= _supportedLimit) _opening = derived;
    }
  }

  void addExpense(String categoryId, BigInt amount) {
    expense += amount;
    _expenseByCategory.update(
      categoryId,
      (subtotal) => subtotal + amount,
      ifAbsent: () => amount,
    );
  }

  /// Event-period netting (proposal section 18): a refund in this period
  /// reduces the period's eligible expenses and the category subtotal.
  /// A subtotal may net negative when refunds exceed the period's spending
  /// for that category; the exact figure stays visible here while budget
  /// progress clamps at zero.
  void reduceExpense(String categoryId, BigInt amount) {
    expense -= amount;
    _expenseByCategory.update(
      categoryId,
      (subtotal) => subtotal - amount,
      ifAbsent: () => -amount,
    );
  }

  FinanceReport finish(BigInt ledgerBalance, int unsupported) {
    open(ledgerBalance, unsupported);
    final opening = _opening;
    // The closing identity stays exact BigInt arithmetic; the derived
    // closing fails closed to null when it exceeds the supported range
    // (decision D14) so the UI renders Unavailable — never a genuine
    // zero and never a clamped, truncated or wrapped figure.
    BigInt? closing;
    if (opening != null && unsupportedEntries == 0) {
      final derived =
          opening + openingCapital + income - expense + incoming - outgoing;
      if (derived.abs() <= _supportedLimit) closing = derived;
    }
    return FinanceReport(
      period: period,
      accountId: accountId,
      accountCount: accountCount,
      openingBalancePaise: opening,
      openingCapitalPaise: openingCapital,
      incomePaise: income,
      expensePaise: expense,
      incomingTransfersPaise: incoming,
      outgoingTransfersPaise: outgoing,
      closingBalancePaise: closing,
      expenseByCategory: Map.unmodifiable(_expenseByCategory),
      entryCount: entryCount,
      futureDatedEntries: futureDatedEntries,
      unsupportedEntries: unsupportedEntries,
    );
  }
}
