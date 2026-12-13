import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

import '../../utils/finance_date_utils.dart';
import 'finance_enums.dart';

class FinanceTransaction {
  FinanceTransaction({
    required this.id,
    required this.accountId,
    required this.type,
    required this.amountPaise,
    required DateTime transactionDate,
    required DateTime createdAt,
    required DateTime updatedAt,
    DateTime? deletedAt,
    this.destinationAccountId,
    this.categoryId,
    this.referenceTransactionId,
    this.adjustmentDirection,
    this.note,
  }) : transactionDate = transactionDate.toUtc(),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc(),
       deletedAt = deletedAt?.toUtc() {
    _validate();
  }

  final String id;
  final String accountId;

  final FinanceTransactionType type;
  final int amountPaise;

  final String? destinationAccountId;
  final String? categoryId;
  final String? referenceTransactionId;

  final BalanceAdjustmentDirection? adjustmentDirection;

  final String? note;

  final DateTime transactionDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get isTransfer => type == FinanceTransactionType.transfer;

  bool get isAdjustment => type == FinanceTransactionType.balanceAdjustment;

  bool get isReversal =>
      type == FinanceTransactionType.expenseRefund ||
      type == FinanceTransactionType.incomeReversal;

  Map<String, Object?> toMap() => {
    'id': id,
    'account_id': accountId,
    'destination_account_id': destinationAccountId,
    'category_id': categoryId,
    'reference_transaction_id': referenceTransactionId,
    'transaction_type': type.name,
    'amount_paise': amountPaise,
    'adjustment_direction': adjustmentDirection?.name,
    'note': note,
    'transaction_date_ms': FinanceDateUtils.encodeTimestamp(transactionDate),
    'created_at_ms': FinanceDateUtils.encodeTimestamp(createdAt),
    'updated_at_ms': FinanceDateUtils.encodeTimestamp(updatedAt),
    'deleted_at_ms': deletedAt?.millisecondsSinceEpoch,
  };

  factory FinanceTransaction.fromMap(Map<String, Object?> map) {
    final direction = map['adjustment_direction'] as String?;
    final deletion = map['deleted_at_ms'] as int?;
    return FinanceTransaction(
      id: map['id'] as String,
      accountId: map['account_id'] as String,
      destinationAccountId: map['destination_account_id'] as String?,
      categoryId: map['category_id'] as String?,
      referenceTransactionId: map['reference_transaction_id'] as String?,
      type: FinanceTransactionType.values.byName(
        map['transaction_type'] as String,
      ),
      amountPaise: map['amount_paise'] as int,
      adjustmentDirection: direction == null
          ? null
          : BalanceAdjustmentDirection.values.byName(direction),
      note: map['note'] as String?,
      transactionDate: FinanceDateUtils.decodeTimestamp(
        map['transaction_date_ms'] as int,
      ),
      createdAt: FinanceDateUtils.decodeTimestamp(map['created_at_ms'] as int),
      updatedAt: FinanceDateUtils.decodeTimestamp(map['updated_at_ms'] as int),
      deletedAt: deletion == null
          ? null
          : FinanceDateUtils.decodeTimestamp(deletion),
    );
  }

  void _validate() {
    if (id.trim().isEmpty || accountId.trim().isEmpty) {
      throw ArgumentError('Transaction ID and account ID are required.');
    }

    if (amountPaise <= 0) {
      throw ArgumentError('Transaction amount must be greater than zero.');
    }
    MoneyUtils.validatePaise(amountPaise);
    if (isTransfer) {
      if (destinationAccountId == null ||
          destinationAccountId!.trim().isEmpty) {
        throw ArgumentError('Transfer requires a destination account.');
      }

      if (accountId == destinationAccountId) {
        throw ArgumentError('Cannot transfer money to the same account.');
      }
    } else if (destinationAccountId != null) {
      throw ArgumentError('Only transfers can have a destination account.');
    }

    if (isTransfer || isAdjustment) {
      if (categoryId != null) {
        throw ArgumentError(
          'Transfers and adjustments cannot have '
          'an income or expense category.',
        );
      }
    } else {
      if (categoryId == null || categoryId!.trim().isEmpty) {
        throw ArgumentError('Transaction category is required.');
      }
    }

    if (isReversal) {
      if (referenceTransactionId == null ||
          referenceTransactionId!.trim().isEmpty ||
          referenceTransactionId == id) {
        throw ArgumentError('A valid original transaction is required.');
      }
    } else if (referenceTransactionId != null) {
      throw ArgumentError(
        'Only refunds and reversals can reference '
        'an original transaction.',
      );
    }

    if (isAdjustment && adjustmentDirection == null) {
      throw ArgumentError('Balance adjustment direction is required.');
    }

    if (!isAdjustment && adjustmentDirection != null) {
      throw ArgumentError(
        'Adjustment direction is only valid for '
        'balance adjustments.',
      );
    }
  }
}
