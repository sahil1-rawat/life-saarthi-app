import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_budget_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _ledgerTable = FinanceSchema.transactionsTable;
final _today = DateTime(2026, 12, 29, 12);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  for (final size in [1000, 10000, 100000]) {
    test('disposable Finance ledger with $size transactions', () async {
      final directory = await Directory.systemTemp.createTemp(
        'life_saarthi_finance_benchmark_',
      );
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      final database = _MeasuredService();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final db = await database.database;
      final expected = await _seed(db, size);
      final ledger = FinanceTransactionRepository(
        databaseService: database,
        clock: () => _today,
      );
      final budgets = FinanceBudgetRepository(
        databaseService: database,
        clock: () => _today,
      );
      final reports = FinanceReportRepository(
        databaseService: database,
        clock: () => _today,
      );
      final analytics = FinanceAnalyticsRepository(
        reports: reports,
        budgets: budgets,
      );
      final period = FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        _today,
      );
      final request = (period: period, accountId: null);
      await budgets.createBudget(
        id: 'monthly',
        month: _today,
        limitPaise: 100000,
      );
      await _plans(db, size, period);

      await _sample(database, size, 'history pages', 2, 500, () async {
        final first = await ledger.getHistory(includeTransfers: true);
        final next = await ledger.getHistory(
          includeTransfers: true,
          after: first.next,
        );
        expect(first.entries, hasLength(50));
        expect(next.entries, hasLength(50));
        expect(
          first.entries.last.transactionDate.isBefore(
            next.entries.first.transactionDate,
          ),
          isFalse,
        );
        expect({
          for (final row in [...first.entries, ...next.entries]) row.id,
        }, hasLength(100));
      });
      await _sample(database, size, 'literal history search', 1, 750, () async {
        final result = await ledger.getHistory(
          search: 'COMMUTE %',
          includeTransfers: true,
        );
        expect(result.entries, isNotEmpty);
        expect(
          result.entries.map((entry) => entry.note),
          everyElement('Commute % pass'),
        );
      });
      await _sample(database, size, 'two exact balances', 4, 3000, () async {
        expect(await ledger.getAccountBalancePaise('bank'), expected.bank);
        expect(await ledger.getAccountBalancePaise('wallet'), expected.wallet);
      });
      await _sample(database, size, 'budget', 2, 2000, () async {
        expect(
          (await budgets.getProgress(_today)).single.spentPaise,
          BigInt.from(expected.monthExpense),
        );
      });
      await _sample(database, size, 'report', 2, 5000, () async {
        final report = await reports.getReport(request);
        expect(
          report.closingBalancePaise,
          BigInt.from(expected.bank + expected.wallet),
        );
        expect(report.expensePaise, BigInt.from(expected.monthExpense));
      });
      await _sample(database, size, 'analytics', 3, 6000, () async {
        final result = await analytics.getAnalytics(request);
        expect(result.expensePaise, BigInt.from(expected.monthExpense));
        expect(result.budgets!.single.spentPaise, result.expensePaise);
        expect(result.trend.length, lessThanOrEqualTo(12));
      });
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}

Future<void> _sample(
  _MeasuredService database,
  int size,
  String name,
  int reads,
  int ceilingMs,
  Future<void> Function() action,
) async {
  await action();
  final samples = <int>[];
  for (var repetition = 0; repetition < 5; repetition++) {
    database.selects = 0;
    final watch = Stopwatch()..start();
    await action();
    samples.add(watch.elapsedMicroseconds);
    expect(database.selects, reads, reason: '$name SELECT count');
  }
  samples.sort();
  stdout.writeln(
    '$size $name median_ms=${samples[2] / 1000} max_ms=${samples.last / 1000} selects=$reads',
  );
  expect(
    samples.last,
    lessThan(ceilingMs * 1000),
    reason: '$name at $size rows',
  );
}

Future<({int bank, int wallet, int monthExpense})> _seed(
  Database db,
  int size,
) async {
  final timestamp = _today.millisecondsSinceEpoch;
  final initial = db.batch();
  for (final (id, type, amount) in [
    ('bank', 'savings', 1000000),
    ('wallet', 'wallet', 100000),
  ]) {
    initial.insert(FinanceSchema.accountsTable, {
      'id': id,
      'name': id,
      'account_type': type,
      'opening_balance_paise': amount,
      'opening_balance_date': '2025-12-01',
      'created_at_ms': timestamp,
      'updated_at_ms': timestamp,
    });
  }
  for (final (id, type) in [
    ('food', 'expense'),
    ('transport', 'expense'),
    ('pay', 'income'),
  ]) {
    initial.insert(FinanceSchema.categoriesTable, {
      'id': id,
      'name': id,
      'category_type': type,
      'created_at_ms': timestamp,
      'updated_at_ms': timestamp,
    });
  }
  await initial.commit(noResult: true);
  final totals = {'bank': 1000000, 'wallet': 100000};
  var monthExpense = 0;
  for (var first = 0; first < size; first += 500) {
    final batch = db.batch();
    for (var i = first; i < size && i < first + 500; i++) {
      final date = DateTime(2026, 1, 1 + i % 345, 12);
      final source = i % 10 == 0 ? 'wallet' : 'bank';
      final destination = source == 'bank' ? 'wallet' : 'bank';
      final amount = i % 950 + 101;
      final transfer = i % 7 == 0;
      final income = !transfer && i % 4 == 0;
      final deleted = i % 17 == 0;
      batch.insert(_ledgerTable, {
        'id': 'tx-$i',
        'account_id': source,
        'destination_account_id': transfer ? destination : null,
        'category_id': transfer
            ? null
            : income
            ? 'pay'
            : i.isEven
            ? 'food'
            : 'transport',
        'transaction_type': transfer
            ? 'transfer'
            : income
            ? 'income'
            : 'expense',
        'amount_paise': amount,
        'transaction_date_ms': date.millisecondsSinceEpoch,
        'note': i % 11 == 0 ? 'Commute % pass' : null,
        'created_at_ms': timestamp,
        'updated_at_ms': timestamp,
        'deleted_at_ms': deleted ? timestamp : null,
      });
      if (deleted) continue;
      totals[source] = totals[source]! + (income ? amount : -amount);
      if (transfer) {
        totals[destination] = totals[destination]! + amount;
      } else if (!income && date.month == 12) {
        monthExpense += amount;
      }
    }
    await batch.commit(noResult: true);
  }
  return (
    bank: totals['bank']!,
    wallet: totals['wallet']!,
    monthExpense: monthExpense,
  );
}

Future<void> _plans(Database db, int size, FinanceReportPeriod period) async {
  final live = FinanceSchema.liveTransactions;
  final start = period.fromInclusive.millisecondsSinceEpoch;
  final end = period.beforeExclusive.millisecondsSinceEpoch;
  final queries = [
    (
      'history',
      'SELECT * FROM $_ledgerTable WHERE $live AND transaction_type IN (?, ?, ?) '
          'ORDER BY transaction_date_ms DESC, id DESC LIMIT 51',
      <Object>['income', 'expense', 'transfer'],
    ),
    (
      'balance',
      'SELECT transaction_type, amount_paise, 1 AS incoming FROM $_ledgerTable '
          'WHERE destination_account_id = ? AND $live UNION ALL '
          'SELECT transaction_type, amount_paise, 0 AS incoming FROM $_ledgerTable '
          'WHERE account_id = ? AND $live',
      <Object>['bank', 'bank'],
    ),
    (
      'budget',
      'SELECT category_id, amount_paise FROM $_ledgerTable WHERE transaction_type = ? '
          'AND $live AND transaction_date_ms >= ? AND transaction_date_ms < ?',
      <Object>['expense', start, end],
    ),
    (
      'report',
      'SELECT transaction_type, account_id, destination_account_id, category_id, '
          'amount_paise, transaction_date_ms FROM $_ledgerTable WHERE $live AND transaction_date_ms < ? '
          'ORDER BY transaction_date_ms ASC',
      <Object>[end],
    ),
  ];
  for (final (name, sql, arguments) in queries) {
    final rows = await db.rawQuery('EXPLAIN QUERY PLAN $sql', arguments);
    final details = rows.map((row) => row['detail']).join(' | ');
    stdout.writeln('$size plan $name: $details');
    if (name == 'balance') {
      expect(details, contains('idx_finance_tx_account_date'));
      expect(details, contains('idx_finance_tx_destination_date'));
    } else {
      expect(details, contains('idx_finance_tx_date'));
    }
  }
}

class _MeasuredService extends DatabaseService {
  _MeasuredService() : super.forUser('finance_benchmark');

  int selects = 0;

  void count() => selects++;

  @override
  Future<T> runOperation<T>(Future<T> Function(sqflite.Database) operation) =>
      super.runOperation((db) => operation(_CountedDatabase(db, count)));
}

abstract class _ReadExecutor implements sqflite.DatabaseExecutor {
  _ReadExecutor(this.delegate, this.count);

  final sqflite.DatabaseExecutor delegate;
  final void Function() count;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    count();
    return delegate.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<sqflite.QueryCursor> queryCursor(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
    int? bufferSize,
  }) {
    count();
    return delegate.queryCursor(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
      bufferSize: bufferSize,
    );
  }

  @override
  Future<sqflite.QueryCursor> rawQueryCursor(
    String sql,
    List<Object?>? arguments, {
    int? bufferSize,
  }) {
    count();
    return delegate.rawQueryCursor(sql, arguments, bufferSize: bufferSize);
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    sqflite.ConflictAlgorithm? conflictAlgorithm,
  }) => delegate.insert(
    table,
    values,
    nullColumnHack: nullColumnHack,
    conflictAlgorithm: conflictAlgorithm,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountedDatabase extends _ReadExecutor implements sqflite.Database {
  _CountedDatabase(this._connection, void Function() count)
    : super(_connection, count);

  final sqflite.Database _connection;

  @override
  Future<T> transaction<T>(
    Future<T> Function(sqflite.Transaction) action, {
    bool? exclusive,
  }) => _connection.transaction(
    (transaction) => action(_CountedTransaction(transaction, count)),
    exclusive: exclusive,
  );
}

class _CountedTransaction extends _ReadExecutor implements sqflite.Transaction {
  _CountedTransaction(super.delegate, super.count);
}
