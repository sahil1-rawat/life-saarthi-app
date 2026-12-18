import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _createdAt = DateTime.utc(2026, 12, 10, 9, 30, 12, 345);
final _updatedAt = DateTime.utc(2026, 12, 11, 10, 42, 6, 789);

FinanceCategory _category({
  String id = 'category-a',
  String name = 'Groceries',
  FinanceCategoryType type = FinanceCategoryType.expense,
  String iconKey = 'category',
  bool isSystem = false,
  bool isArchived = false,
  DateTime? createdAt,
  DateTime? updatedAt,
}) {
  return FinanceCategory(
    id: id,
    name: name,
    type: type,
    iconKey: iconKey,
    isSystem: isSystem,
    isArchived: isArchived,
    createdAt: createdAt ?? _createdAt,
    updatedAt: updatedAt ?? _updatedAt,
  );
}

void main() {
  group('FinanceCategory mapping', () {
    test('toMap uses exactly the eight SQLite column names and values', () {
      final category = _category(
        id: ' category-a ',
        name: '  Household   Groceries  ',
        iconKey: 'basket',
        isSystem: true,
        isArchived: true,
      );

      expect(category.toMap(), {
        'id': ' category-a ',
        'name': 'Household   Groceries',
        'category_type': 'expense',
        'icon_key': 'basket',
        'is_system': 1,
        'is_archived': 1,
        'created_at_ms': _createdAt.millisecondsSinceEpoch,
        'updated_at_ms': _updatedAt.millisecondsSinceEpoch,
      });
    });

    test('maps constructor defaults to the default icon and integer flags', () {
      final category = FinanceCategory(
        id: 'category-a',
        name: 'Groceries',
        type: FinanceCategoryType.expense,
        createdAt: _createdAt,
        updatedAt: _updatedAt,
      );
      final row = category.toMap();

      expect(row['icon_key'], 'category');
      expect(row['is_system'], isA<int>().having((flag) => flag, 'value', 0));
      expect(row['is_archived'], isA<int>().having((flag) => flag, 'value', 0));
    });

    for (final type in FinanceCategoryType.values) {
      test('round-trips an ${type.name} category with its persisted flags', () {
        final original = _category(
          type: type,
          isSystem: type == FinanceCategoryType.income,
          isArchived: type == FinanceCategoryType.expense,
        );
        final row = original.toMap();
        final restored = FinanceCategory.fromMap(row);

        expect(row['category_type'], type.name);
        expect(restored.type, type);
        expect(restored.isSystem, original.isSystem);
        expect(restored.isArchived, original.isArchived);
        expect(restored.toMap(), row);
      });
    }

    for (final column in ['is_system', 'is_archived']) {
      test('rejects values other than integer 0 and 1 for $column', () {
        for (final invalid in [-1, 2, 0.0, 1.0, '0', '1', false, true, null]) {
          final row = _category().toMap()..[column] = invalid;
          expect(
            () => FinanceCategory.fromMap(row),
            throwsA(
              isA<FormatException>().having(
                (error) => error.message,
                'message',
                contains(column),
              ),
            ),
            reason: '$invalid (${invalid.runtimeType})',
          );
        }
      });
    }

    test('rejects unknown category type names', () {
      for (final value in ['transfer', 'Income', '']) {
        final row = _category().toMap()..['category_type'] = value;
        expect(() => FinanceCategory.fromMap(row), throwsArgumentError);
      }
    });

    test('rejects a missing value in every required SQLite column', () {
      final completeRow = _category().toMap();
      for (final column in completeRow.keys) {
        final incomplete = Map<String, Object?>.of(completeRow)..remove(column);
        expect(
          () => FinanceCategory.fromMap(incomplete),
          column == 'is_system' || column == 'is_archived'
              ? throwsFormatException
              : throwsA(isA<TypeError>()),
          reason: column,
        );
      }
    });

    test('rejects wrongly typed text and timestamp fields', () {
      const invalidFields = <String, Object>{
        'id': 7,
        'name': false,
        'category_type': 0,
        'icon_key': 1,
        'created_at_ms': '1765000000000',
        'updated_at_ms': 1.0,
      };
      for (final field in invalidFields.entries) {
        final row = _category().toMap()..[field.key] = field.value;
        expect(
          () => FinanceCategory.fromMap(row),
          throwsA(isA<TypeError>()),
          reason: field.key,
        );
      }
    });

    test(
      'normalizes timestamps to UTC and round-trips signed epoch millis',
      () {
        const createdMillis = -1;
        final updatedMillis = _updatedAt.millisecondsSinceEpoch;
        final category = _category(
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdMillis),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMillis),
        );
        final row = category.toMap();
        final restored = FinanceCategory.fromMap(row);

        expect(category.createdAt.isUtc, isTrue);
        expect(category.updatedAt.isUtc, isTrue);
        expect(row['created_at_ms'], createdMillis);
        expect(row['updated_at_ms'], updatedMillis);
        expect(
          restored.createdAt,
          DateTime.fromMillisecondsSinceEpoch(createdMillis, isUtc: true),
        );
        expect(restored.updatedAt, _updatedAt);
      },
    );

    test('reuses constructor identity validation when reading rows', () {
      expect(() => _category(id: ' \t'), throwsArgumentError);
      for (final column in ['id', 'name']) {
        final row = _category().toMap()..[column] = ' \t';
        expect(() => FinanceCategory.fromMap(row), throwsArgumentError);
      }
      final row = _category().toMap()..['name'] = '  Household   Groceries  ';
      expect(FinanceCategory.fromMap(row).name, 'Household   Groceries');
    });

    test('preserves unknown, empty and whitespace-only legacy icon keys', () {
      for (final key in ['unrecognized-icon', '', '  ']) {
        final row = _category().toMap()..['icon_key'] = key;
        final restored = FinanceCategory.fromMap(row);
        expect(restored.iconKey, key);
        expect(restored.toMap(), row);
      }
    });
  });

  group('FinanceCategory copyWith', () {
    test(
      'updates permitted fields and preserves identity and original values',
      () {
        final original = _category(
          type: FinanceCategoryType.income,
          isSystem: true,
          isArchived: true,
        );
        final before = original.toMap();
        final newTime = _updatedAt.add(const Duration(milliseconds: 1));
        final updated = original.copyWith(
          name: '  Salary  ',
          iconKey: '',
          isArchived: false,
          updatedAt: newTime.toLocal(),
        );

        expect(updated.name, 'Salary');
        expect(updated.iconKey, '');
        expect(updated.isArchived, isFalse);
        expect(updated.updatedAt, newTime);
        expect(updated.updatedAt.isUtc, isTrue);
        expect(updated.id, original.id);
        expect(updated.type, FinanceCategoryType.income);
        expect(updated.isSystem, isTrue);
        expect(updated.createdAt, original.createdAt);
        expect(original.toMap(), before);
      },
    );

    test('omitted replacements preserve values and the update timestamp', () {
      final original = _category();
      final before = original.toMap();

      expect(original.copyWith().toMap(), before);
      expect(original.copyWith(isArchived: true).toMap(), {
        ...before,
        'is_archived': 1,
      });
    });

    test('validates replacement names through the constructor', () {
      final original = _category();
      expect(() => original.copyWith(name: ' \t'), throwsArgumentError);
    });
  });

  test(
    'round-trips model and defaulted rows in the real SQLite v6 table',
    () async {
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp(
        'finance_category_mapping_',
      );
      final previousFactory = sqflite.databaseFactoryOrNull;
      final factory = createDatabaseFactoryFfi();
      sqflite.databaseFactoryOrNull = factory;
      final database = DatabaseService.forUser('category-mapping');
      addTearDown(() async {
        try {
          await database.close();
        } finally {
          sqflite.databaseFactoryOrNull = previousFactory;
          await directory.delete(recursive: true);
        }
      });
      await factory.setDatabasesPath(directory.path);

      await database.runOperation((db) async {
        expect(await db.getVersion(), 11);
        final system = _category(
          id: 'custom-icon',
          type: FinanceCategoryType.income,
          iconKey: '',
          isSystem: true,
          isArchived: true,
        );
        final defaulted = _category(id: 'default-icon');
        final expectedDefaultRow = defaulted.toMap();
        final rowUsingDefaults = Map<String, Object?>.of(expectedDefaultRow)
          ..remove('icon_key')
          ..remove('is_system')
          ..remove('is_archived');
        await db.insert(FinanceSchema.categoriesTable, system.toMap());
        await db.insert(FinanceSchema.categoriesTable, rowUsingDefaults);

        final rows = await db.query(
          FinanceSchema.categoriesTable,
          orderBy: 'id',
        );
        expect(rows, [system.toMap(), expectedDefaultRow]);
        expect(rows.map((row) => FinanceCategory.fromMap(row).toMap()), rows);
      });
    },
  );
}
