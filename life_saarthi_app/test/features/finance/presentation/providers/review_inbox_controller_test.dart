import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_admission.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_entry.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/review_inbox_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_ledger_revision_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_figures_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_controller.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_pilot.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 4 (D12/D13): feature-gated production wiring of the
// durable review inbox. The controller is session-scoped, disabled by
// default, and every durable operation passes the feature/consent/access/
// session gate chain. Recording is explicitly user-confirmed; Finance
// consumers refresh only after successful commits. Isolated host test
// databases only; no production ingestion, no native changes.

final _posted = DateTime.utc(2026, 4, 12, 10);
final _event = DateTime.utc(2026, 4, 12, 9, 58);
final _opening = DateTime.utc(2026, 4, 12);

var now = DateTime.utc(2026, 4, 13, 8);

const _inboxTable = 'review_inbox';
const _ledgerTable = 'finance_transactions';
const _mappingTable = 'review_account_map';
const _tombstoneTable = 'review_dedup_tombstones';

String _key(String seed) => Sha256Utils.hexOfString(seed);

ReviewAdmission _alert({
  String source = 'com.phonepe.app',
  String action = 'paid',
  int amount = 50000,
  String key = 'delivery-1',
  String? reference,
  String? suffix,
  String? party,
}) => ReviewAdmission(
  source: source,
  action: action,
  amountPaise: amount,
  deliveryKey: _key(key),
  posted: _posted,
  reference: reference,
  suffix: suffix,
  party: party,
  eventTime: _event,
);

Matcher _issue(ReviewInboxIssue issue) => throwsA(
  isA<ReviewInboxError>().having((error) => error.issue, 'issue', issue),
);

Matcher _stateError([String? message]) => throwsA(
  isA<StateError>().having(
    (error) => error.message,
    'message',
    message ?? isNotNull,
  ),
);

/// Gated repository wrapper for concurrency/disposal/failure tests. The
/// inner repository is constructed directly (not through the container) so
/// the override cannot recurse.
class _GatedReviewRepository extends Fake implements ReviewInboxRepository {
  _GatedReviewRepository(this.inner);

  final ReviewInboxRepository inner;
  final Completer<void> recordGate = Completer<void>();
  final Completer<void> retentionGate = Completer<void>();
  Object? retentionError;
  int recordCalls = 0;
  int retentionCalls = 0;

  @override
  Future<FinanceTransaction> recordConfirmed(
    String entryId,
    ReviewRecording recording,
  ) async {
    recordCalls++;
    await recordGate.future;
    return inner.recordConfirmed(entryId, recording);
  }

  @override
  Future<List<ReviewInboxEntry>> getInbox({
    ReviewInboxStatus? status,
    String? source,
    String? accountId,
    int limit = 100,
  }) => inner.getInbox(
    status: status,
    source: source,
    accountId: accountId,
    limit: limit,
  );

  @override
  Future<ReviewRetentionSweep> runRetentionSweep() async {
    retentionCalls++;
    await retentionGate.future;
    final error = retentionError;
    if (error != null) throw error;
    return inner.runRetentionSweep();
  }
}

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository transactions;
  late ReviewInboxRepository repository;
  late ProviderContainer container;
  late ReviewInboxController controller;

  ReviewInboxControllerState state() =>
      container.read(reviewInboxControllerProvider);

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
        'finance_accounts',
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
        'finance_categories',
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

  Future<List<Map<String, Object?>>> rows(String table) =>
      service.runOperation((db) => db.query(table));

  Future<int> count(String table) async => (await rows(table)).length;

  /// Direct bounded inbox seeding for backlog/bounded-load fixtures (the
  /// admission path is covered by the repository suite; these rows only
  /// exercise controller-side scheduling and pagination).
  Future<void> seedInboxRows(int count, {required String statusPrefix}) =>
      service.runOperation((db) async {
        final batch = db.batch();
        for (var i = 0; i < count; i++) {
          batch.insert(_inboxTable, {
            'id': 'row-$statusPrefix-$i',
            'source': 'com.phonepe.app',
            'action': 'paid',
            'amount_paise': 1000,
            'delivery_key': _key('backlog-$statusPrefix-$i'),
            'content_fingerprint': _key('fingerprint-$statusPrefix-$i'),
            'key_reused': 0,
            'reference': null,
            'suffix': null,
            'party': null,
            'posted_ms': _posted.millisecondsSinceEpoch,
            'event_time_ms': _event.millisecondsSinceEpoch,
            'status': 'review_required',
            'account_id': null,
            'ledger_id': null,
            'matched_id': null,
            'recorded_at_ms': null,
            'created_at_ms': now.millisecondsSinceEpoch - i,
            'updated_at_ms': now.millisecondsSinceEpoch - i,
          });
        }
        await batch.commit(noResult: true);
      });

  Future<ReviewInboxEntry> admitOne(ReviewAdmission alert) async =>
      (await repository.admit([alert])).single;

  Future<ReviewInboxEntry> mappedEntry({
    String action = 'paid',
    String key = 'delivery-1',
    String accountId = 'cash',
    String? reference,
    int amount = 50000,
  }) async {
    final entry = await admitOne(
      _alert(
        action: action,
        key: key,
        suffix: '1234',
        reference: reference,
        amount: amount,
      ),
    );
    return repository.mapAccount(entry.id, accountId);
  }

  Future<FinanceTransaction> seedLedger({
    String account = 'cash',
    String category = 'expense',
    FinanceTransactionType type = FinanceTransactionType.expense,
    int amount = 100000,
    DateTime? date,
  }) => transactions.createTransaction(
    transactions.newTransactionDraft(
      accountId: account,
      categoryId: category,
      type: type,
      amountPaise: amount,
      transactionDate: date ?? DateTime(2026, 4, 12, 12),
    ),
  );

  Future<void> grantFullGates() async {
    controller.setConsent(true);
    controller.setNotificationAccessGranted(true);
  }

  ProviderContainer buildContainer({
    bool featureEnabled = true,
    ReviewInboxRepository? repositoryOverride,
  }) {
    final created = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(service),
        if (featureEnabled)
          reviewInboxFeatureEnabledProvider.overrideWithValue(true),
        reviewInboxClockProvider.overrideWithValue(() => now),
        if (repositoryOverride != null)
          reviewInboxRepositoryProvider.overrideWithValue(repositoryOverride),
      ],
    );
    addTearDown(created.dispose);
    return created;
  }

  setUp(() async {
    now = DateTime.utc(2026, 4, 13, 8);
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_review_ctl_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('review-ctl-test');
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
    container = buildContainer();
    controller = container.read(reviewInboxControllerProvider.notifier);
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  // ==========================================
  // A. FEATURE GATE — DISABLED BY DEFAULT
  // ==========================================

  test('the feature gate is disabled by default', () {
    final plain = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(service)],
    );
    addTearDown(plain.dispose);

    expect(plain.read(reviewInboxFeatureEnabledProvider), isFalse);
    expect(
      plain.read(reviewInboxControllerProvider).loadState,
      ReviewInboxLoadState.disabled,
    );
  });

  test('while disabled the controller is inert: every operation refused, '
      'nothing persisted, startup does nothing', () async {
    final plain = buildContainer(featureEnabled: false);
    final plainController = plain.read(reviewInboxControllerProvider.notifier);
    final disabled = _stateError('The durable review inbox is disabled.');

    expect(
      plain.read(reviewInboxControllerProvider).loadState,
      ReviewInboxLoadState.disabled,
    );
    await expectLater(plainController.loadInbox(), disabled);
    await expectLater(plainController.admitBatch([_alert()]), disabled);
    await expectLater(
      plainController.recordConfirmed(
        'entry',
        const ReviewRecording(accountId: 'cash'),
      ),
      disabled,
    );
    await expectLater(plainController.ignore('entry'), disabled);
    await expectLater(
      plainController.purgeReviewHistory(removeDedupGuards: true),
      disabled,
    );
    await expectLater(plainController.runRetention(), disabled);
    // The startup hook itself never throws and performs no work.
    await plainController.startSession();

    // Consent cannot even be granted while the gate is off.
    plainController.setConsent(true);
    expect(plain.read(reviewInboxControllerProvider).consentGranted, isFalse);

    expect(await count(_inboxTable), 0);
    expect(await count(_ledgerTable), 0);
    expect(await count(_mappingTable), 0);
    expect(await count(_tombstoneTable), 0);
  });

  // ==========================================
  // B. CONSENT AND NOTIFICATION-ACCESS GATES
  // ==========================================

  test('writes require explicit consent; reads work without it', () async {
    final entry = await mappedEntry();

    await expectLater(
      controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _stateError('Review inbox consent is not granted.'),
    );
    await expectLater(
      controller.ignore(entry.id),
      _stateError('Review inbox consent is not granted.'),
    );
    await expectLater(
      controller.admitBatch([_alert(key: 'delivery-x')]),
      _stateError('Review inbox consent is not granted.'),
    );

    // Reads are available without consent (the operator's own data).
    await controller.loadInbox();
    expect(state().loadState, ReviewInboxLoadState.ready);
    expect(state().entries, hasLength(1));
  });

  test('consent revocation takes effect immediately', () async {
    final entry = await mappedEntry();
    controller.setConsent(true);
    expect(state().consentGranted, isTrue);

    controller.setConsent(false);
    expect(state().consentGranted, isFalse);
    await expectLater(
      controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _stateError('Review inbox consent is not granted.'),
    );
    expect(await count(_ledgerTable), 0);
  });

  test('admission requires notification access; revocation fails closed; '
      'recording already-admitted rows stays available', () async {
    // Consent only: notification access is still denied here.
    controller.setConsent(true);

    // Access not yet granted: admission is refused.
    await expectLater(
      controller.admitBatch([_alert()]),
      _stateError('Notification access is not granted.'),
    );
    expect(await count(_inboxTable), 0);

    controller.setNotificationAccessGranted(true);
    final admitted = await controller.admitBatch([_alert(suffix: '1234')]);
    // Unmapped ordinary alerts land in review_required (repository suite).
    expect(admitted.single.status, ReviewInboxStatus.reviewRequired);

    // Revocation closes admission...
    controller.setNotificationAccessGranted(false);
    await expectLater(
      controller.admitBatch([_alert(key: 'delivery-2')]),
      _stateError('Notification access is not granted.'),
    );

    // ...but does not retroactively block operator confirmation of the
    // already-admitted row (trust gates ingestion, not bookkeeping).
    final saved = await controller.recordConfirmed(
      admitted.single.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(saved.type, FinanceTransactionType.expense);
  });

  test('an empty admission batch is a no-op and touches no database', () async {
    await grantFullGates();

    expect(await controller.admitBatch(const []), isEmpty);
    expect(await count(_inboxTable), 0);
  });

  // ==========================================
  // C. ADMISSION CONTRACT (FAIL-CLOSED; NEVER SYNTHETIC)
  // ==========================================

  test('invalid native delivery identities are rejected fail-closed with '
      'zero persistence', () async {
    await grantFullGates();

    // The pilot's transient UUIDv3-style key (36 characters, MD5-based)
    // never satisfies the permanent 64-hex SHA-256 admission contract.
    // Sub-step 6 (D14) refined the native emitter to produce conforming
    // versioned keys; this guard stays valid for any malformed or legacy
    // shaped identity.
    const uuidV3Style = '550e8400-e29b-41d4-a716-446655440000';
    await expectLater(
      controller.admitBatch([
        ReviewAdmission(
          source: 'com.phonepe.app',
          action: 'paid',
          amountPaise: 50000,
          deliveryKey: uuidV3Style,
          posted: _posted,
          eventTime: _event,
        ),
      ]),
      _issue(ReviewInboxIssue.invalidAdmission),
    );

    expect(await count(_inboxTable), 0);
    expect(await count(_ledgerTable), 0);
    expect(state().lastIssue, ReviewInboxIssue.invalidAdmission);
  });

  test('unqualified notification sources are rejected', () async {
    await grantFullGates();

    await expectLater(
      controller.admitBatch([_alert(source: 'com.example.unqualified')]),
      _issue(ReviewInboxIssue.invalidAdmission),
    );
    expect(await count(_inboxTable), 0);
  });

  test('synthetic previews never enter durable storage and the transient '
      'pilot shares no admission path', () async {
    await grantFullGates();

    // Synthetic previews never carry a conforming identity: the native
    // preview emits a non-hex 'synthetic-N' marker, and any UUIDv3-style
    // key (as below) is likewise rejected by the durable repository before
    // any write (contract above). The controller exposes no path from the
    // transient pilot into storage.
    await expectLater(
      controller.admitBatch([
        ReviewAdmission(
          source: 'com.phonepe.app',
          action: 'paid',
          amountPaise: 12345601,
          deliveryKey: '6f2a1c9e-3b7d-4c11-9a2e-8d5f0b6c4e12',
          posted: _posted,
          eventTime: _event,
          reference: 'SYNTHETIC',
        ),
      ]),
      _issue(ReviewInboxIssue.invalidAdmission),
    );
    expect(await count(_inboxTable), 0);
    expect(await count(_ledgerTable), 0);

    // The transient pilot provider remains independent and untouched.
    expect(container.read(reviewPilotProvider), isEmpty);
  });

  // ==========================================
  // D. BOUNDED LOADING AND STATE
  // ==========================================

  test('inbox loading is bounded, newest-first and limit-validated', () async {
    await seedInboxRows(150, statusPrefix: 'load');

    await controller.loadInbox();
    expect(state().entries, hasLength(ReviewInboxController.inboxLimit));
    expect(state().hasLoaded, isTrue);
    expect(state().loadState, ReviewInboxLoadState.ready);
    // Newest first: seeded created_at_ms decreases with the index.
    expect(state().entries.first.id, 'row-load-0');

    await controller.loadInbox(limit: 200);
    expect(state().entries, hasLength(150));

    await expectLater(controller.loadInbox(limit: 0), throwsRangeError);
    await expectLater(controller.loadInbox(limit: 201), throwsRangeError);
  });

  test(
    'a failed refresh keeps loaded entries and surfaces the failure',
    () async {
      await seedInboxRows(3, statusPrefix: 'keep');
      await controller.loadInbox();
      expect(state().entries, hasLength(3));

      // Closing the database makes the next read fail genuinely; the
      // controller must not mask the loaded entries nor crash.
      await service.close();
      await controller.loadInbox();

      expect(state().loadState, ReviewInboxLoadState.failed);
      expect(state().entries, hasLength(3));
      expect(state().hasLoaded, isTrue);
    },
  );

  // ==========================================
  // E. ACCOUNT MAPPING AND REMOVAL
  // ==========================================

  test('mapping persists the account and re-evaluates the entry', () async {
    await grantFullGates();
    final entry = await admitOne(_alert(suffix: '1234'));
    expect(entry.status, ReviewInboxStatus.reviewRequired);

    final mapped = await controller.mapAccount(entry.id, 'cash');

    expect(mapped.accountId, 'cash');
    expect(state().entries.single.accountId, 'cash');
    expect(await count(_mappingTable), 1);
  });

  test(
    'mapping rejects archived accounts and removes mappings explicitly',
    () async {
      await grantFullGates();
      final entry = await admitOne(_alert(suffix: '1234'));

      await expectLater(
        controller.mapAccount(entry.id, 'archived'),
        _issue(ReviewInboxIssue.accountArchived),
      );
      expect(await count(_mappingTable), 0);

      await controller.mapAccount(entry.id, 'cash');
      await controller.removeAccountMapping(entry.id);
      expect(await count(_mappingTable), 0);
      // Existing entries are untouched by removal.
      expect(state().entries.single.accountId, 'cash');
    },
  );

  test('mappings are readable without consent; removal is consent-gated and '
      'touches only the mapping table', () async {
    final entry = await admitOne(_alert(suffix: '1234'));
    await repository.mapAccount(entry.id, 'cash');
    final other = await admitOne(_alert(suffix: '9999', key: 'delivery-2'));
    await repository.mapAccount(other.id, 'bank');

    // Reads stay available without consent (privacy/mapping settings must
    // not depend on review consent) but keep the feature gate.
    final mappings = await controller.accountMappings();
    expect(mappings, hasLength(2));
    expect(
      mappings.map((mapping) => '${mapping.source}/${mapping.suffix}').toList(),
      ['com.phonepe.app/1234', 'com.phonepe.app/9999'],
    );

    // Removal is consent-gated.
    await expectLater(
      controller.removeMapping(source: 'com.phonepe.app', suffix: '1234'),
      _stateError('Review inbox consent is not granted.'),
    );

    controller.setConsent(true);
    await controller.removeMapping(source: 'com.phonepe.app', suffix: '1234');

    // Only the targeted mapping is gone; the other survives.
    expect(
      (await controller.accountMappings()).map((mapping) => mapping.suffix),
      ['9999'],
    );
    // Entries keep their mapped outcomes; the inbox stays intact.
    expect(state().entries, hasLength(2));
    expect(
      state().entries.firstWhere((item) => item.id == entry.id).accountId,
      'cash',
    );
    // Future admissions for the removed suffix are unmapped.
    final future = await admitOne(_alert(suffix: '1234', key: 'delivery-3'));
    expect(future.status, ReviewInboxStatus.reviewRequired);
    expect(future.accountId, isNull);
    expect(state().lastIssue, isNull);

    // Blank keys are rejected without leaking an in-flight action.
    await expectLater(
      controller.removeMapping(source: ' ', suffix: '1234'),
      throwsArgumentError,
    );
    expect(state().activeEntryId, isNull);
  });

  // ==========================================
  // F. DUPLICATE AND CORRECTION CANDIDATES
  // ==========================================

  test(
    'duplicate candidates surface same-reference entries without merging',
    () async {
      await grantFullGates();
      final first = await admitOne(_alert(key: 'd1', reference: 'REF-9'));
      final second = await admitOne(_alert(key: 'd2', reference: 'REF-9'));

      final candidates = await controller.duplicateCandidates(first.id);

      expect(candidates, hasLength(1));
      expect(candidates.single.id, second.id);
      // Both rows stay visible and independently reviewable.
      expect(await count(_inboxTable), 2);

      final noReference = await admitOne(_alert(key: 'd3'));
      expect(await controller.duplicateCandidates(noReference.id), isEmpty);

      await expectLater(
        controller.duplicateCandidates('missing-id'),
        _issue(ReviewInboxIssue.entryMissing),
      );
    },
  );

  test(
    'linkMatched is an explicit consent-gated annotation, never a merge',
    () async {
      final first = await admitOne(_alert(key: 'l1', reference: 'REF-9'));
      final second = await admitOne(_alert(key: 'l2', reference: 'REF-9'));

      // Operator annotation requires consent (like every mapping/status
      // write); notification access is not involved.
      await expectLater(
        controller.linkMatched(first.id, second.id),
        _stateError('Review inbox consent is not granted.'),
      );

      controller.setConsent(true);
      final linked = await controller.linkMatched(first.id, second.id);

      expect(linked.matchedId, second.id);
      // The published state reflects the annotation after the reload...
      expect(
        state().entries.firstWhere((item) => item.id == first.id).matchedId,
        second.id,
      );
      // ...and both rows stay independently reviewable: no merge, no
      // automatic status change, and the matched side is untouched.
      expect(await count(_inboxTable), 2);
      expect(
        state().entries.firstWhere((item) => item.id == second.id).matchedId,
        isNull,
      );
      expect(state().lastIssue, isNull);

      // A conflicting amount violates the exact-match join condition; the
      // issue surfaces for operator feedback and the inbox stays honest.
      final conflict = await admitOne(
        _alert(key: 'l3', reference: 'REF-9', amount: 61000),
      );
      await expectLater(
        controller.linkMatched(first.id, conflict.id),
        _issue(ReviewInboxIssue.invalidMatch),
      );
      expect(state().lastIssue, ReviewInboxIssue.invalidMatch);

      // Missing entries surface entryMissing.
      await expectLater(
        controller.linkMatched(first.id, 'missing-id'),
        _issue(ReviewInboxIssue.entryMissing),
      );
      expect(state().lastIssue, ReviewInboxIssue.entryMissing);
      expect(state().activeEntryId, isNull);
    },
  );

  test(
    'correction candidates delegate to validated history per action',
    () async {
      await grantFullGates();
      final original = await seedLedger(amount: 100000);
      final refundEntry = await mappedEntry(
        action: 'refunded',
        key: 'refund-1',
      );

      final candidates = await controller.correctionCandidates(refundEntry.id);

      expect(candidates, hasLength(1));
      expect(candidates.single.id, original.id);
      expect(candidates.single.type, FinanceTransactionType.expense);

      // A reversal alert proposes income originals, not expenses.
      final reversalEntry = await mappedEntry(
        action: 'reversed',
        key: 'reversal-1',
      );
      expect(await controller.correctionCandidates(reversalEntry.id), isEmpty);

      // Non-correction actions and unmapped alerts are refused.
      final ordinary = await mappedEntry(key: 'ordinary-1');
      await expectLater(
        controller.correctionCandidates(ordinary.id),
        _issue(ReviewInboxIssue.notCorrectionAction),
      );
      final unmapped = await admitOne(
        _alert(action: 'refunded', key: 'refund-2'),
      );
      await expectLater(
        controller.correctionCandidates(unmapped.id),
        _issue(ReviewInboxIssue.noAccount),
      );
    },
  );

  // ==========================================
  // G. TRANSITIONS AND EXPLICIT RE-REVIEW
  // ==========================================

  test('ignore and return-to-review are explicit and state-guarded', () async {
    await grantFullGates();
    final entry = await mappedEntry();

    final ignored = await controller.ignore(entry.id);
    expect(ignored.status, ReviewInboxStatus.ignored);
    expect(state().entries.single.status, ReviewInboxStatus.ignored);

    final returned = await controller.returnToReview(entry.id);
    expect(returned.status, ReviewInboxStatus.reviewRequired);

    // Returning a non-ignored entry is an invalid state.
    await expectLater(
      controller.returnToReview(entry.id),
      _issue(ReviewInboxIssue.invalidState),
    );
  });

  test('re-review releases the ledger link of a recorded entry only', () async {
    await grantFullGates();
    final entry = await mappedEntry();
    final saved = await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    expect(state().entries.single.status, ReviewInboxStatus.recorded);

    final reopened = await controller.reReview(entry.id);

    expect(reopened.status, ReviewInboxStatus.reviewRequired);
    expect(reopened.ledgerId, isNull);
    expect(reopened.recordedAt, isNull);
    // The linked ledger entry itself is untouched (section 5.3).
    expect(await transactions.getTransactionById(saved.id), isNotNull);

    await expectLater(
      controller.reReview(entry.id),
      _issue(ReviewInboxIssue.invalidState),
    );
  });

  // ==========================================
  // H. USER-CONFIRMED RECORDING (ALL FIVE DISPATCHES)
  // ==========================================

  test(
    'recording an expense refreshes balances, summaries and revisions',
    () async {
      await grantFullGates();
      final entry = await mappedEntry();

      final saved = await controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );

      expect(saved.type, FinanceTransactionType.expense);
      expect(saved.amountPaise, 50000);
      expect(await transactions.getAccountBalancePaise('cash'), 50000);
      expect(container.read(financeLedgerRevisionProvider), (
        all: 1,
        expenses: 1,
      ));
      final summary = await container.read(
        financeTransactionSummaryProvider((
          accountId: 'cash',
          categoryId: null,
          type: null,
          fromInclusive: null,
          beforeExclusive: null,
          search: '',
        )).future,
      );
      expect(summary.expensePaise, 50000);
      // The controller state reflects the committed recording.
      expect(state().entries.single.status, ReviewInboxStatus.recorded);
      expect(state().entries.single.ledgerId, saved.id);
      expect(state().activeEntryId, isNull);
      expect(state().lastIssue, isNull);
    },
  );

  test('recording income refreshes the income side only', () async {
    await grantFullGates();
    final entry = await mappedEntry(action: 'received', key: 'in-1');

    final saved = await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'income'),
    );

    expect(saved.type, FinanceTransactionType.income);
    expect(await transactions.getAccountBalancePaise('cash'), 150000);
    expect(container.read(financeLedgerRevisionProvider), (
      all: 1,
      expenses: 0,
    ));
    final summary = await container.read(
      financeTransactionSummaryProvider((
        accountId: 'cash',
        categoryId: null,
        type: null,
        fromInclusive: null,
        beforeExclusive: null,
        search: '',
      )).future,
    );
    expect(summary.incomePaise, 50000);
  });

  test('recording a transfer moves both account balances', () async {
    await grantFullGates();
    final entry = await mappedEntry(action: 'transferred', key: 'tr-1');

    final saved = await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', destinationAccountId: 'bank'),
    );

    expect(saved.type, FinanceTransactionType.transfer);
    expect(await transactions.getAccountBalancePaise('cash'), 50000);
    // Bank opens at 50000 and receives the transfer.
    expect(await transactions.getAccountBalancePaise('bank'), 100000);
    expect(container.read(financeLedgerRevisionProvider), (
      all: 1,
      expenses: 0,
    ));
  });

  test(
    'recording a refund nets the expense and bumps the spending revision',
    () async {
      await grantFullGates();
      final original = await seedLedger(amount: 100000);
      final entry = await mappedEntry(
        action: 'refunded',
        key: 'ref-1',
        amount: 30000,
      );

      final saved = await controller.recordConfirmed(
        entry.id,
        ReviewRecording(
          accountId: 'cash',
          categoryId: 'expense',
          referenceTransactionId: original.id,
        ),
      );

      expect(saved.type, FinanceTransactionType.expenseRefund);
      expect(saved.referenceTransactionId, original.id);
      // D13 event-period semantics: balance += refund; expense nets down.
      expect(await transactions.getAccountBalancePaise('cash'), 30000);
      // The expenses revision bump keeps budget consumers fresh (sub-step 4).
      expect(container.read(financeLedgerRevisionProvider), (
        all: 1,
        expenses: 1,
      ));
      final summary = await container.read(
        financeTransactionSummaryProvider((
          accountId: 'cash',
          categoryId: null,
          type: null,
          fromInclusive: null,
          beforeExclusive: null,
          search: '',
        )).future,
      );
      expect(summary.expensePaise, 70000);
    },
  );

  test(
    'recording a reversal nets the income and leaves spending alone',
    () async {
      await grantFullGates();
      final original = await seedLedger(
        category: 'income',
        type: FinanceTransactionType.income,
        amount: 80000,
      );
      final entry = await mappedEntry(
        action: 'reversed',
        key: 'rev-1',
        amount: 20000,
      );

      final saved = await controller.recordConfirmed(
        entry.id,
        ReviewRecording(
          accountId: 'cash',
          categoryId: 'income',
          referenceTransactionId: original.id,
        ),
      );

      expect(saved.type, FinanceTransactionType.incomeReversal);
      expect(await transactions.getAccountBalancePaise('cash'), 160000);
      expect(container.read(financeLedgerRevisionProvider), (
        all: 1,
        expenses: 0,
      ));
      final summary = await container.read(
        financeTransactionSummaryProvider((
          accountId: 'cash',
          categoryId: null,
          type: null,
          fromInclusive: null,
          beforeExclusive: null,
          search: '',
        )).future,
      );
      expect(summary.incomePaise, 60000);
    },
  );

  test('recording requirements are enforced with zero partial state', () async {
    await grantFullGates();

    final ordinary = await mappedEntry(key: 'req-1');
    await expectLater(
      controller.recordConfirmed(
        ordinary.id,
        const ReviewRecording(accountId: 'cash'),
      ),
      _issue(ReviewInboxIssue.categoryRequired),
    );

    final refund = await mappedEntry(action: 'refunded', key: 'req-2');
    await expectLater(
      controller.recordConfirmed(
        refund.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.referenceRequired),
    );

    final transfer = await mappedEntry(action: 'transferred', key: 'req-3');
    await expectLater(
      controller.recordConfirmed(
        transfer.id,
        const ReviewRecording(accountId: 'cash'),
      ),
      _issue(ReviewInboxIssue.destinationRequired),
    );

    // Nothing recorded, nothing claimed, no revision published.
    expect(await count(_ledgerTable), 0);
    expect(container.read(financeLedgerRevisionProvider), (
      all: 0,
      expenses: 0,
    ));
    await controller.loadInbox();
    expect(state().entries, hasLength(3));
    for (final entry in state().entries) {
      expect(entry.status, isNot(ReviewInboxStatus.recorded));
      expect(entry.ledgerId, isNull);
    }
    expect(state().activeEntryId, isNull);
  });

  test(
    'concurrent confirmation is blocked while an action is in flight',
    () async {
      final gated = _GatedReviewRepository(repository);
      final gatedContainer = buildContainer(repositoryOverride: gated);
      final gatedController = gatedContainer.read(
        reviewInboxControllerProvider.notifier,
      );
      gatedController.setConsent(true);
      gatedController.setNotificationAccessGranted(true);
      final entry = await mappedEntry();

      final first = gatedController.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      expect(gatedController.state.activeEntryId, entry.id);
      // Double-tap / concurrent action: refused while the first is pending.
      await expectLater(
        gatedController.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        _stateError('Another review inbox action is in progress.'),
      );
      await expectLater(
        gatedController.ignore(entry.id),
        _stateError('Another review inbox action is in progress.'),
      );

      gated.recordGate.complete();
      final saved = await first;
      expect(gated.recordCalls, 1);
      expect(gatedController.state.activeEntryId, isNull);
      expect(saved.type, FinanceTransactionType.expense);
      expect(await count(_ledgerTable), 1);
    },
  );

  test('a retry after a committed recording surfaces alreadyRecorded exactly '
      'once and never duplicates the ledger entry', () async {
    await grantFullGates();
    final entry = await mappedEntry();

    final saved = await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    await expectLater(
      controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _issue(ReviewInboxIssue.alreadyRecorded),
    );

    expect(await count(_ledgerTable), 1);
    expect(state().lastIssue, ReviewInboxIssue.alreadyRecorded);
    // The inbox reloaded so the committed state stays visible.
    expect(state().entries.single.status, ReviewInboxStatus.recorded);
    expect(state().entries.single.ledgerId, saved.id);
    expect(state().activeEntryId, isNull);
  });

  test(
    'a failed ledger insert rolls the claim back and publishes nothing',
    () async {
      await grantFullGates();
      final entry = await mappedEntry();
      await controller.loadInbox();

      await service.runOperation(
        (db) => db.execute(
          'CREATE TEMP TRIGGER fail_ledger BEFORE INSERT ON $_ledgerTable '
          'BEGIN SELECT RAISE(ABORT, \'test rejection\'); END',
        ),
      );

      await expectLater(
        controller.recordConfirmed(
          entry.id,
          const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
        ),
        throwsA(isA<Exception>()),
      );

      // The claim rolled back with the ledger insert: no torn state.
      expect(await count(_ledgerTable), 0);
      expect(state().entries.single.status, isNot(ReviewInboxStatus.recorded));
      expect(state().entries.single.ledgerId, isNull);
      expect(container.read(financeLedgerRevisionProvider), (
        all: 0,
        expenses: 0,
      ));
      expect(state().activeEntryId, isNull);

      await service.runOperation(
        (db) => db.execute('DROP TRIGGER fail_ledger'),
      );
      // After the failure clears, the same confirmation still works.
      final saved = await controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      expect(saved.type, FinanceTransactionType.expense);
      expect(await count(_ledgerTable), 1);
    },
  );

  // ==========================================
  // I. RETENTION SCHEDULING
  // ==========================================

  test(
    'startup retention does nothing while the feature is disabled',
    () async {
      await seedInboxRows(2, statusPrefix: 'idle');
      now = now.add(const Duration(days: 31));

      final plain = buildContainer(featureEnabled: false);
      await plain.read(reviewInboxControllerProvider.notifier).startSession();

      expect(await count(_inboxTable), 2);
    },
  );

  test('startup retention runs the bounded sweep when enabled', () async {
    await grantFullGates();
    final entry = await mappedEntry();
    await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    await seedInboxRows(1, statusPrefix: 'stale');

    // Age everything past the unresolved window (30 days) but keep the
    // recorded row inside its 90-day evidence window.
    now = now.add(const Duration(days: 31));
    await controller.startSession();

    expect(state().lastRetention, isNotNull);
    expect(state().lastRetention!.unresolvedExpired, 1);
    expect(state().lastRetention!.recordedExpired, 0);
    expect(state().retentionFailed, isFalse);
    // The recorded evidence row survives; the stale unresolved row is gone.
    expect(await count(_inboxTable), 1);
    expect(await count(_ledgerTable), 1);
  });

  test('the at-most-once-daily guard skips repeats unless forced', () async {
    await seedInboxRows(2, statusPrefix: 'daily');
    now = now.add(const Duration(days: 31));

    final first = await controller.runRetention();
    expect(first.unresolvedExpired, 2);
    expect(await count(_inboxTable), 0);

    // A fresh backlog inside the same 24-hour window is not swept again.
    await seedInboxRows(3, statusPrefix: 'daily2');
    now = now.add(const Duration(hours: 23, minutes: 9));
    final second = await controller.runRetention();
    expect(second.skipped, isTrue);
    expect(second.passes, 0);
    expect(await count(_inboxTable), 3);

    // Past the window the sweep runs again and clears the aged backlog.
    now = now.add(const Duration(days: 31));
    final third = await controller.runRetention();
    expect(third.skipped, isFalse);
    expect(third.unresolvedExpired, 3);
    expect(await count(_inboxTable), 0);

    // force bypasses the guard inside the window: the sweep runs even though
    // no sweep is due (the young row is not old enough to expire — the point
    // is that the guard was bypassed, not that rows aged).
    await seedInboxRows(1, statusPrefix: 'daily3');
    now = now.add(const Duration(hours: 12));
    final forced = await controller.runRetention(force: true);
    expect(forced.skipped, isFalse);
    expect(forced.passes, greaterThan(0));
    expect(await count(_inboxTable), 1);
  });

  test('concurrent retention calls join a single in-flight sweep', () async {
    final gated = _GatedReviewRepository(repository);
    final gatedContainer = buildContainer(repositoryOverride: gated);
    final gatedController = gatedContainer.read(
      reviewInboxControllerProvider.notifier,
    );

    final first = gatedController.runRetention();
    final second = gatedController.runRetention();
    expect(
      gatedContainer.read(reviewInboxControllerProvider).isRetentionRunning,
      isTrue,
    );

    gated.retentionGate.complete();
    final outcomes = await Future.wait([first, second]);

    expect(gated.retentionCalls, 1);
    expect(outcomes[0], same(outcomes[1]));
    expect(
      gatedContainer.read(reviewInboxControllerProvider).isRetentionRunning,
      isFalse,
    );
  });

  test('a backlog larger than one bounded batch is processed across capped '
      'passes without unbounded work', () async {
    await seedInboxRows(450, statusPrefix: 'backlog');
    now = now.add(const Duration(days: 31));

    final outcome = await controller.runRetention(force: true);

    // 200 + 200 + 50 expired rows, plus one final no-op pass that detects
    // convergence (bounded by construction).
    expect(outcome.passes, 4);
    expect(outcome.unresolvedExpired, 450);
    expect(await count(_inboxTable), 0);

    // A pathological backlog stops at the pass cap; the remainder waits for
    // the next daily/startup window. Bounded work, guaranteed convergence.
    await seedInboxRows(2500, statusPrefix: 'cap');
    now = now.add(const Duration(days: 31));
    final capped = await controller.runRetention(force: true);
    expect(capped.passes, ReviewInboxController.maxCatchUpPasses);
    expect(
      capped.unresolvedExpired,
      ReviewInboxController.maxCatchUpPasses * 200,
    );
    expect(await count(_inboxTable), 500);
  });

  test('recorded evidence expires at 90 days with an atomic tombstone and '
      'tombstones expire at 120 days; the ledger is never touched', () async {
    await grantFullGates();
    final entry = await mappedEntry();
    await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    final ledgerBefore = await rows(_ledgerTable);
    final balanceBefore = await transactions.getAccountBalancePaise('cash');

    // 91 days: recorded evidence expires and is tombstoned in the same pass.
    now = now.add(const Duration(days: 91));
    final expired = await controller.runRetention(force: true);
    expect(expired.recordedExpired, 1);
    expect(await count(_inboxTable), 0);
    expect(await count(_tombstoneTable), 1);
    expect(await rows(_ledgerTable), ledgerBefore);
    expect(await transactions.getAccountBalancePaise('cash'), balanceBefore);

    // 121 days after recording: the tombstone guard expires too.
    now = now.add(const Duration(days: 30));
    final tombstones = await controller.runRetention(force: true);
    expect(tombstones.tombstonesExpired, 1);
    expect(await count(_tombstoneTable), 0);
    expect(await rows(_ledgerTable), ledgerBefore);
  });

  test(
    'retention failures are caught, flagged and never block Finance',
    () async {
      final gated = _GatedReviewRepository(repository)
        ..retentionError = Exception('fixture');
      // The gate must be releasable; complete it before the sweep so the
      // injected failure fires immediately instead of hanging.
      gated.retentionGate.complete();
      final gatedContainer = buildContainer(repositoryOverride: gated);
      final gatedController = gatedContainer.read(
        reviewInboxControllerProvider.notifier,
      );

      final outcome = await gatedController.runRetention(force: true);

      expect(outcome.failed, isTrue);
      expect(
        gatedContainer.read(reviewInboxControllerProvider).retentionFailed,
        isTrue,
      );
      // Unrelated Finance functionality is unaffected.
      final saved = await transactions.createTransaction(
        transactions.newTransactionDraft(
          accountId: 'cash',
          categoryId: 'expense',
          type: FinanceTransactionType.expense,
          amountPaise: 100,
          transactionDate: DateTime(2026, 4, 12, 12),
        ),
      );
      expect(saved.id, isNotEmpty);
      expect(await transactions.getAccountBalancePaise('cash'), 99900);
    },
  );

  // ==========================================
  // J. PURGE (PRIVACY) — LEDGER NEVER TOUCHED
  // ==========================================

  test('normal purge tombstones recorded rows, keeps guards and never '
      'touches the ledger', () async {
    await grantFullGates();
    final recorded = await mappedEntry(key: 'purge-1');
    await controller.recordConfirmed(
      recorded.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    await admitOne(_alert(key: 'purge-2', suffix: '1234'));
    final ledgerBefore = await rows(_ledgerTable);
    final balanceBefore = await transactions.getAccountBalancePaise('cash');

    await controller.purgeReviewHistory(removeDedupGuards: false);

    expect(await count(_inboxTable), 0);
    expect(await count(_mappingTable), 0);
    expect(await count(_tombstoneTable), 1); // dedup guard survives
    expect(await rows(_ledgerTable), ledgerBefore);
    expect(await transactions.getAccountBalancePaise('cash'), balanceBefore);
    expect(state().entries, isEmpty);
  });

  test('complete privacy purge also removes dedup guards; ledger unchanged; '
      'purge does not require review consent', () async {
    await grantFullGates();
    final recorded = await mappedEntry(key: 'purge-3');
    await controller.recordConfirmed(
      recorded.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );
    final ledgerBefore = await rows(_ledgerTable);

    // Consent revoked: privacy deletion must remain available.
    controller.setConsent(false);
    await controller.purgeReviewHistory(removeDedupGuards: true);

    expect(await count(_inboxTable), 0);
    expect(await count(_mappingTable), 0);
    expect(await count(_tombstoneTable), 0);
    expect(await rows(_ledgerTable), ledgerBefore);
  });

  // ==========================================
  // K. SESSION SCOPE, ISOLATION AND DISPOSAL
  // ==========================================

  test('the repository instance is session-scoped: one per container, none '
      'across users', () {
    final first = container.read(reviewInboxRepositoryProvider);
    final second = container.read(reviewInboxRepositoryProvider);
    expect(identical(first, second), isTrue);

    final other = buildContainer();
    expect(
      identical(first, other.read(reviewInboxRepositoryProvider)),
      isFalse,
    );
  });

  test('operations after session closure are rejected', () async {
    final entry = await mappedEntry();
    container.read(userSessionLifecycleProvider).beginClose();

    await expectLater(
      controller.loadInbox(),
      _stateError('The review inbox session has ended.'),
    );
    await expectLater(
      controller.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      ),
      _stateError('The review inbox session has ended.'),
    );
    await expectLater(
      controller.purgeReviewHistory(removeDedupGuards: true),
      _stateError('The review inbox session has ended.'),
    );
    expect(await count(_ledgerTable), 0);
  });

  test('user switching keeps review data isolated per database', () async {
    await grantFullGates();
    final entry = await mappedEntry();
    await controller.recordConfirmed(
      entry.id,
      const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
    );

    // A second user on a different database sees nothing of the first.
    // Explicit try/finally cleanup keeps the temp-directory deletion in
    // tearDown deterministic regardless of addTearDown ordering.
    final otherService = DatabaseService.forUser('review-ctl-other');
    try {
      final otherContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(otherService),
          reviewInboxFeatureEnabledProvider.overrideWithValue(true),
          reviewInboxClockProvider.overrideWithValue(() => now),
        ],
      );
      try {
        final otherController = otherContainer.read(
          reviewInboxControllerProvider.notifier,
        );
        otherController.setConsent(true);

        await otherController.loadInbox();
        expect(otherController.state.entries, isEmpty);
        await expectLater(
          otherController.mapAccount(entry.id, 'cash'),
          _issue(ReviewInboxIssue.entryMissing),
        );
        expect(
          await otherService.runOperation((db) => db.query(_ledgerTable)),
          isEmpty,
        );
      } finally {
        otherContainer.dispose();
      }
    } finally {
      await otherService.close();
    }
  });

  test(
    'provider disposal during an asynchronous recording publishes nothing',
    () async {
      final gated = _GatedReviewRepository(repository);
      // Inline container (no addTearDown): this test disposes it explicitly
      // mid-body, and Riverpod containers must not be disposed twice.
      final gatedContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(service),
          reviewInboxFeatureEnabledProvider.overrideWithValue(true),
          reviewInboxClockProvider.overrideWithValue(() => now),
          reviewInboxRepositoryProvider.overrideWithValue(gated),
        ],
      );
      final gatedController = gatedContainer.read(
        reviewInboxControllerProvider.notifier,
      );
      gatedController.setConsent(true);
      gatedController.setNotificationAccessGranted(true);
      final entry = await mappedEntry();
      await controller.loadInbox();

      final pending = gatedController.recordConfirmed(
        entry.id,
        const ReviewRecording(accountId: 'cash', categoryId: 'expense'),
      );
      // Dispose the container while the recording is in flight, then let it
      // finish: the committed data is durable, but nothing may be published.
      gatedContainer.dispose();
      gated.recordGate.complete();

      final saved = await pending;
      expect(saved.type, FinanceTransactionType.expense);
      expect(await count(_ledgerTable), 1);
      // Durable state is committed in the database...
      final durable = await service.runOperation(
        (db) => db.query(_inboxTable, where: 'id = ?', whereArgs: [entry.id]),
      );
      expect(durable.single['status'], 'recorded');
      expect(durable.single['ledger_id'], saved.id);
      // ...while the disposed controller published nothing and the live
      // session container remains unaffected (its loaded view is untouched).
      expect(state().entries.single.status, ReviewInboxStatus.reviewRequired);
    },
  );

  // ==========================================
  // L. REVIEW-ONLY PILOT COMPATIBILITY
  // ==========================================

  test('the transient review-only pilot is unaffected while the durable '
      'feature is disabled', () async {
    final plain = buildContainer(featureEnabled: false);
    final plainController = plain.read(reviewInboxControllerProvider.notifier);

    // The pilot provider coexists and stays independent.
    expect(plain.read(reviewPilotProvider), isEmpty);
    await expectLater(
      plainController.loadInbox(),
      _stateError('The durable review inbox is disabled.'),
    );
    expect(plain.read(reviewPilotProvider), isEmpty);
    expect(
      plain.read(reviewInboxControllerProvider).loadState,
      ReviewInboxLoadState.disabled,
    );
  });
}
