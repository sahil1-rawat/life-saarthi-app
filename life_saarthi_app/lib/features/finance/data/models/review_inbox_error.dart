enum ReviewInboxIssue {
  /// The admission input violates the fail-closed contract (source,
  /// action, amount, delivery-key format, suffix, or reference rules).
  /// Nothing is persisted for a rejected admission.
  invalidAdmission,

  /// The inbox entry does not exist.
  entryMissing,

  /// The chosen or mapped account does not exist.
  accountMissing,

  /// The chosen or mapped account is archived.
  accountArchived,

  /// The entry is already recorded; a committed recording is never
  /// duplicated by a retry or a concurrent racer.
  alreadyRecorded,

  /// The requested state transition is not valid for the current status.
  invalidState,

  /// A dedup tombstone shows this delivery was already recorded;
  /// re-recording is blocked after expiry or purge.
  duplicateRecordingBlocked,

  /// A cross-source internal-transfer pattern is unresolved; ordinary
  /// income/expense recording stays blocked until the operator resolves
  /// both sides (proposal section 7).
  internalTransferUnresolved,

  /// Ordinary income/expense recording requires a category.
  categoryRequired,

  /// Refund/reversal recording requires the original entry reference.
  referenceRequired,

  /// Transfer recording requires a distinct destination account.
  destinationRequired,

  /// An explicit duplicate link violates the exact-match join condition
  /// (reference, amount, direction and local day).
  invalidMatch,

  /// Correction candidates require an account-mapped alert.
  noAccount,

  /// Correction candidates only apply to refund/reversal alerts.
  notCorrectionAction,
}

class ReviewInboxError implements Exception {
  const ReviewInboxError(this.issue);

  final ReviewInboxIssue issue;

  @override
  String toString() => 'Review inbox operation failed: ${issue.name}';
}
