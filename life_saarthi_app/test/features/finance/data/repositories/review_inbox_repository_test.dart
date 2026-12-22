import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_admission.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_entry.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/review_inbox_repository.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 3 Phase 3B (D12): durable review-inbox repository.
// Admission is idempotent by delivery identity plus content fingerprint;
// recording is claim-first, explicitly user-confirmed, and atomic with
// the ledger entry; cleanup never touches the ledger. Isolated host test
// databases only; no production wiring exists yet.

final _posted = DateTime.utc(2026, 4, 12, 10);
final _event = DateTime.utc(2026, 4, 12, 9, 58);
final _opening = DateTime.utc(2026, 4, 12);

var now = DateTime.utc(2026, 4, 13, 8);

const _inboxTable = FinanceSchema.reviewInboxTable;
const _ledgerTable = FinanceSchema.transactionsTable;

String _key(String seed) => Sha256Utils.hexOfString(seed);

ReviewAdmission _alert({
  String source = 'com.phonepe.app',
  String action = 'paid',
  int amount = 50000,
  String key = 'delivery-1',
  String? reference,
  String? suffix,
  String? party,
  DateTime? posted,
  DateTime? eventTime,
}) => ReviewAdmission(
  source: source,
  action: action,
  amountPaise: amount,
  deliveryKey: _key(key),
  posted: posted ?? _posted,
  reference: reference,
  suffix: suffix,
  party: party,
  eventTime: eventTime ?? _event,
);

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amount = 100000,
  DateTime? date,
}) => FinanceTransaction(
  id: id,
  accountId: account,
  categoryId:
      category ??
      (type == FinanceTransactionType.income ? 'income' : 'expense'),
  type: type,
  amountPaise: amount,
  transactionDate: date ?? DateTime(2026, 4, 12, 12),
  createdAt: _opening,
  updatedAt: _opening,
);

Matcher _issue(ReviewInboxIssue issue) => throwsA(
  isA<ReviewInboxError>().having((error) => error.issue, 'issue', issue),
);

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository transactions;
  late ReviewInboxRepository repository;

  Future<void> seed() => service.runOperation((db) async {
    for (final spec in [
      ('cash', 100000, false),
      ('bank', 50000, false),
      ('archived', 0, true),
      // Early-opening account for candidate-window fixtures that need
      // originals dated before the cash opening date.
      ('early', 0, false),
    ]) {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: spec.$1,
          name: spec.$1,
          type: FinanceAccountType.cash,
          openingBalancePaise: spec.$2,
          openingBalanceDate: spec.$1 == 'early'
              ? _opening.subtract(const Duration(days: 30))
              : _opening,
          isArchived: spec.$3,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
    for (final id in ['income', 'expense']) {
      await db.insert(
        FinanceSchema.categoriesTable,
        FinanceCategory(
          id: id,
          name: id,
          type: id == 'income'
              ? FinanceCategoryType.income
              : FinanceCategoryType.expense,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    }
  });

  Future<List<Map<String, Object?>>> inboxRows() =>
      service.runOperation((db) => db.query(_inboxTable));

  Future<List<Map<String, Object?>>> ledgerRows() =>
      service.runOperation((db) => db.query(_ledgerTable));

  Future<List<Map<String, Object?>>> tombstoneRows() => service.runOperation(
    (db) => db.query(FinanceSchema.reviewDedupTombstonesTable),
  );

  Future<List<Map<String, Object?>>> mappingRows() => service.runOperation(
    (db) => db.query(FinanceSchema.reviewAccountMapTable),
  );

  Future<void> seedMapping(String source, String suffix, String accountId) =>
      service.runOperation(
        (db) => db.insert(FinanceSchema.reviewAccountMapTable, {
          'source': source,
          'suffix': suffix,
          'account_id': accountId,
          'created_at_ms': now.millisecondsSinceEpoch,
          'updated_at_ms': now.millisecondsSinceEpoch,
        }),
      );

  Future<ReviewInboxEntry> admitOne(ReviewAdmission alert) async =>
      (await repository.admit([alert])).single;

  Future<List<ReviewInboxEntry>> getInbox({ReviewInboxStatus? status}) =>
      repository.getInbox(status: status, limit: 200);

  Future<ReviewInboxEntry> getEntry(String id) async =>
      (await getInbox()).firstWhere((entry) => entry.id == id);

  Future<List<String>> getInboxIds() async =>
      (await getInbox()).map((entry) => entry.id).toList();

  setUp(() async {
    now = DateTime.utc(2026, 4, 13, 8);
    directory = await Directory.systemTemp.createTemp('life_saarthi_review_');
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('review-test');
    transactions = FinanceTransactionRepository(
      databaseService: service,
      clock: () => now,
    );
    repository = ReviewInboxRepository(
      databaseService: service,
      transactions: transactions,
      clock: () => now,
    );
    await seed();
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  // ==========================================
  // ADMISSION CONTRACT (FAIL-CLOSED, SECTION 6.2)
  // ==========================================

  test('unmapped ordinary alerts land in review_required', () async {
    final entry = await admitOne(_alert());

    expect(entry.status, ReviewInboxStatus.reviewRequired);
    expect(entry.accountId, isNull);
    expect(entry.action, 'paid');
    expect(entry.amountPaise, 50000);
    expect(entry.keyReused, isFalse);
    expect(entry.ledgerId, isNull);
    expect(entry.deliveryKey, _key('delivery-1'));
    expect(entry.contentFingerprint, hasLength(64));
  });

  test(
    'mapped ordinary alerts land in detected with the mapped account',
    () async {
      await seedMapping('com.phonepe.app', '1234', 'cash');

      final entry = await admitOne(_alert(suffix: '1234'));

      expect(entry.status, ReviewInboxStatus.detected);
      expect(entry.accountId, 'cash');
    },
  );

  test('non-ordinary actions always land in review_required', () async {
    await seedMapping('com.phonepe.app', '1234', 'cash');

    for (final action in ['refunded', 'reversed', 'transferred']) {
      final entry = await admitOne(
        _alert(action: action, key: 'delivery-$action', suffix: '1234'),
      );
      expect(entry.status, ReviewInboxStatus.reviewRequired);
    }
    expect(await inboxRows(), hasLength(3));
  });

  test('invalid admissions are rejected before any write', () async {
    final invalid = <ReviewAdmission>[
      // The pilot's transient UUIDv3-style key is not the durable
      // contract: synthetic previews are never durable.
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: 'synthetic-0',
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k').substring(1),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k').toUpperCase(),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.example.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k'),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'failed',
        amountPaise: 100,
        deliveryKey: _key('k'),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 0,
        deliveryKey: _key('k'),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: MoneyUtils.maxAbsPaise + 1,
        deliveryKey: _key('k'),
        posted: _posted,
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k'),
        posted: _posted,
        reference: '   ',
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k'),
        posted: _posted,
        suffix: '123',
      ),
      ReviewAdmission(
        source: 'com.phonepe.app',
        action: 'paid',
        amountPaise: 100,
        deliveryKey: _key('k'),
        posted: _posted,
        suffix: '12345',
      ),
    ];
    for (final admission in invalid) {
      await expectLater(
        repository.admit([admission]),
        _issue(ReviewInboxIssue.invalidAdmission),
      );
    }
    // One malformed alert rejects the whole batch: nothing is persisted.
    await expectLater(
      repository.admit([_alert(), invalid.first]),
      _issue(ReviewInboxIssue.invalidAdmission),
    );
    expect(await inboxRows(), isEmpty);
  });

  test('empty batches admit nothing', () async {
    expect(await repository.admit([]), isEmpty);
    expect(await inboxRows(), isEmpty);
  });

  // ==========================================
  // IDEMPOTENCY AND RESTART REPLAY (SECTION 6.2, 6.4)
  // ==========================================

  test(
    'replaying the same delivery updates times without touching state',
    () async {
      await seedMapping('com.phonepe.app', '1234', 'cash');
      final entry = await admitOne(_alert(suffix: '1234'));
      await repository.ignore(entry.id);

      // Re-admission after operator state: same content updates times
      // only; ignored status and the mapping survive.
      final replay = await admitOne(
        _alert(suffix: '1234', posted: _posted.add(const Duration(minutes: 5))),
      );

      expect(replay.id, entry.id);
      expect(replay.status, ReviewInboxStatus.ignored);
      expect(replay.accountId, 'cash');
      expect(replay.posted, _posted.add(const Duration(minutes: 5)));
      expect(await inboxRows(), hasLength(1));
    },
  );

  test(
    'admission survives process restart with full replay idempotency',
    () async {
      final alert = _alert(suffix: '1234');
      await seedMapping('com.phonepe.app', '1234', 'cash');
      final first = await admitOne(alert);

      // Simulated process death: close and reopen the same user database.
      await service.close();
      service = DatabaseService.forUser('review-test');
      transactions = FinanceTransactionRepository(
        databaseService: service,
        clock: () => now,
      );
      repository = ReviewInboxRepository(
        databaseService: service,
        transactions: transactions,
        clock: () => now,
      );

      final replay = await admitOne(alert);

      expect(replay.id, first.id);
      expect(await inboxRows(), hasLength(1));
      final persisted = (await inboxRows()).single;
      expect(persisted['status'], 'detected');
      expect(persisted['account_id'], 'cash');
    },
  );

  test('duplicate alerts within one batch collapse to one row', () async {
    final entries = await repository.admit([_alert(), _alert()]);

    expect(entries, hasLength(2));
    expect(entries[0].id, entries[1].id);
    expect(await inboxRows(), hasLength(1));
  });

  // ==========================================
  // NOTIFICATION KEY REUSE (SECTION 6.3)
  // ==========================================

  test('key reuse adds an independently reviewable second row', () async {
    await seedMapping('com.phonepe.app', '1234', 'cash');
    final first = await admitOne(_alert(suffix: '1234'));
    expect(first.status, ReviewInboxStatus.detected);

    // Same delivery key, substantively different content.
    final reused = await admitOne(
      _alert(suffix: '1234', amount: 77000, key: 'delivery-1'),
    );

    expect(reused.id, isNot(first.id));
    expect(reused.keyReused, isTrue);
    expect(reused.status, ReviewInboxStatus.reviewRequired);
    expect(reused.deliveryKey, isNot(first.deliveryKey));
    expect(reused.deliveryKey, hasLength(64));
    // The first row is never rewritten.
    final unchanged = (await inboxRows()).firstWhere(
      (row) => row['id'] == first.id,
    );
    expect(unchanged['status'], 'detected');
    expect(unchanged['amount_paise'], 50000);
    expect(unchanged['key_reused'], 0);

    // Replaying the reused pair is idempotent; a third content yields a
    // third row.
    await admitOne(_alert(suffix: '1234', amount: 77000, key: 'delivery-1'));
    expect(await inboxRows(), hasLength(2));
    await admitOne(
      _alert(suffix: '1234', amount: 88000, action: 'sent', key: 'delivery-1'),
    );
    expect(await inboxRows(), hasLength(3));
  });

  test('key reuse never rewrites a recorded original', () async {
    final original = await transactions.createTransaction(_draft('original'));
    final entry = await admitOne(_alert());
    final saved = await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(saved.id, isNot(original.id));

    final reused = await admitOne(_alert(amount: 99000));

    expect(reused.status, ReviewInboxStatus.reviewRequired);
    // The recorded row keeps its status, link and amount: key reuse only
    // ever adds an independently reviewable second row.
    final recorded = (await inboxRows()).firstWhere(
      (row) => row['id'] == entry.id,
    );
    expect(recorded['status'], 'recorded');
    expect(recorded['ledger_id'], saved.id);
    expect(recorded['amount_paise'], 50000);
    expect(await ledgerRows(), hasLength(2));
  });

  // ==========================================
  // TOMBSTONES AND RETENTION (SECTION 11)
  // ==========================================

  test(
    'recorded evidence expires at 90 days with an atomic tombstone',
    () async {
      final entry = await admitOne(_alert());
      final saved = await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      final ledgerBefore = await ledgerRows();

      // 89 days 23 hours: still evidence.
      now = now.add(const Duration(days: 89, hours: 23));
      expect((await repository.runRetentionSweep()).recordedExpired, 0);
      expect(await inboxRows(), hasLength(1));

      // Exactly 90 days: expires, tombstoned in the same pass.
      now = now.add(const Duration(hours: 1));
      final sweep = await repository.runRetentionSweep();

      expect(sweep.recordedExpired, 1);
      expect(await inboxRows(), isEmpty);
      final tombstones = await tombstoneRows();
      expect(tombstones, hasLength(1));
      expect(tombstones.single['recorded_ledger_id'], saved.id);
      expect(tombstones.single['delivery_key'], entry.deliveryKey);
      // The ledger is never touched by cleanup.
      expect(await ledgerRows(), ledgerBefore);
    },
  );

  test('tombstoned deliveries re-admit as blocked duplicates', () async {
    final alert = _alert();
    final entry = await admitOne(alert);
    await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    final ledgerBefore = await ledgerRows();

    now = now.add(const Duration(days: 91));
    await repository.runRetentionSweep();

    // Re-admission after expiry: duplicate with no match, never
    // recordable (duplicate protection after evidence expiry).
    final reAdmitted = await admitOne(alert);

    expect(reAdmitted.status, ReviewInboxStatus.duplicate);
    expect(reAdmitted.matchedId, isNull);
    await expectLater(
      repository.recordConfirmed(
        reAdmitted.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.duplicateRecordingBlocked),
    );
    expect(await ledgerRows(), ledgerBefore);
  });

  test(
    'tombstones expire 120 days after recording (documented limitation)',
    () async {
      final alert = _alert();
      final entry = await admitOne(alert);
      await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );

      // 91 days: evidence expires, guard is written and survives.
      now = now.add(const Duration(days: 91));
      await repository.runRetentionSweep();
      expect(await tombstoneRows(), hasLength(1));

      // 120 days after recording: the guard itself expires. The residual
      // re-admission window is bounded by Android not re-delivering old
      // notifications (proposal section 11.3).
      now = now.add(const Duration(days: 30));
      final sweep = await repository.runRetentionSweep();

      expect(sweep.tombstonesExpired, 1);
      expect(await tombstoneRows(), isEmpty);

      // Re-admission is possible again — and recordable (residual risk).
      final reAdmitted = await admitOne(alert);
      expect(reAdmitted.status, ReviewInboxStatus.reviewRequired);
      await repository.recordConfirmed(
        reAdmitted.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      expect(await ledgerRows(), hasLength(2));
    },
  );

  test('unresolved rows expire 30 days after their last update', () async {
    final stale = await admitOne(_alert(key: 'stale'));
    now = now.add(const Duration(days: 1));
    final fresh = await admitOne(_alert(key: 'fresh'));

    // Stale age 29d23h: still unresolved evidence.
    now = now.add(const Duration(days: 28, hours: 23));
    expect((await repository.runRetentionSweep()).unresolvedExpired, 0);
    expect(await getInboxIds(), containsAll([stale.id, fresh.id]));

    // Stale age exactly 30 days: expires; the newer row survives.
    now = now.add(const Duration(hours: 1));
    final sweep = await repository.runRetentionSweep();

    expect(sweep.unresolvedExpired, 1);
    expect(await getInboxIds(), [fresh.id]);
  });

  test('sweeps are bounded at 200 rows per class', () async {
    for (var i = 0; i < 250; i++) {
      await admitOne(_alert(key: 'bulk-$i'));
    }
    expect(await inboxRows(), hasLength(250));

    now = now.add(const Duration(days: 31));
    final first = await repository.runRetentionSweep();
    expect(first.unresolvedExpired, 200);
    expect(await inboxRows(), hasLength(50));

    final second = await repository.runRetentionSweep();
    expect(second.unresolvedExpired, 50);
    expect(await inboxRows(), isEmpty);
  });

  // ==========================================
  // ACCOUNT MAPPING (SECTIONS 3.2, 9)
  // ==========================================

  test(
    'mapping sets the account, persists the guard, re-evaluates status',
    () async {
      final entry = await admitOne(_alert(reference: 'REF-1', suffix: '1234'));

      final mapped = await repository.mapAccount(entry.id, 'cash');

      expect(mapped.accountId, 'cash');
      expect(mapped.status, ReviewInboxStatus.reviewRequired);
      final mappings = await mappingRows();
      expect(mappings, hasLength(1));
      expect(mappings.single['source'], 'com.phonepe.app');
      expect(mappings.single['suffix'], '1234');
      expect(mappings.single['account_id'], 'cash');
    },
  );

  test(
    'mapping against a compatible same-reference row flags a duplicate',
    () async {
      await seedMapping('com.phonepe.app', '1234', 'cash');
      final first = await admitOne(_alert(reference: 'REF-1', suffix: '1234'));
      final second = await admitOne(
        _alert(reference: 'REF-1', suffix: '1234', key: 'delivery-2'),
      );
      // Admission already flagged the pair (same source, mapped account).
      expect(first.status, ReviewInboxStatus.detected);
      expect(second.status, ReviewInboxStatus.duplicate);
      expect(second.matchedId, first.id);
    },
  );

  test(
    'mapping guards reject missing, archived and terminal entries',
    () async {
      final entry = await admitOne(_alert());

      await expectLater(
        repository.mapAccount(entry.id, 'missing-account'),
        _issue(ReviewInboxIssue.accountMissing),
      );
      await expectLater(
        repository.mapAccount(entry.id, 'archived'),
        _issue(ReviewInboxIssue.accountArchived),
      );
      await expectLater(
        repository.mapAccount('missing-entry', 'cash'),
        _issue(ReviewInboxIssue.entryMissing),
      );

      await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      final recordedEntry = (await getEntry(entry.id));
      await expectLater(
        repository.mapAccount(recordedEntry.id, 'bank'),
        _issue(ReviewInboxIssue.invalidState),
      );
      await repository.ignore((await admitOne(_alert(key: 'ignored-one'))).id);
      final ignoredEntry = (await getInbox(
        status: ReviewInboxStatus.ignored,
      )).single;
      await expectLater(
        repository.mapAccount(ignoredEntry.id, 'bank'),
        _issue(ReviewInboxIssue.invalidState),
      );
    },
  );

  test(
    'remapping corrects the mapping; removal unmaps future admissions',
    () async {
      final entry = await admitOne(_alert(suffix: '1234'));

      await repository.mapAccount(entry.id, 'cash');
      await repository.mapAccount(entry.id, 'bank');

      final mappings = await mappingRows();
      expect(mappings, hasLength(1));
      expect(mappings.single['account_id'], 'bank');

      await repository.removeAccountMapping(entry.id);
      expect(await mappingRows(), isEmpty);

      // Future admissions for the suffix are unmapped; the existing entry
      // is untouched.
      final future = await admitOne(_alert(suffix: '1234', key: 'delivery-2'));
      expect(future.status, ReviewInboxStatus.reviewRequired);
      expect(future.accountId, isNull);
      final existing = await getEntry(entry.id);
      expect(existing.accountId, 'bank');
    },
  );

  test(
    'getAccountMappings lists persisted mappings deterministically',
    () async {
      expect(await repository.getAccountMappings(), isEmpty);

      await seedMapping('com.phonepe.app', '1234', 'cash');
      await seedMapping('com.sbi.lotusintouch', '0001', 'bank');
      await seedMapping('com.phonepe.app', '9999', 'cash');

      final mappings = await repository.getAccountMappings();

      expect(mappings, hasLength(3));
      // Sorted by source then suffix; timestamps round-trip as UTC.
      expect(
        mappings
            .map((mapping) => '${mapping.source}/${mapping.suffix}')
            .toList(),
        [
          'com.phonepe.app/1234',
          'com.phonepe.app/9999',
          'com.sbi.lotusintouch/0001',
        ],
      );
      expect(mappings.first.accountId, 'cash');
      expect(mappings.first.createdAt, now);
      expect(mappings.first.updatedAt, now);
    },
  );

  test('removeAccountMappingFor deletes only the targeted mapping', () async {
    final entry = await admitOne(_alert(suffix: '1234'));
    await repository.mapAccount(entry.id, 'cash');
    await seedMapping('com.sbi.lotusintouch', '0001', 'bank');

    await repository.removeAccountMappingFor(
      source: 'com.phonepe.app',
      suffix: '1234',
    );

    final remaining = await repository.getAccountMappings();
    expect(remaining, hasLength(1));
    expect(remaining.single.source, 'com.sbi.lotusintouch');
    expect(remaining.single.accountId, 'bank');

    // Future admissions for the removed suffix are unmapped; the existing
    // entry keeps its mapped outcome.
    final future = await admitOne(_alert(suffix: '1234', key: 'delivery-2'));
    expect(future.status, ReviewInboxStatus.reviewRequired);
    expect(future.accountId, isNull);
    expect((await getEntry(entry.id)).accountId, 'cash');

    // Only the mapping table is touched: no inbox, ledger or tombstone
    // rows are affected. Removing a non-existent key is a no-op.
    expect(await ledgerRows(), isEmpty);
    expect(await tombstoneRows(), isEmpty);
    await repository.removeAccountMappingFor(
      source: 'com.missing.app',
      suffix: '0000',
    );
    expect(await repository.getAccountMappings(), hasLength(1));

    // Blank keys are rejected.
    await expectLater(
      repository.removeAccountMappingFor(source: ' ', suffix: '1234'),
      throwsArgumentError,
    );
    await expectLater(
      repository.removeAccountMappingFor(source: 'com.phonepe.app', suffix: ''),
      throwsArgumentError,
    );
  });

  test('admission revalidates mappings against archived accounts', () async {
    await seedMapping('com.phonepe.app', '1234', 'cash');
    await service.runOperation(
      (db) => db.update(
        FinanceSchema.accountsTable,
        {'is_archived': 1},
        where: 'id = ?',
        whereArgs: ['cash'],
      ),
    );

    final entry = await admitOne(_alert(suffix: '1234'));

    expect(entry.status, ReviewInboxStatus.reviewRequired);
    expect(entry.accountId, isNull);
  });

  // ==========================================
  // SAME-SOURCE REFERENCE DEDUP (SECTION 7 BULLET 2)
  // ==========================================

  test('conflicting amounts on one reference force review', () async {
    await seedMapping('com.phonepe.app', '1234', 'cash');
    await admitOne(_alert(reference: 'REF-1', suffix: '1234'));

    final conflict = await admitOne(
      _alert(
        reference: 'REF-1',
        suffix: '1234',
        key: 'delivery-2',
        amount: 61000,
      ),
    );

    expect(conflict.status, ReviewInboxStatus.reviewRequired);
    expect(conflict.matchedId, isNull);
  });

  test('suffix-less reference matches need review (pilot parity)', () async {
    await seedMapping('com.phonepe.app', '1234', 'cash');
    await admitOne(_alert(reference: 'REF-1', suffix: '1234'));

    final entry = await admitOne(_alert(reference: 'REF-1', key: 'delivery-2'));

    expect(entry.status, ReviewInboxStatus.reviewRequired);
  });

  // ==========================================
  // CROSS-SOURCE RULES (SECTION 7 BULLETS 3-4)
  // ==========================================

  test(
    'cross-source matches never auto-merge; candidates stay independent',
    () async {
      final phonepe = await admitOne(_alert(reference: 'REF-9', amount: 42000));
      final gpay = await admitOne(
        _alert(
          source: 'com.google.android.apps.nbu.paisa.user',
          action: 'credited',
          reference: 'REF-9',
          amount: 42000,
          key: 'delivery-gpay',
          eventTime: DateTime.utc(2026, 4, 12, 11),
        ),
      );

      // Same reference and amount but opposite direction: that is the
      // internal-transfer pattern (checked separately), not a duplicate.
      // A different amount keeps this pair out of the internal-transfer
      // pattern while still sharing the reference for candidate purposes.
      final sbi = await admitOne(
        _alert(
          source: 'com.sbi.lotusintouch',
          action: 'sent',
          reference: 'REF-9',
          amount: 43000,
          key: 'delivery-sbi',
        ),
      );

      expect(phonepe.status, ReviewInboxStatus.reviewRequired);
      expect(sbi.status, ReviewInboxStatus.reviewRequired);
      expect(sbi.matchedId, isNull, reason: 'no automatic cross-source link');

      final candidates = await repository.duplicateCandidates(phonepe.id);
      expect(
        candidates.map((entry) => entry.id),
        containsAll([gpay.id, sbi.id]),
      );
    },
  );

  test('explicit linking re-verifies the exact-match join condition', () async {
    final entry = await admitOne(
      _alert(
        source: 'com.sbi.lotusintouch',
        action: 'sent',
        reference: 'REF-9',
        amount: 42000,
      ),
    );
    final match = await admitOne(
      _alert(
        source: 'com.google.android.apps.nbu.paisa.user',
        action: 'sent',
        reference: 'REF-9',
        amount: 42000,
        key: 'delivery-gpay',
      ),
    );

    final linked = await repository.linkMatched(entry.id, match.id);
    expect(linked.matchedId, match.id);
    expect(linked.status, ReviewInboxStatus.reviewRequired);

    // Conflicting amount, different day, opposite direction, self-link
    // and non-ordinary rows all violate the join condition.
    final amountConflict = await admitOne(
      _alert(
        source: 'com.phonepe.app',
        action: 'paid',
        reference: 'REF-9',
        amount: 43000,
        key: 'delivery-a',
      ),
    );
    await expectLater(
      repository.linkMatched(entry.id, amountConflict.id),
      _issue(ReviewInboxIssue.invalidMatch),
    );
    final differentDay = await admitOne(
      _alert(
        source: 'com.phonepe.app',
        action: 'sent',
        reference: 'REF-9',
        amount: 42000,
        key: 'delivery-b',
        eventTime: DateTime.utc(2026, 4, 13, 9),
      ),
    );
    await expectLater(
      repository.linkMatched(entry.id, differentDay.id),
      _issue(ReviewInboxIssue.invalidMatch),
    );
    final oppositeDirection = await admitOne(
      _alert(
        source: 'com.phonepe.app',
        action: 'received',
        reference: 'REF-9',
        amount: 42000,
        key: 'delivery-c',
      ),
    );
    await expectLater(
      repository.linkMatched(entry.id, oppositeDirection.id),
      _issue(ReviewInboxIssue.invalidMatch),
    );
    await expectLater(
      repository.linkMatched(entry.id, entry.id),
      _issue(ReviewInboxIssue.invalidMatch),
    );
    final nonOrdinary = await admitOne(
      _alert(
        source: 'com.phonepe.app',
        action: 'transferred',
        reference: 'REF-9',
        amount: 42000,
        key: 'delivery-d',
      ),
    );
    await expectLater(
      repository.linkMatched(entry.id, nonOrdinary.id),
      _issue(ReviewInboxIssue.invalidMatch),
    );
  });

  test(
    'internal-transfer patterns force review and block ordinary recording',
    () async {
      await seedMapping('com.phonepe.app', '1234', 'cash');
      // Debit on PhonePe with the mapped account...
      final debit = await admitOne(
        _alert(reference: 'REF-INT', suffix: '1234', key: 'delivery-debit'),
      );
      expect(debit.status, ReviewInboxStatus.detected);
      // ... matched credit on GPay, same reference/amount/local day.
      final credit = await admitOne(
        _alert(
          source: 'com.google.android.apps.nbu.paisa.user',
          action: 'received',
          reference: 'REF-INT',
          amount: 50000,
          key: 'delivery-int',
        ),
      );

      expect(credit.status, ReviewInboxStatus.reviewRequired);
      // The credit admission flipped both sides into review with mutual
      // links; the debit's returned snapshot predates its own flip.
      final creditLinked = await getEntry(credit.id);
      expect(creditLinked.matchedId, debit.id);
      final flipped = await getEntry(debit.id);
      expect(flipped.status, ReviewInboxStatus.reviewRequired);
      expect(flipped.matchedId, credit.id);

      // Neither side can be recorded as ordinary income/expense while the
      // pattern is unresolved — and the claim rolls back entirely.
      await expectLater(
        repository.recordConfirmed(
          debit.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        _issue(ReviewInboxIssue.internalTransferUnresolved),
      );
      await expectLater(
        repository.recordConfirmed(
          credit.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        _issue(ReviewInboxIssue.internalTransferUnresolved),
      );
      expect(await ledgerRows(), isEmpty);
      final afterBlock = await getEntry(debit.id);
      expect(afterBlock.status, ReviewInboxStatus.reviewRequired);
      expect(afterBlock.recordedAt, isNull);

      // The pattern needs the same local day: a next-day credit is a
      // normal credit, not an internal transfer.
      final nextDay = await admitOne(
        _alert(
          source: 'com.google.android.apps.nbu.paisa.user',
          action: 'received',
          reference: 'REF-DAY',
          amount: 50000,
          key: 'delivery-day',
          eventTime: DateTime.utc(2026, 4, 13, 9),
        ),
      );
      final debitDay = await admitOne(
        _alert(
          reference: 'REF-DAY',
          suffix: '1234',
          key: 'delivery-day-debit',
          eventTime: DateTime.utc(2026, 4, 12, 9),
        ),
      );
      expect(nextDay.matchedId, isNull);
      expect(debitDay.status, isNot(ReviewInboxStatus.reviewRequired));
    },
  );

  // ==========================================
  // CLAIM-FIRST RECORDING (SECTIONS 5.2, 8.2, 9)
  // ==========================================

  test(
    'ordinary expense recording commits claim, ledger and link atomically',
    () async {
      final entry = await admitOne(_alert());

      final saved = await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );

      expect(saved.type, FinanceTransactionType.expense);
      expect(saved.amountPaise, 50000);
      expect(saved.accountId, 'cash');
      expect(saved.categoryId, 'expense');
      expect(saved.transactionDate, _event);

      final recorded = await getEntry(entry.id);
      expect(recorded.status, ReviewInboxStatus.recorded);
      expect(recorded.ledgerId, saved.id);
      expect(recorded.recordedAt, now);
      expect(recorded.accountId, 'cash');
      expect(await ledgerRows(), hasLength(1));
      expect(await transactions.getAccountBalancePaise('cash'), 50000);
    },
  );

  test('credited actions record as income, never as expenses', () async {
    final entry = await admitOne(_alert(action: 'credited', key: 'credit'));

    final saved = await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'income'),
    );

    expect(saved.type, FinanceTransactionType.income);
    expect(await transactions.getAccountBalancePaise('cash'), 150000);
  });

  test(
    'ordinary recording requires a category and rolls the claim back',
    () async {
      final entry = await admitOne(_alert());

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash'),
        ),
        _issue(ReviewInboxIssue.categoryRequired),
      );

      final unchanged = await getEntry(entry.id);
      expect(unchanged.status, ReviewInboxStatus.reviewRequired);
      expect(unchanged.recordedAt, isNull);
      expect(unchanged.ledgerId, isNull);
      expect(await ledgerRows(), isEmpty);

      // A later valid confirmation still works after the rollback.
      await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      expect(await ledgerRows(), hasLength(1));
    },
  );

  test(
    'invalid categories propagate repository validation and roll back',
    () async {
      final entry = await admitOne(_alert());

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'income'),
        ),
        throwsA(
          isA<FinanceTransactionError>().having(
            (error) => error.issue,
            'issue',
            FinanceTransactionIssue.categoryTypeMismatch,
          ),
        ),
      );
      final unchanged = await getEntry(entry.id);
      expect(unchanged.status, ReviewInboxStatus.reviewRequired);
      expect(unchanged.recordedAt, isNull);
      expect(await ledgerRows(), isEmpty);
    },
  );

  test(
    'refunded alerts record as corrections requiring the original',
    () async {
      final original = await transactions.createTransaction(_draft('original'));
      final entry = await admitOne(_alert(action: 'refunded', key: 'refund'));

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        _issue(ReviewInboxIssue.referenceRequired),
      );

      final saved = await repository.recordConfirmed(
        entry.id,
        ReviewRecording(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
        ),
      );

      expect(saved.type, FinanceTransactionType.expenseRefund);
      expect(saved.referenceTransactionId, original.id);
      final recorded = await getEntry(entry.id);
      expect(recorded.status, ReviewInboxStatus.recorded);
      expect(recorded.ledgerId, saved.id);
    },
  );

  test('correction integrity failures roll the claim back entirely', () async {
    final original = await transactions.createTransaction(_draft('original'));
    final entry = await admitOne(_alert(action: 'refunded', key: 'refund'));

    // Wrong account versus the original (3A rule): the correction is
    // rejected and the claim rolls back with it.
    await expectLater(
      repository.recordConfirmed(
        entry.id,
        ReviewRecording(
          accountId: 'bank',
          categoryId: 'expense',
          referenceTransactionId: original.id,
        ),
      ),
      throwsA(
        isA<FinanceTransactionError>().having(
          (error) => error.issue,
          'issue',
          FinanceTransactionIssue.accountMismatch,
        ),
      ),
    );
    final unchanged = await getEntry(entry.id);
    expect(unchanged.status, ReviewInboxStatus.reviewRequired);
    expect(unchanged.recordedAt, isNull);
    expect(unchanged.ledgerId, isNull);
    expect(await ledgerRows(), hasLength(1));

    // Over-cap corrections roll back too.
    await expectLater(
      repository.recordConfirmed(
        entry.id,
        ReviewRecording(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
        ),
      ),
      completes,
    );
    final third = await admitOne(
      _alert(action: 'refunded', key: 'refund-over', amount: 100001),
    );
    await expectLater(
      repository.recordConfirmed(
        third.id,
        ReviewRecording(
          accountId: original.accountId,
          categoryId: original.categoryId!,
          referenceTransactionId: original.id,
        ),
      ),
      throwsA(
        isA<FinanceTransactionError>().having(
          (error) => error.issue,
          'issue',
          FinanceTransactionIssue.correctionLimitExceeded,
        ),
      ),
    );
    final thirdUnchanged = await getEntry(third.id);
    expect(thirdUnchanged.status, ReviewInboxStatus.reviewRequired);
    expect(thirdUnchanged.recordedAt, isNull);
  });

  test('reversed alerts record as income reversals', () async {
    final original = await transactions.createTransaction(
      _draft('income-original', type: FinanceTransactionType.income),
    );
    final entry = await admitOne(_alert(action: 'reversed', key: 'reverse'));

    final saved = await repository.recordConfirmed(
      entry.id,
      ReviewRecording(
        accountId: original.accountId,
        categoryId: original.categoryId!,
        referenceTransactionId: original.id,
      ),
    );

    expect(saved.type, FinanceTransactionType.incomeReversal);
    expect(saved.referenceTransactionId, original.id);
  });

  test(
    'transferred alerts record as transfers between distinct accounts',
    () async {
      final entry = await admitOne(
        _alert(action: 'transferred', key: 'transfer'),
      );

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash'),
        ),
        _issue(ReviewInboxIssue.destinationRequired),
      );
      // Self-transfers are physically impossible (model + schema CHECK).
      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(
            accountId: 'cash',
            destinationAccountId: 'cash',
          ),
        ),
        throwsArgumentError,
      );

      final saved = await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', destinationAccountId: 'bank'),
      );

      expect(saved.type, FinanceTransactionType.transfer);
      expect(saved.destinationAccountId, 'bank');
      expect(await transactions.getAccountBalancePaise('cash'), 50000);
      expect(await transactions.getAccountBalancePaise('bank'), 100000);
    },
  );

  test('concurrent confirmations commit exactly one ledger entry', () async {
    final entry = await admitOne(_alert());

    Future<String> attempt() => repository
        .recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        )
        .then(
          (_) => 'saved',
          onError: (Object error) =>
              error is ReviewInboxError &&
                  error.issue == ReviewInboxIssue.alreadyRecorded
              ? 'blocked'
              : 'other:$error',
        );

    final results = await Future.wait([attempt(), attempt()]);

    expect(results.where((outcome) => outcome == 'saved'), hasLength(1));
    expect(results.where((outcome) => outcome == 'blocked'), hasLength(1));
    expect(await ledgerRows(), hasLength(1));
    final recorded = await getEntry(entry.id);
    expect(recorded.status, ReviewInboxStatus.recorded);
  });

  test(
    'retry after a committed recording never duplicates the ledger',
    () async {
      final entry = await admitOne(_alert());
      await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        _issue(ReviewInboxIssue.alreadyRecorded),
      );
      expect(await ledgerRows(), hasLength(1));
    },
  );

  test(
    'a database failure at the link step rolls back the whole recording',
    () async {
      final entry = await admitOne(_alert());
      await service.runOperation(
        (db) => db.execute(
          "CREATE TEMP TRIGGER fail_link BEFORE UPDATE OF ledger_id ON "
          "$_inboxTable WHEN NEW.ledger_id IS NOT NULL AND OLD.ledger_id IS NULL "
          "BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
        ),
      );

      await expectLater(
        repository.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );

      // Claim and ledger insert rolled back with the failed link.
      final unchanged = await getEntry(entry.id);
      expect(unchanged.status, ReviewInboxStatus.reviewRequired);
      expect(unchanged.recordedAt, isNull);
      expect(unchanged.ledgerId, isNull);
      expect(await ledgerRows(), isEmpty);

      // After the failure clears, the same confirmation commits cleanly.
      await service.runOperation((db) => db.execute('DROP TRIGGER fail_link'));
      final saved = await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      expect(saved.type, FinanceTransactionType.expense);
      expect(await ledgerRows(), hasLength(1));
    },
  );

  test('ignored entries must return to review before recording', () async {
    final entry = await admitOne(_alert());
    await repository.ignore(entry.id);

    await expectLater(
      repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.invalidState),
    );

    final returned = await repository.returnToReview(entry.id);
    expect(returned.status, ReviewInboxStatus.reviewRequired);
    await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(await ledgerRows(), hasLength(1));
  });

  test('state transitions enforce the pilot state machine', () async {
    final entry = await admitOne(_alert());

    // Ignore is idempotent; return-to-review only applies to ignored.
    await repository.ignore(entry.id);
    final ignoredAgain = await repository.ignore(entry.id);
    expect(ignoredAgain.status, ReviewInboxStatus.ignored);
    await expectLater(repository.returnToReview(entry.id), completes);
    await expectLater(
      repository.reReview(entry.id),
      _issue(ReviewInboxIssue.invalidState),
    );

    final other = await admitOne(_alert(key: 'other'));
    await expectLater(
      repository.returnToReview(other.id),
      _issue(ReviewInboxIssue.invalidState),
    );
    await repository.ignore(other.id);
    // Ignored entries cannot be recorded directly.
    await expectLater(
      repository.recordConfirmed(
        other.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.invalidState),
    );
    await repository.returnToReview(other.id);
    final recorded = await repository.recordConfirmed(
      other.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(recorded.id, isNotEmpty);
    await expectLater(
      repository.ignore(other.id),
      _issue(ReviewInboxIssue.invalidState),
    );
  });

  // ==========================================
  // DERIVED LINK STATES (SECTION 5.3)
  // ==========================================

  test('linked-entry trash, restore and edits derive at read time', () async {
    final entry = await admitOne(_alert());
    final saved = await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );

    expect((await getEntry(entry.id)).linkState, ReviewLinkState.normal);

    // Trashing the linked entry is derived, not stored.
    final trashed = await transactions.deleteTransaction(
      saved.id,
      expectedUpdatedAt: saved.updatedAt,
    );
    expect((await getEntry(entry.id)).linkState, ReviewLinkState.trashed);

    // Restoring writes nothing to the inbox: the link survives and the
    // entry stays recorded. The soft-delete lifecycle necessarily bumps
    // the ledger version, so section 5.3's version rule derives the
    // informational "changed after recording" hint after a round-trip —
    // a conservative over-warning (documented interpretation; the
    // alternative would under-warn real edits or touch the frozen v12
    // schema and the Level 3 delete path).
    final restored = await transactions.restoreTransaction(
      trashed.id,
      expectedUpdatedAt: trashed.updatedAt,
    );
    final afterRestore = await getEntry(entry.id);
    expect(afterRestore.status, ReviewInboxStatus.recorded);
    expect(afterRestore.ledgerId, saved.id);
    expect(afterRestore.recordedAt, now);
    expect(afterRestore.linkState, ReviewLinkState.edited);

    // An edit after recording surfaces the edited hint. The draft must
    // carry the restored version (stale guard) and the new amount.
    final edited = await transactions.updateTransaction(
      FinanceTransaction(
        id: restored.id,
        accountId: restored.accountId,
        categoryId: restored.categoryId,
        type: restored.type,
        amountPaise: 51000,
        transactionDate: restored.transactionDate,
        createdAt: restored.createdAt,
        updatedAt: restored.updatedAt,
        note: restored.note,
      ),
    );
    expect(edited.amountPaise, 51000);
    expect((await getEntry(entry.id)).linkState, ReviewLinkState.edited);

    // Re-review releases the link for explicit re-recording.
    final reReviewed = await repository.reReview(entry.id);
    expect(reReviewed.status, ReviewInboxStatus.reviewRequired);
    expect(reReviewed.ledgerId, isNull);
    expect(reReviewed.recordedAt, isNull);
    expect((await getEntry(entry.id)).linkState, ReviewLinkState.none);
    // The first ledger entry still exists: re-review never deletes
    // ledger data (soft-delete semantics carry the lifecycle).
    expect(await transactions.getTransactionById(saved.id), isNotNull);
    final reRecorded = await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(reRecorded.id, isNot(saved.id));
    expect((await getEntry(entry.id)).ledgerId, reRecorded.id);
  });

  // ==========================================
  // SESSION GUARDS AND ISOLATION
  // ==========================================

  test('operations refuse to run when the session is closing', () async {
    final closing = ReviewInboxRepository(
      databaseService: service,
      transactions: transactions,
      clock: () => now,
      isSessionClosing: () => true,
    );

    await expectLater(closing.admit([_alert()]), throwsStateError);
    await expectLater(closing.getInbox(), throwsStateError);
    await expectLater(
      closing.recordConfirmed('any', const ReviewRecording(accountId: 'cash')),
      throwsStateError,
    );
  });

  test('review data is isolated per user database', () async {
    await admitOne(_alert(key: 'user-a'));

    final otherService = DatabaseService.forUser('review-other');
    addTearDown(otherService.close);
    final otherTransactions = FinanceTransactionRepository(
      databaseService: otherService,
      clock: () => now,
    );
    final otherRepository = ReviewInboxRepository(
      databaseService: otherService,
      transactions: otherTransactions,
      clock: () => now,
    );

    expect(await otherRepository.getInbox(), isEmpty);
    final foreign = (await inboxRows()).single['id'] as String;
    await expectLater(
      otherRepository.recordConfirmed(
        foreign,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.entryMissing),
    );

    // The owning session still sees and can record its own entry.
    final mine = (await getInbox()).single;
    await repository.recordConfirmed(
      mine.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(await otherRepository.getInbox(), isEmpty);
  });

  // ==========================================
  // PURGE (SECTION 11.3)
  // ==========================================

  test(
    'normal purge tombstones recorded rows and preserves the ledger',
    () async {
      final recordedEntry = await admitOne(_alert(key: 'recorded'));
      await repository.recordConfirmed(
        recordedEntry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      await repository.mapAccount(
        (await admitOne(_alert(key: 'mapped', suffix: '1234'))).id,
        'bank',
      );
      await admitOne(_alert(key: 'unresolved'));
      final ledgerBefore = await ledgerRows();
      final balanceBefore = await transactions.getAccountBalancePaise('cash');

      final result = await repository.purgeReviewHistory(
        removeDedupGuards: false,
      );

      expect(result.inboxDeleted, 3);
      expect(result.mappingsDeleted, 1);
      expect(result.tombstoned, 1);
      expect(result.tombstonesDeleted, 0);
      expect(await inboxRows(), isEmpty);
      expect(await mappingRows(), isEmpty);
      // The guard survives: re-admission is a blocked duplicate.
      final tombstones = await tombstoneRows();
      expect(tombstones, hasLength(1));
      expect(tombstones.single['recorded_ledger_id'], isNotNull);
      final reAdmitted = await admitOne(_alert(key: 'recorded'));
      expect(reAdmitted.status, ReviewInboxStatus.duplicate);
      // The ledger is untouched by any purge variant.
      expect(await ledgerRows(), ledgerBefore);
      expect(await transactions.getAccountBalancePaise('cash'), balanceBefore);
    },
  );

  test(
    'complete privacy deletion removes guards; ledger stays intact',
    () async {
      final entry = await admitOne(_alert());
      await repository.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      await repository.mapAccount(
        (await admitOne(_alert(key: 'mapped', suffix: '1234'))).id,
        'bank',
      );
      final ledgerBefore = await ledgerRows();

      final result = await repository.purgeReviewHistory(
        removeDedupGuards: true,
      );

      expect(result.tombstonesDeleted, 0, reason: 'no tombstones existed yet');
      expect(result.inboxDeleted, 2);
      expect(result.mappingsDeleted, 1);
      expect(await inboxRows(), isEmpty);
      expect(await mappingRows(), isEmpty);
      expect(await tombstoneRows(), isEmpty);

      // Documented residual risk: without guards, a manually re-posted
      // delivery re-admits as a fresh, recordable row.
      final reAdmitted = await admitOne(_alert());
      expect(reAdmitted.status, ReviewInboxStatus.reviewRequired);
      await repository.recordConfirmed(
        reAdmitted.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      // ... and even that re-recording leaves the pre-purge ledger rows
      // intact (append-only; cleanup never deletes ledger data).
      final ledgerAfter = await ledgerRows();
      expect(ledgerAfter, hasLength(ledgerBefore.length + 1));
      expect(
        ledgerAfter.map((row) => row['id']),
        contains(ledgerBefore.single['id']),
      );
    },
  );

  test('sweep and purge never modify any ledger row', () async {
    final entry = await admitOne(_alert());
    await repository.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    final ledgerBefore = await ledgerRows();

    now = now.add(const Duration(days: 200));
    await repository.runRetentionSweep();
    await repository.purgeReviewHistory(removeDedupGuards: true);

    expect(await ledgerRows(), ledgerBefore);
  });

  // ==========================================
  // CORRECTION CANDIDATES (SECTIONS 10.2, 10.3)
  // ==========================================

  test('refund candidates follow the 7-day window and manual search', () async {
    // Originals on the event day, six days back (inside the default
    // window) and eight days back (outside it), on the early-opening
    // account so every window edge is legal against the opening date.
    final inside = await transactions.createTransaction(
      _draft('inside', account: 'early', date: DateTime(2026, 4, 12, 9)),
    );
    final edge = await transactions.createTransaction(
      _draft('edge', account: 'early', date: DateTime(2026, 4, 6, 9)),
    );
    final older = await transactions.createTransaction(
      _draft('older', account: 'early', date: DateTime(2026, 4, 4, 9)),
    );
    final income = await transactions.createTransaction(
      _draft(
        'income-row',
        account: 'early',
        type: FinanceTransactionType.income,
      ),
    );
    await seedMapping('com.phonepe.app', '1234', 'early');
    final entry = await admitOne(
      _alert(action: 'refunded', suffix: '1234', key: 'refund-window'),
    );

    final suggested = await repository.correctionCandidates(entry.id);
    expect(
      suggested.map((entry) => entry.id),
      containsAll([inside.id, edge.id]),
    );
    expect(suggested.map((entry) => entry.id), isNot(contains(older.id)));
    expect(suggested.map((entry) => entry.id), isNot(contains(income.id)));

    // Manual range reaches older originals.
    final manual = await repository.correctionCandidates(
      entry.id,
      fromInclusive: DateTime(2026, 4, 1),
      beforeExclusive: DateTime(2026, 4, 5),
    );
    expect(manual.map((entry) => entry.id), [older.id]);

    // Delegation parity with the transaction repository's own history.
    final delegated = await transactions.getHistory(
      accountId: 'early',
      type: FinanceTransactionType.expense,
      fromInclusive: DateTime(2026, 4, 6),
      beforeExclusive: DateTime(2026, 4, 13),
    );
    expect(
      (await repository.correctionCandidates(entry.id)).map((e) => e.id),
      delegated.entries.map((e) => e.id),
    );
  });

  test('reversal candidates propose income originals only', () async {
    final income = await transactions.createTransaction(
      _draft('income-row', type: FinanceTransactionType.income),
    );
    await transactions.createTransaction(_draft('expense-row'));
    await seedMapping('com.phonepe.app', '1234', 'cash');
    final entry = await admitOne(
      _alert(action: 'reversed', suffix: '1234', key: 'reverse-window'),
    );

    final candidates = await repository.correctionCandidates(entry.id);

    expect(candidates.map((entry) => entry.id), [income.id]);
  });

  test('correction candidates enforce their preconditions', () async {
    final ordinary = await admitOne(_alert(key: 'ordinary'));
    await expectLater(
      repository.correctionCandidates(ordinary.id),
      _issue(ReviewInboxIssue.notCorrectionAction),
    );

    final unmapped = await admitOne(
      _alert(action: 'refunded', key: 'unmapped-refund'),
    );
    await expectLater(
      repository.correctionCandidates(unmapped.id),
      _issue(ReviewInboxIssue.noAccount),
    );

    await expectLater(
      repository.correctionCandidates('missing'),
      _issue(ReviewInboxIssue.entryMissing),
    );
  });
}
