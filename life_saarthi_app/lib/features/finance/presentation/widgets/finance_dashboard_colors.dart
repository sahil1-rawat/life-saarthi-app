import 'package:flutter/material.dart';

class FinanceDashboardColors {
  const FinanceDashboardColors._({
    required this.page,
    required this.surface,
    required this.selected,
    required this.accent,
    required this.onAccent,
    required this.text,
    required this.detail,
    required this.summary,
  });

  final Color page;
  final Color surface;
  final Color selected;
  final Color accent;
  final Color onAccent;
  final Color text;
  final Color detail;
  final Color summary;

  static const summaryText = Color(0xFFF1F4FC);
  static const summaryDetail = Color(0xFFCBD4ED);

  static FinanceDashboardColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  static const _dark = FinanceDashboardColors._(
    page: Color(0xFF0F1427),
    surface: Color(0xFF1B233C),
    selected: Color(0xFF343F65),
    accent: Color(0xFF7889CB),
    onAccent: Color(0xFF0F1427),
    text: summaryText,
    detail: Color(0xFFAEBAD6),
    summary: Color(0xFF28345B),
  );

  static const _light = FinanceDashboardColors._(
    page: Color(0xFFF2F4FA),
    surface: Colors.white,
    selected: Color(0xFFE3E8F5),
    accent: Color(0xFF5265AD),
    onAccent: Colors.white,
    text: Color(0xFF19233D),
    detail: Color(0xFF4D5976),
    summary: Color(0xFF28345B),
  );
}
