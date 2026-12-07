import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import 'finance_enums.dart';

class FinanceAccount {
  FinanceAccount({
    required this.id,
    required String name,
    required this.type,
    required this.openingBalancePaise,
    required DateTime openingBalanceDate,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.currency = FinanceCurrency.inr,
    this.bankName,
    this.lastFourDigits,
    this.isArchived = false,
  }) : name = name.trim(),
       openingBalanceDate = FinanceDateUtils.dateOnly(openingBalanceDate),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    if (id.trim().isEmpty) {
      throw ArgumentError('Account ID cannot be empty.');
    }

    if (this.name.isEmpty) {
      throw ArgumentError('Account name cannot be empty.');
    }

    if (lastFourDigits != null &&
        !RegExp(r'^[0-9]{4}$').hasMatch(lastFourDigits!)) {
      throw ArgumentError(
        'Account identifier must contain exactly four digits.',
      );
    }

    MoneyUtils.validatePaise(openingBalancePaise);
  }

  final String id;
  final String name;

  final FinanceAccountType type;
  final FinanceCurrency currency;

  final int openingBalancePaise;
  final DateTime openingBalanceDate;

  final String? bankName;
  final String? lastFourDigits;

  final bool isArchived;

  final DateTime createdAt;
  final DateTime updatedAt;

  // Sentinel used to distinguish an omitted nullable field
  // from a field explicitly set to null.
  static const Object _unchanged = Object();

  // ==========================================
  // MODEL TO DATABASE MAP
  // ==========================================

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'account_type': type.name,
      'currency': currency.name,
      'opening_balance_paise': openingBalancePaise,
      'opening_balance_date': FinanceDateUtils.encodeDate(openingBalanceDate),
      'bank_name': bankName,
      'last_four_digits': lastFourDigits,
      'is_archived': isArchived ? 1 : 0,
      'created_at_ms': FinanceDateUtils.encodeTimestamp(createdAt),
      'updated_at_ms': FinanceDateUtils.encodeTimestamp(updatedAt),
    };
  }

  // ==========================================
  // DATABASE MAP TO MODEL
  // ==========================================

  factory FinanceAccount.fromMap(Map<String, Object?> map) {
    final archived = map['is_archived'];

    if (archived is! int || (archived != 0 && archived != 1)) {
      throw const FormatException('Invalid account archive flag.');
    }

    return FinanceAccount(
      id: map['id'] as String,
      name: map['name'] as String,
      type: FinanceAccountType.values.byName(map['account_type'] as String),
      currency: FinanceCurrency.values.byName(map['currency'] as String),
      openingBalancePaise: map['opening_balance_paise'] as int,
      openingBalanceDate: FinanceDateUtils.decodeDate(
        map['opening_balance_date'] as String,
      ),
      bankName: map['bank_name'] as String?,
      lastFourDigits: map['last_four_digits'] as String?,
      isArchived: archived == 1,
      createdAt: FinanceDateUtils.decodeTimestamp(map['created_at_ms'] as int),
      updatedAt: FinanceDateUtils.decodeTimestamp(map['updated_at_ms'] as int),
    );
  }

  // ==========================================
  // IMMUTABLE MODEL UPDATES
  // ==========================================

  FinanceAccount copyWith({
    String? name,
    FinanceAccountType? type,
    int? openingBalancePaise,
    DateTime? openingBalanceDate,
    Object? bankName = _unchanged,
    Object? lastFourDigits = _unchanged,
    bool? isArchived,
    DateTime? updatedAt,
  }) {
    return FinanceAccount(
      id: id,
      name: name ?? this.name,
      type: type ?? this.type,
      currency: currency,
      openingBalancePaise: openingBalancePaise ?? this.openingBalancePaise,
      openingBalanceDate: openingBalanceDate ?? this.openingBalanceDate,
      bankName: identical(bankName, _unchanged)
          ? this.bankName
          : bankName as String?,
      lastFourDigits: identical(lastFourDigits, _unchanged)
          ? this.lastFourDigits
          : lastFourDigits as String?,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
