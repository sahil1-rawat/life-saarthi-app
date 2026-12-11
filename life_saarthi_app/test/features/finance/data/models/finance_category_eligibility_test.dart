import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_eligibility.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';

final _timestamp = DateTime.utc(2026, 12, 11);
const _ordinaryTypes = {
  FinanceTransactionType.income: FinanceCategoryType.income,
  FinanceTransactionType.expense: FinanceCategoryType.expense,
};

FinanceCategory _category(
  FinanceCategoryType type, {
  bool isSystem = false,
  bool isArchived = false,
}) => FinanceCategory(
  id: 'category',
  name: 'Category',
  type: type,
  isSystem: isSystem,
  isArchived: isArchived,
  createdAt: _timestamp,
  updatedAt: _timestamp,
);

void main() {
  test(
    'accepts matching active income and expense categories of either origin',
    () {
      for (final entry in _ordinaryTypes.entries) {
        for (final isSystem in [false, true]) {
          expect(
            evaluateOrdinaryTransactionCategory(
              transactionType: entry.key,
              category: _category(entry.value, isSystem: isSystem),
            ),
            FinanceCategoryEligibility.eligible,
          );
        }
      }
    },
  );

  test('distinguishes missing categories for ordinary transactions', () {
    for (final type in _ordinaryTypes.keys) {
      expect(
        evaluateOrdinaryTransactionCategory(
          transactionType: type,
          category: null,
        ),
        FinanceCategoryEligibility.missing,
      );
    }
  });

  test('rejects archived categories of both types and origins', () {
    for (final entry in _ordinaryTypes.entries) {
      for (final isSystem in [false, true]) {
        expect(
          evaluateOrdinaryTransactionCategory(
            transactionType: entry.key,
            category: _category(
              entry.value,
              isSystem: isSystem,
              isArchived: true,
            ),
          ),
          FinanceCategoryEligibility.archived,
        );
      }
    }
  });

  test('distinguishes active category type mismatches in both directions', () {
    for (final entry in _ordinaryTypes.entries) {
      final wrongType = FinanceCategoryType.values.singleWhere(
        (type) => type != entry.value,
      );
      expect(
        evaluateOrdinaryTransactionCategory(
          transactionType: entry.key,
          category: _category(wrongType),
        ),
        FinanceCategoryEligibility.typeMismatch,
      );
    }
  });

  test(
    'leaves transfers, adjustments, refunds and reversals to their own rules',
    () {
      final cases = {
        FinanceTransactionType.transfer: null,
        FinanceTransactionType.balanceAdjustment: null,
        FinanceTransactionType.expenseRefund: _category(
          FinanceCategoryType.expense,
          isArchived: true,
        ),
        FinanceTransactionType.incomeReversal: _category(
          FinanceCategoryType.income,
          isArchived: true,
        ),
      };
      for (final entry in cases.entries) {
        expect(
          evaluateOrdinaryTransactionCategory(
            transactionType: entry.key,
            category: entry.value,
          ),
          FinanceCategoryEligibility.notApplicable,
        );
      }
    },
  );
}
