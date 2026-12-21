/// Fail-closed admission contract for the durable review inbox (AT-06
/// sub-step 3 Phase 3B, proposal sections 3.1, 6.2 and 11.4). Only the
/// minimized parsed fields cross into the durable repository; raw
/// notification content never does. Synthetic or non-contract inputs are
/// rejected before any write, so synthetic previews are never durable.
///
/// The native delivery key is a 64-character lowercase-hex SHA-256 digest
/// (proposal section 6.1). The pilot's transient UUIDv3-style keys do not
/// satisfy this contract and are rejected — durable admission of real,
/// pinned, qualified alerts only arrives with the feature wiring.
class ReviewAdmission {
  const ReviewAdmission({
    required this.source,
    required this.action,
    required this.amountPaise,
    required this.deliveryKey,
    required this.posted,
    this.reference,
    this.suffix,
    this.party,
    this.eventTime,
  });

  /// The three qualified publisher packages (schema allowlist).
  static const Set<String> allowedSources = {
    'com.phonepe.app',
    'com.google.android.apps.nbu.paisa.user',
    'com.sbi.lotusintouch',
  };

  /// The eight parser actions (schema allowlist). Pending, failed and
  /// declined payments are excluded at the parser and never admitted.
  static const Set<String> allowedActions = {
    'paid',
    'sent',
    'received',
    'debited',
    'credited',
    'refunded',
    'reversed',
    'transferred',
  };

  /// Actions that map to ordinary income/expense once confirmed.
  static const Set<String> ordinaryActions = {
    'paid',
    'sent',
    'received',
    'credited',
    'debited',
  };

  /// Credit-side ordinary actions; the remainder of [ordinaryActions] are
  /// debit-side.
  static const Set<String> creditActions = {'received', 'credited'};

  static bool isOrdinary(String action) => ordinaryActions.contains(action);

  static bool isCredit(String action) => creditActions.contains(action);

  final String source;
  final String action;
  final int amountPaise;

  /// SHA-256 lowercase-hex delivery identity; raw keys are never stored.
  final String deliveryKey;

  /// Posting time (always present in the native contract).
  final DateTime posted;
  final String? reference;

  /// Four-digit masked account suffix, when published.
  final String? suffix;
  final String? party;
  final DateTime? eventTime;
}

/// The explicit user-confirmed recording payload (proposal sections 5.2,
/// 8.2 and 9). The alert's action pins the ledger classification —
/// refunds, reversals and transfers are never ordinary income or expense —
/// so the confirmation only supplies operator choices: account, category,
/// correction original, or transfer destination. Recording is never
/// unattended (D12 decision 6).
class ReviewRecording {
  const ReviewRecording({
    required this.accountId,
    this.categoryId,
    this.referenceTransactionId,
    this.destinationAccountId,
    this.transactionDate,
    this.note,
  });

  final String accountId;

  /// Required for ordinary income/expense and for correction types.
  final String? categoryId;

  /// Required for refunds/reversals: the original ledger entry.
  final String? referenceTransactionId;

  /// Required for transfers: a distinct destination account.
  final String? destinationAccountId;

  /// Defaults to the event time, then the posting time.
  final DateTime? transactionDate;
  final String? note;
}
