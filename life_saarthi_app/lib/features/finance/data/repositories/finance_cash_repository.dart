import 'package:sqflite/sqflite.dart';
import '../../utils/finance_date_utils.dart';
import 'finance_transaction_repository.dart';
import '../../../../core/services/database_service.dart';
import '../../utils/money_utils.dart';
import '../models/finance_cash.dart';

class FinanceCashRepository {
  FinanceCashRepository(this._db, this._closing, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final DatabaseService _db;
  final bool Function() _closing;
  static const _catalog = 'finance_denominations';
  Future<T> _run<T>(Future<T> Function(Database) work) {
    if (_closing()) return Future.error(StateError('Session closing'));
    return _db.runOperation(work);
  }

  Future<List<CashDenomination>> denominations() => _run(
    (db) async => (await db.query(
      _catalog,
      orderBy: 'kind DESC, value_paise DESC',
    )).map(CashDenomination.fromRow).toList(growable: false),
  );

  static const _match = 'id = ? AND kind = ? AND value_paise = ?';
  List<Object> _args(CashDenomination item) => [
    item.id,
    item.kind.name,
    item.valuePaise,
  ];

  Future<void> save(
    CashKind kind,
    int valuePaise, {
    CashDenomination? original,
  }) async {
    MoneyUtils.validatePaise(valuePaise);
    if (valuePaise <= 0) throw const FormatException('Enter a positive value.');
    await _run(
      (db) => db.transaction((txn) async {
        final values = {'kind': kind.name, 'value_paise': valuePaise};
        if (original == null) {
          await txn.insert(_catalog, values);
        } else if (await txn.update(
              _catalog,
              values,
              where: _match,
              whereArgs: _args(original),
            ) !=
            1) {
          throw StateError('Denomination changed');
        }
      }),
    );
  }

  Future<void> remove(CashDenomination item) => _run((db) async {
    if (await db.delete(_catalog, where: _match, whereArgs: _args(item)) != 1) {
      throw StateError('Denomination changed');
    }
  });

  Future<CashCount> recordCount(
    String accountId,
    DateTime date,
    Map<CashDenomination, int> quantities,
  ) async {
    final day = FinanceDateUtils.dateOnly(date);
    final entries = Map<CashDenomination, int>.of(quantities);
    if (entries.isEmpty) {
      throw const FormatException(
        'Enter at least one quantity, including zero.',
      );
    }
    final counted = cashTotal(entries);
    return _run(
      (db) => db.transaction((txn) async {
        final now = _clock().toUtc();
        if (day.isAfter(FinanceDateUtils.localDate(now))) {
          throw const FormatException('Choose today or earlier.');
        }
        final accounts = await txn.query(
          'finance_accounts',
          where: "id=? AND account_type='cash' AND is_archived=0",
          whereArgs: [accountId],
        );
        if (accounts.isEmpty) throw StateError('Active cash account required');
        final account = accounts.single;
        if (day.isBefore(
          FinanceDateUtils.decodeDate(
            account['opening_balance_date'] as String,
          ),
        )) {
          throw const FormatException(
            'Choose a date on or after account opening.',
          );
        }
        final catalog = await txn.query(_catalog);
        final byId = {for (final row in catalog) row['id']: row};
        for (final item in entries.keys) {
          final current = byId[item.id];
          if (current == null ||
              current['kind'] != item.kind.name ||
              current['value_paise'] != item.valuePaise) {
            throw StateError('Stale denomination');
          }
        }
        final ledger = await FinanceTransactionRepository.readLedgerBalance(
          txn,
          accountId,
          account,
          beforeExclusiveMs: DateTime(
            day.year,
            day.month,
            day.day + 1,
          ).millisecondsSinceEpoch,
        );
        final id = await txn.insert('finance_cash_counts', {
          'account_id': accountId,
          'count_date': FinanceDateUtils.encodeDate(day),
          'recorded_at_ms': now.millisecondsSinceEpoch,
          'counted_paise': counted,
          'ledger_paise': ledger,
        });
        final batch = txn.batch();
        for (final entry in entries.entries) {
          if (entry.value == 0) continue;
          batch.insert('finance_cash_lines', {
            'count_id': id,
            'kind': entry.key.kind.name,
            'value_paise': entry.key.valuePaise,
            'quantity': entry.value,
          });
        }
        await batch.commit(noResult: true);
        return CashCount(id, day, now, counted, ledger);
      }),
    );
  }

  Future<List<CashCount>> history(String accountId, {int page = 0}) =>
      _run((db) async {
        final rows = await db.query(
          'finance_cash_counts',
          where: 'account_id=?',
          whereArgs: [accountId],
          orderBy: 'count_date DESC, id DESC',
          limit: 21,
          offset: page * 20,
        );
        return [
          for (final row in rows)
            CashCount(
              row['id'] as int,
              FinanceDateUtils.decodeDate(row['count_date'] as String),
              DateTime.fromMillisecondsSinceEpoch(
                row['recorded_at_ms'] as int,
                isUtc: true,
              ),
              row['counted_paise'] as int,
              row['ledger_paise'] as int,
            ),
        ];
      });

  Future<List<({CashKind kind, int value, int quantity})>> lines(int id) =>
      _run((db) async {
        final rows = await db.query(
          'finance_cash_lines',
          where: 'count_id=?',
          whereArgs: [id],
          orderBy: 'value_paise DESC',
        );
        return [
          for (final row in rows)
            (
              kind: CashKind.values.byName(row['kind'] as String),
              value: row['value_paise'] as int,
              quantity: row['quantity'] as int,
            ),
        ];
      });
}
