import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_admission.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_entry.dart';
import 'package:life_saarthi_app/features/finance/data/models/review_inbox_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/review_inbox_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_controller.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_inbox_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/review_inbox_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/review_action_presentation.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

// AT-06 sub-step 5 (proposal section 16 item 5): the durable review inbox
// recording UI. These widget tests exercise the real controller and the real
// gate chain over fake repositories — no database, no production ingestion,
// no synthetic previews. They pin: the disabled production default (no
// activation path), bounded load states, entry-card vocabulary for all five
// recording classes, filters, the explicit-action flows (record only via
// 'Confirm & record', ignore, re-review with the ledger-survives warning,
// account mapping, explicit duplicate linking), the settings/consent/privacy
// sheet (retention, the two distinct purge confirmations), the in-flight
// double-tap guard, post-commit inbox reload, and the AGENTS.md section 16
// responsive/accessibility constraints.

final _now = DateTime.utc(2026, 12, 22, 10);
final _event = DateTime.utc(2026, 12, 20, 9, 30);
final _opening = DateTime.utc(2026, 10, 1);

const _source = 'com.phonepe.app';

FinanceAccount _account(
  String id, {
  String? lastFour,
  bool archived = false,
  String? name,
}) => FinanceAccount(
  id: id,
  name: name ?? (id == 'cash' ? 'Cash wallet' : 'Reserve'),
  type: FinanceAccountType.cash,
  openingBalancePaise: 0,
  openingBalanceDate: _opening,
  createdAt: _opening,
  updatedAt: _opening,
  lastFourDigits: lastFour,
  isArchived: archived,
);

FinanceCategory _category(String id, FinanceCategoryType type) =>
    FinanceCategory(
      id: id,
      name: id,
      type: type,
      createdAt: _opening,
      updatedAt: _opening,
    );

ReviewInboxEntry _entry(
  String id, {
  String action = 'paid',
  String source = _source,
  int amountPaise = 50000,
  ReviewInboxStatus status = ReviewInboxStatus.detected,
  String? suffix,
  String? reference,
  String? party,
  String? accountId,
  String? matchedId,
  String? ledgerId,
  ReviewLinkState linkState = ReviewLinkState.none,
  DateTime? time,
  DateTime? created,
}) {
  final eventTime = time ?? _event;
  return ReviewInboxEntry(
    id: id,
    source: source,
    action: action,
    amountPaise: amountPaise,
    deliveryKey: 'delivery-$id',
    contentFingerprint: 'fingerprint-$id',
    keyReused: false,
    status: status,
    createdAt: created ?? _now,
    updatedAt: _now,
    posted: eventTime,
    eventTime: eventTime,
    reference: reference,
    suffix: suffix,
    party: party,
    accountId: accountId,
    matchedId: matchedId,
    ledgerId: ledgerId,
    recordedAt: status == ReviewInboxStatus.recorded ? _now : null,
    linkState: linkState,
  );
}

FinanceTransaction _original(
  String id, {
  FinanceTransactionType type = FinanceTransactionType.expense,
  String accountId = 'cash',
  String categoryId = 'Groceries',
  int amountPaise = 100000,
  String? referenceTransactionId,
}) => FinanceTransaction(
  id: id,
  accountId: accountId,
  categoryId: categoryId,
  type: type,
  amountPaise: amountPaise,
  referenceTransactionId: referenceTransactionId,
  transactionDate: _event,
  createdAt: _event,
  updatedAt: _event,
);

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [
    _account('cash', lastFour: '3456'),
    _account('reserve', lastFour: '7890'),
    _account('old', archived: true, name: 'Old wallet'),
  ];
}

class _Categories extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    _category('Groceries', FinanceCategoryType.expense),
    _category('Salary', FinanceCategoryType.income),
  ];
}

class _Ledger extends Fake implements FinanceTransactionRepository {
  final balances = {'cash': 100000, 'reserve': 50000};
  bool Function(String accountId)? balanceThrows;
  final applied = <String, int>{};
  bool appliedError = false;

  @override
  Future<int> getAccountBalancePaise(String accountId) async {
    if (balanceThrows?.call(accountId) ?? false) {
      throw StateError('fixture unavailable');
    }
    return balances[accountId] ?? 0;
  }

  @override
  Future<int> getCorrectionAppliedPaise(
    String originalId,
    FinanceTransactionType correctionType,
  ) async {
    if (appliedError) throw StateError('fixture unavailable');
    return applied[originalId] ?? 0;
  }
}

/// In-memory stand-in for the durable repository. Mirrors the contract the
/// controller and the UI rely on: mutations are visible to the post-action
/// inbox reload, reads never require consent, and every operation is logged
/// in [calls] for guard assertions.
class _ReviewRepo extends Fake implements ReviewInboxRepository {
  List<ReviewInboxEntry> entries = [];
  List<ReviewAccountMapping> mappings = [];
  List<FinanceTransaction> originals = [];
  List<ReviewInboxEntry> duplicates = [];

  final calls = <String>[];
  final recordings = <({String entryId, ReviewRecording recording})>[];
  final purgeFlags = <bool>[];
  int inboxCalls = 0;
  int retentionCalls = 0;
  ({int recorded, int unresolved, int tombstones}) sweepCounts = (
    recorded: 0,
    unresolved: 0,
    tombstones: 0,
  );

  Completer<void>? ignoreGate;
  Completer<void>? recordGate;
  Completer<void>? retentionGate;
  Completer<void>? purgeGate;
  Completer<void>? linkGate;
  Completer<void>? mapGate;
  Completer<void>? candidatesGate;

  Object? inboxError;
  Object? recordError;
  Object? candidatesError;
  Object? duplicatesError;
  Object? mappingsError;
  Object? retentionError;
  Object? purgeError;
  Object? linkError;
  Object? mapError;

  ReviewInboxEntry _require(String id) =>
      entries.firstWhere((entry) => entry.id == id);

  void _replace(ReviewInboxEntry entry, ReviewInboxEntry updated) =>
      entries = [for (final row in entries) row.id == entry.id ? updated : row];

  ReviewInboxEntry _update(
    ReviewInboxEntry entry, {
    ReviewInboxStatus? status,
    String? accountId,
    String? matchedId,
    String? ledgerId,
    ReviewLinkState? linkState,
    DateTime? recordedAt,
    bool clearLink = false,
  }) => ReviewInboxEntry(
    id: entry.id,
    source: entry.source,
    action: entry.action,
    amountPaise: entry.amountPaise,
    deliveryKey: entry.deliveryKey,
    contentFingerprint: entry.contentFingerprint,
    keyReused: entry.keyReused,
    status: status ?? entry.status,
    createdAt: entry.createdAt,
    updatedAt: _now,
    posted: entry.posted,
    eventTime: entry.eventTime,
    reference: entry.reference,
    suffix: entry.suffix,
    party: entry.party,
    accountId: clearLink ? null : (accountId ?? entry.accountId),
    matchedId: matchedId ?? entry.matchedId,
    ledgerId: clearLink ? null : (ledgerId ?? entry.ledgerId),
    recordedAt: clearLink ? null : (recordedAt ?? entry.recordedAt),
    linkState: clearLink
        ? ReviewLinkState.none
        : (linkState ?? entry.linkState),
  );

  @override
  Future<List<ReviewInboxEntry>> getInbox({
    ReviewInboxStatus? status,
    String? source,
    String? accountId,
    int limit = 100,
  }) async {
    inboxCalls++;
    calls.add('getInbox');
    if (inboxError case final error?) throw error;
    return entries
        .where((entry) => status == null || entry.status == status)
        .where((entry) => source == null || entry.source == source)
        .where((entry) => accountId == null || entry.accountId == accountId)
        .take(limit)
        .toList();
  }

  @override
  Future<ReviewInboxEntry> mapAccount(String entryId, String accountId) async {
    calls.add('mapAccount:$entryId:$accountId');
    await mapGate?.future;
    if (mapError case final error?) throw error;
    final entry = _require(entryId);
    final updated = _update(entry, accountId: accountId);
    _replace(entry, updated);
    if (entry.suffix != null) {
      mappings = [
        ...mappings.where(
          (mapping) =>
              mapping.source != entry.source || mapping.suffix != entry.suffix,
        ),
        (
          source: entry.source,
          suffix: entry.suffix!,
          accountId: accountId,
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
    }
    return updated;
  }

  @override
  Future<List<ReviewAccountMapping>> getAccountMappings() async {
    calls.add('getAccountMappings');
    if (mappingsError case final error?) throw error;
    return mappings;
  }

  @override
  Future<void> removeAccountMappingFor({
    required String source,
    required String suffix,
  }) async {
    calls.add('removeMappingFor:$source:$suffix');
    mappings = mappings
        .where(
          (mapping) => mapping.source != source || mapping.suffix != suffix,
        )
        .toList();
  }

  @override
  Future<ReviewInboxEntry> ignore(String entryId) async {
    calls.add('ignore:$entryId');
    await ignoreGate?.future;
    final entry = _require(entryId);
    final updated = _update(entry, status: ReviewInboxStatus.ignored);
    _replace(entry, updated);
    return updated;
  }

  @override
  Future<ReviewInboxEntry> returnToReview(String entryId) async {
    calls.add('returnToReview:$entryId');
    final entry = _require(entryId);
    final updated = _update(entry, status: ReviewInboxStatus.detected);
    _replace(entry, updated);
    return updated;
  }

  @override
  Future<ReviewInboxEntry> reReview(String entryId) async {
    calls.add('reReview:$entryId');
    final entry = _require(entryId);
    final updated = _update(
      entry,
      status: ReviewInboxStatus.detected,
      clearLink: true,
    );
    _replace(entry, updated);
    return updated;
  }

  @override
  Future<ReviewInboxEntry> linkMatched(
    String entryId,
    String matchedEntryId,
  ) async {
    calls.add('linkMatched:$entryId:$matchedEntryId');
    await linkGate?.future;
    if (linkError case final error?) throw error;
    final entry = _require(entryId);
    final updated = _update(entry, matchedId: matchedEntryId);
    _replace(entry, updated);
    return updated;
  }

  @override
  Future<FinanceTransaction> recordConfirmed(
    String entryId,
    ReviewRecording recording,
  ) async {
    calls.add('recordConfirmed:$entryId');
    recordings.add((entryId: entryId, recording: recording));
    await recordGate?.future;
    if (recordError case final error?) throw error;
    final entry = _require(entryId);
    _replace(
      entry,
      _update(
        entry,
        status: ReviewInboxStatus.recorded,
        ledgerId: 'ledger-$entryId',
        recordedAt: _now,
      ),
    );
    final destination = recording.destinationAccountId;
    final isCorrection = recording.referenceTransactionId != null;
    final type = destination != null
        ? FinanceTransactionType.transfer
        : isCorrection
        ? FinanceTransactionType.expenseRefund
        : FinanceTransactionType.expense;
    return FinanceTransaction(
      id: 'ledger-$entryId',
      accountId: recording.accountId,
      destinationAccountId: destination,
      categoryId: destination == null ? recording.categoryId : null,
      type: type,
      amountPaise: entry.amountPaise,
      referenceTransactionId: recording.referenceTransactionId,
      transactionDate: recording.transactionDate ?? _now,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<List<ReviewInboxEntry>> duplicateCandidates(String entryId) async {
    calls.add('duplicateCandidates:$entryId');
    if (duplicatesError case final error?) throw error;
    return duplicates;
  }

  @override
  Future<List<FinanceTransaction>> correctionCandidates(
    String entryId, {
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    int limit = 50,
  }) async {
    calls.add('correctionCandidates:$entryId');
    await candidatesGate?.future;
    if (candidatesError case final error?) throw error;
    return originals.take(limit).toList();
  }

  @override
  Future<ReviewRetentionSweep> runRetentionSweep() async {
    retentionCalls++;
    calls.add('runRetentionSweep');
    await retentionGate?.future;
    if (retentionError case final error?) throw error;
    // Only the first pass reports rows so the controller's bounded
    // catch-up loop terminates like the real repository does.
    final counts = retentionCalls == 1
        ? sweepCounts
        : (recorded: 0, unresolved: 0, tombstones: 0);
    return (
      recordedExpired: counts.recorded,
      unresolvedExpired: counts.unresolved,
      tombstonesExpired: counts.tombstones,
    );
  }

  @override
  Future<
    ({
      int inboxDeleted,
      int mappingsDeleted,
      int tombstonesDeleted,
      int tombstoned,
    })
  >
  purgeReviewHistory({required bool removeDedupGuards}) async {
    calls.add('purge:$removeDedupGuards');
    purgeFlags.add(removeDedupGuards);
    await purgeGate?.future;
    if (purgeError case final error?) throw error;
    entries = [];
    mappings = [];
    return (
      inboxDeleted: 0,
      mappingsDeleted: 0,
      tombstonesDeleted: 0,
      tombstoned: 0,
    );
  }
}

void main() {
  late _ReviewRepo review;
  late _Ledger ledger;
  late ProviderContainer container;

  ProviderContainer buildContainer({bool featureEnabled = true}) =>
      ProviderContainer(
        overrides: [
          reviewInboxFeatureEnabledProvider.overrideWithValue(featureEnabled),
          reviewInboxRepositoryProvider.overrideWithValue(review),
          reviewInboxClockProvider.overrideWithValue(() => _now),
          financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
          financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
          financeTransactionRepositoryProvider.overrideWithValue(ledger),
          financeTransactionClockProvider.overrideWithValue(() => _now),
        ],
      );

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: const ReviewInboxScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> mountThemed(
    WidgetTester tester, {
    ThemeData? theme,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          builder: textScale == 1
              ? null
              : (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
          home: const ReviewInboxScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void grantConsent() =>
      container.read(reviewInboxControllerProvider.notifier).setConsent(true);

  ReviewInboxControllerState state() =>
      container.read(reviewInboxControllerProvider);

  String money(int paise) => MoneyUtils.formatPaise(paise);

  String signedAmountOf(String action, int paise) =>
      reviewActionClassOf(action)!.signedAmount(paise, money);

  String shortDate(WidgetTester tester, DateTime utc) =>
      MaterialLocalizations.of(
        tester.element(find.text('Review inbox').first),
      ).formatShortDate(utc.toLocal());

  /// A roomy viewport so every card button and the whole confirmation sheet
  /// are laid out without scrolling.
  void useTallViewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1300);
    addTearDown(tester.view.reset);
  }

  /// Scrolls the inbox list until [finder] is fully inside the viewport.
  /// The list builds lazily, so an unbuilt target is scrolled towards
  /// first (the pilot's tapReachable pattern, AGENTS.md section 16).
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    final height =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    for (var step = 0; step < 24; step++) {
      if (finder.evaluate().isEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();
        continue;
      }
      final rect = tester.getRect(finder);
      if (rect.top >= 0 && rect.bottom <= height) break;
      await tester.drag(
        find.byType(ListView),
        Offset(0, rect.bottom > height ? -100 : 100),
      );
      await tester.pumpAndSettle();
    }
    expect(finder, findsOneWidget);
  }

  /// Cancels any toast still on screen before the test ends: the toast's
  /// auto-dismiss timer outlives the widget tree and fails the binding's
  /// pending-timer check, and tearDown runs too late for that check.
  Future<void> clearToast(WidgetTester tester) async {
    AppToast.dismiss();
    await tester.pump();
  }

  setUp(() {
    review = _ReviewRepo();
    ledger = _Ledger();
    container = buildContainer();
  });

  tearDown(() {
    AppToast.dismiss();
    container.dispose();
  });

  // ==========================================
  // FEATURE GATE AND LOAD STATES
  // ==========================================

  group('feature gate and load states', () {
    testWidgets('disabled gate renders an inert surface with no activation '
        'path and no database access', (tester) async {
      final scope = buildContainer(featureEnabled: false);
      addTearDown(scope.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(home: const ReviewInboxScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Durable review inbox — inactive'), findsOneWidget);
      expect(
        find.textContaining('There is no activation switch in this app.'),
        findsOneWidget,
      );
      // No activation control of any kind, and no AppBar actions.
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byTooltip('Refresh inbox'), findsNothing);
      expect(find.byTooltip('Review inbox settings'), findsNothing);
      expect(find.text('Review & record'), findsNothing);
      // The controller stays fully inert: zero database access.
      expect(review.inboxCalls, 0);
      expect(
        scope.read(reviewInboxControllerProvider).loadState,
        ReviewInboxLoadState.disabled,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('initial load failure retries and a failed refresh keeps '
        'loaded entries', (tester) async {
      review.inboxError = StateError('fixture unavailable');
      await mount(tester);
      expect(find.text('Could not load the review inbox.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      review.inboxError = null;
      review.entries = [_entry('e1', party: 'First')];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load the review inbox.'), findsNothing);
      expect(find.text('Review & record'), findsOneWidget);

      // A failed refresh never masks the loaded page.
      review.inboxError = StateError('fixture unavailable');
      await tester.tap(find.byTooltip('Refresh inbox'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not refresh the review inbox. Showing previously loaded '
          'alerts.',
        ),
        findsOneWidget,
      );
      expect(find.text('Review & record'), findsOneWidget);
    });

    testWidgets('empty inbox explains that nothing posts automatically', (
      tester,
    ) async {
      await mount(tester);
      expect(
        find.text(
          'No alerts yet. Detected payment alerts will appear here for your '
          'explicit review.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('nothing is ever posted automatically'),
        findsOneWidget,
      );
    });

    testWidgets('event-day grouping orders entries by event time with an '
        'admission-time tie-break', (tester) async {
      useTallViewport(tester);
      final older = DateTime.utc(2026, 12, 20, 9, 30);
      final newer = DateTime.utc(2026, 12, 21, 18);
      review.entries = [
        _entry('e1', party: 'First', time: older),
        _entry('e2', party: 'Second', time: newer),
        // Same event time as e1 but admitted later: deterministic
        // tie-break puts the later-admitted entry first.
        _entry(
          'e3',
          party: 'Third',
          time: older,
          created: _now.add(const Duration(hours: 1)),
        ),
      ];
      await mount(tester);

      expect(find.text(shortDate(tester, newer)), findsOneWidget);
      expect(find.text(shortDate(tester, older)), findsOneWidget);
      // Newest event day first; within the day the later-admitted entry
      // comes first.
      expect(
        tester.getTopLeft(find.text(shortDate(tester, newer))).dy,
        lessThan(tester.getTopLeft(find.text(shortDate(tester, older))).dy),
      );
      expect(
        tester.getTopLeft(find.text('Third')).dy,
        lessThan(tester.getTopLeft(find.text('First')).dy),
      );
    });

    testWidgets('the bounded page note appears at the inbox limit', (
      tester,
    ) async {
      review.entries = [
        for (var i = 0; i < ReviewInboxController.inboxLimit; i++)
          _entry('bulk-$i', party: 'P$i'),
      ];
      await mount(tester);
      expect(
        find.text(
          'Showing the ${ReviewInboxController.inboxLimit} most recent '
          'alerts. Filters apply to this page.',
        ),
        findsOneWidget,
      );
    });
  });

  // ==========================================
  // ENTRY CARDS
  // ==========================================

  group('entry cards', () {
    testWidgets('all five recording classes present proper labels and '
        'signed amounts with masked details', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 3000);
      addTearDown(tester.view.reset);
      review.entries = [
        _entry(
          'a',
          action: 'paid',
          amountPaise: 50000,
          party: 'Party A',
          reference: 'REF-1',
          suffix: '3456',
        ),
        _entry(
          'b',
          action: 'received',
          amountPaise: 60000,
          party: 'Party B',
          reference: 'REF-2',
          suffix: '7890',
        ),
        _entry(
          'c',
          action: 'transferred',
          amountPaise: 70000,
          party: 'Party C',
          reference: 'REF-3',
          suffix: '3456',
        ),
        _entry(
          'd',
          action: 'refunded',
          amountPaise: 80000,
          party: 'Party D',
          reference: 'REF-4',
          suffix: '3456',
        ),
        _entry(
          'e',
          action: 'reversed',
          amountPaise: 90000,
          party: 'Party E',
          reference: 'REF-5',
          suffix: '3456',
        ),
      ];
      await mount(tester);

      expect(find.text('Expense'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Transfer'), findsOneWidget);
      expect(find.text('Expense refund'), findsOneWidget);
      expect(find.text('Income reversal'), findsOneWidget);
      // Signed amounts follow the balance direction of the recorded entry:
      // refund plus, reversal minus, transfer unsigned. Distinct amounts
      // keep every assertion unambiguous.
      expect(find.text(signedAmountOf('paid', 50000)), findsOneWidget);
      expect(find.text(signedAmountOf('received', 60000)), findsOneWidget);
      expect(find.text(signedAmountOf('transferred', 70000)), findsOneWidget);
      expect(find.text(signedAmountOf('refunded', 80000)), findsOneWidget);
      expect(find.text(signedAmountOf('reversed', 90000)), findsOneWidget);
      // Masked and parsed details; raw notification content never appears.
      expect(find.text('Account ending 3456'), findsNWidgets(4));
      expect(find.text('Account ending 7890'), findsOneWidget);
      expect(find.text('Party A'), findsOneWidget);
      expect(find.text('Reference REF-1'), findsOneWidget);
      expect(find.textContaining('PhonePe'), findsNWidgets(5));
      // Section 12.1 wording on every unrecorded alert.
      expect(find.text('Detected — not verified as settled'), findsNWidgets(5));
      expect(find.text('Detected'), findsNWidgets(6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('recorded cards annotate trashed and edited links and an '
        'unlisted action falls back safely', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 3000);
      addTearDown(tester.view.reset);
      review.entries = [
        _entry(
          'r1',
          status: ReviewInboxStatus.recorded,
          ledgerId: 'ledger-r1',
          linkState: ReviewLinkState.trashed,
        ),
        _entry(
          'r2',
          status: ReviewInboxStatus.recorded,
          ledgerId: 'ledger-r2',
          linkState: ReviewLinkState.edited,
        ),
        _entry('u1', action: 'unknown-action'),
      ];
      await mount(tester);

      expect(find.text('Linked entry is in the trash'), findsOneWidget);
      expect(find.text('Linked entry changed after recording'), findsOneWidget);
      // Recorded cards never carry the unverified-settled wording.
      expect(find.text('Detected — not verified as settled'), findsOneWidget);
      expect(find.text('Re-review'), findsNWidgets(2));
      // Unknown actions fail safe: neutral label, unsigned amount, no crash.
      expect(find.text('Transaction'), findsOneWidget);
      expect(find.text(money(50000)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // ==========================================
  // FILTERS
  // ==========================================

  group('filters', () {
    testWidgets('status chips filter and the filtered empty state clears '
        'all filters', (tester) async {
      review.entries = [
        _entry('d1'),
        _entry('r1', status: ReviewInboxStatus.recorded, ledgerId: 'ledger-r1'),
        _entry('i1', status: ReviewInboxStatus.ignored),
      ];
      await mount(tester);
      expect(find.text('Review & record'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Recorded'));
      await tester.pumpAndSettle();
      expect(find.text('Review & record'), findsNothing);
      expect(find.text('Re-review'), findsOneWidget);

      // A status with no entries shows the filtered-empty state.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Duplicate'));
      await tester.pumpAndSettle();
      expect(find.text('No alerts match the current filters.'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Review & record'), findsOneWidget);
      expect(find.text('Re-review'), findsOneWidget);
    });

    testWidgets('source and account filters stage in the sheet and clear '
        'from removable chips', (tester) async {
      review.entries = [
        _entry('m1', accountId: 'cash', party: 'Mapped'),
        _entry('m2', accountId: 'reserve', party: 'Other'),
      ];
      await mount(tester);

      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Filter alerts'), findsOneWidget);

      await tester.tap(find.text('Source app'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PhonePe').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mapped account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash wallet').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();

      // Removable chips mirror the applied filters; the list is filtered.
      expect(find.widgetWithText(InputChip, 'PhonePe'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Cash wallet'), findsOneWidget);
      expect(find.text('Mapped'), findsOneWidget);
      expect(find.text('Other'), findsNothing);

      await tester.tap(find.byTooltip('Clear source filter'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'PhonePe'), findsNothing);
      expect(find.widgetWithText(InputChip, 'Cash wallet'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear account filter'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Cash wallet'), findsNothing);
      expect(find.text('Other'), findsOneWidget);
    });
  });

  // ==========================================
  // OPERATOR ACTIONS
  // ==========================================

  group('operator actions', () {
    testWidgets('ignore runs through the controller with an in-flight '
        'banner and every action disabled', (tester) async {
      useTallViewport(tester);
      review.entries = [_entry('e1', party: 'One'), _entry('e2', party: 'Two')];
      review.ignoreGate = Completer<void>();
      await mount(tester);
      grantConsent();
      await tester.pump();

      await tester.tap(find.text('Ignore').first);
      await tester.pump();

      // In-flight: live-region banner, published active id, and no second
      // action can start while the first runs.
      expect(
        find.text('Updating review inbox – showing previous results'),
        findsOneWidget,
      );
      expect(state().activeEntryId, 'e1');
      await tester.tap(find.text('Ignore').last);
      await tester.pump();
      expect(
        review.calls.where((call) => call.startsWith('ignore:')),
        hasLength(1),
      );

      review.ignoreGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Alert ignored.'), findsOneWidget);
      expect(state().activeEntryId, isNull);
      // The committed state is visible after the automatic reload.
      expect(
        review.entries.singleWhere((entry) => entry.id == 'e1').status,
        ReviewInboxStatus.ignored,
      );
      expect(find.text('Return to review'), findsOneWidget);
      await clearToast(tester);
    });

    testWidgets('re-review confirms explicitly that the ledger entry '
        'survives', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry('r1', status: ReviewInboxStatus.recorded, ledgerId: 'ledger-r1'),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await tester.tap(find.text('Re-review'));
      await tester.pumpAndSettle();
      expect(find.text('Re-review this alert?'), findsOneWidget);
      expect(
        find.textContaining('does NOT delete the existing ledger transaction'),
        findsOneWidget,
      );

      // Cancel changes nothing.
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(
        review.calls.where((call) => call.startsWith('reReview:')),
        isEmpty,
      );

      await tester.tap(find.text('Re-review'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Re-review'));
      await tester.pumpAndSettle();
      expect(
        find.text('Alert returned to review. The ledger entry is unchanged.'),
        findsOneWidget,
      );
      expect(review.entries.single.status, ReviewInboxStatus.detected);
      expect(find.text('Review & record'), findsOneWidget);
      await clearToast(tester);
    });

    testWidgets('map account preselects the unique suffix match and saves '
        'through the controller', (tester) async {
      useTallViewport(tester);
      review.entries = [_entry('e1', suffix: '3456')];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await tester.tap(find.text('Map account'));
      await tester.pumpAndSettle();
      expect(find.text('Map account for PhonePe'), findsOneWidget);
      expect(
        find.textContaining('ending 3456 will be detected'),
        findsOneWidget,
      );
      final field = tester.widget<DropdownButtonFormField<String>>(
        find.widgetWithText(DropdownButtonFormField<String>, 'Account'),
      );
      expect(field.initialValue, 'cash');

      await tester.tap(find.text('Save mapping'));
      await tester.pumpAndSettle();
      expect(
        find.text('Account mapped for future alerts from PhonePe.'),
        findsOneWidget,
      );
      expect(review.calls, contains('mapAccount:e1:cash'));
      await clearToast(tester);
    });

    testWidgets('duplicate candidates link only on explicit confirmation '
        'and failures surface the join condition', (tester) async {
      useTallViewport(tester);
      final candidate = _entry('c1', reference: 'REF-1', amountPaise: 30000);
      review.entries = [_entry('e1', reference: 'REF-1'), candidate];
      review.duplicates = [candidate];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await tester.tap(find.text('Possible duplicates').first);
      await tester.pumpAndSettle();
      expect(find.text('Possible duplicates'), findsWidgets);
      expect(find.textContaining('never merged automatically'), findsOneWidget);
      // The candidate is identified by class, amount and date — never by
      // raw content.
      expect(find.text('Expense · ${money(30000)}'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Mark as duplicate'));
      await tester.pumpAndSettle();
      expect(find.text('Link these alerts?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Mark as duplicate'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alerts linked as duplicates.'), findsOneWidget);
      // Explicit link only: no merge, no auto-status, nothing deleted.
      expect(review.calls, contains('linkMatched:e1:c1'));
      expect(
        review.entries.singleWhere((entry) => entry.id == 'e1').matchedId,
        'c1',
      );
      expect(
        review.entries.singleWhere((entry) => entry.id == 'c1').status,
        ReviewInboxStatus.detected,
      );
      expect(review.entries, hasLength(2));

      // A failed candidate read surfaces the exact-match message (toast and
      // the persistent inbox banner).
      review.duplicatesError = const ReviewInboxError(
        ReviewInboxIssue.invalidMatch,
      );
      await tester.tap(find.text('Possible duplicates').first);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The two alerts no longer satisfy the exact-match condition, so '
          'the duplicate link was not made.',
        ),
        findsNWidgets(2),
      );
      expect(
        find.textContaining('These alerts share the reference'),
        findsNothing,
      );
      await clearToast(tester);
    });

    testWidgets('consent refusal is actionable instead of a misleading '
        'in-flight message', (tester) async {
      useTallViewport(tester);
      review.entries = [_entry('e1')];
      await mount(tester);

      // No consent yet: the controller gate would refuse with a StateError;
      // the UI must short-circuit with guidance instead.
      await tester.tap(find.text('Ignore'));
      await tester.pump();
      expect(
        find.text(
          'Grant durable review consent in Review inbox settings before '
          'acting on alerts.',
        ),
        findsOneWidget,
      );
      expect(review.calls.where((call) => call.startsWith('ignore:')), isEmpty);
      expect(state().consentGranted, isFalse);

      grantConsent();
      await tester.pump();
      await tester.tap(find.text('Ignore'));
      await tester.pumpAndSettle();
      expect(find.text('Alert ignored.'), findsOneWidget);
      expect(review.calls, contains('ignore:e1'));
      await clearToast(tester);
    });
  });

  // ==========================================
  // RECORDING SHEET
  // ==========================================

  group('recording sheet', () {
    Future<void> openSheet(WidgetTester tester) async {
      // Several cards can offer the action at once; the first is enough.
      await tester.tap(find.text('Review & record').first);
      await tester.pumpAndSettle();
    }

    testWidgets('expense records only on explicit confirm with preview, '
        'validation, note and post-commit reload', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry('e1', action: 'paid', suffix: '3456', party: 'Cafe'),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      expect(find.text('Record Expense'), findsOneWidget);
      expect(
        find.textContaining('nothing is posted until you confirm'),
        findsOneWidget,
      );
      // Scope to the sheet: the entry card behind shows the same masked
      // suffix line.
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Account ending 3456')),
        findsOneWidget,
      );
      expect(
        find.text('Suggested: matches the detected account ending 3456.'),
        findsOneWidget,
      );
      // Opening the sheet never records: reads only.
      expect(
        review.calls.where((call) => call.startsWith('recordConfirmed:')),
        isEmpty,
      );
      // Unique-suffix preselection and the reliable impact preview.
      final account = tester.widget<DropdownButtonFormField<String>>(
        find.widgetWithText(DropdownButtonFormField<String>, 'Account'),
      );
      expect(account.initialValue, 'cash');
      expect(
        find.text('Balance after recording: ${money(50000)}'),
        findsOneWidget,
      );

      // Validation blocks an incomplete recording with field-level errors.
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      expect(find.text('Choose an eligible category.'), findsOneWidget);
      expect(find.text('Review the highlighted fields.'), findsOneWidget);
      expect(review.recordings, isEmpty);

      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description (optional)'),
        'Lunch at cafe',
      );

      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      expect(review.recordings, hasLength(1));
      final recording = review.recordings.single.recording;
      expect(recording.accountId, 'cash');
      expect(recording.categoryId, 'Groceries');
      expect(recording.referenceTransactionId, isNull);
      expect(recording.destinationAccountId, isNull);
      expect(recording.transactionDate, DateUtils.dateOnly(_event.toLocal()));
      expect(recording.note, 'Lunch at cafe');
      expect(find.text('Expense of ${money(50000)} recorded.'), findsOneWidget);
      // The sheet closed and the inbox reloaded after the commit.
      expect(find.text('Record Expense'), findsNothing);
      expect(review.inboxCalls, greaterThanOrEqualTo(2));
      expect(review.entries.single.status, ReviewInboxStatus.recorded);
      await clearToast(tester);
    });

    testWidgets('income preview adds and an unavailable balance never shows '
        'as a genuine zero', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry(
          'i1',
          action: 'received',
          amountPaise: 20000,
          accountId: 'reserve',
        ),
        _entry('i2', action: 'received', amountPaise: 20000, accountId: 'cash'),
      ];
      ledger.balanceThrows = (accountId) => accountId == 'cash';
      await mount(tester);
      grantConsent();
      await tester.pump();

      await tester.tap(find.text('Review & record').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Balance after recording: ${money(70000)}'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Review & record').last);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Balance unavailable — recording is still validated when you '
          'confirm.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Balance after recording'), findsNothing);
    });

    testWidgets('transfer requires a distinct destination and never offers '
        'a category', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry('t1', action: 'transferred', amountPaise: 30000, suffix: '3456'),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      expect(find.text('Record Transfer'), findsOneWidget);
      expect(
        find.text(
          'A transfer moves money between your own accounts — it is never '
          'income or expense.',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
        findsNothing,
      );
      expect(
        find.textContaining('Both account balances update after recording.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      expect(
        find.text('Choose a different destination account.'),
        findsOneWidget,
      );
      expect(review.recordings, isEmpty);

      // Open the destination menu: only active accounts other than the
      // source are offered. The source field itself shows the selected
      // 'Cash wallet', so exactly one such text exists while the menu is
      // open; archived accounts are never offered.
      await tester.tap(
        find.widgetWithText(
          DropdownButtonFormField<String>,
          'Destination account',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cash wallet'), findsOneWidget);
      expect(find.text('Old wallet'), findsNothing);
      expect(find.text('Reserve'), findsOneWidget);
      await tester.tap(find.text('Reserve'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      final recording = review.recordings.single.recording;
      expect(recording.accountId, 'cash');
      expect(recording.destinationAccountId, 'reserve');
      expect(recording.categoryId, isNull);
      expect(
        find.text('Transfer of ${money(30000)} recorded.'),
        findsOneWidget,
      );
      await clearToast(tester);
    });

    testWidgets('refund candidates fail closed for unmapped alerts', (
      tester,
    ) async {
      useTallViewport(tester);
      review.entries = [_entry('f0', action: 'refunded', amountPaise: 20000)];
      review.candidatesError = const ReviewInboxError(
        ReviewInboxIssue.noAccount,
      );
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      expect(find.text('Record Expense refund'), findsOneWidget);
      expect(
        find.text(
          'Map an account for this alert first — refund and reversal '
          'originals are suggested from the mapped account history.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(review.recordings, isEmpty);
    });

    testWidgets('refund selects an original, shows headroom and blocks '
        'fully-corrected originals', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry(
          'f1',
          action: 'refunded',
          amountPaise: 20000,
          accountId: 'cash',
          suffix: '3456',
        ),
      ];
      review.originals = [
        _original('orig-1', amountPaise: 100000),
        _original('orig-2', amountPaise: 40000),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      expect(find.text('Record Expense refund'), findsOneWidget);
      // Corrections pin account and category: no conflicting dropdowns.
      expect(
        find.widgetWithText(DropdownButtonFormField<String>, 'Account'),
        findsNothing,
      );
      expect(
        find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
        findsNothing,
      );
      expect(find.text('Search older originals'), findsOneWidget);
      final radios = find.byType(RadioListTile<String>);
      expect(radios, findsNWidgets(2));

      // Fully-corrected original: headroom is zero and Confirm is blocked.
      ledger.applied['orig-2'] = 40000;
      await tester.tap(radios.at(1));
      await tester.pumpAndSettle();
      // The correction wording and the pinned fields render only once an
      // original is selected.
      expect(find.textContaining('never ordinary income'), findsOneWidget);
      expect(
        find.text('Account: Cash wallet (same as the original)'),
        findsOneWidget,
      );
      expect(
        find.text('Category: Groceries (same as the original)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Already corrected: ${money(40000)} · Remaining eligible: '
          '${money(0)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Fully corrected — no eligible amount remains. Trash an existing '
          'correction to free headroom.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Only ${money(0)} remains eligible on the selected original. '
          'Trash an existing correction to free headroom, or choose another '
          'original.',
        ),
        findsOneWidget,
      );
      expect(review.recordings, isEmpty);

      // Partial headroom below the detected amount also blocks.
      ledger.applied['orig-1'] = 90000;
      await tester.tap(radios.at(0));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Only ${money(10000)} remains eligible — this correction cannot '
          'be recorded at the detected amount.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      expect(review.recordings, isEmpty);

      // With real headroom the correction records against the pinned
      // original account and category. Switch originals to force a fresh
      // headroom read.
      ledger.applied['orig-1'] = 0;
      await tester.tap(radios.at(1));
      await tester.pumpAndSettle();
      await tester.tap(radios.at(0));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Already corrected: ${money(0)} · Remaining eligible: '
          '${money(100000)}',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      final recording = review.recordings.single.recording;
      expect(recording.accountId, 'cash');
      expect(recording.categoryId, 'Groceries');
      expect(recording.referenceTransactionId, 'orig-1');
      expect(recording.destinationAccountId, isNull);
      expect(
        find.text('Expense refund of ${money(20000)} recorded.'),
        findsOneWidget,
      );
      await clearToast(tester);
    });

    testWidgets('reversal keeps its own wording and records with the '
        'original pinned', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry('v1', action: 'reversed', amountPaise: 15000, accountId: 'cash'),
      ];
      review.originals = [
        _original(
          'orig-inc',
          type: FinanceTransactionType.income,
          categoryId: 'Salary',
          amountPaise: 60000,
        ),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      expect(find.text('Record Income reversal'), findsOneWidget);
      await tester.tap(find.byType(RadioListTile<String>));
      await tester.pumpAndSettle();
      // The correction wording renders only once an original is selected.
      expect(find.textContaining('never ordinary expense'), findsOneWidget);
      expect(find.text('Original amount: ${money(60000)}'), findsOneWidget);
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();
      final recording = review.recordings.single.recording;
      expect(recording.accountId, 'cash');
      expect(recording.categoryId, 'Salary');
      expect(recording.referenceTransactionId, 'orig-inc');
      expect(
        find.text('Income reversal of ${money(15000)} recorded.'),
        findsOneWidget,
      );
      await clearToast(tester);
    });

    testWidgets('cancel and barrier dismiss never record', (tester) async {
      useTallViewport(tester);
      review.entries = [_entry('e1')];
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(review.recordings, isEmpty);

      await openSheet(tester);
      // Tap the modal barrier in the strip above the bottom sheet.
      await tester.tapAt(const Offset(400, 10));
      await tester.pumpAndSettle();
      expect(find.text('Record Expense'), findsNothing);
      expect(review.recordings, isEmpty);
    });

    testWidgets('double confirm is guarded and unknown actions cannot '
        'record', (tester) async {
      useTallViewport(tester);
      review.entries = [
        _entry('e1', suffix: '3456'),
        _entry('u1', action: 'unknown-action'),
      ];
      review.recordGate = Completer<void>();
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm & record'));
      await tester.pump();
      // In flight: the button is relabelled and disabled; a second tap
      // cannot start another recording.
      expect(find.text('Recording…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Recording…'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Recording…'));
      await tester.pump();
      expect(review.recordings, hasLength(1));

      review.recordGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Expense of ${money(50000)} recorded.'), findsOneWidget);

      // Unknown actions: the sheet explains the fail-safe close.
      await tester.tap(find.text('Review & record').last);
      await tester.pumpAndSettle();
      expect(find.text('Cannot record this alert'), findsOneWidget);
      expect(
        find.textContaining('does not satisfy the recording contract'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(review.recordings, hasLength(1));
      await clearToast(tester);
    });

    testWidgets('alreadyRecorded closes the sheet with an informational '
        'outcome instead of a dead form', (tester) async {
      useTallViewport(tester);
      review.entries = [_entry('e1', accountId: 'cash')];
      review.recordError = const ReviewInboxError(
        ReviewInboxIssue.alreadyRecorded,
      );
      await mount(tester);
      grantConsent();
      await tester.pump();

      await openSheet(tester);
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm & record'));
      await tester.pumpAndSettle();

      expect(find.text('Record Expense'), findsNothing);
      expect(find.text('Expense of ${money(50000)} recorded.'), findsNothing);
      // Informational toast plus the inbox banner; nothing recorded twice.
      expect(
        find.text('This alert is already recorded. The inbox was refreshed.'),
        findsNWidgets(2),
      );
      expect(state().lastIssue, ReviewInboxIssue.alreadyRecorded);
      await clearToast(tester);
    });
  });

  // ==========================================
  // SETTINGS, CONSENT AND PRIVACY
  // ==========================================

  group('settings, consent and privacy', () {
    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Review inbox settings'));
      await tester.pumpAndSettle();
    }

    testWidgets('settings show status, toggle consent and load mappings', (
      tester,
    ) async {
      useTallViewport(tester);
      review.mappings = [
        (
          source: _source,
          suffix: '3456',
          accountId: 'cash',
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
      await mount(tester);

      await openSettings(tester);
      expect(find.text('Review inbox settings'), findsOneWidget);
      expect(find.text('Feature status'), findsOneWidget);
      expect(
        find.textContaining(
          'every recording still requires your explicit '
          'confirmation',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Kept in memory for this session only'),
        findsOneWidget,
      );
      expect(
        find.textContaining('No qualified source is active in this build'),
        findsOneWidget,
      );
      expect(find.text('PhonePe'), findsOneWidget);
      expect(find.text('Ending 3456 → Cash wallet'), findsOneWidget);
      expect(
        find.textContaining('Unresolved alerts expire after 30 days'),
        findsOneWidget,
      );

      // The consent switch drives the controller gate (session memory).
      expect(state().consentGranted, isFalse);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(state().consentGranted, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(state().consentGranted, isFalse);
    });

    testWidgets('mapping removal confirms and reloads the list', (
      tester,
    ) async {
      useTallViewport(tester);
      review.mappings = [
        (
          source: _source,
          suffix: '3456',
          accountId: 'cash',
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
      await mount(tester);
      grantConsent();
      await tester.pump();
      await openSettings(tester);

      await tester.tap(find.byTooltip('Remove mapping'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this mapping?'), findsOneWidget);
      expect(
        find.textContaining(
          'Future alerts from PhonePe ending 3456 will be '
          'unmapped',
        ),
        findsOneWidget,
      );

      // Cancel changes nothing.
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(review.calls, isNot(contains('removeMappingFor:$_source:3456')));

      await tester.tap(find.byTooltip('Remove mapping'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove mapping'));
      await tester.pumpAndSettle();
      expect(find.text('Mapping removed.'), findsOneWidget);
      expect(review.calls, contains('removeMappingFor:$_source:3456'));
      expect(find.text('No account mappings yet.'), findsOneWidget);
      await clearToast(tester);
    });

    testWidgets('mapping load failure retries instead of faking empty', (
      tester,
    ) async {
      useTallViewport(tester);
      review.mappingsError = StateError('fixture unavailable');
      await mount(tester);
      await openSettings(tester);
      expect(find.text('Could not load account mappings.'), findsOneWidget);
      expect(find.text('No account mappings yet.'), findsNothing);

      review.mappingsError = null;
      review.mappings = [
        (
          source: _source,
          suffix: '3456',
          accountId: 'cash',
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Ending 3456 → Cash wallet'), findsOneWidget);
    });

    testWidgets('retention runs on demand and reports outcome or failure', (
      tester,
    ) async {
      useTallViewport(tester);
      review.sweepCounts = (recorded: 1, unresolved: 2, tombstones: 3);
      await mount(tester);
      await openSettings(tester);

      await tester.tap(find.text('Run cleanup now'));
      await tester.pumpAndSettle();
      expect(review.retentionCalls, greaterThanOrEqualTo(1));
      expect(
        find.text('Cleanup finished. Your ledger is unchanged.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Last cleanup: 1 recorded, 2 unresolved and 3 tombstone rows '
          'expired.',
        ),
        findsOneWidget,
      );

      review.retentionError = StateError('fixture unavailable');
      await tester.tap(find.text('Run cleanup now'));
      await tester.pumpAndSettle();
      expect(
        find.text('The cleanup could not finish. Your ledger is unchanged.'),
        findsOneWidget,
      );
      expect(
        find.text('The last cleanup could not finish. You can run it again.'),
        findsOneWidget,
      );
      await clearToast(tester);
    });

    testWidgets('purge variants have distinct ledger-safe confirmations', (
      tester,
    ) async {
      useTallViewport(tester);
      review.entries = [_entry('e1')];
      review.mappings = [
        (
          source: _source,
          suffix: '3456',
          accountId: 'cash',
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
      await mount(tester);
      await openSettings(tester);

      // Normal purge: tombstones keep the 120-day duplicate protection.
      await tester.tap(find.text('Purge review history'));
      await tester.pumpAndSettle();
      expect(find.text('Purge review history?'), findsOneWidget);
      expect(
        find.textContaining('Your Finance ledger is NOT touched'),
        findsOneWidget,
      );
      expect(find.textContaining('for 120 days'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(review.purgeFlags, isEmpty);

      await tester.tap(find.text('Purge review history'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Purge review history'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Review history purged. Duplicate protection remains for 120 '
          'days.',
        ),
        findsOneWidget,
      );
      expect(review.purgeFlags, [false]);

      // Complete privacy deletion: tombstones removed, residual risk stated.
      await tester.tap(find.text('Delete all review privacy data'));
      await tester.pumpAndSettle();
      expect(find.text('Delete all review privacy data?'), findsOneWidget);
      expect(
        find.textContaining(
          'a manually re-posted alert could be admitted and recorded again',
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete everything'));
      await tester.pumpAndSettle();
      expect(
        find.text('All review privacy data deleted. Your ledger is unchanged.'),
        findsOneWidget,
      );
      expect(review.purgeFlags, [false, true]);
      expect(review.entries, isEmpty);
      await clearToast(tester);
    });
  });

  // ==========================================
  // RESPONSIVE AND ACCESSIBILITY (AGENTS.md section 16)
  // ==========================================

  group('responsive and accessibility', () {
    testWidgets('inbox is usable at 320 px with 2x text and no exceptions', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 550);
      addTearDown(tester.view.reset);
      review.entries = [
        _entry('e1', suffix: '3456', party: 'A reasonably long party name'),
      ];
      await mountThemed(tester, textScale: 2);

      expect(tester.takeException(), isNull);
      final action = find.text('Review & record');
      // The primary action is reachable and tappable at 2x on a narrow
      // screen: scroll until fully on-screen, then exercise the tap.
      await reveal(tester, action);
      final height =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final rect = tester.getRect(action);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(height));
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Record Expense'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('recording sheet confirm is reachable above the keyboard '
        'inset at 320 px and 2x text', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 550);
      addTearDown(tester.view.reset);
      review.entries = [_entry('e1', suffix: '3456')];
      await mountThemed(tester, textScale: 2);
      grantConsent();
      await tester.pump();

      await reveal(tester, find.text('Review & record'));
      await tester.tap(find.text('Review & record'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 115);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      // Scroll the sheet so the action is visible above the keyboard; the
      // sheet's inset-aware bottom padding keeps it clear of the keys
      // (the transactions-screen form pattern).
      final confirm = find.text('Confirm & record');
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(confirm).dy,
        lessThanOrEqualTo(550 - 115),
        reason: 'the fixed action must stay reachable above the keyboard',
      );
      // The tap registers above the inset and produces validation feedback.
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Choose an eligible category.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dark theme renders the inbox and cards without exceptions', (
      tester,
    ) async {
      review.entries = [
        _entry('e1', action: 'refunded', suffix: '3456', party: 'Refund me'),
      ];
      await mountThemed(tester, theme: ThemeData.dark());
      expect(
        Theme.of(tester.element(find.byType(ReviewInboxScreen))).brightness,
        Brightness.dark,
      );
      expect(find.text('Expense refund'), findsOneWidget);
      expect(find.text('Review & record'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('semantics expose day headers and the in-flight live region', (
      tester,
    ) async {
      // Disposed inline at the end of the body: the binding verifies
      // semantics-handle disposal inside the test body, before tearDown
      // callbacks run.
      final handle = tester.ensureSemantics();
      final older = DateTime.utc(2026, 12, 20, 9, 30);
      final newer = DateTime.utc(2026, 12, 21, 18);
      review.entries = [_entry('e1', time: older), _entry('e2', time: newer)];
      review.ignoreGate = Completer<void>();
      await mount(tester);

      expect(find.bySemanticsLabel(shortDate(tester, newer)), findsOneWidget);
      expect(find.bySemanticsLabel(shortDate(tester, older)), findsOneWidget);

      grantConsent();
      await tester.pump();
      await tester.tap(find.text('Ignore').first);
      await tester.pump();
      expect(
        find.bySemanticsLabel(
          'Updating review inbox – showing previous results',
        ),
        findsOneWidget,
      );
      review.ignoreGate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await clearToast(tester);
      handle.dispose();
    });
  });
}
