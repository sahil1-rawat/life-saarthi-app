import '../../utils/finance_date_utils.dart';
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

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'category_type': type.name,
      'icon_key': iconKey,
      'is_system': isSystem ? 1 : 0,
      'is_archived': isArchived ? 1 : 0,
      'created_at_ms': FinanceDateUtils.encodeTimestamp(createdAt),
      'updated_at_ms': FinanceDateUtils.encodeTimestamp(updatedAt),
    };
  }

  factory FinanceCategory.fromMap(Map<String, Object?> map) {
    return FinanceCategory(
      id: map['id'] as String,
      name: map['name'] as String,
      type: FinanceCategoryType.values.byName(map['category_type'] as String),
      iconKey: map['icon_key'] as String,
      isSystem: _decodeFlag(map['is_system'], 'is_system'),
      isArchived: _decodeFlag(map['is_archived'], 'is_archived'),
      createdAt: FinanceDateUtils.decodeTimestamp(map['created_at_ms'] as int),
      updatedAt: FinanceDateUtils.decodeTimestamp(map['updated_at_ms'] as int),
    );
  }

  static bool _decodeFlag(Object? value, String column) {
    if (value is! int || (value != 0 && value != 1)) {
      throw FormatException('Expected integer 0 or 1 for $column.');
    }
    return value == 1;
  }

  FinanceCategory copyWith({
    String? name,
    String? iconKey,
    bool? isArchived,
    DateTime? updatedAt,
  }) {
    return FinanceCategory(
      id: id,
      name: name ?? this.name,
      type: type,
      iconKey: iconKey ?? this.iconKey,
      isSystem: isSystem,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
