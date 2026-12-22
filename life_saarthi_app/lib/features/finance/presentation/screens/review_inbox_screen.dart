import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/review_inbox_entry.dart';
import '../../data/models/review_inbox_error.dart';
import '../../data/repositories/review_inbox_repository.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/review_inbox_controller.dart';
import '../providers/review_inbox_provider.dart';
import '../providers/review_pilot.dart';
import '../widgets/finance_dashboard_colors.dart';
import '../widgets/finance_ui.dart';
import '../widgets/review_action_presentation.dart';
import 'review_recording_sheet.dart';

/// Durable review inbox (AT-06 sub-step 5, proposal section 16 item 5).
///
/// The screen renders the session-scoped [ReviewInboxControllerState]:
/// bounded newest-first loading, explicit operator actions (record,
/// ignore, return to review, re-review, explicit duplicate linking,
/// account mapping) and the derived recorded/edited/trashed link states.
///
/// Wording follows proposal section 12.1: detected alerts are labeled
/// "Detected — not verified as settled"; recording is always an explicit
/// bookkeeping act. While the feature gate is disabled (the production
/// default) the screen renders an inert status surface with NO activation
/// path — enabling durable recording requires the controller's explicit
/// session consent plus qualified, verified sources (sub-step 6+).
class ReviewInboxScreen extends ConsumerStatefulWidget {
  const ReviewInboxScreen({super.key});

  @override
  ConsumerState<ReviewInboxScreen> createState() => _ReviewInboxScreenState();
}

class _ReviewInboxScreenState extends ConsumerState<ReviewInboxScreen>
    with WidgetsBindingObserver {
  ReviewInboxStatus? _status;
  String? _source;
  String? _account;
  bool _filtersOpen = false;

  ReviewInboxControllerState get _controllerState =>
      ref.read(reviewInboxControllerProvider);

  bool get _busy =>
      _controllerState.activeEntryId != null ||
      ref.read(userSessionLifecycleProvider).isClosing;

  /// Consent is authoritatively enforced by the controller gate chain. The
  /// UI only short-circuits the pointless round-trip and points the
  /// operator at the settings switch, so a consent refusal never surfaces
  /// as the misleading in-flight StateError message.
  bool _consentReady() {
    if (_controllerState.consentGranted) return true;
    AppToast.info(
      context,
      'Grant durable review consent in Review inbox settings before acting '
      'on alerts.',
    );
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(reviewInboxFeatureEnabledProvider)) {
      Future.microtask(_reload);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ref.read(reviewInboxFeatureEnabledProvider)) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    try {
      await ref.read(reviewInboxControllerProvider.notifier).loadInbox();
    } on StateError {
      // Gate/session rejection: the published state already reflects it.
    }
  }

  List<ReviewInboxEntry> _visible(List<ReviewInboxEntry> entries) {
    final visible = entries
        .where((entry) => _status == null || entry.status == _status)
        .where((entry) => _source == null || entry.source == _source)
        .where((entry) => _account == null || entry.accountId == _account)
        .toList();
    // The controller loads newest-first by admission time; the inbox
    // presents event-day grouping, so order by event time descending with
    // admission time as the deterministic tie-break (List.sort is not
    // guaranteed stable).
    visible.sort((a, b) {
      final byTime = b.time.compareTo(a.time);
      return byTime != 0 ? byTime : b.createdAt.compareTo(a.createdAt);
    });
    return visible;
  }

  // ==========================================
  // OPERATOR ACTIONS (ALL THROUGH THE CONTROLLER)
  // ==========================================

  Future<void> _record(ReviewInboxEntry entry) async {
    if (_busy) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    // The sheet confirms success itself and the controller refreshes the
    // affected Finance consumers only after a successful commit; a failed
    // or rolled-back recording publishes nothing.
    await showReviewRecordingSheet(context, entry: entry);
  }

  Future<void> _runAction(
    Future<void> Function(ReviewInboxController controller) action,
    String successMessage,
  ) async {
    if (_busy) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    if (!_consentReady()) return;
    final controller = ref.read(reviewInboxControllerProvider.notifier);
    try {
      await action(controller);
      if (!mounted || lifecycle.isClosing) return;
      AppToast.success(context, successMessage);
    } on ReviewInboxError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, reviewInboxIssueMessage(error.issue));
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, 'Something went wrong. Nothing was changed.');
    }
  }

  Future<void> _confirmReReview(ReviewInboxEntry entry) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ResponsiveAlertDialog(
        title: const Text('Re-review this alert?'),
        content: const Text(
          'Re-review releases the link to the recorded ledger entry so '
          'this alert can be reviewed and recorded again. It does NOT '
          'delete the existing ledger transaction — that entry stays in '
          'your Finance history unless you delete it there. Recording '
          'again can create a second ledger entry for the same money; '
          'only continue if the first recording was wrong.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Re-review'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runAction(
      (controller) => controller.reReview(entry.id),
      'Alert returned to review. The ledger entry is unchanged.',
    );
  }

  Future<void> _openSettings() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _ReviewSettingsSheet(),
    );
  }

  Future<void> _showDuplicates(ReviewInboxEntry entry) async {
    if (_busy) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    List<ReviewInboxEntry> candidates;
    try {
      candidates = await ref
          .read(reviewInboxControllerProvider.notifier)
          .duplicateCandidates(entry.id);
    } on ReviewInboxError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, reviewInboxIssueMessage(error.issue));
      return;
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
      return;
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, 'Could not load duplicate candidates.');
      return;
    }
    if (!mounted || lifecycle.isClosing) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) =>
          _DuplicateCandidatesSheet(entry: entry, candidates: candidates),
    );
  }

  Future<void> _mapAccount(ReviewInboxEntry entry) async {
    if (_busy) return;
    final accounts = ref.read(financeAccountNotifierProvider).activeAccounts;
    if (accounts.isEmpty) {
      AppToast.info(
        context,
        'Create an active account in Finance before mapping alerts.',
      );
      return;
    }
    // Preselect the unique account whose masked last-four digits match
    // the detected suffix (the pilot's operator-owned convention).
    final suffix = entry.suffix;
    String? suffixMatch;
    if (suffix != null) {
      final eligible = accounts
          .where((account) => account.lastFourDigits == suffix)
          .toList();
      if (eligible.length == 1) suffixMatch = eligible.single.id;
    }
    final preselected = suffixMatch ?? accounts.first.id;
    final sourceLabel = reviewSources[entry.source] ?? entry.source;
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _MapAccountDialog(
        title: 'Map account for $sourceLabel',
        description: entry.suffix == null
            ? 'Future ordinary alerts from $sourceLabel will be detected '
                  'with this account. Existing alerts are untouched.'
            : 'Future ordinary alerts from $sourceLabel ending '
                  '${entry.suffix} will be detected with this account. '
                  'Existing alerts are untouched.',
        accounts: accounts,
        initial: preselected,
      ),
    );
    if (selected == null || !mounted) return;
    await _runAction(
      (controller) => controller.mapAccount(entry.id, selected),
      'Account mapped for future alerts from $sourceLabel.',
    );
  }

  // ==========================================
  // FILTERS
  // ==========================================

  Future<void> _openFilters(Map<String, String> accountNames) async {
    if (_filtersOpen) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    _filtersOpen = true;
    FocusScope.of(context).unfocus();
    try {
      var source = _source;
      var account = _account;
      final applied = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: false,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => StatefulBuilder(
          builder: (sheetContext, update) => SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: FinanceSpacing.medium,
                children: [
                  Text(
                    'Filter alerts',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  _filterSelect(
                    sheetContext,
                    label: 'Source app',
                    selected: source,
                    options: {
                      for (final entry in reviewSources.entries)
                        entry.key: entry.value,
                    },
                    onChanged: (value) => update(() => source = value),
                  ),
                  _filterSelect(
                    sheetContext,
                    label: 'Mapped account',
                    selected: account,
                    options: accountNames,
                    onChanged: (value) => update(() => account = value),
                  ),
                  Wrap(
                    spacing: FinanceSpacing.medium,
                    children: [
                      TextButton(
                        onPressed: () => update(() {
                          source = null;
                          account = null;
                        }),
                        child: const Text('Reset filters'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        child: const Text('Apply filters'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (mounted &&
          !lifecycle.isClosing &&
          applied == true &&
          (source != _source || account != _account)) {
        setState(() {
          _source = source;
          _account = account;
        });
      }
    } finally {
      _filtersOpen = false;
    }
  }

  Widget _filterSelect(
    BuildContext context, {
    required String label,
    required String? selected,
    required Map<String, String> options,
    required ValueChanged<String?> onChanged,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          isExpanded: true,
          value: selected,
          hint: Text(label),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text(label)),
            if (selected != null && !options.containsKey(selected))
              DropdownMenuItem<String?>(
                value: selected,
                child: const Text('Selection unavailable'),
              ),
            for (final entry in options.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) {
            if (value != selected) onChanged(value);
          },
        ),
      ),
    );
  }

  // ==========================================
  // BUILD
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final featureEnabled = ref.watch(reviewInboxFeatureEnabledProvider);
    final colors = FinanceDashboardColors.of(context);
    final scaffold = Scaffold(
      appBar: AppBar(
        title: const Text('Review inbox'),
        actions: [
          if (featureEnabled) ...[
            IconButton(
              tooltip: 'Review inbox settings',
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
            IconButton(
              tooltip: 'Refresh inbox',
              onPressed: _busy ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ],
      ),
      backgroundColor: colors.page,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: featureEnabled
                ? _buildEnabledBody(colors)
                : _buildDisabledBody(),
          ),
        ),
      ),
    );
    return scaffold;
  }

  /// Inert status surface shown while the feature gate is disabled (the
  /// production default). Deliberately exposes no activation path.
  Widget _buildDisabledBody() {
    return ListView(
      padding: const EdgeInsets.all(FinanceSpacing.large),
      children: [
        FinanceSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: FinanceSpacing.medium,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Durable review inbox — inactive',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const Text(
                'This feature is disabled in this build. No payment '
                'notifications are collected, stored or posted, and no '
                'ledger entries are created.',
              ),
              const Text(
                'The review-only transient pilot ("Automatic tracking") '
                'remains the available detection experience: it keeps '
                'alerts in memory for the session and never posts to '
                'Finance.',
              ),
              const Text(
                'Enabling durable review additionally requires your '
                'explicit session consent and qualified, verified '
                'notification sources. There is no activation switch in '
                'this app.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEnabledBody(FinanceDashboardColors colors) {
    final state = ref.watch(reviewInboxControllerProvider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((s) => s.accounts),
    );
    final accountNames = {
      for (final account in accounts)
        account.id: account.isArchived
            ? '${account.name} (archived)'
            : account.name,
    };
    final visible = _visible(state.entries);

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(FinanceSpacing.large),
          children: [
            const Text(
              'Detected — not verified as settled. Alerts appear here for '
              'your explicit review; nothing is ever posted automatically.',
            ),
            const SizedBox(height: FinanceSpacing.medium),
            Wrap(
              spacing: FinanceSpacing.small,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (status, label) in [
                  (null, 'All'),
                  (ReviewInboxStatus.detected, 'Detected'),
                  (ReviewInboxStatus.reviewRequired, 'Review required'),
                  (ReviewInboxStatus.recorded, 'Recorded'),
                  (ReviewInboxStatus.duplicate, 'Duplicate'),
                  (ReviewInboxStatus.ignored, 'Ignored'),
                ])
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(label),
                    selected: _status == status,
                    onSelected: (_) => setState(() => _status = status),
                  ),
                OutlinedButton.icon(
                  style: financeOutlineStyle(context),
                  onPressed: () => _openFilters(accountNames),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Filters'),
                ),
              ],
            ),
            if (_source != null || _account != null)
              Wrap(
                spacing: 6,
                children: [
                  if (_source != null)
                    InputChip(
                      label: Text(reviewSources[_source] ?? _source!),
                      deleteButtonTooltipMessage: 'Clear source filter',
                      onDeleted: () => setState(() => _source = null),
                    ),
                  if (_account != null)
                    InputChip(
                      label: Text(accountNames[_account] ?? 'Selected account'),
                      deleteButtonTooltipMessage: 'Clear account filter',
                      onDeleted: () => setState(() => _account = null),
                    ),
                ],
              ),
            const SizedBox(height: FinanceSpacing.small),
            if (state.lastIssue case final issue?)
              FinanceFeedback(message: reviewInboxIssueMessage(issue)),
            if (state.loadState == ReviewInboxLoadState.failed &&
                state.hasLoaded)
              FinanceFeedback(
                message:
                    'Could not refresh the review inbox. Showing '
                    'previously loaded alerts.',
                actionLabel: 'Retry',
                onAction: _reload,
              ),
            if (state.entries.length >= ReviewInboxController.inboxLimit)
              Text(
                'Showing the ${ReviewInboxController.inboxLimit} most '
                'recent alerts. Filters apply to this page.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (state.loadState == ReviewInboxLoadState.loading &&
                !state.hasLoaded)
              const LinearProgressIndicator(
                semanticsLabel: 'Loading review inbox',
              ),
            if (state.loadState == ReviewInboxLoadState.failed &&
                !state.hasLoaded)
              FinanceSurface(
                compact: true,
                child: FinanceFeedback(
                  message: 'Could not load the review inbox.',
                  actionLabel: 'Retry',
                  onAction: _reload,
                ),
              ),
            if (state.hasLoaded &&
                state.loadState != ReviewInboxLoadState.failed &&
                visible.isEmpty)
              FinanceSurface(
                compact: true,
                child: FinanceFeedback(
                  message: state.entries.isEmpty
                      ? 'No alerts yet. Detected payment alerts will '
                            'appear here for your explicit review.'
                      : 'No alerts match the current filters.',
                  actionLabel: state.entries.isEmpty ? null : 'Clear filters',
                  onAction: state.entries.isEmpty
                      ? null
                      : () => setState(() {
                          _status = null;
                          _source = null;
                          _account = null;
                        }),
                ),
              ),
            for (final (index, entry) in visible.indexed) ...[
              if (index == 0 ||
                  !DateUtils.isSameDay(
                    visible[index - 1].time.toLocal(),
                    entry.time.toLocal(),
                  ))
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 0, 4),
                  child: Semantics(
                    header: true,
                    child: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatShortDate(entry.time.toLocal()),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _ReviewEntryCard(
                  key: ValueKey(entry.id),
                  entry: entry,
                  accountName: entry.accountId == null
                      ? null
                      : accountNames[entry.accountId] ?? 'Account unavailable',
                  busy: _busy,
                  onRecord: () => _record(entry),
                  onIgnore: () => _runAction(
                    (controller) => controller.ignore(entry.id),
                    'Alert ignored.',
                  ),
                  onReturnToReview: () => _runAction(
                    (controller) => controller.returnToReview(entry.id),
                    'Alert returned to review.',
                  ),
                  onReReview: () => _confirmReReview(entry),
                  onDuplicates: () => _showDuplicates(entry),
                  onMapAccount: () => _mapAccount(entry),
                ),
              ),
            ],
          ],
        ),
        if (state.activeEntryId != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Material(
                child: Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Updating review inbox – showing previous results',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ==========================================
// ENTRY CARD
// ==========================================

class _ReviewEntryCard extends StatelessWidget {
  const _ReviewEntryCard({
    super.key,
    required this.entry,
    required this.accountName,
    required this.busy,
    required this.onRecord,
    required this.onIgnore,
    required this.onReturnToReview,
    required this.onReReview,
    required this.onDuplicates,
    required this.onMapAccount,
  });

  final ReviewInboxEntry entry;
  final String? accountName;
  final bool busy;
  final VoidCallback onRecord;
  final VoidCallback onIgnore;
  final VoidCallback onReturnToReview;
  final VoidCallback onReReview;
  final VoidCallback onDuplicates;
  final VoidCallback onMapAccount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actionClass = reviewActionClassOf(entry.action);
    final localizations = MaterialLocalizations.of(context);
    final time = entry.time.toLocal();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final recordable =
        entry.status == ReviewInboxStatus.detected ||
        entry.status == ReviewInboxStatus.reviewRequired ||
        entry.status == ReviewInboxStatus.duplicate;

    final title = Text(
      actionClass?.label ?? unknownReviewActionLabel,
      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    );
    final amount = Text(
      actionClass == null
          ? MoneyUtils.formatPaise(entry.amountPaise)
          : actionClass.signedAmount(entry.amountPaise, MoneyUtils.formatPaise),
      style: theme.textTheme.titleSmall?.copyWith(
        color: financeToneColor(
          context,
          actionClass?.tone ?? FinanceTone.neutral,
        ),
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return FinanceSurface(
      compact: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: FinanceSpacing.small,
            children: [
              FinanceIcon(
                actionClass?.icon ?? Icons.receipt_long_outlined,
                tone: actionClass?.tone ?? FinanceTone.neutral,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final horizontal =
                            constraints.maxWidth >= 250 &&
                            MediaQuery.textScalerOf(context).scale(16) <= 20;
                        return horizontal
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: FinanceSpacing.small,
                                children: [
                                  Expanded(child: title),
                                  Flexible(child: amount),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 2,
                                children: [title, amount],
                              );
                      },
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
                      Text(accountName!, style: secondary),
                    if (entry.party != null)
                      Text(entry.party!, style: secondary),
                    if (entry.reference != null)
                      Text('Reference ${entry.reference}', style: secondary),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _StatusChip(status: entry.status),
              if (entry.status != ReviewInboxStatus.recorded)
                Text('Detected — not verified as settled', style: secondary),
              if (entry.matchedId != null)
                Text(
                  'Explicitly linked as a duplicate of another alert',
                  style: secondary,
                ),
              if (entry.status == ReviewInboxStatus.recorded &&
                  entry.linkState == ReviewLinkState.trashed)
                Text(
                  'Linked entry is in the trash',
                  style: secondary?.copyWith(
                    color: theme.colorScheme.tertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (entry.status == ReviewInboxStatus.recorded &&
                  entry.linkState == ReviewLinkState.edited)
                Text(
                  'Linked entry changed after recording',
                  style: secondary?.copyWith(
                    color: theme.colorScheme.tertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: FinanceSpacing.small,
            children: [
              if (recordable) ...[
                FilledButton.tonal(
                  onPressed: busy ? null : onRecord,
                  child: const Text('Review & record'),
                ),
                TextButton(
                  onPressed: busy ? null : onIgnore,
                  child: const Text('Ignore'),
                ),
                if (entry.reference != null)
                  TextButton(
                    onPressed: busy ? null : onDuplicates,
                    child: const Text('Possible duplicates'),
                  ),
                if (entry.suffix != null)
                  TextButton(
                    onPressed: busy ? null : onMapAccount,
                    child: const Text('Map account'),
                  ),
              ] else if (entry.status == ReviewInboxStatus.ignored)
                TextButton(
                  onPressed: busy ? null : onReturnToReview,
                  child: const Text('Return to review'),
                )
              else if (entry.status == ReviewInboxStatus.recorded)
                TextButton(
                  onPressed: busy ? null : onReReview,
                  child: const Text('Re-review'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final ReviewInboxStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (status) {
      ReviewInboxStatus.detected => (
        'Detected',
        theme.colorScheme.onSurfaceVariant,
      ),
      ReviewInboxStatus.reviewRequired => (
        'Review required',
        theme.colorScheme.tertiary,
      ),
      ReviewInboxStatus.duplicate => (
        'Possible duplicate',
        theme.colorScheme.tertiary,
      ),
      ReviewInboxStatus.ignored => (
        'Ignored',
        theme.colorScheme.onSurfaceVariant,
      ),
      ReviewInboxStatus.recorded => (
        'Recorded',
        financeToneColor(context, FinanceTone.income),
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FinanceSpacing.small),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

// ==========================================
// DUPLICATE CANDIDATES SHEET (SECTION 7)
// ==========================================

class _DuplicateCandidatesSheet extends ConsumerStatefulWidget {
  const _DuplicateCandidatesSheet({
    required this.entry,
    required this.candidates,
  });

  final ReviewInboxEntry entry;
  final List<ReviewInboxEntry> candidates;

  @override
  ConsumerState<_DuplicateCandidatesSheet> createState() =>
      _DuplicateCandidatesSheetState();
}

class _DuplicateCandidatesSheetState
    extends ConsumerState<_DuplicateCandidatesSheet> {
  // `late`: State field initializers run before the element assigns the
  // widget (framework.dart createState happens in the StatefulElement
  // constructor), so `widget` is only safe from build onward.
  late final List<ReviewInboxEntry> _candidates = widget.candidates;
  bool _linking = false;

  Future<void> _link(ReviewInboxEntry candidate) async {
    if (_linking) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ResponsiveAlertDialog(
        title: const Text('Link these alerts?'),
        content: Text(
          'This marks the alert as a duplicate of the selected one. '
          'Nothing is merged, deleted or recorded — candidates stay '
          'independently reviewable until you act on each of them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Mark as duplicate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || lifecycle.isClosing) return;
    if (!ref.read(reviewInboxControllerProvider).consentGranted) {
      AppToast.error(
        context,
        'Grant durable review consent in Review inbox settings before '
        'linking duplicates.',
      );
      return;
    }
    setState(() => _linking = true);
    try {
      await ref
          .read(reviewInboxControllerProvider.notifier)
          .linkMatched(widget.entry.id, candidate.id);
      if (!mounted || lifecycle.isClosing) return;
      AppToast.success(context, 'Alerts linked as duplicates.');
      Navigator.of(context).pop();
    } on ReviewInboxError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _linking = false);
      AppToast.error(context, reviewInboxIssueMessage(error.issue));
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _linking = false);
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _linking = false);
      AppToast.error(context, 'Could not link the alerts. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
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
            Text('Possible duplicates', style: theme.textTheme.titleLarge),
            const Text(
              'These alerts share the reference of this alert. Candidates '
              'are never merged automatically — only your explicit action '
              'links them, and linking never records or deletes anything.',
            ),
            if (_candidates.isEmpty)
              const Text('No alerts share this reference.'),
            for (final candidate in _candidates)
              FinanceSurface(
                compact: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: FinanceSpacing.small,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            '${reviewActionClassOf(candidate.action)?.label ?? unknownReviewActionLabel} · '
                            '${MoneyUtils.formatPaise(candidate.amountPaise)}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${reviewSources[candidate.source] ?? candidate.source} · '
                            '${localizations.formatShortDate(candidate.time.toLocal())}',
                            style: secondary,
                          ),
                          Text(switch (candidate.status) {
                            ReviewInboxStatus.detected => 'Detected',
                            ReviewInboxStatus.reviewRequired =>
                              'Review required',
                            ReviewInboxStatus.duplicate => 'Possible duplicate',
                            ReviewInboxStatus.ignored => 'Ignored',
                            ReviewInboxStatus.recorded => 'Recorded',
                          }, style: secondary),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: _linking ? null : () => _link(candidate),
                      child: const Text('Mark as duplicate'),
                    ),
                  ],
                ),
              ),
            if (_linking)
              const LinearProgressIndicator(
                semanticsLabel: 'Linking duplicate alerts',
              ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// MAP ACCOUNT DIALOG
// ==========================================

class _MapAccountDialog extends StatefulWidget {
  const _MapAccountDialog({
    required this.title,
    required this.description,
    required this.accounts,
    required this.initial,
  });

  final String title;
  final String description;
  final List<FinanceAccount> accounts;
  final String initial;

  @override
  State<_MapAccountDialog> createState() => _MapAccountDialogState();
}

class _MapAccountDialogState extends State<_MapAccountDialog> {
  late String? _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    return ResponsiveAlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: FinanceSpacing.medium,
        children: [
          Text(widget.description),
          DropdownButtonFormField<String>(
            key: ValueKey(_selected),
            initialValue: _selected,
            isExpanded: true,
            decoration: financeFieldDecoration(
              context,
              'Account',
              Icons.account_balance_wallet_outlined,
            ),
            items: [
              for (final account in widget.accounts)
                DropdownMenuItem(
                  value: account.id,
                  child: Text(account.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _selected = id),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _selected == null
              ? null
              : () => Navigator.of(context).pop(_selected),
          child: const Text('Save mapping'),
        ),
      ],
    );
  }
}

// ==========================================
// SETTINGS / CONSENT / PRIVACY SHEET (SECTION 11)
// ==========================================

class _ReviewSettingsSheet extends ConsumerStatefulWidget {
  const _ReviewSettingsSheet();

  @override
  ConsumerState<_ReviewSettingsSheet> createState() =>
      _ReviewSettingsSheetState();
}

class _ReviewSettingsSheetState extends ConsumerState<_ReviewSettingsSheet> {
  /// Null while the first read is in flight; a failure keeps the list
  /// empty with a retry, never a fake "no mappings".
  List<ReviewAccountMapping>? _mappings;
  String? _mappingsError;

  ReviewInboxControllerState get _state =>
      ref.read(reviewInboxControllerProvider);

  bool get _purging => _state.activeEntryId == 'purge';

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadMappings);
  }

  Future<void> _loadMappings() async {
    setState(() => _mappingsError = null);
    try {
      final mappings = await ref
          .read(reviewInboxControllerProvider.notifier)
          .accountMappings();
      if (!mounted) return;
      setState(() => _mappings = mappings);
    } catch (_) {
      if (!mounted) return;
      setState(() => _mappingsError = 'Could not load account mappings.');
    }
  }

  Future<void> _setConsent(bool granted) async {
    try {
      ref.read(reviewInboxControllerProvider.notifier).setConsent(granted);
    } on StateError {
      // Session ended; the published state already reflects the gates.
    }
  }

  Future<void> _runRetention() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || _purging || _state.isRetentionRunning) return;
    try {
      final outcome = await ref
          .read(reviewInboxControllerProvider.notifier)
          .runRetention(force: true);
      if (!mounted || lifecycle.isClosing) return;
      if (outcome.failed) {
        AppToast.error(
          context,
          'The cleanup could not finish. Your ledger is unchanged.',
        );
      } else if (outcome.skipped) {
        AppToast.info(context, 'Cleanup already ran today.');
      } else {
        AppToast.success(
          context,
          'Cleanup finished. Your ledger is unchanged.',
        );
      }
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, 'The cleanup could not finish. Try again.');
    }
  }

  Future<void> _purge({required bool removeDedupGuards}) async {
    if (_purging || _state.isRetentionRunning) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ResponsiveAlertDialog(
        title: Text(
          removeDedupGuards
              ? 'Delete all review privacy data?'
              : 'Purge review history?',
        ),
        content: Text(
          removeDedupGuards
              ? 'This removes inbox rows, account mappings AND the '
                    'duplicate-protection tombstones. Your Finance ledger '
                    'is NOT touched — recorded entries stay in your '
                    'history. Warning: without tombstones, a manually '
                    're-posted alert could be admitted and recorded '
                    'again. Android does not re-deliver old '
                    'notifications, so the risk is bounded but real. '
                    'Continue only for a complete privacy reset.'
              : 'Recorded alerts are first replaced by '
                    'duplicate-protection tombstones, then inbox rows and '
                    'account mappings are deleted. Your Finance ledger is '
                    'NOT touched. Tombstones keep re-recording protection '
                    'for 120 days.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              removeDedupGuards ? 'Delete everything' : 'Purge review history',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || lifecycle.isClosing) return;
    try {
      await ref
          .read(reviewInboxControllerProvider.notifier)
          .purgeReviewHistory(removeDedupGuards: removeDedupGuards);
      if (!mounted || lifecycle.isClosing) return;
      AppToast.success(
        context,
        removeDedupGuards
            ? 'All review privacy data deleted. Your ledger is unchanged.'
            : 'Review history purged. Duplicate protection remains for '
                  '120 days.',
      );
      await _loadMappings();
    } on ReviewInboxError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, reviewInboxIssueMessage(error.issue));
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'The purge could not finish. Your ledger is unchanged.',
      );
    }
  }

  Future<void> _removeMapping(ReviewAccountMapping mapping) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || _state.activeEntryId != null) return;
    final sourceLabel = reviewSources[mapping.source] ?? mapping.source;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ResponsiveAlertDialog(
        title: const Text('Remove this mapping?'),
        content: Text(
          'Future alerts from $sourceLabel ending ${mapping.suffix} will '
          'be unmapped and land in review. Existing alerts and your '
          'Finance ledger are untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove mapping'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || lifecycle.isClosing) return;
    if (!ref.read(reviewInboxControllerProvider).consentGranted) {
      AppToast.error(
        context,
        'Grant durable review consent in Review inbox settings before '
        'removing mappings.',
      );
      return;
    }
    try {
      await ref
          .read(reviewInboxControllerProvider.notifier)
          .removeMapping(source: mapping.source, suffix: mapping.suffix);
      if (!mounted || lifecycle.isClosing) return;
      AppToast.success(context, 'Mapping removed.');
      await _loadMappings();
    } on ReviewInboxError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, reviewInboxIssueMessage(error.issue));
    } on StateError {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(
        context,
        'Another review inbox action is in progress. Try again.',
      );
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      AppToast.error(context, 'The mapping could not be removed. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(reviewInboxControllerProvider);
    final featureEnabled = ref.watch(reviewInboxFeatureEnabledProvider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((s) => s.accounts),
    );
    String accountName(String id) {
      for (final account in accounts) {
        if (account.id == id) {
          return account.isArchived
              ? '${account.name} (archived)'
              : account.name;
        }
      }
      return 'Account unavailable';
    }

    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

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
            Text('Review inbox settings', style: theme.textTheme.titleLarge),

            // ---- Feature status (section 16 item 5: no activation path) ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text('Feature status', style: titleStyle),
                  Text(
                    featureEnabled
                        ? 'Enabled for this session. Alerts can be '
                              'admitted and recorded, but every recording '
                              'still requires your explicit confirmation.'
                        : 'Disabled. No notifications are collected, '
                              'stored or posted.',
                    style: secondary,
                  ),
                ],
              ),
            ),

            // ---- Explicit consent (session memory only) ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text('Consent', style: titleStyle),
                  // The consent tile sits inside FinanceSurface's decorated
                  // box; a transparent Material keeps its ink splashes and
                  // background painting visible (framework debug contract).
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Durable review consent'),
                      subtitle: Text(
                        'Kept in memory for this session only — never '
                        'persisted. Revoking stops new admissions, mappings '
                        'and recordings immediately; already-recorded ledger '
                        'entries are untouched.',
                        style: secondary,
                      ),
                      value: state.consentGranted,
                      onChanged: featureEnabled ? _setConsent : null,
                    ),
                  ),
                ],
              ),
            ),

            // ---- Notification access status (admission-only semantics) ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text('Notification access', style: titleStyle),
                  Text(
                    state.notificationAccessGranted
                        ? 'Granted (as reported by the native status '
                              'check). Admission requires it; revocation '
                              'fails admission closed.'
                        : 'Not granted. No qualified source is active in '
                              'this build, so admission stays fail-closed. '
                              'Already-admitted alerts remain manageable.',
                    style: secondary,
                  ),
                ],
              ),
            ),

            // ---- Account mappings ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: FinanceSpacing.small,
                children: [
                  Text('Account mappings', style: titleStyle),
                  Text(
                    'Future ordinary alerts from a source and masked '
                    'suffix pair are detected with the mapped account. '
                    'Removing a mapping only affects future admissions; '
                    'existing alerts are untouched.',
                    style: secondary,
                  ),
                  if (_mappings == null && _mappingsError == null)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading account mappings',
                    ),
                  if (_mappingsError case final error?)
                    FinanceFeedback(
                      message: error,
                      actionLabel: 'Retry',
                      onAction: _loadMappings,
                    ),
                  if (_mappings case final mappings? when mappings.isEmpty)
                    const Text('No account mappings yet.'),
                  if (_mappings case final mappings?)
                    for (final mapping in mappings)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: FinanceSpacing.small,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  reviewSources[mapping.source] ??
                                      mapping.source,
                                  style: titleStyle,
                                ),
                                Text(
                                  'Ending ${mapping.suffix} → '
                                  '${accountName(mapping.accountId)}',
                                  style: secondary,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove mapping',
                            onPressed: state.activeEntryId != null || _purging
                                ? null
                                : () => _removeMapping(mapping),
                            icon: const Icon(Icons.delete_outline, size: 19),
                          ),
                        ],
                      ),
                ],
              ),
            ),

            // ---- Retention and bounded cleanup ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: FinanceSpacing.small,
                children: [
                  Text('Retention and cleanup', style: titleStyle),
                  Text(
                    'Unresolved alerts expire after 30 days, recorded '
                    'evidence after 90 days, and duplicate-protection '
                    'tombstones after 120 days. Bounded cleanup runs at '
                    'startup and at most once a day. Cleanup never '
                    'touches your Finance ledger.',
                    style: secondary,
                  ),
                  if (state.lastRetention case final retention?)
                    Text(
                      retention.failed
                          ? 'The last cleanup could not finish. You can '
                                'run it again.'
                          : 'Last cleanup: ${retention.recordedExpired} '
                                'recorded, ${retention.unresolvedExpired} '
                                'unresolved and '
                                '${retention.tombstonesExpired} tombstone '
                                'rows expired.',
                      style: retention.failed
                          ? secondary?.copyWith(
                              color: theme.colorScheme.error,
                              fontWeight: FontWeight.w600,
                            )
                          : secondary,
                    ),
                  if (state.isRetentionRunning)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Running review inbox cleanup',
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      style: financeOutlineStyle(context),
                      onPressed:
                          state.isRetentionRunning ||
                              _purging ||
                              state.activeEntryId != null
                          ? null
                          : _runRetention,
                      icon: const Icon(Icons.cleaning_services_outlined),
                      label: const Text('Run cleanup now'),
                    ),
                  ),
                ],
              ),
            ),

            // ---- Destructive privacy actions (both ledger-safe) ----
            FinanceSurface(
              compact: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: FinanceSpacing.small,
                children: [
                  Text('Privacy and history deletion', style: titleStyle),
                  Text(
                    'Neither variant touches your Finance ledger — '
                    'recorded entries stay in your history.',
                    style: secondary,
                  ),
                  if (_purging)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Purging review data',
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      style: financeOutlineStyle(context),
                      onPressed:
                          _purging ||
                              state.isRetentionRunning ||
                              state.activeEntryId != null
                          ? null
                          : () => _purge(removeDedupGuards: false),
                      icon: const Icon(Icons.history_toggle_off),
                      label: const Text('Purge review history'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      onPressed:
                          _purging ||
                              state.isRetentionRunning ||
                              state.activeEntryId != null
                          ? null
                          : () => _purge(removeDedupGuards: true),
                      icon: const Icon(Icons.delete_forever_outlined),
                      label: const Text('Delete all review privacy data'),
                    ),
                  ),
                ],
              ),
            ),

            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
