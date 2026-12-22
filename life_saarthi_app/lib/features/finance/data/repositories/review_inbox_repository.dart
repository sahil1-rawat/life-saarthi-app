import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/services/database_service.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../../utils/sha256_utils.dart';
import '../database/finance_schema.dart';
import '../models/finance_enums.dart';
import '../models/finance_transaction.dart';
import '../models/review_admission.dart';
import '../models/review_inbox_entry.dart';
import '../models/review_inbox_error.dart';
import 'finance_transaction_repository.dart';

/// One bounded retention pass result (counts of rows acted on).
typedef ReviewRetentionSweep = ({
  int recordedExpired,
  int unresolvedExpired,
  int tombstonesExpired,
});

/// One persisted (source, suffix) account mapping (review table only —
/// never ledger data). Mappings outlive individual inbox rows, which the
/// retention policy expires.
typedef ReviewAccountMapping = ({
  String source,
  String suffix,
  String accountId,
  DateTime createdAt,
  DateTime updatedAt,
});

/// Durable review-inbox repository (AT-06 sub-step 3 Phase 3B, D12).
///
/// Persists only minimized parsed fields and SHA-256 hashes — never raw
/// notification content (proposal section 11.4). Admission is idempotent
/// by delivery identity plus content fingerprint, so replayed drain
/// batches and restarts lose nothing committed and duplicate nothing that
/// was not (section 6.2). Recording is claim-first, explicitly
/// user-confirmed, and commits atomically with the ledger entry in one
/// transaction (section 8.2): a torn state is impossible and concurrent
/// confirmations resolve to exactly one ledger entry. Cleanup (retention
/// sweep, purge) never touches ledger entries.
///
/// No production wiring exists yet (sub-step 4); the feature gate and the
/// transient pilot are untouched. Host test databases only.
class ReviewInboxRepository {
  ReviewInboxRepository({
    required DatabaseService databaseService,
    required FinanceTransactionRepository transactions,
    DateTime Function()? clock,
    bool Function()? isSessionClosing,
  }) : _databaseService = databaseService,
       _transactions = transactions,
       _clock = clock ?? DateTime.now,
       _isSessionClosing = isSessionClosing;

  static const _inbox = FinanceSchema.reviewInboxTable;
  static const _mappings = FinanceSchema.reviewAccountMapTable;
  static const _tombstones = FinanceSchema.reviewDedupTombstonesTable;
  static const _ledger = FinanceSchema.transactionsTable;
  static const _accounts = FinanceSchema.accountsTable;

  // Owner-approved retention constants (D12 decisions): unresolved inbox
  // rows expire 30 days after their last update, recorded evidence 90
  // days after recording, and tombstones 120 days after recording. A row
  // expires when its age reaches the constant (inclusive boundary).
  static const unresolvedRetention = Duration(days: 30);
  static const recordedRetention = Duration(days: 90);
  static const tombstoneRetention = Duration(days: 120);

  // Bounded sweep batch (proposal section 11.2). SQLite lacks DELETE
  // LIMIT, so each class selects ids first, then deletes — bounded by
  // construction and atomic inside the sweep transaction.
  static const _sweepLimit = 200;

  // Default refund/reversal suggestion window: the 7 local days ending on
  // the event day (D12 decision 3). Older originals are found through an
  // explicit manual range, never silently.
  static const suggestionWindowDays = 7;

  // Canonical identity fields are NUL-separated; NUL cannot occur in the
  // minimized parsed fields, and building it via fromCharCode keeps this
  // source file plain ASCII.
  static final String _nul = String.fromCharCode(0);

  static final RegExp _hexKey = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _suffixPattern = RegExp(r'^[0-9]{4}$');

  final DatabaseService _databaseService;
  final FinanceTransactionRepository _transactions;
  final DateTime Function() _clock;
  final bool Function()? _isSessionClosing;

  // ==========================================
  // ADMISSION (PROPOSAL SECTION 6)
  // ==========================================

  /// Admits a drained batch in one transaction. Every alert is validated
  /// against the fail-closed contract before any write: a malformed alert
  /// rejects the whole batch with [ReviewInboxIssue.invalidAdmission] and
  /// nothing is persisted, so synthetic previews are never durable.
  /// Returns the resulting entries in input order.
  Future<List<ReviewInboxEntry>> admit(List<ReviewAdmission> alerts) async {
    if (alerts.isEmpty) return Future.value(const <ReviewInboxEntry>[]);
    for (final alert in alerts) {
      _requireValidAdmission(alert);
    }
    return _runOperation(
      (db) => db.transaction((txn) async {
        final ids = <String>[];
        for (final alert in alerts) {
          ids.add(await _admitOne(txn, alert));
        }
        return _readEntries(txn, ids);
      }),
    );
  }

  Future<String> _admitOne(Transaction txn, ReviewAdmission alert) async {
    final now = _clock();
    final fingerprint = _fingerprintOf(alert);

    // Section 6.2 step 2: a tombstone hit yields a duplicate row with no
    // match; it cannot be recorded again (duplicate protection after
    // evidence expiry or purge).
    if (await _findTombstone(txn, alert.source, alert.deliveryKey) != null) {
      final id = const Uuid().v4();
      await _insertRow(
        txn,
        id,
        alert,
        fingerprint,
        status: ReviewInboxStatus.duplicate,
        now: now,
      );
      return id;
    }

    final existing = await _findByDelivery(
      txn,
      alert.source,
      alert.deliveryKey,
    );
    if (existing != null) {
      if (existing['content_fingerprint'] == fingerprint) {
        // Section 6.2 step 3: same content — update times only; never
        // overwrite operator state (status, account, link, match).
        await _updateTimes(txn, existing['id'] as String, alert, now);
        return existing['id'] as String;
      }
      // Section 6.3: notification key reuse — a second, independently
      // reviewable row with the extended identity. The raw notification
      // key never crosses this boundary, so the extended identity is
      // derived from the stored delivery identity (deterministic,
      // source-scoped, restart-stable, collision-resistant).
      final reusedKey = _reusedKeyOf(alert.deliveryKey, fingerprint);
      final reused = await _findByDelivery(txn, alert.source, reusedKey);
      if (reused != null) {
        await _updateTimes(txn, reused['id'] as String, alert, now);
        return reused['id'] as String;
      }
      final id = const Uuid().v4();
      await _insertRow(
        txn,
        id,
        alert,
        fingerprint,
        status: ReviewInboxStatus.reviewRequired,
        now: now,
        deliveryKey: reusedKey,
        keyReused: true,
      );
      return id;
    }

    // Section 6.2 step 4: a fresh row. Mapping revalidation (sections 3.2
    // and 9): the mapped account must still exist and be non-archived.
    final accountId = await _resolveMappedAccount(
      txn,
      alert.source,
      alert.suffix,
    );
    var status = ReviewInboxStatus.reviewRequired;
    if (accountId != null && ReviewAdmission.isOrdinary(alert.action)) {
      status = ReviewInboxStatus.detected;
    }
    String? matchedId;

    // Section 7 bullet 2 (pilot parity): same-reference matching on the
    // same source. Compatible rows on the mapped account flag a suggested
    // duplicate; anything else sharing the reference needs review. Both
    // rows stay visible — this is never a merge.
    if (alert.reference != null) {
      final related = await txn.query(
        _inbox,
        where: 'source = ? AND reference = ?',
        whereArgs: [alert.source, alert.reference],
      );
      var conflict = false;
      String? duplicateId;
      for (final row in related) {
        final prior = ReviewInboxEntry.fromMap(row);
        final compatible =
            alert.suffix != null &&
            prior.suffix == alert.suffix &&
            prior.amountPaise == alert.amountPaise &&
            ReviewAdmission.isOrdinary(prior.action) &&
            _directionOf(prior.action) == _directionOf(alert.action) &&
            accountId != null &&
            prior.accountId == accountId;
        if (compatible) {
          duplicateId ??= prior.id;
        } else {
          conflict = true;
        }
      }
      if (conflict) {
        status = ReviewInboxStatus.reviewRequired;
      } else if (duplicateId != null) {
        status = ReviewInboxStatus.duplicate;
        matchedId = duplicateId;
      }
    }

    final id = const Uuid().v4();
    var entry = ReviewInboxEntry(
      id: id,
      source: alert.source,
      action: alert.action,
      amountPaise: alert.amountPaise,
      deliveryKey: alert.deliveryKey,
      contentFingerprint: fingerprint,
      keyReused: false,
      status: status,
      createdAt: now,
      updatedAt: now,
      reference: alert.reference,
      suffix: alert.suffix,
      party: alert.party,
      posted: alert.posted,
      eventTime: alert.eventTime,
      accountId: accountId,
      matchedId: matchedId,
    );

    // Section 7 bullet 4: a debit on one source and a matching credit on
    // another (same reference/amount/local day) is a possible internal
    // transfer. Both sides go to review_required and ordinary recording
    // stays blocked until the operator resolves them. Recorded and
    // ignored rows are never flipped.
    final counterpart = await _findInternalTransferCounterpart(txn, entry);
    if (counterpart != null) {
      entry = ReviewInboxEntry(
        id: entry.id,
        source: entry.source,
        action: entry.action,
        amountPaise: entry.amountPaise,
        deliveryKey: entry.deliveryKey,
        contentFingerprint: entry.contentFingerprint,
        keyReused: entry.keyReused,
        status: ReviewInboxStatus.reviewRequired,
        createdAt: entry.createdAt,
        updatedAt: entry.updatedAt,
        reference: entry.reference,
        suffix: entry.suffix,
        party: entry.party,
        posted: entry.posted,
        eventTime: entry.eventTime,
        accountId: entry.accountId,
        matchedId: counterpart.id,
      );
      await txn.update(
        _inbox,
        {
          'status': ReviewInboxStatus.reviewRequired.wire,
          'matched_id': id,
          'updated_at_ms': now.millisecondsSinceEpoch,
        },
        where:
            "id = ? AND status IN ('detected', 'review_required', "
            "'duplicate')",
        whereArgs: [counterpart.id],
      );
    }

    await _insertRow(
      txn,
      entry.id,
      alert,
      fingerprint,
      status: entry.status,
      now: now,
      accountId: entry.accountId,
      matchedId: entry.matchedId,
    );
    return entry.id;
  }

  static Future<void> _insertRow(
    Transaction txn,
    String id,
    ReviewAdmission alert,
    String fingerprint, {
    required ReviewInboxStatus status,
    required DateTime now,
    String? deliveryKey,
    bool keyReused = false,
    String? accountId,
    String? matchedId,
  }) async {
    await txn.insert(_inbox, {
      'id': id,
      'source': alert.source,
      'action': alert.action,
      'amount_paise': alert.amountPaise,
      'delivery_key': deliveryKey ?? alert.deliveryKey,
      'content_fingerprint': fingerprint,
      'key_reused': keyReused ? 1 : 0,
      'reference': alert.reference,
      'suffix': alert.suffix,
      'party': alert.party,
      'posted_ms': alert.posted.millisecondsSinceEpoch,
      'event_time_ms': alert.eventTime?.millisecondsSinceEpoch,
      'status': status.wire,
      'account_id': accountId,
      'ledger_id': null,
      'matched_id': matchedId,
      'recorded_at_ms': null,
      'created_at_ms': now.millisecondsSinceEpoch,
      'updated_at_ms': now.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.abort);
  }

  static Future<void> _updateTimes(
    Transaction txn,
    String id,
    ReviewAdmission alert,
    DateTime now,
  ) => txn.update(
    _inbox,
    {
      'posted_ms': alert.posted.millisecondsSinceEpoch,
      'event_time_ms': alert.eventTime?.millisecondsSinceEpoch,
      'updated_at_ms': now.millisecondsSinceEpoch,
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  static void _requireValidAdmission(ReviewAdmission alert) {
    if (!ReviewAdmission.allowedSources.contains(alert.source) ||
        !ReviewAdmission.allowedActions.contains(alert.action) ||
        alert.amountPaise < 1 ||
        alert.amountPaise > MoneyUtils.maxAbsPaise ||
        !_hexKey.hasMatch(alert.deliveryKey) ||
        (alert.reference != null && alert.reference!.trim().isEmpty) ||
        (alert.suffix != null && !_suffixPattern.hasMatch(alert.suffix!))) {
      throw const ReviewInboxError(ReviewInboxIssue.invalidAdmission);
    }
  }

  /// SHA-256 of the version-tagged parsed event identity, NUL-separated.
  /// Times are excluded: a re-post with updated times never changes
  /// identity, while substantive content changes (action, amount,
  /// reference, suffix, party) do (proposal section 6.3).
  static String _fingerprintOf(ReviewAdmission alert) =>
      Sha256Utils.hexOfString(
        'life-saarthi-review-fingerprint-v1$_nul${alert.source}$_nul'
        '${alert.action}$_nul${alert.amountPaise}$_nul'
        '${alert.reference ?? ''}$_nul${alert.suffix ?? ''}$_nul'
        '${alert.party ?? ''}',
      );

  /// Extended identity for a reused notification key, NUL-separated. The
  /// proposal's section 6.3 formula hashes the raw key; the raw key never
  /// crosses the native boundary by design, so the derivation uses the
  /// stored delivery identity — deterministic, source-scoped and
  /// restart-stable all the same. Recorded in the development log for
  /// owner review.
  static String _reusedKeyOf(String deliveryKey, String fingerprint) =>
      Sha256Utils.hexOfString('$deliveryKey$_nul$fingerprint');

  static String? _directionOf(String action) {
    if (!ReviewAdmission.isOrdinary(action)) return null;
    return ReviewAdmission.isCredit(action) ? 'credit' : 'debit';
  }

  static DateTime _localDayOf(ReviewInboxEntry entry) =>
      FinanceDateUtils.localDate(entry.time);

  // ==========================================
  // INBOX READS (DERIVED LINK STATES, SECTION 5.3)
  // ==========================================

  /// Reads inbox rows newest-first with derived link states from the
  /// linked-ledger join. Bounded; filters are explicit.
  Future<List<ReviewInboxEntry>> getInbox({
    ReviewInboxStatus? status,
    String? source,
    String? accountId,
    int limit = 100,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 200, 'limit');
    return _runOperation((db) async {
      final conditions = <String>[];
      final arguments = <Object>[];
      if (status != null) {
        conditions.add('ri.status = ?');
        arguments.add(status.wire);
      }
      if (source != null) {
        conditions.add('ri.source = ?');
        arguments.add(source);
      }
      if (accountId != null) {
        conditions.add('ri.account_id = ?');
        arguments.add(accountId);
      }
      final rows = await db.rawQuery(
        'SELECT ri.*, lt.deleted_at_ms AS linked_deleted_ms, '
        'lt.updated_at_ms AS linked_updated_ms '
        'FROM $_inbox ri '
        'LEFT JOIN $_ledger lt ON lt.id = ri.ledger_id '
        '${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')} '}'
        'ORDER BY ri.created_at_ms DESC, ri.id DESC '
        'LIMIT ?',
        [...arguments, limit],
      );
      return rows.map(_entryFromRow).toList();
    });
  }

  static ReviewInboxEntry _entryFromRow(Map<String, Object?> row) =>
      ReviewInboxEntry.fromMap(
        row,
        linkedDeletedAtMs: row['linked_deleted_ms'] as int?,
        linkedUpdatedAtMs: row['linked_updated_ms'] as int?,
      );

  static Future<List<ReviewInboxEntry>> _readEntries(
    Transaction txn,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const <ReviewInboxEntry>[];
    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = await txn.rawQuery(
      'SELECT ri.*, lt.deleted_at_ms AS linked_deleted_ms, '
      'lt.updated_at_ms AS linked_updated_ms '
      'FROM $_inbox ri '
      'LEFT JOIN $_ledger lt ON lt.id = ri.ledger_id '
      'WHERE ri.id IN ($placeholders)',
      ids,
    );
    final byId = {
      for (final row in rows) row['id'] as String: _entryFromRow(row),
    };
    return <ReviewInboxEntry>[
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  static Future<ReviewInboxEntry?> _readOne(Transaction txn, String id) async {
    final entries = await _readEntries(txn, [id]);
    return entries.singleOrNull;
  }

  static Future<Map<String, Object?>?> _findByDelivery(
    Transaction txn,
    String source,
    String deliveryKey,
  ) async {
    final rows = await txn.query(
      _inbox,
      where: 'source = ? AND delivery_key = ?',
      whereArgs: [source, deliveryKey],
      limit: 1,
    );
    return rows.singleOrNull;
  }

  static Future<Map<String, Object?>?> _findTombstone(
    Transaction txn,
    String source,
    String deliveryKey,
  ) async {
    final rows = await txn.query(
      _tombstones,
      where: 'source = ? AND delivery_key = ?',
      whereArgs: [source, deliveryKey],
      limit: 1,
    );
    return rows.singleOrNull;
  }

  /// Mapping revalidation (sections 3.2 and 9): returns the mapped
  /// account only when it still exists and is non-archived.
  static Future<String?> _resolveMappedAccount(
    Transaction txn,
    String source,
    String? suffix,
  ) async {
    if (suffix == null) return null;
    final mappings = await txn.query(
      _mappings,
      columns: ['account_id'],
      where: 'source = ? AND suffix = ?',
      whereArgs: [source, suffix],
      limit: 1,
    );
    if (mappings.isEmpty) return null;
    final accountId = mappings.single['account_id'] as String;
    final accounts = await txn.query(
      _accounts,
      columns: ['is_archived'],
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (accounts.isEmpty) return null;
    return (accounts.single['is_archived'] as int) == 0 ? accountId : null;
  }

  // ==========================================
  // MAPPING (PROPOSAL SECTIONS 3.2 AND 9)
  // ==========================================

  /// Explicit operator mapping action. The unique-last-four guard is
  /// enforced at repository level: the chosen account must exist and be
  /// non-archived, and (source, suffix) is the mapping's unique key. The
  /// "exactly one non-archived account matches the suffix" assertion is
  /// operator-owned — accounts store no digits to verify against.
  /// Mirrors the pilot's post-mapping re-evaluation: compatible
  /// same-reference entries on the same account make this a suggested
  /// duplicate; otherwise review is needed. Recorded and ignored entries
  /// are never silently rewritten (they must be re-reviewed first).
  Future<ReviewInboxEntry> mapAccount(String entryId, String accountId) async {
    _requireNonblankId(entryId, 'entryId');
    _requireNonblankId(accountId, 'accountId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final entry = ReviewInboxEntry.fromMap(row);
        if (entry.status == ReviewInboxStatus.recorded ||
            entry.status == ReviewInboxStatus.ignored) {
          throw const ReviewInboxError(ReviewInboxIssue.invalidState);
        }
        final account = await _findLedgerRow(txn, _accounts, accountId);
        if (account == null) {
          throw const ReviewInboxError(ReviewInboxIssue.accountMissing);
        }
        if ((account['is_archived'] as int) != 0) {
          throw const ReviewInboxError(ReviewInboxIssue.accountArchived);
        }
        final now = _clock();
        final suffix = entry.suffix;
        if (suffix != null) {
          await txn.insert(_mappings, {
            'source': entry.source,
            'suffix': suffix,
            'account_id': accountId,
            'created_at_ms': now.millisecondsSinceEpoch,
            'updated_at_ms': now.millisecondsSinceEpoch,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        var status = ReviewInboxStatus.reviewRequired;
        String? matchedId;
        if (entry.reference != null) {
          final related = await txn.query(
            _inbox,
            where: 'reference = ? AND id != ? AND account_id = ?',
            whereArgs: [entry.reference, entryId, accountId],
          );
          final compatible =
              related.isNotEmpty &&
              related.every(
                (other) =>
                    other['amount_paise'] == entry.amountPaise &&
                    ReviewAdmission.isOrdinary(other['action'] as String) &&
                    _directionOf(other['action'] as String) ==
                        _directionOf(entry.action) &&
                    other['suffix'] == entry.suffix,
              );
          if (compatible) {
            status = ReviewInboxStatus.duplicate;
            matchedId = related.first['id'] as String;
          }
        }
        await txn.update(
          _inbox,
          {
            'account_id': accountId,
            'status': status.wire,
            'matched_id': matchedId,
            'updated_at_ms': now.millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [entryId],
        );
        return (await _readOne(txn, entryId))!;
      }),
    );
  }

  /// Removes the (source, suffix) mapping; future admissions for that
  /// suffix are unmapped (section 3.2). Existing entries are untouched.
  Future<void> removeAccountMapping(String entryId) async {
    _requireNonblankId(entryId, 'entryId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final suffix = row['suffix'] as String?;
        if (suffix == null) return;
        await txn.delete(
          _mappings,
          where: 'source = ? AND suffix = ?',
          whereArgs: [row['source'], suffix],
        );
      }),
    );
  }

  /// Read-only view of the persisted (source, suffix) account mappings for
  /// the review settings control (AT-06 sub-step 5). Reads the mapping
  /// table directly because mappings outlive individual inbox rows. Never
  /// returns ledger data.
  Future<List<ReviewAccountMapping>> getAccountMappings() async {
    return _runOperation((db) async {
      final rows = await db.query(_mappings, orderBy: 'source ASC, suffix ASC');
      return rows
          .map(
            (row) => (
              source: row['source'] as String,
              suffix: row['suffix'] as String,
              accountId: row['account_id'] as String,
              createdAt: DateTime.fromMillisecondsSinceEpoch(
                row['created_at_ms'] as int,
                isUtc: true,
              ),
              updatedAt: DateTime.fromMillisecondsSinceEpoch(
                row['updated_at_ms'] as int,
                isUtc: true,
              ),
            ),
          )
          .toList();
    });
  }

  /// Deletes one persisted mapping by its (source, suffix) key. Only the
  /// review mapping table is touched: inbox rows, ledger entries and
  /// tombstones are unaffected; future admissions for the suffix stay
  /// unmapped (section 3.2).
  Future<void> removeAccountMappingFor({
    required String source,
    required String suffix,
  }) async {
    _requireNonblankId(source, 'source');
    _requireNonblankId(suffix, 'suffix');
    await _runOperation((db) async {
      await db.delete(
        _mappings,
        where: 'source = ? AND suffix = ?',
        whereArgs: [source, suffix],
      );
    });
  }

  // ==========================================
  // OPERATOR STATE TRANSITIONS (SECTION 5.1, 5.3)
  // ==========================================

  /// Marks an unrecorded entry ignored. Idempotent; recorded entries must
  /// be re-reviewed first.
  Future<ReviewInboxEntry> ignore(String entryId) =>
      _transition(entryId, ReviewInboxStatus.ignored, const {
        ReviewInboxStatus.detected,
        ReviewInboxStatus.reviewRequired,
        ReviewInboxStatus.duplicate,
        ReviewInboxStatus.ignored,
      });

  /// Returns an ignored entry to review (explicit re-review).
  Future<ReviewInboxEntry> returnToReview(String entryId) => _transition(
    entryId,
    ReviewInboxStatus.reviewRequired,
    const {ReviewInboxStatus.ignored},
  );

  /// Explicit re-review of a recorded entry (section 5.3): releases the
  /// ledger link and recorded timestamp so the alert can be recorded
  /// again — an operator decision, never automatic. The linked ledger
  /// entry itself is untouched (soft-delete semantics carry the lifecycle).
  Future<ReviewInboxEntry> reReview(String entryId) async {
    _requireNonblankId(entryId, 'entryId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        if (row['status'] != ReviewInboxStatus.recorded.wire) {
          throw const ReviewInboxError(ReviewInboxIssue.invalidState);
        }
        await txn.update(
          _inbox,
          {
            'status': ReviewInboxStatus.reviewRequired.wire,
            'ledger_id': null,
            'recorded_at_ms': null,
            'updated_at_ms': _clock().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [entryId],
        );
        return (await _readOne(txn, entryId))!;
      }),
    );
  }

  Future<ReviewInboxEntry> _transition(
    String entryId,
    ReviewInboxStatus target,
    Set<ReviewInboxStatus> allowedFrom,
  ) async {
    _requireNonblankId(entryId, 'entryId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final status = ReviewInboxStatus.fromWire(row['status'] as String);
        if (!allowedFrom.contains(status)) {
          throw const ReviewInboxError(ReviewInboxIssue.invalidState);
        }
        await txn.update(
          _inbox,
          {
            'status': target.wire,
            'updated_at_ms': _clock().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [entryId],
        );
        return (await _readOne(txn, entryId))!;
      }),
    );
  }

  // ==========================================
  // CLAIM-FIRST RECORDING (PROPOSAL SECTION 8.2)
  // ==========================================

  /// Records a user-confirmed alert. Claim-first ordering: the status
  /// guard predicate commits before any ledger write, the ledger entry
  /// inserts through the validated transaction-aware paths inside the
  /// SAME transaction, and the link UPDATE completes the single commit.
  /// Any failure rolls the claim back too — a torn state is impossible,
  /// concurrent confirmations resolve to exactly one ledger entry, and
  /// retries after a commit surface [ReviewInboxIssue.alreadyRecorded]
  /// instead of duplicating. The alert's action pins the classification:
  /// paid/sent/debited become expenses, received/credited become income,
  /// refunded/reversed become corrections with the required original
  /// reference, and transferred becomes a transfer between distinct
  /// accounts — never ordinary income or expense.
  Future<FinanceTransaction> recordConfirmed(
    String entryId,
    ReviewRecording recording,
  ) async {
    _requireNonblankId(entryId, 'entryId');
    _requireNonblankId(recording.accountId, 'accountId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final entry = ReviewInboxEntry.fromMap(row);
        // Sections 6.2 step 2 and 11.3: a tombstoned delivery was already
        // recorded; re-recording stays blocked after expiry or purge.
        if (await _findTombstone(txn, entry.source, entry.deliveryKey) !=
            null) {
          throw const ReviewInboxError(
            ReviewInboxIssue.duplicateRecordingBlocked,
          );
        }
        switch (entry.status) {
          case ReviewInboxStatus.recorded:
            throw const ReviewInboxError(ReviewInboxIssue.alreadyRecorded);
          case ReviewInboxStatus.ignored:
            throw const ReviewInboxError(ReviewInboxIssue.invalidState);
          case ReviewInboxStatus.detected:
          case ReviewInboxStatus.reviewRequired:
          case ReviewInboxStatus.duplicate:
            break;
        }
        final now = _clock();
        // 1. Claim — the guard predicate makes every retry and every
        // concurrent racer after the first a no-op.
        final claimed = await txn.update(
          _inbox,
          {
            'status': ReviewInboxStatus.recorded.wire,
            'account_id': recording.accountId,
            'recorded_at_ms': now.millisecondsSinceEpoch,
            'updated_at_ms': now.millisecondsSinceEpoch,
          },
          where:
              "id = ? AND status IN ('detected', 'review_required', "
              "'duplicate')",
          whereArgs: [entryId],
        );
        if (claimed != 1) {
          throw const ReviewInboxError(ReviewInboxIssue.alreadyRecorded);
        }
        // 2. Ledger insert through the validated paths, same transaction.
        final saved = await _recordLedgerEntry(txn, entry, recording, now);
        // 3. Link — the partial unique index guarantees no two alerts
        // share a ledger entry.
        await txn.update(
          _inbox,
          {'ledger_id': saved.id, 'updated_at_ms': now.millisecondsSinceEpoch},
          where: 'id = ?',
          whereArgs: [entryId],
        );
        return saved;
      }),
    );
  }

  Future<FinanceTransaction> _recordLedgerEntry(
    Transaction txn,
    ReviewInboxEntry entry,
    ReviewRecording recording,
    DateTime now,
  ) async {
    final date = recording.transactionDate ?? entry.eventTime ?? entry.posted;
    switch (entry.action) {
      case 'paid':
      case 'sent':
      case 'debited':
        return _recordOrdinary(
          txn,
          entry,
          recording,
          date,
          now,
          FinanceTransactionType.expense,
        );
      case 'received':
      case 'credited':
        return _recordOrdinary(
          txn,
          entry,
          recording,
          date,
          now,
          FinanceTransactionType.income,
        );
      case 'refunded':
      case 'reversed':
        final reference = recording.referenceTransactionId;
        if (reference == null) {
          throw const ReviewInboxError(ReviewInboxIssue.referenceRequired);
        }
        final category = recording.categoryId;
        if (category == null) {
          throw const ReviewInboxError(ReviewInboxIssue.categoryRequired);
        }
        return _transactions.insertCorrectionInTransaction(
          txn,
          FinanceTransaction(
            id: const Uuid().v4(),
            accountId: recording.accountId,
            categoryId: category,
            referenceTransactionId: reference,
            type: entry.action == 'refunded'
                ? FinanceTransactionType.expenseRefund
                : FinanceTransactionType.incomeReversal,
            amountPaise: entry.amountPaise,
            transactionDate: date,
            createdAt: now,
            updatedAt: now,
            note: recording.note,
          ),
        );
      case 'transferred':
        final destination = recording.destinationAccountId;
        if (destination == null) {
          throw const ReviewInboxError(ReviewInboxIssue.destinationRequired);
        }
        return _transactions.insertTransferInTransaction(
          txn,
          FinanceTransaction(
            id: const Uuid().v4(),
            accountId: recording.accountId,
            destinationAccountId: destination,
            type: FinanceTransactionType.transfer,
            amountPaise: entry.amountPaise,
            transactionDate: date,
            createdAt: now,
            updatedAt: now,
            note: recording.note,
          ),
        );
      default:
        // Unreachable: admission validates against the action allowlist
        // and the schema enforces the same CHECK.
        throw StateError('Unknown review action: ${entry.action}');
    }
  }

  Future<FinanceTransaction> _recordOrdinary(
    Transaction txn,
    ReviewInboxEntry entry,
    ReviewRecording recording,
    DateTime date,
    DateTime now,
    FinanceTransactionType type,
  ) async {
    final category = recording.categoryId;
    if (category == null) {
      throw const ReviewInboxError(ReviewInboxIssue.categoryRequired);
    }
    // Section 7 bullet 4: unresolved cross-source internal-transfer
    // patterns block ordinary recording until the operator resolves them.
    if (await _findInternalTransferCounterpart(txn, entry) != null) {
      throw const ReviewInboxError(ReviewInboxIssue.internalTransferUnresolved);
    }
    return _transactions.insertInTransaction(
      txn,
      FinanceTransaction(
        id: const Uuid().v4(),
        accountId: recording.accountId,
        categoryId: category,
        type: type,
        amountPaise: entry.amountPaise,
        transactionDate: date,
        createdAt: now,
        updatedAt: now,
        note: recording.note,
      ),
    );
  }

  /// Section 7 bullet 4: a debit on one source and a matching credit on
  /// another (same reference, amount and local day) is a possible
  /// internal transfer. Both rows are flagged at admission and ordinary
  /// recording of either side stays blocked while the pair exists.
  static Future<ReviewInboxEntry?> _findInternalTransferCounterpart(
    Transaction txn,
    ReviewInboxEntry entry,
  ) async {
    if (entry.reference == null || _directionOf(entry.action) == null) {
      return null;
    }
    final rows = await txn.query(
      _inbox,
      where: 'source != ? AND reference = ? AND amount_paise = ?',
      whereArgs: [entry.source, entry.reference, entry.amountPaise],
    );
    for (final row in rows) {
      final other = ReviewInboxEntry.fromMap(row);
      final direction = _directionOf(other.action);
      if (direction == null || direction == _directionOf(entry.action)) {
        continue;
      }
      if (_localDayOf(other) == _localDayOf(entry)) return other;
    }
    return null;
  }

  // ==========================================
  // DUPLICATE CANDIDATES (PROPOSAL SECTION 7)
  // ==========================================

  /// Cross-source (and same-source) duplicate suggestions: every other
  /// entry sharing this entry's reference, any status. Candidates are
  /// never merged and never auto-statused by this query — only an
  /// explicit operator action links or ignores.
  Future<List<ReviewInboxEntry>> duplicateCandidates(String entryId) async {
    _requireNonblankId(entryId, 'entryId');
    return _runOperation((db) async {
      final row = await _findLedgerRow(db, _inbox, entryId);
      if (row == null) {
        throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
      }
      final reference = row['reference'] as String?;
      if (reference == null) return const <ReviewInboxEntry>[];
      final rows = await db.query(
        _inbox,
        where: 'reference = ? AND id != ?',
        whereArgs: [reference, entryId],
        orderBy: 'created_at_ms DESC, id DESC',
        limit: 100,
      );
      return rows.map(ReviewInboxEntry.fromMap).toList();
    });
  }

  /// Explicit duplicate link (section 7: "only an explicit action links
  /// or ignores"). The exact-match join condition — reference, amount,
  /// direction and local day all equal, both sides ordinary — is
  /// re-verified here. Links annotate; they never merge rows.
  Future<ReviewInboxEntry> linkMatched(
    String entryId,
    String matchedEntryId,
  ) async {
    _requireNonblankId(entryId, 'entryId');
    _requireNonblankId(matchedEntryId, 'matchedEntryId');
    return _runOperation(
      (db) => db.transaction((txn) async {
        final row = await _findLedgerRow(txn, _inbox, entryId);
        if (row == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final otherRow = await _findLedgerRow(txn, _inbox, matchedEntryId);
        if (otherRow == null) {
          throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
        }
        final entry = ReviewInboxEntry.fromMap(row);
        final other = ReviewInboxEntry.fromMap(otherRow);
        final joinConditionSatisfied =
            entryId != matchedEntryId &&
            entry.reference != null &&
            entry.reference == other.reference &&
            entry.amountPaise == other.amountPaise &&
            _directionOf(entry.action) != null &&
            _directionOf(entry.action) == _directionOf(other.action) &&
            _localDayOf(entry) == _localDayOf(other);
        if (!joinConditionSatisfied) {
          throw const ReviewInboxError(ReviewInboxIssue.invalidMatch);
        }
        await txn.update(
          _inbox,
          {
            'matched_id': matchedEntryId,
            'updated_at_ms': _clock().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [entryId],
        );
        return (await _readOne(txn, entryId))!;
      }),
    );
  }

  // ==========================================
  // CORRECTION CANDIDATES (PROPOSAL SECTIONS 10.2 AND 10.3)
  // ==========================================

  /// Original-entry suggestions for refund/reversal recording, delegated
  /// to the transaction repository's validated history at the data layer:
  /// refunded alerts propose expense originals, reversed alerts propose
  /// income originals, on the entry's mapped account. The default window
  /// is the 7 local days ending on the event day (D12 decision 3); older
  /// originals are found through an explicit manual range. Without a
  /// reference the schema rejects the correction insert, so an unlinked
  /// refund cannot be recorded at all.
  Future<List<FinanceTransaction>> correctionCandidates(
    String entryId, {
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    int limit = 50,
  }) async {
    _requireNonblankId(entryId, 'entryId');
    RangeError.checkValueInInterval(limit, 1, 100, 'limit');
    return _runOperation((db) async {
      final row = await _findLedgerRow(db, _inbox, entryId);
      if (row == null) {
        throw const ReviewInboxError(ReviewInboxIssue.entryMissing);
      }
      final action = row['action'] as String;
      final type = switch (action) {
        'refunded' => FinanceTransactionType.expense,
        'reversed' => FinanceTransactionType.income,
        _ => throw const ReviewInboxError(ReviewInboxIssue.notCorrectionAction),
      };
      final accountId = row['account_id'] as String?;
      if (accountId == null) {
        throw const ReviewInboxError(ReviewInboxIssue.noAccount);
      }
      final anchor = FinanceDateUtils.localDate(
        ReviewInboxEntry.fromMap(row).time,
      );
      final from =
          fromInclusive ??
          FinanceDateUtils.localMidnight(
            anchor.subtract(Duration(days: suggestionWindowDays - 1)),
          );
      final before =
          beforeExclusive ??
          FinanceDateUtils.localMidnight(anchor.add(const Duration(days: 1)));
      final page = await _transactions.getHistory(
        accountId: accountId,
        type: type,
        fromInclusive: from,
        beforeExclusive: before,
        limit: limit,
      );
      return page.entries;
    });
  }

  // ==========================================
  // RETENTION, TOMBSTONES AND PURGE (PROPOSAL SECTION 11)
  // ==========================================

  /// One bounded retention pass (sections 11.2 and 11.3): recorded
  /// evidence expires 90 days after recording and is tombstoned in the
  /// same transaction; unresolved rows expire 30 days after their last
  /// update; tombstones expire 120 days after recording. Each class is
  /// capped at 200 rows. Scheduling (startup plus at most once daily)
  /// belongs to the feature wiring — this method is one explicit pass.
  /// Ledger entries are never touched.
  Future<ReviewRetentionSweep> runRetentionSweep() async {
    return _runOperation(
      (db) => db.transaction((txn) async {
        final now = _clock();
        var recordedExpired = 0;
        var unresolvedExpired = 0;
        var tombstonesExpired = 0;

        final recordedRows = await txn.query(
          _inbox,
          columns: [
            'id',
            'source',
            'delivery_key',
            'ledger_id',
            'recorded_at_ms',
          ],
          where:
              "status = 'recorded' AND recorded_at_ms IS NOT NULL "
              'AND recorded_at_ms <= ?',
          whereArgs: [now.subtract(recordedRetention).millisecondsSinceEpoch],
          orderBy: 'recorded_at_ms ASC',
          limit: _sweepLimit,
        );
        for (final row in recordedRows) {
          final ledgerId = row['ledger_id'] as String?;
          if (ledgerId == null) continue;
          // Tombstone + delete commit atomically (section 11.3).
          await txn.insert(_tombstones, {
            'source': row['source'],
            'delivery_key': row['delivery_key'],
            'recorded_ledger_id': ledgerId,
            'recorded_at_ms': row['recorded_at_ms'],
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          await txn.delete(_inbox, where: 'id = ?', whereArgs: [row['id']]);
          recordedExpired++;
        }

        final unresolvedRows = await txn.query(
          _inbox,
          columns: ['id'],
          where:
              "status IN ('detected', 'review_required', 'duplicate', "
              "'ignored') AND updated_at_ms <= ?",
          whereArgs: [now.subtract(unresolvedRetention).millisecondsSinceEpoch],
          orderBy: 'updated_at_ms ASC',
          limit: _sweepLimit,
        );
        for (final row in unresolvedRows) {
          await txn.delete(_inbox, where: 'id = ?', whereArgs: [row['id']]);
          unresolvedExpired++;
        }

        final tombstoneRows = await txn.query(
          _tombstones,
          columns: ['source', 'delivery_key'],
          where: 'recorded_at_ms <= ?',
          whereArgs: [now.subtract(tombstoneRetention).millisecondsSinceEpoch],
          limit: _sweepLimit,
        );
        for (final row in tombstoneRows) {
          await txn.delete(
            _tombstones,
            where: 'source = ? AND delivery_key = ?',
            whereArgs: [row['source'], row['delivery_key']],
          );
          tombstonesExpired++;
        }

        return (
          recordedExpired: recordedExpired,
          unresolvedExpired: unresolvedExpired,
          tombstonesExpired: tombstonesExpired,
        );
      }),
    );
  }

  /// Purges review history (section 11.3). Normal purge: recorded rows
  /// are tombstoned first so the dedup guards survive, then inbox rows
  /// and mappings are deleted and existing tombstones are kept. Complete
  /// privacy-data deletion additionally removes tombstones; the residual
  /// risk (a manually re-posted alert could be re-admitted and
  /// re-recorded) is documented and bounded by Android not re-delivering
  /// old notifications. Neither variant ever touches ledger entries:
  /// ledger totals are unchanged by any purge variant.
  Future<
    ({
      int inboxDeleted,
      int mappingsDeleted,
      int tombstonesDeleted,
      int tombstoned,
    })
  >
  purgeReviewHistory({required bool removeDedupGuards}) async {
    return _runOperation(
      (db) => db.transaction((txn) async {
        var tombstoned = 0;
        if (!removeDedupGuards) {
          final recorded = await txn.query(
            _inbox,
            columns: ['source', 'delivery_key', 'ledger_id', 'recorded_at_ms'],
            where: "status = 'recorded' AND ledger_id IS NOT NULL",
          );
          for (final row in recorded) {
            final recordedAt = row['recorded_at_ms'];
            if (recordedAt == null) continue;
            await txn.insert(_tombstones, {
              'source': row['source'],
              'delivery_key': row['delivery_key'],
              'recorded_ledger_id': row['ledger_id'],
              'recorded_at_ms': recordedAt,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
            tombstoned++;
          }
        }
        final inboxDeleted = await txn.delete(_inbox);
        final mappingsDeleted = await txn.delete(_mappings);
        var tombstonesDeleted = 0;
        if (removeDedupGuards) {
          tombstonesDeleted = await txn.delete(_tombstones);
        }
        return (
          inboxDeleted: inboxDeleted,
          mappingsDeleted: mappingsDeleted,
          tombstonesDeleted: tombstonesDeleted,
          tombstoned: tombstoned,
        );
      }),
    );
  }

  // ==========================================
  // SHARED HELPERS
  // ==========================================

  Future<T> _runOperation<T>(Future<T> Function(Database db) operation) {
    if (_isSessionClosing?.call() ?? false) {
      throw StateError('The review inbox session has ended.');
    }
    return _databaseService.runOperation(operation);
  }

  static Future<Map<String, Object?>?> _findLedgerRow(
    DatabaseExecutor db,
    String table,
    String id,
  ) async {
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.singleOrNull;
  }

  static void _requireNonblankId(String id, String parameter) {
    if (id.trim().isEmpty) {
      throw ArgumentError('$parameter must not be blank.');
    }
  }
}
