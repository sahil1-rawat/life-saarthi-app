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

class CashCount {
  const CashCount(
    this.id,
    this.day,
    this.recordedAt,
    this.counted,
    this.ledger,
  );
  final int id;
  final DateTime day;
  final DateTime recordedAt;
  final int counted;
  final int ledger;
  BigInt get variance => BigInt.from(counted) - BigInt.from(ledger);
}

int cashTotal(Map<CashDenomination, int> quantities) {
  var total = BigInt.zero;
  final seen = <int>{};
  for (final entry in quantities.entries) {
    final amount = entry.key.valuePaise;
    if (!seen.add(entry.key.id) || entry.value < 0 || amount <= 0) {
      throw const FormatException('Check each denomination and quantity.');
    }
    total += BigInt.from(amount) * BigInt.from(entry.value);
    if (total > BigInt.from(MoneyUtils.maxAbsPaise)) {
      throw const FormatException('Count exceeds the supported amount.');
    }
  }
  return total.toInt();
}
