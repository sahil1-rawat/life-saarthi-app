import 'package:sqflite/sqflite.dart';

import '../../utils/money_utils.dart';

abstract final class FinanceSchema {
  static const String accountsTable = 'finance_accounts';

  static const String categoriesTable = 'finance_categories';

  static const String transactionsTable = 'finance_transactions';
  static const String budgetsTable = 'finance_budgets';
  static const String savingsGoalsTable = 'finance_savings_goals';
  static const String savingsEventsTable = 'finance_savings_events';
  static const String reviewInboxTable = 'review_inbox';
  static const String reviewAccountMapTable = 'review_account_map';
  static const String reviewDedupTombstonesTable = 'review_dedup_tombstones';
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
  }) => _addObjects(db, _budgetSchema, upgrading: upgrading, subject: 'budget');

  static const _savingsSchema = {
    savingsGoalsTable:
        '''
      CREATE TABLE $savingsGoalsTable (
        id TEXT NOT NULL PRIMARY KEY CHECK (length(trim(id)) > 0),
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        target_paise INTEGER NOT NULL CHECK (typeof(target_paise) = 'integer'
          AND target_paise BETWEEN 1 AND ${MoneyUtils.maxAbsPaise}),
        target_date TEXT CHECK (target_date IS NULL OR (
          target_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
          AND substr(target_date, 1, 4) != '0000'
          AND date(target_date, '+0 days') IS target_date)),
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at_ms INTEGER NOT NULL CHECK (typeof(created_at_ms) = 'integer'),
        updated_at_ms INTEGER NOT NULL CHECK (typeof(updated_at_ms) = 'integer')
      )
    ''',
    savingsEventsTable:
        '''
      CREATE TABLE $savingsEventsTable (
        id TEXT NOT NULL PRIMARY KEY CHECK (length(trim(id)) > 0),
        goal_id TEXT NOT NULL REFERENCES $savingsGoalsTable(id) ON DELETE RESTRICT,
        event_type TEXT NOT NULL,
        delta_paise INTEGER NOT NULL CHECK (typeof(delta_paise) = 'integer'
          AND delta_paise BETWEEN -${MoneyUtils.maxAbsPaise} AND ${MoneyUtils.maxAbsPaise}),
        recorded_at_ms INTEGER NOT NULL CHECK (typeof(recorded_at_ms) = 'integer'),
        CHECK ((event_type = 'contribution' AND delta_paise > 0)
          OR (event_type = 'release' AND delta_paise < 0)
          OR (event_type = 'correction' AND delta_paise != 0))
      )
    ''',
    'idx_finance_savings_event_history':
        '''
      CREATE INDEX idx_finance_savings_event_history
      ON $savingsEventsTable (goal_id, recorded_at_ms DESC, id DESC)
    ''',
    'finance_savings_events_no_replace':
        '''
      CREATE TRIGGER finance_savings_events_no_replace BEFORE INSERT ON $savingsEventsTable
      WHEN EXISTS (SELECT 1 FROM $savingsEventsTable WHERE id = NEW.id)
      BEGIN SELECT RAISE(ABORT, 'Savings history is immutable'); END
    ''',
    'finance_savings_events_no_update':
        '''
      CREATE TRIGGER finance_savings_events_no_update BEFORE UPDATE ON $savingsEventsTable
      BEGIN SELECT RAISE(ABORT, 'Savings history is immutable'); END
    ''',
    'finance_savings_events_no_delete':
        '''
      CREATE TRIGGER finance_savings_events_no_delete BEFORE DELETE ON $savingsEventsTable
      BEGIN SELECT RAISE(ABORT, 'Savings history is immutable'); END
    ''',
  };

  static Future<void> addSavingsGoals(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) =>
      _addObjects(db, _savingsSchema, upgrading: upgrading, subject: 'savings');

  static Future<void> addDenominations(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) => _addObjects(
    db,
    {
      'finance_denominations':
          '''CREATE TABLE finance_denominations (
 id INTEGER PRIMARY KEY AUTOINCREMENT,
 kind TEXT NOT NULL CHECK(kind IN ('note','coin')),
 value_paise INTEGER NOT NULL CHECK(typeof(value_paise) = 'integer' AND value_paise BETWEEN 1 AND ${MoneyUtils.maxAbsPaise}),
 UNIQUE(kind,value_paise)
 )''',
    },
    upgrading: upgrading,
    subject: 'addDenominations',
  );
  static Future<void> addCashCounts(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) => _addObjects(
    db,
    {
      'finance_cash_counts':
          '''CREATE TABLE finance_cash_counts(
id INTEGER PRIMARY KEY AUTOINCREMENT,
account_id TEXT NOT NULL REFERENCES finance_accounts(id) ON DELETE RESTRICT,
count_date TEXT NOT NULL CHECK(length(count_date)=10 AND date(count_date,'+0 days') IS NOT NULL AND date(count_date,'+0 days')=count_date),
recorded_at_ms INTEGER NOT NULL,
counted_paise INTEGER NOT NULL CHECK(typeof(counted_paise)='integer' AND counted_paise BETWEEN 0 AND ${MoneyUtils.maxAbsPaise}),
ledger_paise INTEGER NOT NULL CHECK(typeof(ledger_paise)='integer' AND ledger_paise BETWEEN -${MoneyUtils.maxAbsPaise} AND ${MoneyUtils.maxAbsPaise})
)''',
      'finance_cash_lines':
          '''CREATE TABLE finance_cash_lines(
count_id INTEGER NOT NULL REFERENCES finance_cash_counts(id) ON DELETE RESTRICT,
kind TEXT NOT NULL CHECK(kind IN ('note','coin')),
value_paise INTEGER NOT NULL CHECK(typeof(value_paise)='integer' AND value_paise BETWEEN 1 AND ${MoneyUtils.maxAbsPaise}),
quantity INTEGER NOT NULL CHECK(typeof(quantity)='integer' AND quantity BETWEEN 1 AND ${MoneyUtils.maxAbsPaise}),
PRIMARY KEY(count_id,kind,value_paise)
)''',
      'idx_cash_account_date':
          'CREATE INDEX idx_cash_account_date ON finance_cash_counts(account_id,count_date DESC,id DESC)',
    },
    upgrading: upgrading,
    subject: 'addCashCounts',
  );

  // AT-06 (D12, conditionally approved architecture): review inbox
  // structures added additively in schema version 12. No existing table,
  // column or index is altered. Only real, pinned, qualified alerts may
  // ever be admitted here by repository code; synthetic previews are never
  // durable. This sub-step creates the structures only - no writer exists.
  static const _reviewInboxSchema = {
    reviewInboxTable:
        '''
      CREATE TABLE $reviewInboxTable (
        id TEXT NOT NULL PRIMARY KEY
          CHECK (length(trim(id)) > 0),

        source TEXT NOT NULL
          CHECK (
            source IN (
              'com.phonepe.app',
              'com.google.android.apps.nbu.paisa.user',
              'com.sbi.lotusintouch'
            )
          ),

        action TEXT NOT NULL
          CHECK (
            action IN (
              'paid',
              'sent',
              'received',
              'debited',
              'credited',
              'refunded',
              'reversed',
              'transferred'
            )
          ),

        amount_paise INTEGER NOT NULL
          CHECK (
            typeof(amount_paise) = 'integer'
            AND amount_paise BETWEEN
              1 AND ${MoneyUtils.maxAbsPaise}
          ),

        -- SHA-256 lowercase hex delivery identity; raw keys never stored.
        delivery_key TEXT NOT NULL
          CHECK (
            length(delivery_key) = 64
            AND delivery_key GLOB '*[^0-9a-f]*' = 0
          ),

        -- SHA-256 lowercase hex of the parsed event identity.
        content_fingerprint TEXT NOT NULL
          CHECK (
            length(content_fingerprint) = 64
            AND content_fingerprint GLOB '*[^0-9a-f]*' = 0
          ),

        key_reused INTEGER NOT NULL DEFAULT 0
          CHECK (key_reused IN (0, 1)),

        reference TEXT
          CHECK (reference IS NULL OR length(trim(reference)) > 0),

        suffix TEXT
          CHECK (
            suffix IS NULL
            OR (
              length(suffix) = 4
              AND suffix GLOB '[0-9][0-9][0-9][0-9]'
            )
          ),

        party TEXT,

        posted_ms INTEGER
          CHECK (posted_ms IS NULL OR typeof(posted_ms) = 'integer'),

        event_time_ms INTEGER
          CHECK (event_time_ms IS NULL OR typeof(event_time_ms) = 'integer'),

        status TEXT NOT NULL
          CHECK (
            status IN (
              'detected',
              'review_required',
              'duplicate',
              'ignored',
              'recorded'
            )
          ),

        -- Accounts are archived, never deleted; transactions are soft
        -- deleted, so no ON DELETE action can fire in practice.
        account_id TEXT
          REFERENCES $accountsTable(id),

        ledger_id TEXT
          REFERENCES $transactionsTable(id),

        matched_id TEXT,

        recorded_at_ms INTEGER
          CHECK (recorded_at_ms IS NULL OR typeof(recorded_at_ms) = 'integer'),

        created_at_ms INTEGER NOT NULL
          CHECK (typeof(created_at_ms) = 'integer'),

        updated_at_ms INTEGER NOT NULL
          CHECK (typeof(updated_at_ms) = 'integer')
      )
    ''',
    'idx_review_inbox_delivery':
        '''
      CREATE UNIQUE INDEX idx_review_inbox_delivery
      ON $reviewInboxTable (source, delivery_key)
    ''',
    'idx_review_inbox_ledger':
        '''
      CREATE UNIQUE INDEX idx_review_inbox_ledger
      ON $reviewInboxTable (ledger_id)
      WHERE ledger_id IS NOT NULL
    ''',
    'idx_review_inbox_status':
        '''
      CREATE INDEX idx_review_inbox_status
      ON $reviewInboxTable (status, updated_at_ms)
    ''',
    reviewAccountMapTable:
        '''
      CREATE TABLE $reviewAccountMapTable (
        source TEXT NOT NULL
          CHECK (
            source IN (
              'com.phonepe.app',
              'com.google.android.apps.nbu.paisa.user',
              'com.sbi.lotusintouch'
            )
          ),

        suffix TEXT NOT NULL
          CHECK (
            length(suffix) = 4
            AND suffix GLOB '[0-9][0-9][0-9][0-9]'
          ),

        account_id TEXT NOT NULL
          REFERENCES $accountsTable(id) ON DELETE RESTRICT,

        created_at_ms INTEGER NOT NULL
          CHECK (typeof(created_at_ms) = 'integer'),

        updated_at_ms INTEGER NOT NULL
          CHECK (typeof(updated_at_ms) = 'integer'),

        PRIMARY KEY (source, suffix)
      )
    ''',
    reviewDedupTombstonesTable:
        '''
      CREATE TABLE $reviewDedupTombstonesTable (
        source TEXT NOT NULL
          CHECK (
            source IN (
              'com.phonepe.app',
              'com.google.android.apps.nbu.paisa.user',
              'com.sbi.lotusintouch'
            )
          ),

        delivery_key TEXT NOT NULL
          CHECK (
            length(delivery_key) = 64
            AND delivery_key GLOB '*[^0-9a-f]*' = 0
          ),

        recorded_ledger_id TEXT NOT NULL
          REFERENCES $transactionsTable(id),

        recorded_at_ms INTEGER NOT NULL
          CHECK (typeof(recorded_at_ms) = 'integer'),

        PRIMARY KEY (source, delivery_key)
      )
    ''',
  };

  static Future<void> addReviewInbox(
    DatabaseExecutor db, {
    bool upgrading = false,
  }) => _addObjects(
    db,
    _reviewInboxSchema,
    upgrading: upgrading,
    subject: 'review inbox',
  );

  static Future<void> _addObjects(
    DatabaseExecutor db,
    Map<String, String> definitions, {
    required bool upgrading,
    required String subject,
  }) async {
    if (upgrading) {
      final existing = await db.rawQuery(
        'SELECT name, sql FROM sqlite_master '
        'WHERE name IN (${List.filled(definitions.length, '?').join(', ')})',
        definitions.keys.toList(),
      );
      if (existing.isNotEmpty) {
        if (existing.length != definitions.length ||
            existing.any(
              (row) =>
                  _normalizedSql(row['sql'] as String?) !=
                  _normalizedSql(definitions[row['name']]),
            )) {
          throw StateError('The Finance $subject schema is incomplete.');
        }
        return;
      }
    }
    for (final definition in definitions.values) {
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
