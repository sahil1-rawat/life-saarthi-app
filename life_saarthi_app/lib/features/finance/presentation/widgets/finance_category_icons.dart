import 'package:flutter/material.dart';

@immutable
final class FinanceCategoryIcon {
  const FinanceCategoryIcon(this.icon, this.accent);

  final IconData icon;
  final Color accent;

  Color foreground(Brightness brightness) => brightness == Brightness.dark
      ? accent
      : Color.lerp(accent, const Color(0xFF202A45), 0.62)!;
}

abstract final class FinanceCategoryIcons {
  static const fallback = FinanceCategoryIcon(
    Icons.category_outlined,
    Color(0xFFACB5CB),
  );

  /// Stable keys and presentation metadata for category cards and icon choices.
  static const byKey = <String, FinanceCategoryIcon>{
    'salary': FinanceCategoryIcon(Icons.work_outline, Color(0xFF77D6AA)),
    'freelancing': FinanceCategoryIcon(Icons.laptop_mac, Color(0xFF88B5F8)),
    'business': FinanceCategoryIcon(
      Icons.storefront_outlined,
      Color(0xFF84C2B7),
    ),
    'interest': FinanceCategoryIcon(Icons.percent_rounded, Color(0xFFE9CB72)),
    'dividends': FinanceCategoryIcon(Icons.trending_up, Color(0xFF9BCB7F)),
    'gifts': FinanceCategoryIcon(Icons.card_giftcard, Color(0xFFEEA2CB)),
    'rental': FinanceCategoryIcon(Icons.home_work_outlined, Color(0xFF8AA8F5)),
    'other_income': FinanceCategoryIcon(
      Icons.payments_outlined,
      Color(0xFFACB5CB),
    ),
    'food_dining': FinanceCategoryIcon(
      Icons.restaurant_rounded,
      Color(0xFFF5AC72),
    ),
    'groceries': FinanceCategoryIcon(
      Icons.shopping_basket_outlined,
      Color(0xFF77D6AA),
    ),
    'transport': FinanceCategoryIcon(
      Icons.directions_car_outlined,
      Color(0xFF88B5F8),
    ),
    'shopping': FinanceCategoryIcon(
      Icons.shopping_bag_outlined,
      Color(0xFFC3A0F6),
    ),
    'housing': FinanceCategoryIcon(Icons.home_outlined, Color(0xFF8AA8F5)),
    'utilities': FinanceCategoryIcon(Icons.bolt_rounded, Color(0xFFE9CB72)),
    'healthcare': FinanceCategoryIcon(
      Icons.medical_services_outlined,
      Color(0xFFF08C9E),
    ),
    'education': FinanceCategoryIcon(Icons.school_outlined, Color(0xFFA7A5F7)),
    'entertainment': FinanceCategoryIcon(
      Icons.movie_outlined,
      Color(0xFFEEA2CB),
    ),
    'travel': FinanceCategoryIcon(Icons.flight_rounded, Color(0xFF7DD5DF)),
    'insurance': FinanceCategoryIcon(Icons.shield_outlined, Color(0xFF84C2B7)),
    'subscriptions': FinanceCategoryIcon(
      Icons.smartphone_outlined,
      Color(0xFFB2A1EC),
    ),
    'fitness': FinanceCategoryIcon(
      Icons.fitness_center_rounded,
      Color(0xFF9BCB7F),
    ),
    'other_expenses': FinanceCategoryIcon(
      Icons.more_horiz_rounded,
      Color(0xFFACB5CB),
    ),
  };

  static FinanceCategoryIcon forKey(String key) => byKey[key] ?? fallback;
}
