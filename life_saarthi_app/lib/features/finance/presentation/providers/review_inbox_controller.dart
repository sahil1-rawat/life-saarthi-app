import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/utils/app_logger_utils.dart';

import '../../data/models/finance_transaction.dart';
import '../../data/models/review_admission.dart';
import '../../data/models/review_inbox_entry.dart';
import '../../data/models/review_inbox_error.dart';
import '../../data/repositories/review_inbox_repository.dart';
import 'finance_transaction_figures_provider.dart';
import 'review_inbox_provider.dart';

/// Inbox load lifecycle for the durable review inbox controller.
///
/// [disabled] mirrors the feature gate being off (the controller is inert
/// and the review-only transient pilot stays the production behavior);
/// [failed] keeps the last successfully loaded entries visible, matching the
/// established Finance notifier convention of never masking loaded data.
enum ReviewInboxLoadState { disabled, idle, loading, ready, failed }

/// Outcome of one [ReviewInboxController.runRetention] invocation.
///
/// [skipped] marks the at-most-once-daily guard (without [force]); [failed]
/// marks a caught retention failure — retention never throws into unrelated
/// Finance functionality and never touches ledger entries.
final class ReviewInboxRetentionOutcome {
  const ReviewInboxRetentionOutcome({
    this.recordedExpired = 0,
    this.unresolvedExpired = 0,
    this.tombstonesExpired = 0,
    this.passes = 0,
    this.skipped = false,
    this.failed = false,
  });

  final int recordedExpired;
  final int unresolvedExpired;
  final int tombstonesExpired;

  /// Bounded catch-up passes executed (each repository pass caps at 200 rows
  /// per class). A backlog larger than one bounded batch is processed across
  /// passes up to [ReviewInboxController.maxCatchUpPasses]; the remainder is
  /// picked up by the next daily/startup window.
  final int passes;
  final bool skipped;
  final bool failed;
}

/// Session-scoped state of the durable review inbox controller.
///
/// Consent and notification access are session-memory facts — they are never
/// persisted (the v12 schema is frozen; no schema v13). Derived edited and
/// trashed states come from each entry's [ReviewInboxEntry.linkState], which
/// the repository derives at read time from the linked ledger row.
final class ReviewInboxControllerState {
  const ReviewInboxControllerState({
    this.entries = const [],
    this.loadState = ReviewInboxLoadState.idle,
    this.hasLoaded = false,
    this.consentGranted = false,
    this.notificationAccessGranted = false,
    this.activeEntryId,
    this.isRetentionRunning = false,
    this.retentionFailed = false,
    this.lastRetention,
    this.lastIssue,
  });

  /// Bounded inbox load (newest-first, capped at [ReviewInboxController.inboxLimit]).
  final List<ReviewInboxEntry> entries;
  final ReviewInboxLoadState loadState;
  final bool hasLoaded;

  /// Explicit operator consent for durable review processing. Granted only
  /// through [ReviewInboxController.setConsent] while the feature gate is
  /// enabled; revocation takes effect immediately.
  final bool consentGranted;

  /// Notification-access fact reported by the native status check. Required
  /// for admission only; recording already-admitted rows stays available
  /// after a revocation (trust gates ingestion, not operator confirmation).
  final bool notificationAccessGranted;

  /// The entry currently under a mutating action (double-tap guard), or the
  /// string `purge` while a purge runs. Null when idle.
  final String? activeEntryId;
  final bool isRetentionRunning;
  final bool retentionFailed;
  final ReviewInboxRetentionOutcome? lastRetention;

  /// The issue of the last failed controller action, for operator feedback
  /// and retry messaging. Cleared on the next successful action.
  final ReviewInboxIssue? lastIssue;

  ReviewInboxControllerState copyWith({
    List<ReviewInboxEntry>? entries,
    ReviewInboxLoadState? loadState,
    bool? hasLoaded,
    bool? consentGranted,
    bool? notificationAccessGranted,
    String? activeEntryId,
    bool clearActiveEntryId = false,
    bool? isRetentionRunning,
    bool? retentionFailed,
    ReviewInboxRetentionOutcome? lastRetention,
    ReviewInboxIssue? lastIssue,
    bool clearLastIssue = false,
  }) {
    return ReviewInboxControllerState(
      entries: entries ?? this.entries,
      loadState: loadState ?? this.loadState,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      consentGranted: consentGranted ?? this.consentGranted,
      notificationAccessGranted:
          notificationAccessGranted ?? this.notificationAccessGranted,
      activeEntryId: clearActiveEntryId
          ? null
          : (activeEntryId ?? this.activeEntryId),
      isRetentionRunning: isRetentionRunning ?? this.isRetentionRunning,
      retentionFailed: retentionFailed ?? this.retentionFailed,
      lastRetention: lastRetention ?? this.lastRetention,
      lastIssue: clearLastIssue ? null : (lastIssue ?? this.lastIssue),
    );
  }
}

/// Session-scoped controller for the durable review inbox (AT-06 sub-step 4,
/// D12/D13). Wires [ReviewInboxRepository] into the existing UserSession and
/// Riverpod architecture without introducing global state, duplicate
/// repository instances or automatic ledger recording.
///
/// Gate chain, enforced at controller level (never only UI):
///
/// 1. **Feature gate** — [reviewInboxFeatureEnabledProvider] is disabled by
///    default; while disabled every operation is refused and the controller
///    performs no database access, so the review-only transient pilot stays
///    the production behavior.
/// 2. **Explicit consent** — required for every operation that admits,
///    maps, transitions or records (writes new review data or a ledger
///    entry). Consent is session-memory only and revocation takes effect
///    immediately. Reads, retention and purge stay available without
///    consent: cleanup and privacy deletion must not depend on review
///    consent.
/// 3. **Notification access** — additionally required for admission only
///    (the trust path); a revocation fails admission closed.
/// 4. **Session validity** — `ref.mounted` and `!lifecycle.isClosing` are
///    checked before and after every async gap; repository operations keep
///    their runOperation drain-on-close guarantees.
///
/// Recording is always explicitly user-confirmed ([recordConfirmed]); there
/// is no automatic posting, no background confirmation and no polling.
/// Affected Finance providers refresh only after a successful commit.
final reviewInboxControllerProvider =
    NotifierProvider<ReviewInboxController, ReviewInboxControllerState>(
      ReviewInboxController.new,
    );

class ReviewInboxController extends Notifier<ReviewInboxControllerState> {
  /// Bounded inbox load (proposal section 14: UI reads use the
  /// status/updated index; the repository caps a page at 200).
  static const inboxLimit = 100;

  /// Bounded retention catch-up: at most this many sequential repository
  /// sweeps per invocation while progress is made. Each repository sweep is
  /// itself capped at 200 rows per class, so one invocation can never
  /// exceed `maxCatchUpPasses * 200` rows per class; a larger backlog is
  /// finished by the next daily/startup window. No unbounded work.
  static const maxCatchUpPasses = 10;

  static const _retentionInterval = Duration(days: 1);

  late UserSessionLifecycle _lifecycle;
  Future<ReviewInboxRetentionOutcome>? _retentionInFlight;
  String? _actionInFlight;
  DateTime? _lastSweepAt;

  bool get _featureEnabled => ref.read(reviewInboxFeatureEnabledProvider);

  bool get _sessionActive => ref.mounted && !_lifecycle.isClosing;

  @override
  ReviewInboxControllerState build() {
    _lifecycle = ref.read(userSessionLifecycleProvider);
    _actionInFlight = null;
    _retentionInFlight = null;
    // Watching the gate keeps the published state honest if the feature
    // provider ever changes; in production it is a constant false.
    final enabled = ref.watch(reviewInboxFeatureEnabledProvider);
    return ReviewInboxControllerState(
      loadState: enabled
          ? ReviewInboxLoadState.idle
          : ReviewInboxLoadState.disabled,
    );
  }

  // ==========================================
  // GATES
  // ==========================================

  void _requireSession() {
    if (!ref.mounted || _lifecycle.isClosing) {
      throw StateError('The review inbox session has ended.');
    }
  }

  void _requireFeature() {
    _requireSession();
    if (!_featureEnabled) {
      throw StateError('The durable review inbox is disabled.');
    }
  }

  void _requireConsent() {
    _requireFeature();
    if (!state.consentGranted) {
      throw StateError('Review inbox consent is not granted.');
    }
  }

  void _requireAdmissionReady() {
    _requireConsent();
    if (!state.notificationAccessGranted) {
      throw StateError('Notification access is not granted.');
    }
  }

  // ==========================================
  // CONSENT AND NOTIFICATION ACCESS (SESSION MEMORY ONLY)
  // ==========================================

  /// Explicit operator consent for durable review processing. Revocation
  /// always works; granting only takes effect while the feature gate is
  /// enabled. Never persisted (schema frozen; no schema v13).
  void setConsent(bool granted) {
    _requireSession();
    state = state.copyWith(consentGranted: granted && _featureEnabled);
  }

  /// Records the native notification-access fact (grant/denial/revocation)
  /// reported by the existing status check. Revocation fails admission
  /// closed; already-admitted rows stay manageable.
  void setNotificationAccessGranted(bool granted) {
    _requireSession();
    state = state.copyWith(notificationAccessGranted: granted);
  }

  // ==========================================
  // STARTUP RETENTION SCHEDULING (PROPOSAL 11.1/11.2)
  // ==========================================

  /// Startup hook (called unawaited from `UserSession.initialize`). While
  /// the feature is disabled this performs no work at all — no database
  /// access, no timers, no polling. When enabled it runs the bounded
  /// catch-up retention sequence behind the at-most-once-daily guard.
  /// Failures are caught, logged and surfaced through state/outcome; they
  /// never block unrelated Finance functionality.
  Future<void> startSession() async {
    if (!_featureEnabled) return;
    if (!ref.mounted || _lifecycle.isClosing) return;
    await runRetention();
  }

  /// One retention scheduling invocation: joins any in-flight sweep, honors
  /// the session-scoped at-most-once-daily guard unless [force] is set, and
  /// otherwise runs the bounded catch-up loop. There are no periodic timers
  /// — the next opportunity is the next startup or a later daily window.
  ///
  /// Async so that gate rejections surface as a failed future (never a
  /// synchronous throw past the call site).
  Future<ReviewInboxRetentionOutcome> runRetention({bool force = false}) async {
    _requireFeature();
    final active = _retentionInFlight;
    if (active != null) return active;

    final now = _clock();
    final last = _lastSweepAt;
    if (!force && last != null && now.difference(last) < _retentionInterval) {
      return Future.value(const ReviewInboxRetentionOutcome(skipped: true));
    }
    _lastSweepAt = now;

    final completion = Completer<ReviewInboxRetentionOutcome>();
    _retentionInFlight = completion.future;
    if (_sessionActive) {
      state = state.copyWith(isRetentionRunning: true);
    }
    unawaited(() async {
      ReviewInboxRetentionOutcome outcome;
      try {
        outcome = await _runCatchUp();
      } catch (error, stackTrace) {
        // Defensive: _runCatchUp already handles failures. A throw here
        // must never surface as an unhandled asynchronous error nor hang
        // the joined callers.
        AppLogger.log(
          'Review inbox retention failed unexpectedly.',
          error: error.runtimeType,
          stackTrace: stackTrace,
          level: LogLevel.error,
        );
        outcome = const ReviewInboxRetentionOutcome(failed: true);
      }
      completion.complete(outcome);
      _retentionInFlight = null;
      if (_sessionActive) {
        state = state.copyWith(isRetentionRunning: false);
      }
    }());
    return completion.future;
  }

  Future<ReviewInboxRetentionOutcome> _runCatchUp() async {
    var recorded = 0;
    var unresolved = 0;
    var tombstones = 0;
    var passes = 0;
    try {
      final repository = ref.read(reviewInboxRepositoryProvider);
      while (passes < maxCatchUpPasses) {
        if (!ref.mounted || _lifecycle.isClosing) break;
        final sweep = await repository.runRetentionSweep();
        passes++;
        recorded += sweep.recordedExpired;
        unresolved += sweep.unresolvedExpired;
        tombstones += sweep.tombstonesExpired;
        final progressed =
            sweep.recordedExpired +
                sweep.unresolvedExpired +
                sweep.tombstonesExpired >
            0;
        if (!progressed) break;
      }
      final outcome = ReviewInboxRetentionOutcome(
        recordedExpired: recorded,
        unresolvedExpired: unresolved,
        tombstonesExpired: tombstones,
        passes: passes,
      );
      if (_sessionActive) {
        state = state.copyWith(retentionFailed: false, lastRetention: outcome);
      }
      return outcome;
    } catch (error, stackTrace) {
      AppLogger.log(
        'Review inbox retention sweep failed.',
        error: error.runtimeType,
        stackTrace: stackTrace,
        level: LogLevel.error,
      );
      final outcome = ReviewInboxRetentionOutcome(
        recordedExpired: recorded,
        unresolvedExpired: unresolved,
        tombstonesExpired: tombstones,
        passes: passes,
        failed: true,
      );
      if (_sessionActive) {
        state = state.copyWith(retentionFailed: true, lastRetention: outcome);
      }
      return outcome;
    }
  }

  // ==========================================
  // INBOX READS (BOUNDED)
  // ==========================================

  /// Loads the bounded inbox (newest-first). Keeps the previously loaded
  /// entries when a refresh fails and surfaces the failure through
  /// [ReviewInboxControllerState.loadState] so loaded data is never masked.
  Future<void> loadInbox({int limit = inboxLimit}) async {
    _requireFeature();
    RangeError.checkValueInInterval(limit, 1, 200, 'limit');
    state = state.copyWith(loadState: ReviewInboxLoadState.loading);
    try {
      final entries = await ref
          .read(reviewInboxRepositoryProvider)
          .getInbox(limit: limit);
      if (!ref.mounted || _lifecycle.isClosing) return;
      state = state.copyWith(
        entries: entries,
        loadState: ReviewInboxLoadState.ready,
        hasLoaded: true,
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'Review inbox load failed.',
        error: error.runtimeType,
        stackTrace: stackTrace,
        level: LogLevel.error,
      );
      if (ref.mounted && !_lifecycle.isClosing) {
        state = state.copyWith(loadState: ReviewInboxLoadState.failed);
      }
    }
  }

  /// Cross-source (and same-source) duplicate suggestions for an entry.
  /// Candidates are never merged and never auto-statused — only an explicit
  /// operator action links or ignores (proposal section 7).
  Future<List<ReviewInboxEntry>> duplicateCandidates(String entryId) async {
    _requireFeature();
    try {
      return await ref
          .read(reviewInboxRepositoryProvider)
          .duplicateCandidates(entryId);
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    }
  }

  /// Original-entry suggestions for refund/reversal recording: refunded
  /// alerts propose expense originals, reversed alerts propose income
  /// originals. The default window is the 7 local days ending on the event
  /// day (D12 decision 3); older originals need an explicit manual range.
  Future<List<FinanceTransaction>> correctionCandidates(
    String entryId, {
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    int limit = 50,
  }) async {
    _requireFeature();
    try {
      return await ref
          .read(reviewInboxRepositoryProvider)
          .correctionCandidates(
            entryId,
            fromInclusive: fromInclusive,
            beforeExclusive: beforeExclusive,
            limit: limit,
          );
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    }
  }

  /// Read-only persisted (source, suffix) account mappings for the review
  /// settings control (AT-06 sub-step 5). Reads stay available without
  /// consent — privacy and mapping settings must not depend on review
  /// consent — but keep the feature-gate and session checks.
  Future<List<ReviewAccountMapping>> accountMappings() async {
    _requireFeature();
    return ref.read(reviewInboxRepositoryProvider).getAccountMappings();
  }

  // ==========================================
  // ADMISSION (FAIL-CLOSED; NEVER SYNTHETIC)
  // ==========================================

  /// Admits a drained batch through the durable repository. Gated by the
  /// feature gate, explicit consent, notification access and session
  /// validity. Synthetic previews never enter durable storage: the transient
  /// pilot and this repository share no admission path, and the repository
  /// contract rejects non-conforming delivery identities (for example the
  /// pilot's transient UUIDv3-style keys) before any write. No native
  /// delivery-key derivation is changed here (sub-step 6).
  Future<List<ReviewInboxEntry>> admitBatch(
    List<ReviewAdmission> alerts,
  ) async {
    _requireAdmissionReady();
    if (alerts.isEmpty) return const <ReviewInboxEntry>[];
    try {
      final entries = await ref
          .read(reviewInboxRepositoryProvider)
          .admit(alerts);
      await _reloadInbox();
      _publishSuccess();
      return entries;
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    }
  }

  // ==========================================
  // OPERATOR ACTIONS (EXPLICIT, GUARDED)
  // ==========================================

  /// Explicit account mapping with the repository-level unique-last-four
  /// guard. Persists the mapping and re-evaluates the entry status.
  Future<ReviewInboxEntry> mapAccount(String entryId, String accountId) =>
      _requireConsentAndRun(
        entryId,
        (repository) => repository.mapAccount(entryId, accountId),
      );

  /// Removes the (source, suffix) mapping; future admissions for that
  /// suffix are unmapped. Existing entries are untouched.
  Future<void> removeAccountMapping(String entryId) async {
    _requireConsent();
    _beginAction(entryId);
    try {
      await ref
          .read(reviewInboxRepositoryProvider)
          .removeAccountMapping(entryId);
      await _reloadInbox();
      _publishSuccess();
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    } finally {
      _endAction();
    }
  }

  /// Removes one persisted mapping by its (source, suffix) key (settings
  /// control, AT-06 sub-step 5). Only the review mapping table is touched;
  /// inbox rows, ledger entries and tombstones are unaffected.
  Future<void> removeMapping({
    required String source,
    required String suffix,
  }) async {
    _requireConsent();
    _beginAction('mapping:$source:$suffix');
    try {
      await ref
          .read(reviewInboxRepositoryProvider)
          .removeAccountMappingFor(source: source, suffix: suffix);
      await _reloadInbox();
      _publishSuccess();
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    } finally {
      _endAction();
    }
  }

  /// Marks an unrecorded entry ignored (idempotent).
  Future<ReviewInboxEntry> ignore(String entryId) => _requireConsentAndRun(
    entryId,
    (repository) => repository.ignore(entryId),
  );

  /// Returns an ignored entry to review (explicit re-review).
  Future<ReviewInboxEntry> returnToReview(String entryId) =>
      _requireConsentAndRun(
        entryId,
        (repository) => repository.returnToReview(entryId),
      );

  /// Explicit re-review of a recorded entry (proposal section 5.3): releases
  /// the ledger link so the alert can be recorded again. An operator
  /// decision, never automatic; the linked ledger entry is untouched.
  Future<ReviewInboxEntry> reReview(String entryId) => _requireConsentAndRun(
    entryId,
    (repository) => repository.reReview(entryId),
  );

  /// Explicit duplicate link (proposal section 7, AT-06 sub-step 5):
  /// annotates this entry with [matchedEntryId] after the repository
  /// re-verifies the exact-match join condition (reference, amount,
  /// direction and local day, both ordinary). Candidates are never merged
  /// and never auto-statused — only this explicit operator action links.
  Future<ReviewInboxEntry> linkMatched(String entryId, String matchedEntryId) =>
      _requireConsentAndRun(
        entryId,
        (repository) => repository.linkMatched(entryId, matchedEntryId),
      );

  /// User-confirmed recording (D12 decision 6 — never unattended). The
  /// action-pinned classification commits atomically with the claim; affected
  /// Finance providers refresh ONLY after a successful commit. A concurrent
  /// or retried confirmation surfaces [ReviewInboxIssue.alreadyRecorded]
  /// instead of duplicating, and the inbox reloads so the committed state
  /// becomes visible.
  Future<FinanceTransaction> recordConfirmed(
    String entryId,
    ReviewRecording recording,
  ) async {
    _requireConsent();
    _beginAction(entryId);
    try {
      final saved = await ref
          .read(reviewInboxRepositoryProvider)
          .recordConfirmed(entryId, recording);
      if (!ref.mounted || _lifecycle.isClosing) return saved;
      // Successful commit only: refresh the affected Finance consumers.
      refreshFinanceAfterRecordedTransaction(ref, saved);
      await _reloadInbox();
      _publishSuccess();
      return saved;
    } on ReviewInboxError catch (error) {
      if (error.issue == ReviewInboxIssue.alreadyRecorded) {
        // A committed recording is never duplicated by a retry or racer;
        // refresh the visible state without republishing financial data.
        await _reloadInbox();
      }
      _publishIssue(error.issue);
      rethrow;
    } finally {
      _endAction();
    }
  }

  /// Purges review history (proposal section 11.3). Normal purge keeps the
  /// dedup guards (recorded rows are tombstoned first); complete privacy
  /// deletion additionally removes tombstones. The ledger is never touched
  /// by either variant. Requires the feature gate and a valid session;
  /// consent intentionally does not gate privacy deletion.
  Future<void> purgeReviewHistory({required bool removeDedupGuards}) async {
    _requireFeature();
    _beginAction('purge');
    try {
      await ref
          .read(reviewInboxRepositoryProvider)
          .purgeReviewHistory(removeDedupGuards: removeDedupGuards);
      await _reloadInbox();
      _publishSuccess();
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    } finally {
      _endAction();
    }
  }

  // ==========================================
  // ACTION PLUMBING
  // ==========================================

  Future<ReviewInboxEntry> _requireConsentAndRun(
    String entryId,
    Future<ReviewInboxEntry> Function(ReviewInboxRepository repository) action,
  ) async {
    _requireConsent();
    return _runEntryAction(entryId, action);
  }

  Future<ReviewInboxEntry> _runEntryAction(
    String entryId,
    Future<ReviewInboxEntry> Function(ReviewInboxRepository repository) action,
  ) async {
    _beginAction(entryId);
    try {
      final updated = await action(ref.read(reviewInboxRepositoryProvider));
      await _reloadInbox();
      _publishSuccess();
      return updated;
    } on ReviewInboxError catch (error) {
      _publishIssue(error.issue);
      rethrow;
    } finally {
      _endAction();
    }
  }

  void _beginAction(String entryId) {
    _requireSession();
    if (_actionInFlight != null) {
      throw StateError('Another review inbox action is in progress.');
    }
    _actionInFlight = entryId;
    if (_sessionActive) {
      state = state.copyWith(activeEntryId: entryId);
    }
  }

  void _endAction() {
    _actionInFlight = null;
    if (_sessionActive) {
      state = state.copyWith(clearActiveEntryId: true);
    }
  }

  void _publishSuccess() {
    if (_sessionActive) {
      state = state.copyWith(clearLastIssue: true);
    }
  }

  void _publishIssue(ReviewInboxIssue issue) {
    if (_sessionActive) {
      state = state.copyWith(lastIssue: issue);
    }
  }

  Future<void> _reloadInbox() async {
    if (!ref.mounted || _lifecycle.isClosing) return;
    try {
      final entries = await ref
          .read(reviewInboxRepositoryProvider)
          .getInbox(limit: inboxLimit);
      if (!ref.mounted || _lifecycle.isClosing) return;
      state = state.copyWith(
        entries: entries,
        loadState: ReviewInboxLoadState.ready,
        hasLoaded: true,
      );
    } catch (error, stackTrace) {
      // A post-action reload failure keeps the previous entries visible;
      // the action result itself already committed.
      AppLogger.log(
        'Review inbox reload failed.',
        error: error.runtimeType,
        stackTrace: stackTrace,
        level: LogLevel.warning,
      );
      if (ref.mounted && !_lifecycle.isClosing) {
        state = state.copyWith(loadState: ReviewInboxLoadState.failed);
      }
    }
  }

  DateTime _clock() => ref.read(reviewInboxClockProvider)();
}
