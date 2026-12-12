import 'package:flutter/material.dart';

@immutable
final class FinanceCategoryIcon {
  const FinanceCategoryIcon(this.label, this.icon, this.accent);

  final String label;
  final IconData icon;
  final Color accent;

  Color foreground(Brightness brightness) => brightness == Brightness.dark
      ? accent
      : Color.lerp(accent, const Color(0xFF202A45), 0.62)!;
}

abstract final class FinanceCategoryIcons {
  static const genericKey = 'category';
  static const fallback = FinanceCategoryIcon(
    'General category',
    Icons.category_outlined,
    Color(0xFFACB5CB),
  );

  /// Stable keys and presentation metadata for category cards and icon choices.
  static const byKey = <String, FinanceCategoryIcon>{
    'salary': FinanceCategoryIcon(
      'Salary',
      Icons.work_outline,
      Color(0xFF77D6AA),
    ),
    'freelancing': FinanceCategoryIcon(
      'Freelancing',
      Icons.laptop_mac,
      Color(0xFF88B5F8),
    ),
    'business': FinanceCategoryIcon(
      'Business',
      Icons.storefront_outlined,
      Color(0xFF84C2B7),
    ),
    'interest': FinanceCategoryIcon(
      'Interest',
      Icons.percent_rounded,
      Color(0xFFE9CB72),
    ),
    'dividends': FinanceCategoryIcon(
      'Dividends',
      Icons.trending_up,
      Color(0xFF9BCB7F),
    ),
    'gifts': FinanceCategoryIcon(
      'Gifts',
      Icons.card_giftcard,
      Color(0xFFEEA2CB),
    ),
    'rental': FinanceCategoryIcon(
      'Rental',
      Icons.home_work_outlined,
      Color(0xFF8AA8F5),
    ),
    'other_income': FinanceCategoryIcon(
      'Other income',
      Icons.payments_outlined,
      Color(0xFFACB5CB),
    ),
    'food_dining': FinanceCategoryIcon(
      'Food & dining',
      Icons.restaurant_rounded,
      Color(0xFFF5AC72),
    ),
    'groceries': FinanceCategoryIcon(
      'Groceries',
      Icons.shopping_basket_outlined,
      Color(0xFF77D6AA),
    ),
    'transport': FinanceCategoryIcon(
      'Transport',
      Icons.directions_car_outlined,
      Color(0xFF88B5F8),
    ),
    'shopping': FinanceCategoryIcon(
      'Shopping',
      Icons.shopping_bag_outlined,
      Color(0xFFC3A0F6),
    ),
    'housing': FinanceCategoryIcon(
      'Housing',
      Icons.home_outlined,
      Color(0xFF8AA8F5),
    ),
    'utilities': FinanceCategoryIcon(
      'Utilities',
      Icons.bolt_rounded,
      Color(0xFFE9CB72),
    ),
    'healthcare': FinanceCategoryIcon(
      'Healthcare',
      Icons.medical_services_outlined,
      Color(0xFFF08C9E),
    ),
    'education': FinanceCategoryIcon(
      'Education',
      Icons.school_outlined,
      Color(0xFFA7A5F7),
    ),
    'entertainment': FinanceCategoryIcon(
      'Entertainment',
      Icons.movie_outlined,
      Color(0xFFEEA2CB),
    ),
    'travel': FinanceCategoryIcon(
      'Travel',
      Icons.flight_rounded,
      Color(0xFF7DD5DF),
    ),
    'insurance': FinanceCategoryIcon(
      'Insurance',
      Icons.shield_outlined,
      Color(0xFF84C2B7),
    ),
    'subscriptions': FinanceCategoryIcon(
      'Subscriptions',
      Icons.smartphone_outlined,
      Color(0xFFB2A1EC),
    ),
    'fitness': FinanceCategoryIcon(
      'Fitness',
      Icons.fitness_center_rounded,
      Color(0xFF9BCB7F),
    ),
    'other_expenses': FinanceCategoryIcon(
      'Other expenses',
      Icons.more_horiz_rounded,
      Color(0xFFACB5CB),
    ),
  };

  static FinanceCategoryIcon forKey(String key) => byKey[key] ?? fallback;
}
