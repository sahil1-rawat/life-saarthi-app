import 'package:flutter/material.dart';

import '../../data/models/finance_enums.dart';
import 'finance_category_form_screen.dart';

class AddFinanceCategoryScreen extends StatelessWidget {
  const AddFinanceCategoryScreen({super.key, required this.initialType});

  final FinanceCategoryType initialType;

  @override
  Widget build(BuildContext context) =>
      FinanceCategoryFormScreen.add(initialType: initialType);
}
