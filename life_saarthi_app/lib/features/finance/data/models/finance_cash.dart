import '../../utils/money_utils.dart';

enum CashKind { note, coin }

class CashDenomination {
  const CashDenomination(this.id, this.kind, this.valuePaise);
  final int id;
  final CashKind kind;
  final int valuePaise;
  String get label =>
      '${kind == CashKind.note ? 'Note' : 'Coin'} · ${MoneyUtils.formatPaise(valuePaise)}';

  factory CashDenomination.fromRow(Map<String, Object?> row) =>
      CashDenomination(
        row['id'] as int,
        CashKind.values.byName(row['kind'] as String),
        row['value_paise'] as int,
      );
}
