import 'finance_enums.dart';

class FinanceCategory {
  FinanceCategory({
    required this.id,
    required String name,
    required this.type,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.iconKey = 'category',
    this.isSystem = false,
    this.isArchived = false,
  }) : name = name.trim(),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    if (id.trim().isEmpty) {
      throw ArgumentError('Category ID cannot be empty.');
    }

    if (this.name.isEmpty) {
      throw ArgumentError('Category name cannot be empty.');
    }
  }

  final String id;
  final String name;

  final FinanceCategoryType type;

  final String iconKey;

  final bool isSystem;
  final bool isArchived;

  final DateTime createdAt;
  final DateTime updatedAt;
}
