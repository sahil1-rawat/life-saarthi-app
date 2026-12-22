import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../data/models/review_admission.dart';
import '../../data/models/review_inbox_entry.dart';
import '../../data/models/review_inbox_error.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_figures_provider.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../providers/review_inbox_controller.dart';
import '../providers/review_pilot.dart';
import '../widgets/finance_completed_date_picker.dart';
import '../widgets/finance_ui.dart';
import '../widgets/review_action_presentation.dart';

/// Opens the explicit confirmation flow for one durable review-inbox entry
/// (AT-06 sub-step 5; proposal sections 5.2, 8, 9 and 10).
///
/// Recording happens ONLY through the sheet's "Confirm & record" action —
/// never on open, review or dismiss — and only through
/// [ReviewInboxController], so the full gate chain (feature, consent,
/// session), the controller-wide in-flight guard and the post-commit
/// Finance refresh apply. Returns true when a recording committed.
Future<bool> showReviewRecordingSheet(
  BuildContext context, {
  required ReviewInboxEntry entry,
}) async {
  final recorded = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: false,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ReviewRecordingSheet(entry: entry),
  );
  return recorded ?? false;
}

class _ReviewRecordingSheet extends ConsumerStatefulWidget {
  const _ReviewRecordingSheet({required this.entry});

  final ReviewInboxEntry entry;

  @override
  ConsumerState<_ReviewRecordingSheet> createState() =>
      _ReviewRecordingSheetState();
}

class _ReviewRecordingSheetState extends ConsumerState<_ReviewRecordingSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _note;
  late DateTime _date;
  String? _accountId;
  String? _categoryId;
  String? _destinationAccountId;

  // Correction state (refunds/reversals only).
  List<FinanceTransaction> _candidates = const [];
  bool _candidatesLoading = false;
  String? _candidatesError;
  FinanceTransaction? _original;
  int? _appliedPaise;
  bool _appliedLoading = false;
  String? _appliedError;

  bool _saving = false;
  bool _pickingDate = false;
  String? _error;

  ReviewActionClass? get _actionClass =>
      reviewActionClassOf(widget.entry.action);

  bool get _isCorrection =>
      _actionClass == ReviewActionClass.refund ||
      _actionClass == ReviewActionClass.reversal;

  FinanceTransactionType get _correctionType =>
      _actionClass == ReviewActionClass.reversal
      ? FinanceTransactionType.incomeReversal
      : FinanceTransactionType.expenseRefund;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController();
    final today = DateUtils.dateOnly(
      ref.read(financeTransactionClockProvider)().toLocal(),
    );
    final eventDay = DateUtils.dateOnly(widget.entry.time.toLocal());
    _date = eventDay.isAfter(today) ? today : eventDay;
    _accountId = _initialAccountId();
    if (_isCorrection) {
      // Default suggestion window: the 7 local days ending on the event
      // day (D12 decision 3); older originals need an explicit search.
      Future.microtask(_loadCandidates);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Pre-selection mirrors the pilot's suffix convention: the entry's
  /// mapped account when still active, else the unique non-archived
  /// account whose masked last-four digits match the detected suffix.
  String? _initialAccountId() {
    final accounts = ref.read(financeAccountNotifierProvider).activeAccounts;
    final mapped = widget.entry.accountId;
    if (mapped != null && accounts.any((account) => account.id == mapped)) {
      return mapped;
    }
    final suffix = widget.entry.suffix;
    if (suffix != null) {
      final eligible = accounts
          .where((account) => account.lastFourDigits == suffix)
          .toList();
      if (eligible.length == 1) return eligible.single.id;
    }
    return null;
  }

  List<FinanceAccount> get _accounts =>
      ref.read(financeAccountNotifierProvider).activeAccounts;

  FinanceAccount? get _selectedAccount {
    final id = _accountId;
    if (id == null) return null;
    for (final account in _accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  // ==========================================
  // CORRECTION ORIGINALS (SECTIONS 10.2/10.3)
  // ==========================================

  Future<void> _loadCandidates({DateTimeRange? range}) async {
    setState(() {
      _candidatesLoading = true;
      _candidatesError = null;
    });
    try {
      final candidates = await ref
          .read(reviewInboxControllerProvider.notifier)
          .correctionCandidates(
            widget.entry.id,
            fromInclusive: range?.start,
            beforeExclusive: range == null
                ? null
                : DateTime(range.end.year, range.end.month, range.end.day + 1),
            limit: 50,
          );
      if (!mounted) return;
      setState(() {
        _candidates = candidates;
        _candidatesLoading = false;
      });
    } on ReviewInboxError catch (error) {
      if (!mounted) return;
      setState(() {
        _candidatesLoading = false;
        _candidatesError = error.issue == ReviewInboxIssue.noAccount
            ? 'Map an account for this alert first — refund and reversal '
                  'originals are suggested from the mapped account history.'
            : 'Could not load original transactions. Try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _candidatesLoading = false;
        _candidatesError = 'Could not load original transactions. Try again.';
      });
    }
  }

  Future<void> _searchOlderOriginals() async {
    if (_saving || _candidatesLoading) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    FocusScope.of(context).unfocus();
    final range = await pickCompletedRange(
      context,
      ref.read(financeTransactionClockProvider)(),
      null,
    );
    if (!mounted || lifecycle.isClosing || range == null) return;
    await _loadCandidates(range: range);
  }

  Future<void> _selectOriginal(FinanceTransaction original) async {
    if (_saving) return;
    setState(() {
      _original = original;
      _appliedPaise = null;
      _appliedError = null;
      _error = null;
    });
    await _loadApplied(original);
  }

  /// Existing corrections and remaining eligible amount for the selected
  /// original (read-only headroom display; the authoritative cap stays
  /// inside the commit transaction).
  Future<void> _loadApplied(FinanceTransaction original) async {
    setState(() {
      _appliedLoading = true;
      _appliedError = null;
    });
    try {
      final applied = await ref
          .read(financeTransactionRepositoryProvider)
          .getCorrectionAppliedPaise(original.id, _correctionType);
      if (!mounted) return;
      setState(() {
        _appliedPaise = applied;
        _appliedLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appliedLoading = false;
        _appliedError = 'Could not check existing corrections. Try again.';
      });
    }
  }

  // ==========================================
  // DATE
  // ==========================================

  Future<void> _pickDate() async {
    if (_saving || _pickingDate) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    final today = DateUtils.dateOnly(
      ref.read(financeTransactionClockProvider)().toLocal(),
    );
    final account = _selectedAccount;
    final first = account == null
        ? earliestCompletedDate(const <DateTime>[])
        : earliestCompletedDate([account.openingBalanceDate]);
    if (today.isBefore(first)) {
      setState(() => _error = 'No eligible date exists for this account yet.');
      return;
    }
    _pickingDate = true;
    FocusScope.of(context).unfocus();
    try {
      final picked = await showFinanceCompletedDatePicker(
        context: context,
        selected: _date,
        today: today,
        first: first,
      );
      if (!mounted || lifecycle.isClosing || picked == null) return;
      setState(() {
        _date = picked;
        _error = null;
      });
    } finally {
      _pickingDate = false;
    }
  }

  // ==========================================
  // CONFIRM & RECORD (THE ONLY RECORDING PATH)
  // ==========================================

  Future<void> _confirm() async {
    if (_saving || _pickingDate) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    if (!ref.read(reviewInboxControllerProvider).consentGranted) {
      // The controller gate chain refuses recording without consent; the
      // sheet says so actionably instead of letting a StateError surface
      // as a generic failure.
      setState(() {
        _error =
            'Grant durable review consent in Review inbox settings before '
            'recording.';
      });
      return;
    }
    final actionClass = _actionClass;
    if (actionClass == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (!(_formKey.currentState?.validate() ?? false)) {
        setState(() {
          _saving = false;
          _error = 'Review the highlighted fields.';
        });
        return;
      }
      // Corrections: block the common fully-or-partially-corrected case
      // up front. The repository re-verifies the cap inside the commit
      // transaction, so a concurrent correction still fails closed.
      if (_isCorrection) {
        final original = _original;
        final applied = _appliedPaise;
        if (original == null) {
          setState(() {
            _saving = false;
            _error = 'Select the original transaction this corrects.';
          });
          return;
        }
        if (applied == null) {
          setState(() {
            _saving = false;
            _error =
                'Existing corrections are still being checked. '
                'Try again in a moment.';
          });
          return;
        }
        final remaining = original.amountPaise - applied;
        if (remaining < widget.entry.amountPaise) {
          setState(() {
            _saving = false;
            _error =
                'Only ${MoneyUtils.formatPaise(remaining)} remains eligible '
                'on the selected original. Trash an existing correction to '
                'free headroom, or choose another original.';
          });
          return;
        }
      }
      final recording = ReviewRecording(
        accountId: _accountId!,
        categoryId: _isCorrection
            ? _original!.categoryId
            : (_actionClass == ReviewActionClass.transfer ? null : _categoryId),
        referenceTransactionId: _isCorrection ? _original!.id : null,
        destinationAccountId: _actionClass == ReviewActionClass.transfer
            ? _destinationAccountId
            : null,
        transactionDate: _date,
        note: _note.text.trim().isEmpty ? null : _note.text,
      );
      await ref
          .read(reviewInboxControllerProvider.notifier)
          .recordConfirmed(widget.entry.id, recording);
      if (!mounted) return;
      AppToast.success(
        context,
        '${actionClass.label} of '
        '${MoneyUtils.formatPaise(widget.entry.amountPaise)} recorded.',
      );
      Navigator.of(context).pop(true);
    } on ReviewInboxError catch (error) {
      if (!mounted) return;
      if (error.issue == ReviewInboxIssue.alreadyRecorded ||
          error.issue == ReviewInboxIssue.invalidState ||
          error.issue == ReviewInboxIssue.entryMissing) {
        // The entry left the recordable lifecycle (a committed recording
        // is never duplicated by a retry); the controller already
        // reloaded the inbox. Close with the outcome instead of trapping
        // the operator in a dead form.
        AppToast.info(context, reviewInboxIssueMessage(error.issue));
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _saving = false;
        _error = reviewInboxIssueMessage(error.issue);
      });
    } on FinanceTransactionError catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = financeTransactionIssueMessage(error.issue);
      });
    } on ArgumentError catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            error.message?.toString() ??
            'This recording is not valid. Review the details.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Recording failed. Nothing was recorded. Try again.';
      });
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  // ==========================================
  // BUILD
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final actionClass = _actionClass;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    final controllerState = ref.watch(reviewInboxControllerProvider);
    final busy =
        _saving ||
        _pickingDate ||
        controllerState.activeEntryId != null ||
        lifecycle.isClosing;

    final recordable =
        actionClass != null &&
        switch (widget.entry.status) {
          ReviewInboxStatus.detected ||
          ReviewInboxStatus.reviewRequired ||
          ReviewInboxStatus.duplicate => true,
          _ => false,
        };

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: FinanceSpacing.medium,
          children: [
            Text(
              recordable
                  ? 'Record ${actionClass.label}'
                  : 'Cannot record this alert',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (recordable) ...[
              const Text(
                'Detected — not verified as settled. Recording is an '
                'explicit bookkeeping act: nothing is posted until you '
                'confirm, and dismissing this sheet records nothing.',
              ),
              _detectedSummary(context, actionClass),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: FinanceSpacing.medium,
                  children: _fields(context, actionClass, busy),
                ),
              ),
              _impactPreview(context, actionClass),
            ] else
              Text(
                actionClass == null
                    ? '$unknownReviewActionLabel — this alert does not '
                          'satisfy the recording contract.'
                    : 'This alert is no longer recordable from its current '
                          'state. The inbox has been refreshed.',
              ),
            if (_error case final error?) FinanceFeedback(message: error),
            if (recordable) ...[
              if (_saving)
                const LinearProgressIndicator(
                  semanticsLabel: 'Recording transaction',
                ),
              Wrap(
                spacing: FinanceSpacing.small,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : _confirm,
                    child: Text(_saving ? 'Recording…' : 'Confirm & record'),
                  ),
                ],
              ),
            ] else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Close'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detectedSummary(BuildContext context, ReviewActionClass actionClass) {
    final theme = Theme.of(context);
    final entry = widget.entry;
    final localizations = MaterialLocalizations.of(context);
    final time = entry.time.toLocal();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final accountName = entry.accountId == null
        ? null
        : _accounts.any((account) => account.id == entry.accountId)
        ? _accounts.firstWhere((account) => account.id == entry.accountId).name
        : 'Account unavailable';
    return FinanceSurface(
      compact: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: FinanceSpacing.small,
        children: [
          FinanceIcon(actionClass.icon, tone: actionClass.tone),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  '${actionClass.label} · '
                  '${actionClass.signedAmount(entry.amountPaise, MoneyUtils.formatPaise)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: financeToneColor(context, actionClass.tone),
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '${reviewSources[entry.source] ?? entry.source} · '
                  '${localizations.formatShortDate(time)} · '
                  '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                  style: secondary,
                ),
                if (entry.suffix != null)
                  Text('Account ending ${entry.suffix}', style: secondary),
                if (accountName != null)
                  Text('Mapped account: $accountName', style: secondary),
                if (entry.party != null) Text(entry.party!, style: secondary),
                if (entry.reference != null)
                  Text('Reference ${entry.reference}', style: secondary),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _fields(
    BuildContext context,
    ReviewActionClass actionClass,
    bool busy,
  ) {
    return switch (actionClass) {
      ReviewActionClass.expense || ReviewActionClass.income => [
        _accountField(context, busy),
        _categoryField(context, actionClass, busy),
        _dateField(context, busy),
        _noteField(context),
      ],
      ReviewActionClass.transfer => [
        const Text(
          'A transfer moves money between your own accounts — it is never '
          'income or expense.',
        ),
        _accountField(context, busy),
        _destinationField(context, busy),
        _dateField(context, busy),
        _noteField(context),
      ],
      ReviewActionClass.refund || ReviewActionClass.reversal => [
        _correctionField(context, busy),
        _lockedOriginalFields(context),
        if (actionClass == ReviewActionClass.refund)
          const Text(
            'Refunds of own-account transfers cannot be recorded — they '
            'stay review-only.',
          ),
        _dateField(context, busy),
        _noteField(context),
      ],
    };
  }

  Widget _accountField(BuildContext context, bool busy) {
    final accounts = _accounts;
    final suffix = widget.entry.suffix;
    final matches = suffix == null
        ? const <FinanceAccount>[]
        : accounts
              .where((account) => account.lastFourDigits == suffix)
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(('account', _accountId)),
          initialValue: _accountId,
          isExpanded: true,
          decoration: financeFieldDecoration(
            context,
            'Account',
            Icons.account_balance_wallet_outlined,
          ),
          items: [
            for (final account in accounts)
              DropdownMenuItem(
                value: account.id,
                child: Text(account.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: busy
              ? null
              : (id) => setState(() {
                  _accountId = id;
                  _error = null;
                }),
          validator: (id) => id == null ? 'Choose an active account.' : null,
        ),
        if (matches.length == 1)
          Text(
            'Suggested: matches the detected account ending $suffix.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (matches.length > 1)
          Text(
            'Multiple accounts match ending $suffix — choose the one you '
            'used.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (accounts.isEmpty)
          const Text(
            'An active account is required. Create one in Finance first.',
          ),
      ],
    );
  }

  Widget _categoryField(
    BuildContext context,
    ReviewActionClass actionClass,
    bool busy,
  ) {
    final notifier = ref.watch(financeCategoryNotifierProvider);
    final eligible = actionClass == ReviewActionClass.income
        ? notifier.activeIncomeCategories
        : notifier.activeExpenseCategories;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(('category', actionClass, _categoryId)),
          initialValue: _categoryId,
          isExpanded: true,
          decoration: financeFieldDecoration(
            context,
            'Category',
            Icons.category_outlined,
          ),
          items: [
            for (final category in eligible)
              DropdownMenuItem(
                value: category.id,
                child: Text(category.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: busy
              ? null
              : (id) => setState(() {
                  _categoryId = id;
                  _error = null;
                }),
          validator: (id) => id == null ? 'Choose an eligible category.' : null,
        ),
        if (eligible.isEmpty)
          const Text(
            'An eligible category is required. Create one in Categories '
            'first.',
          ),
      ],
    );
  }

  Widget _destinationField(BuildContext context, bool busy) {
    final accounts = _accounts
        .where((account) => account.id != _accountId)
        .toList();
    return DropdownButtonFormField<String>(
      key: ValueKey(('destination', _accountId, _destinationAccountId)),
      initialValue: _destinationAccountId,
      isExpanded: true,
      decoration: financeFieldDecoration(
        context,
        'Destination account',
        Icons.account_balance_outlined,
      ),
      items: [
        for (final account in accounts)
          DropdownMenuItem(
            value: account.id,
            child: Text(account.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: busy || _accountId == null
          ? null
          : (id) => setState(() {
              _destinationAccountId = id;
              _error = null;
            }),
      validator: (id) {
        if (_accountId == null) return 'Choose a source account first.';
        if (id == null) return 'Choose a different destination account.';
        return null;
      },
    );
  }

  Widget _correctionField(BuildContext context, bool busy) {
    final theme = Theme.of(context);
    final l10n = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: FinanceSpacing.small,
      children: [
        Text(
          'Original transaction',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (_candidatesLoading)
          const LinearProgressIndicator(
            semanticsLabel: 'Loading original transactions',
          ),
        if (_candidatesError case final error?)
          FinanceFeedback(
            message: error,
            actionLabel: 'Retry',
            onAction: _loadCandidates,
          ),
        if (!_candidatesLoading &&
            _candidatesError == null &&
            _candidates.isEmpty)
          const Text(
            'No eligible originals in the 7 days ending on the event day. '
            'Search older entries, or ignore this alert if it is not a '
            'correction.',
          ),
        // Selectable radio list while interactive; plain read-only rows
        // while a commit or another controller action is in flight.
        if (busy || _candidatesLoading)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final candidate in _candidates)
                ListTile(
                  leading: Icon(
                    _original?.id == candidate.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: _candidateTitle(candidate),
                  subtitle: _candidateSubtitle(candidate, l10n),
                  contentPadding: EdgeInsets.zero,
                ),
            ],
          )
        else
          RadioGroup<String>(
            groupValue: _original?.id,
            onChanged: (id) {
              if (id == null) return;
              for (final candidate in _candidates) {
                if (candidate.id == id) {
                  _selectOriginal(candidate);
                  return;
                }
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final candidate in _candidates)
                  RadioListTile<String>(
                    value: candidate.id,
                    title: _candidateTitle(candidate),
                    subtitle: _candidateSubtitle(candidate, l10n),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
        OutlinedButton.icon(
          style: financeOutlineStyle(context),
          onPressed: busy || _candidatesLoading ? null : _searchOlderOriginals,
          icon: const Icon(Icons.search, size: 18),
          label: const Text('Search older originals'),
        ),
      ],
    );
  }

  Widget _candidateTitle(FinanceTransaction candidate) => Text(
    '${candidate.type == FinanceTransactionType.expense ? 'Expense' : 'Income'} · '
    '${MoneyUtils.formatPaise(candidate.amountPaise)}',
  );

  Widget _candidateSubtitle(
    FinanceTransaction candidate,
    MaterialLocalizations l10n,
  ) => Text(
    '${l10n.formatShortDate(candidate.transactionDate.toLocal())}'
    '${candidate.note == null || candidate.note!.isEmpty ? '' : ' · ${candidate.note}'}',
  );

  /// Corrections pin the original's account and category (the repository
  /// enforces this), so the sheet shows them read-only instead of
  /// offering a conflicting choice.
  Widget _lockedOriginalFields(BuildContext context) {
    final original = _original;
    if (original == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final accounts = _accounts;
    final accountName =
        accounts.any((account) => account.id == original.accountId)
        ? accounts
              .firstWhere((account) => account.id == original.accountId)
              .name
        : 'Account unavailable';
    // Watch (not read): the notifier loads asynchronously on first
    // creation and the correction flow never watches it elsewhere, so a
    // read would pin this row to 'Category unavailable' until some other
    // rebuild happens.
    final categories = ref.watch(financeCategoryNotifierProvider).categories;
    final categoryName =
        categories.any((category) => category.id == original.categoryId)
        ? categories
              .firstWhere((category) => category.id == original.categoryId)
              .name
        : 'Category unavailable';
    final applied = _appliedPaise;
    final remaining = applied == null ? null : original.amountPaise - applied;
    return FinanceSurface(
      compact: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Text('Account: $accountName (same as the original)'),
          Text('Category: $categoryName (same as the original)'),
          Text(
            'Original amount: '
            '${MoneyUtils.formatPaise(original.amountPaise)}',
          ),
          if (_appliedLoading) const Text('Checking existing corrections…'),
          if (_appliedError case final error?)
            FinanceFeedback(
              message: error,
              actionLabel: 'Retry',
              onAction: () => _loadApplied(original),
            ),
          if (!_appliedLoading && _appliedError == null && applied != null) ...[
            Text(
              'Already corrected: '
              '${MoneyUtils.formatPaise(applied)} · Remaining eligible: '
              '${MoneyUtils.formatPaise(remaining!)}',
            ),
            if (remaining == 0)
              const Text(
                'Fully corrected — no eligible amount remains. Trash an '
                'existing correction to free headroom.',
              )
            else if (remaining < widget.entry.amountPaise)
              Text(
                'Only ${MoneyUtils.formatPaise(remaining)} remains eligible '
                '— this correction cannot be recorded at the detected '
                'amount.',
              ),
          ],
          Text(
            _actionClass == ReviewActionClass.refund
                ? 'A refund returns money to the account and reduces net '
                      'spending — never ordinary income.'
                : 'A reversal takes income back and reduces net income — '
                      'never ordinary expense.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateField(BuildContext context, bool busy) {
    final account = _selectedAccount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        OutlinedButton.icon(
          style: financeOutlineStyle(context),
          onPressed: busy ? null : _pickDate,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(
            'Transaction date · '
            '${MaterialLocalizations.of(context).formatShortDate(_date)}',
          ),
        ),
        if (account != null &&
            DateUtils.dateOnly(_date).isBefore(account.openingBalanceDate))
          const Text('Date is before the account opening date.'),
      ],
    );
  }

  Widget _noteField(BuildContext context) {
    return TextFormField(
      controller: _note,
      enabled: !_saving,
      minLines: 1,
      maxLines: 4,
      decoration: financeFieldDecoration(
        context,
        'Description (optional)',
        Icons.notes_outlined,
      ),
    );
  }

  /// Financial-impact preview. Unavailable balances are never shown as
  /// genuine zero: loading says so, errors say "unavailable", and
  /// corrections show the documented netting semantics instead of a
  /// derived figure.
  Widget _impactPreview(BuildContext context, ReviewActionClass actionClass) {
    if (_isCorrection || actionClass == ReviewActionClass.transfer) {
      final message = actionClass == ReviewActionClass.refund
          ? 'Recording a refund returns money to the account: the balance '
                'increases and net spending (including this month\'s budget '
                'spending) decreases. It is never shown as ordinary income.'
          : actionClass == ReviewActionClass.reversal
          ? 'Recording a reversal takes income back: the balance decreases '
                'and net income decreases. It is never shown as ordinary '
                'expense.'
          : 'A transfer moves money between your own accounts — it is never '
                'income or expense. Both account balances update after '
                'recording.';
      return FinanceSurface(compact: true, child: Text(message));
    }
    final accountId = _accountId;
    if (accountId == null) {
      return FinanceSurface(
        compact: true,
        child: const Text('Choose an account to preview the balance impact.'),
      );
    }
    final balance = ref.watch(financeCurrentBalanceProvider(accountId));
    return balance.when(
      loading: () => FinanceSurface(
        compact: true,
        child: const Text('Balance after recording: calculating…'),
      ),
      error: (_, _) => FinanceSurface(
        compact: true,
        child: const Text(
          'Balance unavailable — recording is still validated when you '
          'confirm.',
        ),
      ),
      data: (current) {
        try {
          final next = actionClass.isCreditSide
              ? MoneyUtils.checkedAdd(current, widget.entry.amountPaise)
              : MoneyUtils.checkedSubtract(current, widget.entry.amountPaise);
          return FinanceSurface(
            compact: true,
            child: Text(
              'Balance after recording: '
              '${MoneyUtils.formatPaise(next)}',
            ),
          );
        } on RangeError {
          return FinanceSurface(
            compact: true,
            child: const Text(
              'The balance after recording is outside the supported range. '
              'Recording is still validated when you confirm.',
            ),
          );
        }
      },
    );
  }
}
