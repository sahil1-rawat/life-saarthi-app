import 'package:flutter/material.dart';

import '../../data/models/finance_transaction_error.dart';
import '../../data/models/review_inbox_error.dart';
import 'finance_ui.dart';

/// Recording class pinned by a parser action (AT-06 sub-step 5, proposal
/// section 8.2). The durable repository pins the ledger classification from
/// the alert action — refunds, reversals and transfers are never ordinary
/// income or expense — so the UI presents this mapping and never lets the
/// operator change it.
enum ReviewActionClass { expense, income, refund, reversal, transfer }

/// Maps one of the eight schema-allowed parser actions to its recording
/// class. Returns null for anything outside the allowlist so presentation
/// fails safe instead of crashing; the repository rejects such actions at
/// recording time regardless.
ReviewActionClass? reviewActionClassOf(String action) => switch (action) {
  'paid' || 'sent' || 'debited' => ReviewActionClass.expense,
  'received' || 'credited' => ReviewActionClass.income,
  'refunded' => ReviewActionClass.refund,
  'reversed' => ReviewActionClass.reversal,
  'transferred' => ReviewActionClass.transfer,
  _ => null,
};

extension ReviewActionClassPresentation on ReviewActionClass {
  /// The proper user-visible label. Corrections keep their own wording: a
  /// refund is never called income and a reversal is never called expense.
  String get label => switch (this) {
    ReviewActionClass.expense => 'Expense',
    ReviewActionClass.income => 'Income',
    ReviewActionClass.refund => 'Expense refund',
    ReviewActionClass.reversal => 'Income reversal',
    ReviewActionClass.transfer => 'Transfer',
  };

  /// True when the recorded entry moves money into the account (ordinary
  /// income and refunds). Reversals and ordinary expenses move money out;
  /// transfers are neutral (both sides update).
  bool get isCreditSide => switch (this) {
    ReviewActionClass.income || ReviewActionClass.refund => true,
    _ => false,
  };

  /// Refunds return money (income tone); reversals take money back
  /// (expense tone); transfers stay neutral.
  FinanceTone get tone => switch (this) {
    ReviewActionClass.income || ReviewActionClass.refund => FinanceTone.income,
    ReviewActionClass.expense ||
    ReviewActionClass.reversal => FinanceTone.expense,
    ReviewActionClass.transfer => FinanceTone.neutral,
  };

  IconData get icon => switch (this) {
    ReviewActionClass.expense => Icons.north_east,
    ReviewActionClass.income => Icons.south_west,
    ReviewActionClass.refund => Icons.call_received,
    ReviewActionClass.reversal => Icons.call_made,
    ReviewActionClass.transfer => Icons.swap_horiz,
  };

  /// Signed amount display. The sign reflects the balance direction of the
  /// recorded entry, never a reinterpretation of the classification.
  String signedAmount(int amountPaise, String Function(int) format) =>
      switch (this) {
        ReviewActionClass.income ||
        ReviewActionClass.refund => '+${format(amountPaise)}',
        ReviewActionClass.expense ||
        ReviewActionClass.reversal => '-${format(amountPaise)}',
        ReviewActionClass.transfer => format(amountPaise),
      };
}

/// Read-only fallback label for actions outside the schema allowlist.
const unknownReviewActionLabel = 'Transaction';

/// Operator-facing message for a durable review inbox failure. Shared by
/// the inbox screen and the recording confirmation sheet so a given issue
/// always reads the same. Unavailable states are described, never shown
/// as genuine zero.
String reviewInboxIssueMessage(ReviewInboxIssue issue) => switch (issue) {
  ReviewInboxIssue.alreadyRecorded =>
    'This alert is already recorded. The inbox was refreshed.',
  ReviewInboxIssue.invalidState =>
    'This alert can no longer be acted on from its current state. The '
        'inbox was refreshed.',
  ReviewInboxIssue.entryMissing => 'This alert is no longer in the inbox.',
  ReviewInboxIssue.duplicateRecordingBlocked =>
    'A dedup guard shows this delivery was already recorded. Re-recording '
        'stays blocked until the guard expires or a complete privacy '
        'deletion removes it.',
  ReviewInboxIssue.internalTransferUnresolved =>
    'An internal-transfer pattern is unresolved: a debit and a matching '
        'credit alert must both be resolved (recorded or ignored) before '
        'an ordinary transaction can be recorded.',
  ReviewInboxIssue.categoryRequired => 'Choose a category.',
  ReviewInboxIssue.referenceRequired =>
    'Select the original transaction this correction refers to.',
  ReviewInboxIssue.destinationRequired =>
    'Choose a destination account different from the source.',
  ReviewInboxIssue.accountMissing =>
    'The chosen account no longer exists. Choose another.',
  ReviewInboxIssue.accountArchived =>
    'The chosen account is archived. Choose an active account.',
  ReviewInboxIssue.noAccount => 'Map an account for this alert first.',
  ReviewInboxIssue.notCorrectionAction =>
    'This alert is not a refund or reversal.',
  ReviewInboxIssue.invalidMatch =>
    'The two alerts no longer satisfy the exact-match condition, so the '
        'duplicate link was not made.',
  ReviewInboxIssue.invalidAdmission =>
    'This alert does not satisfy the recording contract.',
};

/// Operator-facing message for a ledger failure surfaced by a review
/// recording attempt.
String financeTransactionIssueMessage(FinanceTransactionIssue issue) =>
    switch (issue) {
      FinanceTransactionIssue.beforeOpeningDate =>
        'The date is before the account opening date.',
      FinanceTransactionIssue.futureDate => 'The date cannot be in the future.',
      FinanceTransactionIssue.correctionLimitExceeded =>
        'The original has less remaining eligible amount than this '
            'correction. Trash an existing correction to free headroom.',
      FinanceTransactionIssue.categoryTypeMismatch =>
        'The chosen category does not match this transaction type.',
      FinanceTransactionIssue.categoryMissing =>
        'The chosen category no longer exists.',
      FinanceTransactionIssue.categoryArchived =>
        'The chosen category is archived.',
      FinanceTransactionIssue.accountMissing =>
        'The chosen account no longer exists.',
      FinanceTransactionIssue.accountArchived =>
        'The chosen account is archived.',
      FinanceTransactionIssue.ineligibleOriginal =>
        'The selected original is not eligible for this correction. Only '
            'ordinary income/expense originals qualify — refunds of '
            'transfers stay review-only.',
      FinanceTransactionIssue.deleted =>
        'The selected entry was deleted. Choose another original.',
      FinanceTransactionIssue.missing => 'The selected entry no longer exists.',
      _ => 'Recording failed. Nothing was recorded. Try again.',
    };
