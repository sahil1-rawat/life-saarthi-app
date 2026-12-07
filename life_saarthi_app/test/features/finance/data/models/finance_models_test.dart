import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

final testDate = DateTime.utc(2026, 12, 7);

FinanceAccount createAccount({
  String name = 'SBI Bank',
  int openingBalancePaise = 1000000,
  String? lastFourDigits,
}) {
  return FinanceAccount(
    id: 'account-001',
    name: name,
    type: FinanceAccountType.savings,
    openingBalancePaise: openingBalancePaise,
    openingBalanceDate: testDate,
    createdAt: testDate,
    updatedAt: testDate,
    lastFourDigits: lastFourDigits,
  );
}

FinanceTransaction createTransaction({
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amountPaise = 50000,
  String? categoryId,
  String? destinationAccountId,
  String? referenceTransactionId,
  BalanceAdjustmentDirection? adjustmentDirection,
}) {
  return FinanceTransaction(
    id: 'transaction-001',
    accountId: 'account-001',
    type: type,
    amountPaise: amountPaise,
    categoryId: categoryId,
    destinationAccountId: destinationAccountId,
    referenceTransactionId: referenceTransactionId,
    adjustmentDirection: adjustmentDirection,
    transactionDate: testDate,
    createdAt: testDate,
    updatedAt: testDate,
  );
}

void main() {
  group('FinanceAccount', () {
    test('creates account with correct defaults', () {
      final account = createAccount();

      expect(account.name, 'SBI Bank');
      expect(account.currency, FinanceCurrency.inr);
      expect(account.openingBalancePaise, 1000000);
      expect(account.isArchived, isFalse);
      expect(account.createdAt.isUtc, isTrue);
    });

    test('trims account name and rejects blank name', () {
      expect(createAccount(name: '  SBI  ').name, 'SBI');

      expect(() => createAccount(name: '   '), throwsArgumentError);
    });

    test('allows negative opening balance', () {
      final account = createAccount(openingBalancePaise: -50000);

      expect(account.openingBalancePaise, -50000);
    });

    test('validates last four account digits', () {
      expect(createAccount(lastFourDigits: '0123').lastFourDigits, '0123');

      for (final invalid in ['123', '12345', 'ABCD']) {
        expect(
          () => createAccount(lastFourDigits: invalid),
          throwsArgumentError,
        );
      }
    });
    test('rejects opening balance outside supported range', () {
      expect(
        () => createAccount(openingBalancePaise: MoneyUtils.maxAbsPaise + 1),
        throwsRangeError,
      );

      expect(
        () => createAccount(openingBalancePaise: -MoneyUtils.maxAbsPaise - 1),
        throwsRangeError,
      );
    });
  });

  group('FinanceCategory', () {
    test('creates category with correct defaults', () {
      final category = FinanceCategory(
        id: 'category-001',
        name: '  Groceries  ',
        type: FinanceCategoryType.expense,
        createdAt: testDate,
        updatedAt: testDate,
      );

      expect(category.name, 'Groceries');
      expect(category.isSystem, isFalse);
      expect(category.isArchived, isFalse);
      expect(category.iconKey, 'category');
    });

    test('rejects blank category name', () {
      expect(
        () => FinanceCategory(
          id: 'category-001',
          name: ' ',
          type: FinanceCategoryType.expense,
          createdAt: testDate,
          updatedAt: testDate,
        ),
        throwsArgumentError,
      );
    });
  });

  group('FinanceTransaction', () {
    test('creates income and expense transactions', () {
      for (final type in [
        FinanceTransactionType.income,
        FinanceTransactionType.expense,
      ]) {
        final transaction = createTransaction(
          type: type,
          categoryId: 'category-001',
        );

        expect(transaction.amountPaise, 50000);
        expect(transaction.type, type);
        expect(transaction.transactionDate.isUtc, isTrue);
      }
    });

    test('rejects zero and negative amounts', () {
      for (final amount in [0, -100]) {
        expect(
          () => createTransaction(
            amountPaise: amount,
            categoryId: 'category-001',
          ),
          throwsArgumentError,
        );
      }
    });

    test('requires category for income and expense', () {
      for (final type in [
        FinanceTransactionType.income,
        FinanceTransactionType.expense,
      ]) {
        expect(() => createTransaction(type: type), throwsArgumentError);
      }
    });

    test('creates valid internal transfer', () {
      final transaction = createTransaction(
        type: FinanceTransactionType.transfer,
        destinationAccountId: 'account-002',
      );

      expect(transaction.isTransfer, isTrue);
      expect(transaction.categoryId, isNull);
      expect(transaction.destinationAccountId, 'account-002');
    });

    test('rejects invalid transfers', () {
      expect(
        () => createTransaction(type: FinanceTransactionType.transfer),
        throwsArgumentError,
      );

      expect(
        () => createTransaction(
          type: FinanceTransactionType.transfer,
          destinationAccountId: 'account-001',
        ),
        throwsArgumentError,
      );

      expect(
        () => createTransaction(
          type: FinanceTransactionType.transfer,
          destinationAccountId: 'account-002',
          categoryId: 'category-001',
        ),
        throwsArgumentError,
      );
    });

    test('rejects destination account on expense', () {
      expect(
        () => createTransaction(
          categoryId: 'category-001',
          destinationAccountId: 'account-002',
        ),
        throwsArgumentError,
      );
    });

    test('refunds and reversals require original transaction', () {
      for (final type in [
        FinanceTransactionType.expenseRefund,
        FinanceTransactionType.incomeReversal,
      ]) {
        expect(
          () => createTransaction(type: type, categoryId: 'category-001'),
          throwsArgumentError,
        );

        expect(
          () => createTransaction(
            type: type,
            categoryId: 'category-001',
            referenceTransactionId: 'transaction-001',
          ),
          throwsArgumentError,
        );

        final transaction = createTransaction(
          type: type,
          categoryId: 'category-001',
          referenceTransactionId: 'original-001',
        );

        expect(transaction.isReversal, isTrue);
      }
    });

    test('balance adjustment requires valid direction', () {
      expect(
        () => createTransaction(type: FinanceTransactionType.balanceAdjustment),
        throwsArgumentError,
      );

      final transaction = createTransaction(
        type: FinanceTransactionType.balanceAdjustment,
        adjustmentDirection: BalanceAdjustmentDirection.increase,
      );

      expect(transaction.isAdjustment, isTrue);
      expect(transaction.categoryId, isNull);
    });

    test('rejects unrelated adjustment and reference fields', () {
      expect(
        () => createTransaction(
          categoryId: 'category-001',
          adjustmentDirection: BalanceAdjustmentDirection.decrease,
        ),
        throwsArgumentError,
      );

      expect(
        () => createTransaction(
          categoryId: 'category-001',
          referenceTransactionId: 'original-001',
        ),
        throwsArgumentError,
      );
    });
    test('rejects transaction amount outside supported range', () {
      expect(
        () => createTransaction(
          amountPaise: MoneyUtils.maxAbsPaise + 1,
          categoryId: 'category-001',
        ),
        throwsRangeError,
      );
    });
  });
}
