import 'package:sqflite/sqflite.dart';

import '../../utils/money_utils.dart';

abstract final class FinanceSchema {
  static const String accountsTable = 'finance_accounts';

  static const String categoriesTable = 'finance_categories';

  static const String transactionsTable = 'finance_transactions';
  static const String budgetsTable = 'finance_budgets';
  static const String liveTransactions = 'deleted_at_ms IS NULL';

  static ({List<String> conditions, List<int> arguments})
  transactionDateBounds({DateTime? fromInclusive, DateTime? beforeExclusive}) {
    final from = fromInclusive?.millisecondsSinceEpoch;
    final before = beforeExclusive?.millisecondsSinceEpoch;
    if (from != null && before != null && from >= before) {
      throw ArgumentError('Finance queries require a nonempty date range.');
    }
    return (
      conditions: [
        if (from != null) 'transaction_date_ms >= ?',
        if (before != null) 'transaction_date_ms < ?',
      ],
      arguments: [?from, ?before],
    );
  }

  static const _trashColumn =
      "deleted_at_ms INTEGER CHECK (deleted_at_ms IS NULL OR typeof(deleted_at_ms) = 'integer')";
  static const _trashIndex =
      'CREATE INDEX idx_finance_tx_trash ON $transactionsTable '
      '(deleted_at_ms DESC, id DESC) WHERE deleted_at_ms IS NOT NULL';
  static const _budgetSchema = {
    budgetsTable:
        '''
      CREATE TABLE $budgetsTable (
        id TEXT NOT NULL PRIMARY KEY CHECK (length(trim(id)) > 0),
        month_start TEXT NOT NULL
          CHECK (month_start GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-01'
            AND substr(month_start, 1, 4) != '0000'
            AND substr(month_start, 6, 2) BETWEEN '01' AND '12'),
        category_id TEXT REFERENCES $categoriesTable(id) ON DELETE RESTRICT,
        limit_paise INTEGER NOT NULL CHECK (typeof(limit_paise) = 'integer'
          AND limit_paise BETWEEN 1 AND ${MoneyUtils.maxAbsPaise}),
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at_ms INTEGER NOT NULL CHECK (typeof(created_at_ms) = 'integer'),
        updated_at_ms INTEGER NOT NULL CHECK (typeof(updated_at_ms) = 'integer')
      )
    ''',
    'idx_finance_budget_overall':
        '''
      CREATE UNIQUE INDEX idx_finance_budget_overall ON $budgetsTable (month_start)
      WHERE category_id IS NULL
    ''',
    'idx_finance_budget_category':
        '''
      CREATE UNIQUE INDEX idx_finance_budget_category ON $budgetsTable (month_start, category_id)
      WHERE category_id IS NOT NULL
    ''',
    'idx_finance_budget_month':
        '''
      CREATE INDEX idx_finance_budget_month ON $budgetsTable (month_start, id)
    ''',
  };

  static Future<void> addBudgets(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) async {
    if (upgrading) {
      final existing = await db.rawQuery(
        'SELECT name, sql FROM sqlite_master '
        'WHERE name IN (${List.filled(_budgetSchema.length, '?').join(', ')})',
        _budgetSchema.keys.toList(),
      );
      if (existing.isNotEmpty) {
        if (existing.length != _budgetSchema.length ||
            existing.any(
              (row) =>
                  _normalizedSql(row['sql'] as String?) !=
                  _normalizedSql(_budgetSchema[row['name']]),
            )) {
          throw StateError('The Finance budget schema is incomplete.');
        }
        return;
      }
    }
    for (final definition in _budgetSchema.values) {
      await db.execute(definition);
    }
  }

  static String? _normalizedSql(String? sql) =>
      sql?.replaceAll(RegExp(r'\s+'), ' ').trim();

  static Future<void> addTransactionTrash(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) async {
    if (upgrading) {
      final columns = await db.rawQuery(
        'PRAGMA table_info($transactionsTable)',
      );
      if (columns.any((column) => column['name'] == 'deleted_at_ms')) {
        // Older releases can lower user_version without undoing the schema.
        // Resume only when the complete v7 change already exists.
        final catalog = await db.rawQuery(
          "SELECT name, sql FROM sqlite_master WHERE name IN (?, 'idx_finance_tx_trash')",
          [transactionsTable],
        );
        final definitions = {
          for (final row in catalog)
            row['name']: _normalizedSql(row['sql'] as String?),
        };
        if (!(definitions[transactionsTable]?.contains(_trashColumn) ??
                false) ||
            definitions['idx_finance_tx_trash'] != _trashIndex) {
          throw StateError('The Finance transaction schema is incomplete.');
        }
        return;
      }
    }
    await db.execute('ALTER TABLE $transactionsTable ADD COLUMN $_trashColumn');
    await db.execute(_trashIndex);
  }

  static Future<void> createTables(DatabaseExecutor db) async {
    await _createAccountsTable(db);
    await _createCategoriesTable(db);
    await _createTransactionsTable(db);
    await _createIndexes(db);
  }

  // ==========================================
  // ACCOUNTS
  // ==========================================

  static Future<void> _createAccountsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $accountsTable (
        id TEXT NOT NULL PRIMARY KEY
          CHECK (length(trim(id)) > 0),

        name TEXT NOT NULL
          CHECK (length(trim(name)) > 0),

        account_type TEXT NOT NULL
          CHECK (
            account_type IN (
              'savings',
              'current',
              'cash',
              'wallet',
              'other'
            )
          ),

        currency TEXT NOT NULL DEFAULT 'inr'
          CHECK (currency = 'inr'),

        opening_balance_paise INTEGER NOT NULL
          CHECK (
            typeof(opening_balance_paise) = 'integer'
            AND opening_balance_paise BETWEEN
              -${MoneyUtils.maxAbsPaise}
              AND ${MoneyUtils.maxAbsPaise}
          ),

        opening_balance_date TEXT NOT NULL
          CHECK (
            opening_balance_date GLOB
              '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
            AND substr(opening_balance_date, 1, 4) != '0000'
            AND date(opening_balance_date, '+0 days') IS NOT NULL
            AND date(opening_balance_date, '+0 days')
                = opening_balance_date
          ),

        bank_name TEXT,

        last_four_digits TEXT
          CHECK (
            last_four_digits IS NULL
            OR last_four_digits GLOB '[0-9][0-9][0-9][0-9]'
          ),

        is_archived INTEGER NOT NULL DEFAULT 0
          CHECK (is_archived IN (0, 1)),

        created_at_ms INTEGER NOT NULL
          CHECK (typeof(created_at_ms) = 'integer'),

        updated_at_ms INTEGER NOT NULL
          CHECK (typeof(updated_at_ms) = 'integer')
      )
    ''');
  }

  // ==========================================
  // CATEGORIES
  // ==========================================

  static Future<void> _createCategoriesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $categoriesTable (
        id TEXT NOT NULL PRIMARY KEY
          CHECK (length(trim(id)) > 0),

        name TEXT NOT NULL
          CHECK (length(trim(name)) > 0),

        category_type TEXT NOT NULL
          CHECK (category_type IN ('income', 'expense')),

        icon_key TEXT NOT NULL DEFAULT 'category',

        is_system INTEGER NOT NULL DEFAULT 0
          CHECK (is_system IN (0, 1)),

        is_archived INTEGER NOT NULL DEFAULT 0
          CHECK (is_archived IN (0, 1)),

        created_at_ms INTEGER NOT NULL
          CHECK (typeof(created_at_ms) = 'integer'),

        updated_at_ms INTEGER NOT NULL
          CHECK (typeof(updated_at_ms) = 'integer')
      )
    ''');
  }

  // ==========================================
  // TRANSACTIONS
  // ==========================================

  static Future<void> _createTransactionsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $transactionsTable (
        id TEXT NOT NULL PRIMARY KEY
          CHECK (length(trim(id)) > 0),

        account_id TEXT NOT NULL
          REFERENCES $accountsTable(id)
          ON DELETE RESTRICT,

        destination_account_id TEXT
          REFERENCES $accountsTable(id)
          ON DELETE RESTRICT,

        category_id TEXT
          REFERENCES $categoriesTable(id)
          ON DELETE RESTRICT,

        reference_transaction_id TEXT
          REFERENCES $transactionsTable(id)
          ON DELETE RESTRICT,

        transaction_type TEXT NOT NULL
          CHECK (
            transaction_type IN (
              'income',
              'expense',
              'transfer',
              'expenseRefund',
              'incomeReversal',
              'balanceAdjustment'
            )
          ),

        amount_paise INTEGER NOT NULL
          CHECK (
            typeof(amount_paise) = 'integer'
            AND amount_paise BETWEEN
              1 AND ${MoneyUtils.maxAbsPaise}
          ),

        adjustment_direction TEXT
          CHECK (
            adjustment_direction IN ('increase', 'decrease')
          ),

        note TEXT,

        transaction_date_ms INTEGER NOT NULL
          CHECK (typeof(transaction_date_ms) = 'integer'),

        created_at_ms INTEGER NOT NULL
          CHECK (typeof(created_at_ms) = 'integer'),

        updated_at_ms INTEGER NOT NULL
          CHECK (typeof(updated_at_ms) = 'integer'),

        -- Only transfers may have a destination account.
        CHECK (
          (
            transaction_type = 'transfer'
            AND destination_account_id IS NOT NULL
            AND destination_account_id != account_id
          )
          OR
          (
            transaction_type != 'transfer'
            AND destination_account_id IS NULL
          )
        ),

        -- Income, expense, refund and reversal require categories.
        CHECK (
          (
            transaction_type IN ('transfer', 'balanceAdjustment')
            AND category_id IS NULL
          )
          OR
          (
            transaction_type IN (
              'income',
              'expense',
              'expenseRefund',
              'incomeReversal'
            )
            AND category_id IS NOT NULL
          )
        ),

        -- Refunds and reversals must reference an original transaction.
        CHECK (
          (
            transaction_type IN ('expenseRefund', 'incomeReversal')
            AND reference_transaction_id IS NOT NULL
            AND reference_transaction_id != id
          )
          OR
          (
            transaction_type NOT IN ('expenseRefund', 'incomeReversal')
            AND reference_transaction_id IS NULL
          )
        ),

        -- Only balance adjustments may have an adjustment direction.
        CHECK (
          (
            transaction_type = 'balanceAdjustment'
            AND adjustment_direction IS NOT NULL
          )
          OR
          (
            transaction_type != 'balanceAdjustment'
            AND adjustment_direction IS NULL
          )
        )
      )
    ''');
  }

  // ==========================================
  // DATABASE INDEXES
  // ==========================================

  static Future<void> _createIndexes(DatabaseExecutor db) async {
    await db.execute('''
      CREATE INDEX idx_finance_tx_account_date
      ON $transactionsTable (
        account_id,
        transaction_date_ms
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_finance_tx_destination_date
      ON $transactionsTable (
        destination_account_id,
        transaction_date_ms
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_finance_tx_category_date
      ON $transactionsTable (
        category_id,
        transaction_date_ms
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_finance_tx_date
      ON $transactionsTable (transaction_date_ms)
    ''');

    await db.execute('''
      CREATE INDEX idx_finance_tx_reference
      ON $transactionsTable (reference_transaction_id)
    ''');
  }
}
