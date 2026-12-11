import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../constants/default_finance_categories.dart';
import '../database/finance_schema.dart';
import '../models/finance_category.dart';
import '../models/finance_category_initialization_result.dart';
import '../models/finance_category_update_error.dart';
import '../models/finance_category_validation_error.dart';
import '../models/finance_enums.dart';

enum FinanceCategoryFilter { active, archived, all }

enum _NameConflict { active, archived }

class FinanceCategoryRepository {
  FinanceCategoryRepository({
    required DatabaseService databaseService,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  final DatabaseService _databaseService;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  bool get isSessionClosing => _isSessionClosing?.call() ?? false;

  static const _table = FinanceSchema.categoriesTable;
  static final _whitespace = RegExp(r'\s+', unicode: true);

  Future<FinanceCategory> createCategory(FinanceCategory category) {
    return _runOperation(
      (db) => db.transaction((txn) async {
        _validateCustomCategory(category);
        final existingIds = await txn.query(
          _table,
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [category.id],
          limit: 1,
        );
        if (existingIds.isNotEmpty) {
          throw FinanceCategoryValidationError.duplicateId;
        }

        // Keep identity validation and insertion under the same writer lock.
        await _requireUniqueNameAndType(txn, category);
        final now = FinanceDateUtils.encodeTimestamp(_clock());
        final values = category.toMap()
          ..['created_at_ms'] = now
          ..['updated_at_ms'] = now;
        await _insertCategory(txn, values);
        return FinanceCategory.fromMap(values);
      }),
    );
  }

  /// Inserts eligible defaults and reports conflicts without modifying existing rows.
  Future<FinanceCategoryInitializationResult> initializeDefaultCategories() {
    return _runOperation(
      (db) => db.transaction((txn) async {
        final outcomes = <String, FinanceCategoryInitializationOutcome>{};
        DateTime? timestamp;

        for (final definition in DefaultFinanceCategories.all) {
          final id = definition.id;
          final rows = await txn.query(
            _table,
            columns: ['category_type', 'is_system'],
            where: 'id = ?',
            whereArgs: [id],
            limit: 1,
          );
          if (rows.isNotEmpty) {
            final row = rows.single;
            final compatible =
                row['category_type'] == definition.type.name &&
                row['is_system'] == 1;
            outcomes[id] = compatible
                ? FinanceCategoryInitializationOutcome.alreadyInitialized
                : FinanceCategoryInitializationOutcome.incompatibleId;
            continue;
          }

          final conflict = await _findNameAndTypeConflict(
            txn,
            id: id,
            name: definition.name,
            type: definition.type,
          );
          if (conflict != null) {
            outcomes[id] = switch (conflict) {
              _NameConflict.active =>
                FinanceCategoryInitializationOutcome.activeNameConflict,
              _NameConflict.archived =>
                FinanceCategoryInitializationOutcome.archivedNameConflict,
            };
            continue;
          }

          final category = definition.toCategory(
            timestamp: timestamp ??= _clock(),
          );
          await _insertCategory(txn, category.toMap());
          outcomes[id] = FinanceCategoryInitializationOutcome.inserted;
        }

        return FinanceCategoryInitializationResult(outcomes);
      }),
    );
  }

  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) {
    return _runOperation((db) async {
      final archived = switch (filter) {
        FinanceCategoryFilter.active => 0,
        FinanceCategoryFilter.archived => 1,
        FinanceCategoryFilter.all => null,
      };
      final conditions = [
        if (archived != null) 'is_archived = ?',
        if (type != null) 'category_type = ?',
      ];
      final rows = await db.query(
        _table,
        where: conditions.isEmpty ? null : conditions.join(' AND '),
        whereArgs: [?archived, ?type?.name],
      );

      // Dart lowercasing handles names beyond SQLite NOCASE's ASCII range.
      final categories = rows.map(FinanceCategory.fromMap).toList()
        ..sort(compareCategories);
      return List<FinanceCategory>.unmodifiable(categories);
    });
  }

  Future<FinanceCategory?> getCategoryById(String id) async {
    _validateId(id);
    return _runOperation((db) => _findCategory(db, id));
  }

  /// Uses [category]'s original `updatedAt` as the expected stored version.
  Future<FinanceCategory> updateCategory(FinanceCategory category) {
    return _runOperation(
      (db) => db.transaction((txn) async {
        final existing = await _requireCategory(txn, category.id);
        if (existing.isArchived) {
          throw FinanceCategoryUpdateError(FinanceCategoryUpdateIssue.archived);
        }
        if (category.isArchived != existing.isArchived) {
          throw FinanceCategoryUpdateError(
            FinanceCategoryUpdateIssue.archiveStatus,
          );
        }
        if (category.type != existing.type) {
          throw FinanceCategoryUpdateError(
            FinanceCategoryUpdateIssue.immutableType,
          );
        }
        if (category.isSystem != existing.isSystem) {
          throw FinanceCategoryUpdateError(
            FinanceCategoryUpdateIssue.immutableSystemFlag,
          );
        }
        _requireCurrentVersion(existing, category.updatedAt);

        final nameChanged = category.name != existing.name;
        final iconChanged = category.iconKey != existing.iconKey;
        if (iconChanged) {
          _validateIconKey(category.iconKey);
        }
        if (!nameChanged && !iconChanged) {
          return existing;
        }

        // Keep legacy duplicates editable while their normalized key is unchanged.
        if (_normalizedName(category.name) != _normalizedName(existing.name)) {
          await _requireUniqueNameAndType(txn, category);
        }

        final updated = existing.copyWith(
          name: category.name,
          iconKey: category.iconKey,
          updatedAt: _nextUpdatedAt(existing.updatedAt),
        );
        await _persistUpdate(txn, updated, {
          if (nameChanged) 'name': updated.name,
          if (iconChanged) 'icon_key': updated.iconKey,
        });
        return updated;
      }),
    );
  }

  /// Archives the category. A supplied version is checked even on a no-op.
  Future<FinanceCategory> archiveCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _setArchived(id, true, expectedUpdatedAt: expectedUpdatedAt);

  /// Restores the category. A supplied version is checked even on a no-op.
  Future<FinanceCategory> restoreCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _setArchived(id, false, expectedUpdatedAt: expectedUpdatedAt);

  Future<bool> hasTransactions(String categoryId) async {
    _validateId(categoryId);
    return _runOperation(
      (db) => db.transaction((txn) async {
        await _requireCategory(txn, categoryId);
        final rows = await txn.query(
          FinanceSchema.transactionsTable,
          columns: ['category_id'],
          where: 'category_id = ?',
          whereArgs: [categoryId],
          limit: 1,
        );
        return rows.isNotEmpty;
      }),
    );
  }

  Future<FinanceCategory> _setArchived(
    String id,
    bool archived, {
    required DateTime? expectedUpdatedAt,
  }) async {
    _validateId(id);
    return _runOperation(
      (db) => db.transaction((txn) async {
        final existing = await _requireCategory(txn, id);
        if (expectedUpdatedAt != null) {
          _requireCurrentVersion(existing, expectedUpdatedAt);
        }
        if (existing.isArchived == archived) {
          return existing;
        }
        if (!archived) {
          await _requireUniqueNameAndType(txn, existing, activeOnly: true);
        }

        final updated = existing.copyWith(
          isArchived: archived,
          updatedAt: _nextUpdatedAt(existing.updatedAt),
        );
        await _persistUpdate(txn, updated, {'is_archived': archived ? 1 : 0});
        return updated;
      }),
    );
  }

  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) async {
    if (isSessionClosing) {
      throw StateError('The Finance category session has ended.');
    }
    // Admit before yielding so DatabaseService can drain accepted operations.
    return _databaseService.runOperation(operation);
  }

  Future<FinanceCategory?> _findCategory(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : FinanceCategory.fromMap(rows.single);
  }

  Future<FinanceCategory> _requireCategory(
    DatabaseExecutor db,
    String id,
  ) async {
    final category = await _findCategory(db, id);
    if (category == null) {
      throw FinanceCategoryUpdateError(FinanceCategoryUpdateIssue.missing);
    }
    return category;
  }

  Future<void> _requireUniqueNameAndType(
    Transaction txn,
    FinanceCategory category, {
    bool activeOnly = false,
  }) async {
    final conflict = await _findNameAndTypeConflict(
      txn,
      id: category.id,
      name: category.name,
      type: category.type,
      activeOnly: activeOnly,
    );
    switch (conflict) {
      case _NameConflict.active:
        throw FinanceCategoryValidationError.duplicateNameAndType;
      case _NameConflict.archived:
        throw FinanceCategoryValidationError.archivedDuplicateNameAndType;
      case null:
        return;
    }
  }

  Future<_NameConflict?> _findNameAndTypeConflict(
    Transaction txn, {
    required String id,
    required String name,
    required FinanceCategoryType type,
    bool activeOnly = false,
  }) async {
    final normalized = _normalizedName(name);
    final rows = await txn.query(
      _table,
      columns: ['name', 'is_archived'],
      where: activeOnly
          ? 'category_type = ? AND id <> ? AND is_archived = ?'
          : 'category_type = ? AND id <> ?',
      whereArgs: [type.name, id, if (activeOnly) 0],
      orderBy: 'is_archived ASC',
    );
    for (final row in rows) {
      if (_normalizedName(row['name'] as String) == normalized) {
        return row['is_archived'] == 1
            ? _NameConflict.archived
            : _NameConflict.active;
      }
    }
    return null;
  }

  Future<void> _insertCategory(
    Transaction txn,
    Map<String, Object?> values,
  ) async {
    await txn.insert(
      _table,
      values,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<void> _persistUpdate(
    Transaction txn,
    FinanceCategory category,
    Map<String, Object?> changes,
  ) async {
    final affectedRows = await txn.update(
      _table,
      {
        ...changes,
        'updated_at_ms': FinanceDateUtils.encodeTimestamp(category.updatedAt),
      },
      where: 'id = ?',
      whereArgs: [category.id],
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    if (affectedRows != 1) {
      throw StateError('Category update failed.');
    }
  }

  static void _requireCurrentVersion(
    FinanceCategory existing,
    DateTime expected,
  ) {
    if (expected.millisecondsSinceEpoch !=
        existing.updatedAt.millisecondsSinceEpoch) {
      throw FinanceCategoryUpdateError(FinanceCategoryUpdateIssue.stale);
    }
  }

  DateTime _nextUpdatedAt(DateTime previous) {
    final now = FinanceDateUtils.encodeTimestamp(_clock());
    if (now > previous.millisecondsSinceEpoch) {
      return FinanceDateUtils.decodeTimestamp(now);
    }
    return previous.add(const Duration(milliseconds: 1));
  }

  static String _normalizedName(String name) =>
      name.trim().replaceAll(_whitespace, ' ').toLowerCase();

  /// Orders active categories first, then by case-insensitive name and ID.
  static int compareCategories(FinanceCategory a, FinanceCategory b) {
    if (a.isArchived != b.isArchived) {
      return a.isArchived ? 1 : -1;
    }
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName == 0 ? a.id.compareTo(b.id) : byName;
  }

  static void _validateCustomCategory(FinanceCategory category) {
    _validateId(category.id);
    if (category.isArchived) {
      throw FinanceCategoryValidationError.archivedOnCreate;
    }
    if (category.isSystem) {
      throw FinanceCategoryValidationError.systemOnCreate;
    }
    final id = category.id.replaceAll(_whitespace, '').toLowerCase();
    if (id.startsWith('system_income_') || id.startsWith('system_expense_')) {
      throw FinanceCategoryValidationError.reservedId;
    }
    _validateIconKey(category.iconKey);
  }

  static void _validateId(String id) {
    if (id.trim().isEmpty) {
      throw ArgumentError('Category ID cannot be empty.');
    }
  }

  static void _validateIconKey(String iconKey) {
    if (iconKey.trim().isEmpty) {
      throw FinanceCategoryValidationError.blankIconKey;
    }
  }
}
