import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'review_pilot_screen.dart';
import 'review_inbox_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_account_validation_error.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_ledger_revision_provider.dart';
import '../providers/finance_transaction_figures_provider.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../widgets/finance_account_archive_dialog.dart';
import '../widgets/finance_account_card.dart';
import '../widgets/finance_dashboard_colors.dart';
import '../widgets/finance_opening_balance_summary.dart';
import '../widgets/finance_ui.dart';
import 'finance_transactions_screen.dart';
import 'finance_transaction_form_screen.dart';
import 'finance_transfer_form_screen.dart';
import 'add_finance_account_screen.dart';
import 'edit_finance_account_screen.dart';
import 'finance_categories_screen.dart';
import 'finance_cash_screen.dart';
import 'finance_budgets_screen.dart';
import 'finance_reports_screen.dart';
import 'finance_analytics_screen.dart';
import 'finance_savings_goals_screen.dart';

enum _FinanceTool {
  budgets,
  reports,
  analytics,
  savingsGoals,
  cash,
  tracking,
  reviewInbox,
}

class FinanceAccountsScreen extends ConsumerStatefulWidget {
  const FinanceAccountsScreen({super.key});

  @override
  ConsumerState<FinanceAccountsScreen> createState() =>
      _FinanceAccountsScreenState();
}

class _FinanceAccountsScreenState extends ConsumerState<FinanceAccountsScreen> {
  bool _showArchived = false;
  bool _openingForm = false;
  bool _openingCategories = false;
  bool _openingTool = false;
  bool _openingTransactions = false;
  bool _changingArchiveStatus = false;
  String? _accountActionError;
  bool _dismissedRefreshFailure = false;
  final _carouselIds = <bool, String>{};
  FinanceAccountLayout _layout = FinanceAccountLayout.list;

  Future<void> _openTransactions({String? accountId}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingTransactions || lifecycle.isClosing) return;
    setState(() => _openingTransactions = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => FinanceTransactionsScreen(accountId: accountId),
        ),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingTransactions = false);
      }
    }
  }

  Future<void> _openCategories() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingCategories || lifecycle.isClosing) return;
    setState(() => _openingCategories = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const FinanceCategoriesScreen()),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingCategories = false);
      }
    }
  }

  Future<void> _openFinanceTool(_FinanceTool tool) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingTool || lifecycle.isClosing) return;
    setState(() => _openingTool = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => switch (tool) {
            _FinanceTool.tracking => const ReviewPilotScreen(),
            _FinanceTool.reviewInbox => const ReviewInboxScreen(),
            _FinanceTool.cash => const FinanceCashScreen(),
            _FinanceTool.budgets => const FinanceBudgetsScreen(),
            _FinanceTool.reports => const FinanceReportsScreen(),
            _FinanceTool.analytics => const FinanceAnalyticsScreen(),
            _FinanceTool.savingsGoals => const FinanceSavingsGoalsScreen(),
          },
        ),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingTool = false);
      }
    }
  }

  Future<void> _openEntry(FinanceTransactionType type) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingTransactions || lifecycle.isClosing) return;
    setState(() => _openingTransactions = true);
    try {
      final saved = await Navigator.of(context).push<FinanceTransaction>(
        MaterialPageRoute(
          builder: (_) => type == FinanceTransactionType.transfer
              ? const FinanceTransferFormScreen()
              : FinanceTransactionFormScreen(initialType: type),
        ),
      );
      if (!mounted || lifecycle.isClosing || saved == null) return;
      ref.read(financeLedgerRevisionProvider.notifier).recordChange(saved.type);
      ref.invalidate(financeTransactionHistoryProvider);
      if (!saved.isTransfer) ref.invalidate(financeTransactionSummaryProvider);
      for (final id in {saved.accountId, ?saved.destinationAccountId}) {
        ref.invalidate(financeCurrentBalanceProvider(id));
      }
      AppToast.success(
        context,
        saved.isTransfer ? 'Transfer saved.' : 'Transaction saved.',
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingTransactions = false);
      }
    }
  }

  Future<void> _openAccountForm({String? accountId}) async {
    if (!mounted) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingForm ||
        _changingArchiveStatus ||
        lifecycle.isClosing ||
        _isBusy(ref.read(financeAccountNotifierProvider))) {
      return;
    }

    setState(() {
      _openingForm = true;
      _accountActionError = null;
    });
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => accountId == null
              ? const AddFinanceAccountScreen()
              : EditFinanceAccountScreen(accountId: accountId),
        ),
      );
      if (!mounted || lifecycle.isClosing || saved != true) return;
      if (accountId == null) setState(() => _showArchived = false);
      if (accountId != null) {
        ref.invalidate(financeCurrentBalanceProvider(accountId));
      }
      AppToast.success(
        context,
        accountId == null ? 'Account added.' : 'Account updated.',
      );
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _openingForm = false);
    }
  }

  Future<void> _onAccountAction(
    FinanceAccount account,
    FinanceAccountAction action,
  ) => switch (action) {
    FinanceAccountAction.edit => _openAccountForm(accountId: account.id),
    FinanceAccountAction.archive => _changeArchiveStatus(
      account,
      archive: true,
    ),
    FinanceAccountAction.restore => _changeArchiveStatus(
      account,
      archive: false,
    ),
  };

  Future<void> _changeArchiveStatus(
    FinanceAccount account, {
    required bool archive,
  }) async {
    if (!mounted) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing ||
        _changingArchiveStatus ||
        _openingForm ||
        _isBusy(ref.read(financeAccountNotifierProvider))) {
      return;
    }

    setState(() => _changingArchiveStatus = true);
    try {
      final confirmed = await showFinanceAccountArchiveDialog(
        context,
        account: account,
        archive: archive,
      );
      if (!mounted || lifecycle.isClosing || confirmed != true) return;

      final state = ref.read(financeAccountNotifierProvider);
      if (_isBusy(state)) {
        _reportAccountActionError(
          'An account operation is in progress. Try again when it finishes.',
        );
        return;
      }
      final snapshotStillCurrent = state.accounts.any(
        (current) =>
            current.id == account.id &&
            current.updatedAt == account.updatedAt &&
            current.isArchived == account.isArchived,
      );
      if (!snapshotStillCurrent) {
        _reportAccountActionError(
          'This account changed while the confirmation was open. Review the latest account and try again.',
        );
        return;
      }

      setState(() => _accountActionError = null);
      final notifier = ref.read(financeAccountNotifierProvider.notifier);
      if (archive) {
        await notifier.archiveAccount(account.id);
      } else {
        await notifier.restoreAccount(account.id);
      }
      if (!mounted || lifecycle.isClosing) return;
      AppToast.success(
        context,
        archive ? 'Account archived.' : 'Account restored.',
      );
    } catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      _reportAccountActionError(
        error == FinanceAccountValidationError.duplicateNameAndType
            ? 'An active account already has this name and type. Rename or archive that account, then try restoring again.'
            : archive
            ? 'Unable to archive the account. Refresh accounts or try again.'
            : 'Unable to restore the account. Refresh accounts or try again.',
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _changingArchiveStatus = false);
      }
    }
  }

  void _reportAccountActionError(String message) {
    setState(() => _accountActionError = message);
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    final state = ref.read(financeAccountNotifierProvider);
    if (_isBusy(state) || _changingArchiveStatus) return;
    setState(() {
      _accountActionError = null;
      _dismissedRefreshFailure = false;
    });
    await ref.read(financeAccountNotifierProvider.notifier).refresh();
    if (mounted &&
        !lifecycle.isClosing &&
        ref.read(financeAccountNotifierProvider).loadFailure ==
            FinanceAccountLoadFailure.none) {
      ref.invalidate(financeCurrentBalanceProvider);
    }
  }

  bool _isBusy(FinanceAccountState state) =>
      state.isInitialLoading || state.isRefreshing || state.isMutating;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeAccountNotifierProvider);
    ref.listen(financeAccountNotifierProvider, (before, after) {
      if (after.loadFailure != FinanceAccountLoadFailure.refresh) {
        _dismissedRefreshFailure = false;
      }
    });
    final active = state.activeAccounts;
    final archived = state.archivedAccounts;
    final accounts = _showArchived ? archived : active;
    final initialFailure =
        state.loadFailure == FinanceAccountLoadFailure.initialLoad;
    final refreshFailure =
        state.loadFailure == FinanceAccountLoadFailure.refresh;
    final canRefresh = !_isBusy(state);
    final actionsEnabled =
        canRefresh && !_openingForm && !_changingArchiveStatus;
    final showEmpty =
        accounts.isEmpty &&
        (state.accounts.isNotEmpty || (canRefresh && !refreshFailure));
    final colors = FinanceDashboardColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Record the implicit first choice too, before a refresh can reorder rows.
    if (state.hasLoadedAccounts &&
        accounts.isNotEmpty &&
        !accounts.any((a) => a.id == _carouselIds[_showArchived])) {
      _carouselIds[_showArchived] = accounts.first.id;
    }
    final showRefreshError = refreshFailure && !_dismissedRefreshFailure;
    final progress = state.isMutating && !_openingForm
        ? 'Saving account changes…'
        : state.isRefreshing && !state.hasLoadedAccounts
        ? 'Refreshing accounts…'
        : null;

    return Scaffold(
      backgroundColor: colors.page,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: LayoutBuilder(
              builder: (context, bounds) => Column(
                children: [
                  Expanded(
                    child: RefreshIndicator.noSpinner(
                      onRefresh: _refresh,
                      notificationPredicate: (notification) =>
                          canRefresh &&
                          defaultScrollNotificationPredicate(notification),
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                            sliver: SliverToBoxAdapter(
                              child: _buildHeader(
                                colors,
                                canRefresh:
                                    canRefresh && !_changingArchiveStatus,
                                isRefreshing:
                                    state.isRefreshing &&
                                    state.hasLoadedAccounts,
                              ),
                            ),
                          ),
                          if (state.hasLoadedAccounts)
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              sliver: SliverToBoxAdapter(
                                child: FinanceOpeningBalanceSummary(
                                  activeAccounts: active,
                                  archivedCount: archived.length,
                                ),
                              ),
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            sliver: SliverList.list(
                              children: [
                                if (state.isInitialLoading)
                                  Center(
                                    child: CircularProgressIndicator(
                                      color: colors.accent,
                                      semanticsLabel: 'Loading accounts',
                                    ),
                                  )
                                else if (initialFailure)
                                  _AccountNotice(
                                    message: 'Unable to load accounts.',
                                    isError: true,
                                    onRetry: canRefresh ? _refresh : null,
                                  )
                                else ...[
                                  _buildAccountControls(
                                    colors,
                                    active.length,
                                    archived.length,
                                  ),
                                  if (showEmpty) ...[
                                    const SizedBox(height: 10),
                                    _AccountNotice(
                                      message: _showArchived
                                          ? 'No archived accounts'
                                          : 'No active accounts',
                                      icon: _showArchived
                                          ? Icons.inventory_2_outlined
                                          : Icons
                                                .account_balance_wallet_outlined,
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ),
                          if (accounts.isNotEmpty && !initialFailure)
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              sliver: TweenAnimationBuilder<double>(
                                key: ValueKey(_layout),
                                tween: Tween(
                                  begin: reduceMotion ? 1 : 0.8,
                                  end: 1,
                                ),
                                duration: reduceMotion
                                    ? Duration.zero
                                    : const Duration(milliseconds: 150),
                                builder: (_, opacity, child) => SliverOpacity(
                                  opacity: opacity,
                                  sliver: child,
                                ),
                                child: _AccountCollection(
                                  selectedId: _carouselIds[_showArchived],
                                  onSelected: (id) => setState(
                                    () => _carouselIds[_showArchived] = id,
                                  ),
                                  accounts: accounts,
                                  layout: _layout,
                                  onAction: _onAccountAction,
                                  onHistory: (account) =>
                                      _openTransactions(accountId: account.id),
                                  actionsEnabled: actionsEnabled,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!initialFailure &&
                      (progress != null ||
                          showRefreshError ||
                          _accountActionError != null))
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: bounds.maxHeight * .36,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              primary: false,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (progress != null) ...[
                                    LinearProgressIndicator(
                                      color: colors.accent,
                                    ),
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        progress,
                                        style: TextStyle(color: colors.detail),
                                      ),
                                    ),
                                  ],
                                  if (showRefreshError)
                                    _AccountNotice(
                                      message: 'Unable to refresh accounts.',
                                      isError: true,
                                      onRetry: canRefresh ? _refresh : null,
                                    ),
                                  if (_accountActionError case final message?)
                                    _AccountNotice(
                                      message: message,
                                      isError: true,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (showRefreshError || _accountActionError != null)
                            IconButton(
                              tooltip: 'Dismiss account notice',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() {
                                _dismissedRefreshFailure = refreshFailure;
                                _accountActionError = null;
                              }),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    FinanceDashboardColors colors, {
    required bool canRefresh,
    required bool isRefreshing,
  }) {
    final typography = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Finance',
            style: typography.headlineMedium?.copyWith(
              color: colors.text,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 4,
      children: [
        PopupMenuButton<_FinanceTool>(
          tooltip: 'Finance tools',
          enabled: !_openingTool,
          onSelected: _openFinanceTool,
          itemBuilder: (_) => [
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              const PopupMenuItem(
                value: _FinanceTool.tracking,
                child: Text('Automatic tracking'),
              ),
            const PopupMenuItem(
              value: _FinanceTool.reviewInbox,
              child: Text('Review inbox'),
            ),
            const PopupMenuItem(
              value: _FinanceTool.budgets,
              child: Text('Budgets'),
            ),
            const PopupMenuItem(
              value: _FinanceTool.reports,
              child: Text('Reports'),
            ),
            const PopupMenuItem(
              value: _FinanceTool.analytics,
              child: Text('Analytics'),
            ),
            const PopupMenuItem(
              value: _FinanceTool.savingsGoals,
              child: Text('Savings goals'),
            ),
            const PopupMenuItem(
              value: _FinanceTool.cash,
              child: Text('Cash tracker'),
            ),
          ],
        ),
        IconButton.filled(
          tooltip: 'Categories',
          onPressed: _openingCategories ? null : _openCategories,
          style: IconButton.styleFrom(
            shape: shape,
            backgroundColor: colors.surface,
            foregroundColor: colors.text,
          ),
          icon: const Icon(Icons.category_outlined),
        ),
        Tooltip(
          message: 'Refresh accounts',
          excludeFromSemantics: true,
          child: IconButton.filled(
            onPressed: canRefresh ? _refresh : null,
            style: IconButton.styleFrom(
              shape: shape,
              backgroundColor: colors.surface,
              foregroundColor: colors.text,
            ),
            icon: isRefreshing
                ? Semantics(
                    liveRegion: true,
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.detail,
                        semanticsLabel: 'Refreshing accounts…',
                      ),
                    ),
                  )
                : const Icon(
                    Icons.refresh_rounded,
                    semanticLabel: 'Refresh accounts',
                  ),
          ),
        ),
        Tooltip(
          message: 'Add Account',
          excludeFromSemantics: true,
          child: IconButton.filled(
            onPressed: canRefresh && !_openingForm ? _openAccountForm : null,
            style: IconButton.styleFrom(
              shape: shape,
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
            ),
            icon: const Icon(Icons.add_rounded, semanticLabel: 'Add Account'),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [heading, actions],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (type, label, icon) in [
              (FinanceTransactionType.income, 'Income', Icons.south_west),
              (FinanceTransactionType.expense, 'Expense', Icons.north_east),
              (FinanceTransactionType.transfer, 'Transfer', Icons.swap_horiz),
            ])
              FinanceQuickAction(
                onPressed: _openingTransactions ? null : () => _openEntry(type),
                icon: icon,
                label: label,
                tone: switch (type) {
                  FinanceTransactionType.income => FinanceTone.income,
                  FinanceTransactionType.expense => FinanceTone.expense,
                  _ => FinanceTone.neutral,
                },
              ),
            Tooltip(
              message: 'Transactions',
              child: FinanceQuickAction(
                onPressed: _openingTransactions ? null : _openTransactions,
                icon: Icons.receipt_long_outlined,
                label: 'History',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAccountControls(
    FinanceDashboardColors colors,
    int active,
    int archived,
  ) {
    final typography = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'My accounts',
                  style: typography.titleMedium?.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _ControlTrack(
              children: [
                _DashboardChoice(
                  label: 'List view',
                  icon: Icons.view_agenda_outlined,
                  selected: _layout == FinanceAccountLayout.list,
                  onTap: () =>
                      setState(() => _layout = FinanceAccountLayout.list),
                ),
                _DashboardChoice(
                  label: 'Carousel view',
                  icon: Icons.view_carousel_outlined,
                  selected: _layout == FinanceAccountLayout.carousel,
                  onTap: () =>
                      setState(() => _layout = FinanceAccountLayout.carousel),
                ),
                _DashboardChoice(
                  label: 'Grid view',
                  icon: Icons.grid_view_rounded,
                  selected: _layout == FinanceAccountLayout.grid,
                  onTap: () =>
                      setState(() => _layout = FinanceAccountLayout.grid),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ControlTrack(
          children: [
            Expanded(
              child: _DashboardChoice(
                label: 'Active ($active)',
                selected: !_showArchived,
                onTap: () => setState(() => _showArchived = false),
              ),
            ),
            Expanded(
              child: _DashboardChoice(
                label: 'Archived ($archived)',
                selected: _showArchived,
                onTap: () => setState(() => _showArchived = true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ControlTrack extends StatelessWidget {
  const _ControlTrack({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: FinanceDashboardColors.of(context).surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _DashboardChoice extends StatelessWidget {
  const _DashboardChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    final ink = selected ? colors.text : colors.detail;
    final radius = BorderRadius.circular(11);
    final symbol = icon;
    final content = Semantics(
      label: label,
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          borderRadius: radius,
          color: selected ? colors.selected : Colors.transparent,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              // Avoid expanding the icon-only group to the full screen width.
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: symbol == null
                      ? Text(
                          label,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: ink,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        )
                      : Icon(
                          symbol,
                          color: selected ? colors.accent : ink,
                          size: 20,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return symbol == null
        ? content
        : Tooltip(message: label, excludeFromSemantics: true, child: content);
  }
}

class _AccountCollection extends StatelessWidget {
  final String? selectedId;
  final ValueChanged<String> onSelected;
  const _AccountCollection({
    required this.selectedId,
    required this.onSelected,
    required this.accounts,
    required this.layout,
    required this.onAction,
    required this.onHistory,
    required this.actionsEnabled,
  });

  final List<FinanceAccount> accounts;
  final FinanceAccountLayout layout;
  final void Function(FinanceAccount, FinanceAccountAction) onAction;
  final ValueChanged<FinanceAccount> onHistory;
  final bool actionsEnabled;

  FinanceAccountCard _card(int index) {
    final account = accounts[index];
    return FinanceAccountCard(
      key: ValueKey(account.id),
      account: account,
      layout: layout,
      onAction: (action) => onAction(account, action),
      onHistory: () => onHistory(account),
      actionsEnabled: actionsEnabled,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (layout == FinanceAccountLayout.carousel && accounts.isNotEmpty) {
      final found = accounts.indexWhere((a) => a.id == selectedId);
      final index = found < 0 ? 0 : found;
      void move(int step) {
        final target = index + step;
        if (target >= 0 && target < accounts.length) {
          onSelected(accounts[target].id);
        }
      }

      double distance = 0;
      return SliverToBoxAdapter(
        child: GestureDetector(
          onHorizontalDragStart: (_) => distance = 0,
          onHorizontalDragUpdate: (details) => distance += details.delta.dx,
          onHorizontalDragEnd: (details) {
            final speed = details.primaryVelocity ?? 0;
            if (distance.abs() > 40 || speed.abs() > 100) {
              move((speed.abs() > 100 ? speed : distance) < 0 ? 1 : -1);
            }
          },
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Previous account',
                    onPressed: index == 0 ? null : () => move(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        'Account ${index + 1} of ${accounts.length}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next account',
                    onPressed: index + 1 >= accounts.length
                        ? null
                        : () => move(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              _card(index),
            ],
          ),
        ),
      );
    }
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final twoColumns =
            layout == FinanceAccountLayout.grid &&
            constraints.crossAxisExtent >= 568 &&
            MediaQuery.textScalerOf(context).scale(16) <= 20;

        // Rows take their natural height so longer amounts and names can wrap.
        return SliverList.separated(
          itemCount: twoColumns ? (accounts.length + 1) ~/ 2 : accounts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, row) {
            if (!twoColumns) return _card(row);
            final first = row * 2;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _card(first)),
                const SizedBox(width: 10),
                Expanded(
                  child: first + 1 < accounts.length
                      ? _card(first + 1)
                      : const SizedBox.shrink(),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AccountNotice extends StatelessWidget {
  const _AccountNotice({
    required this.message,
    this.isError = false,
    this.onRetry,
    this.icon,
  });

  final String message;
  final bool isError;
  final VoidCallback? onRetry;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    return Card(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null || isError) ...[
                  Icon(
                    icon ?? Icons.info_outline_rounded,
                    color: isError ? theme.colorScheme.error : colors.accent,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Semantics(
                    liveRegion: isError,
                    child: Text(
                      message,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (onRetry != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
