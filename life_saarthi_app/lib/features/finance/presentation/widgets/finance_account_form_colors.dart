import 'package:flutter/material.dart';

class FinanceAccountFormColors {
  const FinanceAccountFormColors._({
    required this.page,
    required this.surface,
    required this.selected,
    required this.accent,
    required this.onAccent,
    required this.text,
    required this.detail,
  });

  final Color page;
  final Color surface;
  final Color selected;
  final Color accent;
  final Color onAccent;
  final Color text;
  final Color detail;

  static FinanceAccountFormColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  static const _dark = FinanceAccountFormColors._(
    page: Color(0xFF0F1427),
    surface: Color(0xFF1A223A),
    selected: Color(0xFF2A3559),
    accent: Color(0xFF798DD7),
    onAccent: Color(0xFF0F1427),
    text: Color(0xFFF1F4FC),
    detail: Color(0xFFAEBAD6),
  );

  static const _light = FinanceAccountFormColors._(
    page: Color(0xFFF3F5FB),
    surface: Colors.white,
    selected: Color(0xFFDEE5FB),
    accent: Color(0xFF5265AD),
    onAccent: Colors.white,
    text: Color(0xFF19233D),
    detail: Color(0xFF4D5976),
  );
}
