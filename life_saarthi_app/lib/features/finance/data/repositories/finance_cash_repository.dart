import 'package:sqflite/sqflite.dart';
import '../../../../core/services/database_service.dart';
import '../../utils/money_utils.dart';
import '../models/finance_cash.dart';

class FinanceCashRepository {
  FinanceCashRepository(this._db, this._closing);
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
}
