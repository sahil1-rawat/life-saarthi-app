import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

import 'finance_enums.dart';

class FinanceAccount {
  FinanceAccount({
    required this.id,
    required String name,
    required this.type,
    required this.openingBalancePaise,
    required this.openingBalanceDate,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.currency = FinanceCurrency.inr,
    this.bankName,
    this.lastFourDigits,
    this.isArchived = false,
  }) : name = name.trim(),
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
}
