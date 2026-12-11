import '../models/finance_category.dart';
import '../models/finance_enums.dart';

/// Immutable definition for a predefined system category.
final class DefaultFinanceCategoryDefinition {
  const DefaultFinanceCategoryDefinition._({
    required this.id,
    required this.name,
    required this.type,
    required this.iconKey,
  });

  /// Persistent category identity. Keep this ID when the display name changes.
  final String id;
  final String name;
  final FinanceCategoryType type;
  final String iconKey;

  /// Builds an initial active category using the caller's timestamp.
  FinanceCategory toCategory({required DateTime timestamp}) {
    return FinanceCategory(
      id: id,
      name: name,
      type: type,
      iconKey: iconKey,
      isSystem: true,
      isArchived: false,
      createdAt: timestamp,
      updatedAt: timestamp,
    );
  }
}

/// Initial defaults for missing categories, with stable IDs reserved for
/// system categories and string keys for presentation to resolve into icons.
abstract final class DefaultFinanceCategories {
  static const income = <DefaultFinanceCategoryDefinition>[
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_salary',
      name: 'Salary',
      type: FinanceCategoryType.income,
      iconKey: 'salary',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_freelancing',
      name: 'Freelancing',
      type: FinanceCategoryType.income,
      iconKey: 'freelancing',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_business',
      name: 'Business',
      type: FinanceCategoryType.income,
      iconKey: 'business',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_interest',
      name: 'Interest',
      type: FinanceCategoryType.income,
      iconKey: 'interest',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_dividends',
      name: 'Dividends',
      type: FinanceCategoryType.income,
      iconKey: 'dividends',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_gifts',
      name: 'Gifts',
      type: FinanceCategoryType.income,
      iconKey: 'gifts',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_rental',
      name: 'Rental Income',
      type: FinanceCategoryType.income,
      iconKey: 'rental',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_income_other',
      name: 'Other Income',
      type: FinanceCategoryType.income,
      iconKey: 'other_income',
    ),
  ];

  static const expense = <DefaultFinanceCategoryDefinition>[
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_food_dining',
      name: 'Food & Dining',
      type: FinanceCategoryType.expense,
      iconKey: 'food_dining',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_groceries',
      name: 'Groceries',
      type: FinanceCategoryType.expense,
      iconKey: 'groceries',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_transport',
      name: 'Transport',
      type: FinanceCategoryType.expense,
      iconKey: 'transport',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_shopping',
      name: 'Shopping',
      type: FinanceCategoryType.expense,
      iconKey: 'shopping',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_housing',
      name: 'Housing',
      type: FinanceCategoryType.expense,
      iconKey: 'housing',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_utilities',
      name: 'Bills & Utilities',
      type: FinanceCategoryType.expense,
      iconKey: 'utilities',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_healthcare',
      name: 'Healthcare',
      type: FinanceCategoryType.expense,
      iconKey: 'healthcare',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_education',
      name: 'Education',
      type: FinanceCategoryType.expense,
      iconKey: 'education',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_entertainment',
      name: 'Entertainment',
      type: FinanceCategoryType.expense,
      iconKey: 'entertainment',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_travel',
      name: 'Travel',
      type: FinanceCategoryType.expense,
      iconKey: 'travel',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_insurance',
      name: 'Insurance',
      type: FinanceCategoryType.expense,
      iconKey: 'insurance',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_subscriptions',
      name: 'Subscriptions',
      type: FinanceCategoryType.expense,
      iconKey: 'subscriptions',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_fitness',
      name: 'Fitness',
      type: FinanceCategoryType.expense,
      iconKey: 'fitness',
    ),
    DefaultFinanceCategoryDefinition._(
      id: 'system_expense_other',
      name: 'Other Expenses',
      type: FinanceCategoryType.expense,
      iconKey: 'other_expenses',
    ),
  ];

  static const all = <DefaultFinanceCategoryDefinition>[...income, ...expense];
}
