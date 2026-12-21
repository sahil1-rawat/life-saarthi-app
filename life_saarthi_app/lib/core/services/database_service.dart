import 'dart:async';
import 'dart:convert';

import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseService {
  DatabaseService.forUser(String userId)
    : _fileName = _userDatabaseName(userId);

  final String _fileName;

  Future<Database>? _databaseFuture;
  Future<void>? _closeFuture;
  static const int _databaseVersion = 12;
  bool _isClosed = false;
  int _activeOperations = 0;

  Completer<void>? _operationsDrained;
  static String _userDatabaseName(String userId) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(userId)) {
      throw ArgumentError('Invalid user ID.');
    }

    return 'life_saarthi_$userId.db';
  }

  Future<T> runOperation<T>(Future<T> Function(Database db) operation) async {
    if (_isClosed) {
      throw StateError('Database session is closed.');
    }

    _activeOperations++;

    try {
      final db = await database;

      return await operation(db);
    } finally {
      _activeOperations--;

      if (_activeOperations == 0) {
        final drained = _operationsDrained;

        _operationsDrained = null;

        drained?.complete();
      }
    }
  }

  Future<Database> get database async {
    if (_isClosed) {
      throw StateError('Database session is closed.');
    }

    return _databaseFuture ??= _initDatabase();
  }

  Future<Database> _initDatabase() async {
    try {
      final databasePath = await getDatabasesPath();

      final path = join(databasePath, _fileName);

      return await openDatabase(
        path,
        version: _databaseVersion,
        singleInstance: false,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
        onDowngrade: (_, _, _) {
          throw StateError(
            'This database requires a newer version of Life Saarthi.',
          );
        },
      );
    } catch (_) {
      _databaseFuture = null;
      rethrow;
    }
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> close() {
    return _closeFuture ??= _closeDatabase();
  }

  Future<void> _closeDatabase() async {
    _isClosed = true;

    // Wait for accepted operations to finish.
    if (_activeOperations > 0) {
      final drained = _operationsDrained ??= Completer<void>();

      await drained.future;
    }

    final databaseFuture = _databaseFuture;

    if (databaseFuture == null) return;

    final Database db;

    try {
      db = await databaseFuture;
    } catch (_) {
      return;
    }

    await db.close();

    _databaseFuture = null;
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createTasksTable(db);

    await _createSyncTables(db);
    await _createDeltaSyncTables(db);

    // Version 6: Finance Module foundation.
    await FinanceSchema.createTables(db);
    await FinanceSchema.addTransactionTrash(db);
    await FinanceSchema.addBudgets(db);
    await FinanceSchema.addSavingsGoals(db);
    await FinanceSchema.addDenominations(db);
    await FinanceSchema.addCashCounts(db);

    // Version 12: AT-06 review inbox structures (additive, D12).
    await FinanceSchema.addReviewInbox(db);
  }

  Future<void> _createTasksTable(Database db) async {
    await db.execute('''
      CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        priority TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        due_date TEXT,
        completed_at TEXT
      )
    ''');
  }

  // NEW: Local synchronization tables.
  Future<void> _createSyncTables(Database db) async {
    await db.execute('''
      CREATE TABLE task_sync_metadata (
        task_id TEXT NOT NULL PRIMARY KEY,

        cloud_revision INTEGER NOT NULL DEFAULT 0
          CHECK (cloud_revision >= 0),

        cloud_updated_at TEXT,

        cloud_mutation_id TEXT,

        is_deleted INTEGER NOT NULL DEFAULT 0
          CHECK (is_deleted IN (0, 1))
      )
    ''');

    await db.execute('''
      CREATE TABLE task_sync_outbox (
        sequence_id INTEGER PRIMARY KEY AUTOINCREMENT,

        mutation_id TEXT NOT NULL UNIQUE,

        task_id TEXT NOT NULL,

        operation TEXT NOT NULL
          CHECK (operation IN ('upsert', 'delete')),

        payload TEXT,

        base_revision INTEGER
          CHECK (base_revision >= 0),

        status TEXT NOT NULL DEFAULT 'pending'
          CHECK (
            status IN ('pending', 'in_flight', 'conflict')
          ),

        created_at TEXT NOT NULL,

        retry_count INTEGER NOT NULL DEFAULT 0
          CHECK (retry_count >= 0),

        last_error TEXT,

        CHECK (
          (operation = 'upsert' AND payload IS NOT NULL)
          OR
          (operation = 'delete' AND payload IS NULL)
        )
      )
    ''');

    // Improve pending operation lookup.
    await db.execute('''
      CREATE INDEX idx_task_outbox_status_sequence
      ON task_sync_outbox (status, sequence_id)
    ''');

    // Improve per-task operation lookup.
    await db.execute('''
      CREATE INDEX idx_task_outbox_task_id
      ON task_sync_outbox (task_id)
    ''');
  }

  // Version 5 is additive: never rebuild the existing task or outbox tables.
  Future<void> _createDeltaSyncTables(Database db) async {
    await db.execute('''
      CREATE TABLE task_sync_pull_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        checkpoint_seconds INTEGER,
        checkpoint_nanos INTEGER CHECK (checkpoint_nanos BETWEEN 0 AND 999999999),
        last_full_scan_ms INTEGER,
        CHECK ((checkpoint_seconds IS NULL) = (checkpoint_nanos IS NULL))
      )
    ''');
    await db.execute('''
      CREATE TABLE task_sync_deferred (
        task_id TEXT PRIMARY KEY NOT NULL
      )
    ''');
  }

  // NEW: Queue existing tasks for initial cloud upload.
  Future<void> _queueExistingTasks(Database db) async {
    final rows = await db.query('tasks');

    if (rows.isEmpty) return;

    final queuedAt = DateTime.now().toUtc().toIso8601String();

    final batch = db.batch();

    for (final row in rows) {
      final taskId = row['id'] as String;

      batch.insert('task_sync_metadata', {
        'task_id': taskId,
        'cloud_revision': 0,
        'is_deleted': 0,
      });

      // Generate a unique mutation identifier.
      final mutationRows = await db.rawQuery(
        'SELECT lower(hex(randomblob(16))) AS mutation_id',
      );

      final mutationId = mutationRows.first['mutation_id'] as String;

      batch.insert('task_sync_outbox', {
        'mutation_id': mutationId,
        'task_id': taskId,
        'operation': 'upsert',
        'payload': jsonEncode(row),
        'base_revision': 0,
        'status': 'pending',
        'created_at': queuedAt,
        'retry_count': 0,
      });
    }

    await batch.commit(noResult: true);
  }

  Future<void> _reconcileInitialTaskOutbox(Database db) async {
    // This reconciliation is only safe before the
    // first cloud synchronization.

    final syncedRows = await db.rawQuery('''
    SELECT COUNT(*) AS total
    FROM task_sync_metadata
    WHERE cloud_revision != 0
      OR cloud_updated_at IS NOT NULL
      OR cloud_mutation_id IS NOT NULL
      OR is_deleted != 0
  ''');

    final syncedCount = syncedRows.first['total'] as int;

    final unsafeRows = await db.rawQuery('''
    SELECT COUNT(*) AS total
    FROM task_sync_outbox
    WHERE status != 'pending'
      OR retry_count != 0
      OR last_error IS NOT NULL
      OR (
        base_revision IS NOT NULL
        AND base_revision != 0
      )
  ''');

    final unsafeCount = unsafeRows.first['total'] as int;

    if (syncedCount > 0 || unsafeCount > 0) {
      throw StateError(
        'Initial outbox reconciliation is unsafe '
        'after cloud synchronization has started.',
      );
    }

    // Remove outdated initial synchronization entries.
    await db.delete('task_sync_outbox');

    // Remove unsynchronized metadata.
    await db.delete('task_sync_metadata');

    // Rebuild the initial queue using current tasks.
    await _queueExistingTasks(db);

    // Verify reconciliation invariants.
    final taskRows = await db.rawQuery('SELECT COUNT(*) AS total FROM tasks');

    final metadataRows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM task_sync_metadata',
    );

    final outboxRows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM task_sync_outbox',
    );

    final taskCount = taskRows.first['total'] as int;

    final metadataCount = metadataRows.first['total'] as int;

    final outboxCount = outboxRows.first['total'] as int;

    if (taskCount != metadataCount || taskCount != outboxCount) {
      throw StateError('Initial task reconciliation failed.');
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Version 1 -> 2
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE tasks ADD COLUMN completed_at TEXT');
    }

    // Version 2 -> 3
    if (oldVersion < 3) {
      await _createSyncTables(db);
    }

    // Version 3 -> 4
    if (oldVersion < 4) {
      await _reconcileInitialTaskOutbox(db);
    }

    // Version 4 -> 5
    if (oldVersion < 5) {
      await _createDeltaSyncTables(db);
    }

    // Version 5 -> 6
    if (oldVersion < 6) {
      await FinanceSchema.createTables(db);
    }

    if (oldVersion < 7 && newVersion >= 7) {
      await FinanceSchema.addTransactionTrash(db, upgrading: true);
    }
    if (oldVersion < 8 && newVersion >= 8) {
      await FinanceSchema.addBudgets(db, upgrading: true);
    }
    if (oldVersion < 9 && newVersion >= 9) {
      await FinanceSchema.addSavingsGoals(db, upgrading: true);
    }
    if (oldVersion < 10 && newVersion >= 10) {
      await FinanceSchema.addDenominations(db, upgrading: true);
    }
    if (oldVersion < 11 && newVersion >= 11) {
      await FinanceSchema.addCashCounts(db, upgrading: true);
    }

    // Version 11 -> 12: AT-06 review inbox structures (additive, D12).
    if (oldVersion < 12 && newVersion >= 12) {
      await FinanceSchema.addReviewInbox(db, upgrading: true);
    }
  }
}
