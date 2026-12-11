import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';

void main() {
  const all = DefaultFinanceCategories.all;
  const income = DefaultFinanceCategories.income;
  const expense = DefaultFinanceCategories.expense;
  final timestamp = DateTime.utc(2026, 12, 11, 9, 30, 15, 123);

  test('exposes the exact income and expense catalogs in order', () {
    expect(all, hasLength(22));
    expect(income, hasLength(8));
    expect(expense, hasLength(14));
    expect(all, orderedEquals([...income, ...expense]));
    expect(
      income.map((entry) => entry.type),
      everyElement(FinanceCategoryType.income),
    );
    expect(
      expense.map((entry) => entry.type),
      everyElement(FinanceCategoryType.expense),
    );

    expect(income.map((entry) => (entry.id, entry.name, entry.iconKey)), const [
      ('system_income_salary', 'Salary', 'salary'),
      ('system_income_freelancing', 'Freelancing', 'freelancing'),
      ('system_income_business', 'Business', 'business'),
      ('system_income_interest', 'Interest', 'interest'),
      ('system_income_dividends', 'Dividends', 'dividends'),
      ('system_income_gifts', 'Gifts', 'gifts'),
      ('system_income_rental', 'Rental Income', 'rental'),
      ('system_income_other', 'Other Income', 'other_income'),
    ]);
    expect(
      expense.map((entry) => (entry.id, entry.name, entry.iconKey)),
      const [
        ('system_expense_food_dining', 'Food & Dining', 'food_dining'),
        ('system_expense_groceries', 'Groceries', 'groceries'),
        ('system_expense_transport', 'Transport', 'transport'),
        ('system_expense_shopping', 'Shopping', 'shopping'),
        ('system_expense_housing', 'Housing', 'housing'),
        ('system_expense_utilities', 'Bills & Utilities', 'utilities'),
        ('system_expense_healthcare', 'Healthcare', 'healthcare'),
        ('system_expense_education', 'Education', 'education'),
        ('system_expense_entertainment', 'Entertainment', 'entertainment'),
        ('system_expense_travel', 'Travel', 'travel'),
        ('system_expense_insurance', 'Insurance', 'insurance'),
        ('system_expense_subscriptions', 'Subscriptions', 'subscriptions'),
        ('system_expense_fitness', 'Fitness', 'fitness'),
        ('system_expense_other', 'Other Expenses', 'other_expenses'),
      ],
    );
  });

  test('uses nonblank reserved IDs and unique normalized identities', () {
    final ids = <String>{};
    final namesByType = <(FinanceCategoryType, String)>{};
    final whitespace = RegExp(r'\s+');
    final iconKeyPattern = RegExp(r'^[a-z]+(?:_[a-z]+)*$');

    for (final entry in all) {
      final normalizedName = entry.name
          .trim()
          .replaceAll(whitespace, ' ')
          .toLowerCase();
      expect(normalizedName, isNotEmpty, reason: entry.id);
      expect(
        entry.id,
        matches('^system_${entry.type.name}_[a-z]+(?:_[a-z]+)*\$'),
      );
      expect(entry.iconKey, matches(iconKeyPattern), reason: entry.id);
      expect(ids.add(entry.id), isTrue, reason: entry.id);
      expect(
        namesByType.add((entry.type, normalizedName)),
        isTrue,
        reason: entry.id,
      );
    }
  });

  test('reuses the immutable definition collections across accesses', () {
    expect(DefaultFinanceCategories.all, same(all));
    expect(DefaultFinanceCategories.income, same(income));
    expect(DefaultFinanceCategories.expense, same(expense));

    for (final entries in [all, income, expense]) {
      expect(() => entries.add(entries.first), throwsUnsupportedError);
      expect(() => entries[0] = entries.last, throwsUnsupportedError);
      expect(() => entries.removeAt(0), throwsUnsupportedError);
    }
  });

  test('converts every definition to an active system category in UTC', () {
    final localTimestamp = timestamp.toLocal();
    final laterTimestamp = DateTime.utc(2026, 12, 12, 9, 30, 15, 123);
    expect(localTimestamp.isUtc, isFalse);

    for (final entry in all) {
      final category = entry.toCategory(timestamp: localTimestamp);
      expect(category.id, entry.id);
      expect(category.name, entry.name);
      expect(category.type, entry.type);
      expect(category.iconKey, entry.iconKey);
      expect(category.isSystem, isTrue);
      expect(category.isArchived, isFalse);
      expect(category.createdAt, timestamp);
      expect(category.updatedAt, timestamp);
      expect(category.createdAt.isUtc, isTrue);
      expect(category.updatedAt.isUtc, isTrue);

      final laterCategory = entry.toCategory(timestamp: laterTimestamp);
      expect(laterCategory.id, category.id);
      expect(laterCategory.createdAt, laterTimestamp);
      expect(laterCategory.updatedAt, laterTimestamp);
    }
  });

  test('serializes every default to SQLite v6 fields and round-trips', () {
    for (final entry in all) {
      final row = entry.toCategory(timestamp: timestamp).toMap();
      expect(row, {
        'id': entry.id,
        'name': entry.name,
        'category_type': entry.type.name,
        'icon_key': entry.iconKey,
        'is_system': 1,
        'is_archived': 0,
        'created_at_ms': timestamp.millisecondsSinceEpoch,
        'updated_at_ms': timestamp.millisecondsSinceEpoch,
      });

      final restored = FinanceCategory.fromMap(row);
      expect(restored.toMap(), row);
      expect(restored.createdAt, timestamp);
      expect(restored.updatedAt, timestamp);
    }
  });
}
