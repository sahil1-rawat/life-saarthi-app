/// Durable review-inbox statuses (proposal section 5.1 mirrors the pilot
/// exactly — no new user-visible states).
enum ReviewInboxStatus {
  detected,
  reviewRequired,
  duplicate,
  ignored,
  recorded;

  static ReviewInboxStatus fromWire(String value) => switch (value) {
    'detected' => detected,
    'review_required' => reviewRequired,
    'duplicate' => duplicate,
    'ignored' => ignored,
    'recorded' => recorded,
    _ => throw ArgumentError.value(value, 'status', 'Unknown review status'),
  };

  String get wire => switch (this) {
    ReviewInboxStatus.detected => 'detected',
    ReviewInboxStatus.reviewRequired => 'review_required',
    ReviewInboxStatus.duplicate => 'duplicate',
    ReviewInboxStatus.ignored => 'ignored',
    ReviewInboxStatus.recorded => 'recorded',
  };
}

/// Derived at read time from the linked ledger row (proposal section 5.3):
/// ledger deletion is soft-only, so the linked entry's lifecycle never
/// mutates inbox state.
enum ReviewLinkState { none, normal, trashed, edited }

/// One durable review-inbox row: minimized parsed fields and hashes only
/// (proposal section 11.4). Raw notification content never reaches this
/// model. [linkState] is derived when reading with the linked-ledger join.
class ReviewInboxEntry {
  const ReviewInboxEntry({
    required this.id,
    required this.source,
    required this.action,
    required this.amountPaise,
    required this.deliveryKey,
    required this.contentFingerprint,
    required this.keyReused,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.posted,
    this.reference,
    this.suffix,
    this.party,
    this.eventTime,
    this.accountId,
    this.ledgerId,
    this.matchedId,
    this.recordedAt,
    this.linkState = ReviewLinkState.none,
  });

  final String id;
  final String source;
  final String action;
  final int amountPaise;

  /// SHA-256 lowercase-hex delivery identity; the raw notification key is
  /// never stored.
  final String deliveryKey;

  /// SHA-256 lowercase hex of the parsed event identity (times excluded,
  /// so re-post time updates never change identity).
  final String contentFingerprint;
  final bool keyReused;
  final ReviewInboxStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? reference;

  /// Four-digit masked account suffix, when published.
  final String? suffix;
  final String? party;
  final DateTime posted;
  final DateTime? eventTime;
  final String? accountId;
  final String? ledgerId;
  final String? matchedId;
  final DateTime? recordedAt;
  final ReviewLinkState linkState;

  /// The event's own time when published, else the posting time.
  DateTime get time => eventTime ?? posted;

  factory ReviewInboxEntry.fromMap(
    Map<String, Object?> row, {
    int? linkedDeletedAtMs,
    int? linkedUpdatedAtMs,
  }) {
    final recordedAtMs = row['recorded_at_ms'] as int?;
    final ledgerId = row['ledger_id'] as String?;
    final linkState = ledgerId == null
        ? ReviewLinkState.none
        : linkedDeletedAtMs != null
        ? ReviewLinkState.trashed
        : (linkedUpdatedAtMs != null &&
              recordedAtMs != null &&
              linkedUpdatedAtMs > recordedAtMs)
        ? ReviewLinkState.edited
        : ReviewLinkState.normal;
    return ReviewInboxEntry(
      id: row['id'] as String,
      source: row['source'] as String,
      action: row['action'] as String,
      amountPaise: row['amount_paise'] as int,
      deliveryKey: row['delivery_key'] as String,
      contentFingerprint: row['content_fingerprint'] as String,
      keyReused: (row['key_reused'] as int) != 0,
      status: ReviewInboxStatus.fromWire(row['status'] as String),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at_ms'] as int,
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row['updated_at_ms'] as int,
        isUtc: true,
      ),
      reference: row['reference'] as String?,
      suffix: row['suffix'] as String?,
      party: row['party'] as String?,
      posted: DateTime.fromMillisecondsSinceEpoch(
        row['posted_ms'] as int,
        isUtc: true,
      ),
      eventTime: switch (row['event_time_ms']) {
        final int value => DateTime.fromMillisecondsSinceEpoch(
          value,
          isUtc: true,
        ),
        _ => null,
      },
      accountId: row['account_id'] as String?,
      ledgerId: ledgerId,
      matchedId: row['matched_id'] as String?,
      recordedAt: switch (recordedAtMs) {
        final int value => DateTime.fromMillisecondsSinceEpoch(
          value,
          isUtc: true,
        ),
        _ => null,
      },
      linkState: linkState,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'source': source,
    'action': action,
    'amount_paise': amountPaise,
    'delivery_key': deliveryKey,
    'content_fingerprint': contentFingerprint,
    'key_reused': keyReused ? 1 : 0,
    'status': status.wire,
    'created_at_ms': createdAt.millisecondsSinceEpoch,
    'updated_at_ms': updatedAt.millisecondsSinceEpoch,
    'reference': reference,
    'suffix': suffix,
    'party': party,
    'posted_ms': posted.millisecondsSinceEpoch,
    'event_time_ms': eventTime?.millisecondsSinceEpoch,
    'account_id': accountId,
    'ledger_id': ledgerId,
    'matched_id': matchedId,
    'recorded_at_ms': recordedAt?.millisecondsSinceEpoch,
  };
}
