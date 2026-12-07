import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/services/database_service.dart';
import '../models/cloud_task_record.dart';
import '../models/task_cloud_page.dart';
import '../repositories/task_cloud_apply_repository.dart';

typedef TaskPageFetcher =
    Future<TaskCloudPage> Function({
      Timestamp? fromInclusive,
      TaskCloudCursor? after,
      required int pageSize,
    });

/// One instance per authenticated SQLite session. Called by the existing
/// single-flight sync engine only; never starts a timer or background job.
class TaskDeltaPullService {
  TaskDeltaPullService({
    required DatabaseService databaseService,
    required TaskCloudApplyRepository cloudApplyRepository,
    required TaskPageFetcher fetchPage,
    required Future<CloudTaskRecord?> Function(String) fetchTask,
    DateTime Function()? now,
    Duration Function()? elapsed,
    int pageSize = 100,
  }) : _databaseService = databaseService,
       _cloudApplyRepository = cloudApplyRepository,
       _fetchPage = fetchPage,
       _fetchTask = fetchTask,
       _now = now ?? DateTime.now,
       _elapsed = elapsed ?? _monotonicClock(),
       _pageSize = pageSize {
    if (pageSize < 1 || pageSize > 500) {
      throw ArgumentError.value(pageSize, 'pageSize');
    }
  }

  static const automaticCooldown = Duration(seconds: 60);
  static const fullReconciliationInterval = Duration(days: 7);
  // Replay the last second, including all records at the boundary timestamp.
  static const overlapSeconds = 1;

  final DatabaseService _databaseService;
  final TaskCloudApplyRepository _cloudApplyRepository;
  final TaskPageFetcher _fetchPage;
  final Future<CloudTaskRecord?> Function(String) _fetchTask;
  final DateTime Function() _now;
  final Duration Function() _elapsed;
  final int _pageSize;

  Duration? _lastSuccess;
  bool _previousPullFailed = false;

  static Duration Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  /// Null means no pull was performed (cooldown or session stopped).
  /// A partial failure leaves the old checkpoint intact. Already applied
  /// pages are safe to replay and their deferred IDs remain durable.
  Future<CloudApplyResult?> pull({
    required bool force,
    required bool Function() isActive,
  }) async {
    if (!isActive()) return null;
    final db = await _databaseService.database;
    final state = await db.query('task_sync_pull_state', where: 'id = 1');
    final row = state.isEmpty ? null : state.single;
    final seconds = row?['checkpoint_seconds'] as int?;
    final nanos = row?['checkpoint_nanos'] as int?;
    if ((seconds == null) != (nanos == null)) {
      throw StateError('Incomplete task pull checkpoint.');
    }
    final checkpoint = seconds == null ? null : Timestamp(seconds, nanos!);
    final lastFullMs = row?['last_full_scan_ms'] as int?;
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final fullDue =
        lastFullMs == null ||
        nowMs < lastFullMs ||
        nowMs - lastFullMs >= fullReconciliationInterval.inMilliseconds;
    final readyBefore = await _readyDeferredIds(db);
    if (!isActive()) return null;
    final lastSuccess = _lastSuccess;
    if (!force &&
        !fullDue &&
        !_previousPullFailed &&
        readyBefore.isEmpty &&
        lastSuccess != null &&
        _elapsed() - lastSuccess < automaticCooldown) {
      return null;
    }

    _previousPullFailed = true;
    final from = fullDue || checkpoint == null
        ? null
        : Timestamp(
            checkpoint.seconds - overlapSeconds,
            checkpoint.nanoseconds,
          );
    Timestamp? newest = fullDue ? null : checkpoint;
    TaskCloudCursor? after;
    var total = const CloudApplyResult(
      inserted: 0,
      updated: 0,
      deleted: 0,
      unchanged: 0,
      stale: 0,
      deferred: 0,
    );

    while (true) {
      if (!isActive()) return null;
      final page = await _fetchPage(
        fromInclusive: from,
        after: after,
        pageSize: _pageSize,
      );
      if (!isActive()) return null;
      if (page.records.isEmpty) {
        if (page.lastCursor != null) {
          throw StateError('Empty cloud page has a cursor.');
        }
        break;
      }
      final cursor = page.lastCursor;
      if (cursor == null ||
          page.records.length > _pageSize ||
          cursor.id != page.records.last.id) {
        throw StateError('Invalid cloud page.');
      }
      if (after != null) {
        final order = compareTaskTimestamps(cursor.updatedAt, after.updatedAt);
        if (order < 0 || (order == 0 && cursor.id.compareTo(after.id) <= 0)) {
          throw StateError('Cloud pagination did not advance.');
        }
      }
      final applied = await _cloudApplyRepository.applyRecords(
        page.records,
        trackDeferred: true,
      );
      total = _add(total, applied);
      final previousNewest = newest;
      if (previousNewest == null ||
          compareTaskTimestamps(cursor.updatedAt, previousNewest) > 0) {
        newest = cursor.updatedAt;
      }
      after = cursor;
      if (page.records.length < _pageSize) break;
    }

    // A record skipped because of an outbox entry is not forgotten when the
    // checkpoint advances. Re-read it once the local chain is clear.
    for (final id in await _readyDeferredIds(db)) {
      if (!isActive()) return null;
      final record = await _fetchTask(id);
      if (!isActive()) return null;
      if (record == null || record.id != id) {
        throw StateError('Deferred cloud task missing or mismatched.');
      }
      total = _add(
        total,
        await _cloudApplyRepository.applyRecords([record], trackDeferred: true),
      );
    }
    if (!isActive()) return null;

    // Commit only after every page and ready deferred fetch succeeded.
    // Each page's task and deferred state were already committed together.
    await db.insert('task_sync_pull_state', {
      'id': 1,
      'checkpoint_seconds': newest?.seconds,
      'checkpoint_nanos': newest?.nanoseconds,
      'last_full_scan_ms': fullDue ? nowMs : lastFullMs,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (!isActive()) return null;
    _lastSuccess = _elapsed();
    _previousPullFailed = false;
    return total;
  }

  Future<List<String>> _readyDeferredIds(Database db) async {
    final rows = await db.rawQuery('''
      SELECT deferred.task_id
      FROM task_sync_deferred AS deferred
      WHERE NOT EXISTS (
        SELECT 1 FROM task_sync_outbox AS pending
        WHERE pending.task_id = deferred.task_id
      )
      ORDER BY deferred.task_id
    ''');
    return rows.map((row) => row['task_id'] as String).toList(growable: false);
  }

  CloudApplyResult _add(CloudApplyResult a, CloudApplyResult b) =>
      CloudApplyResult(
        inserted: a.inserted + b.inserted,
        updated: a.updated + b.updated,
        deleted: a.deleted + b.deleted,
        unchanged: a.unchanged + b.unchanged,
        stale: a.stale + b.stale,
        deferred: a.deferred + b.deferred,
      );
}
