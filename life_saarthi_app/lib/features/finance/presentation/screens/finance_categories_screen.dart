import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_category.dart';
import '../../data/models/finance_category_update_error.dart';
import '../../data/models/finance_category_validation_error.dart';
import '../../data/models/finance_enums.dart';
import '../providers/finance_category_initialization_provider.dart';
import '../providers/finance_category_notifier.dart';
import '../widgets/finance_category_card.dart';
import '../widgets/finance_category_archive_dialog.dart';
import '../widgets/finance_category_summary.dart';
import '../widgets/finance_dashboard_colors.dart';
import 'add_finance_category_screen.dart';
import 'finance_category_form_screen.dart';

class FinanceCategoriesScreen extends ConsumerStatefulWidget {
  const FinanceCategoriesScreen({super.key});

  @override
  ConsumerState<FinanceCategoriesScreen> createState() =>
      _FinanceCategoriesScreenState();
}

class _FinanceCategoriesScreenState
    extends ConsumerState<FinanceCategoriesScreen> {
  FinanceCategoryType _type = FinanceCategoryType.expense;
  FinanceCategoryLayout _layout = FinanceCategoryLayout.grid;
  bool _archived = false;
  bool _retryingDefaults = false;
  bool _openingForm = false;
  bool _changingArchiveStatus = false;
  String? _categoryActionError;

  bool _canRequest(
    FinanceCategoryState categories,
    FinanceCategoryInitializationStatus initialization,
  ) =>
      !_retryingDefaults &&
      !categories.isInitialLoading &&
      !categories.isRefreshing &&
      !categories.isMutating &&
      initialization != FinanceCategoryInitializationStatus.initializing;

  bool _canRequestNow() =>
      mounted &&
      !ref.read(userSessionLifecycleProvider).isClosing &&
      _canRequest(
        ref.read(financeCategoryNotifierProvider),
        ref.read(financeCategoryInitializationProvider).status,
      );

  Future<void> _refresh() async {
    if (_changingArchiveStatus || !_canRequestNow()) return;
    if (_categoryActionError != null) {
      setState(() => _categoryActionError = null);
    }
    await ref.read(financeCategoryNotifierProvider.notifier).refresh();
  }

  Future<void> _openCategoryForm({FinanceCategory? category}) async {
    if (_openingForm ||
        _changingArchiveStatus ||
        !_canRequestNow() ||
        category?.isArchived == true) {
      return;
    }
    if (ref.read(financeCategoryInitializationProvider).status ==
        FinanceCategoryInitializationStatus.idle) {
      return;
    }
    final lifecycle = ref.read(userSessionLifecycleProvider);
    final initialType = _type;
    setState(() => _openingForm = true);
    FinanceCategory? committed;
    try {
      committed = await Navigator.of(context).push<FinanceCategory>(
        MaterialPageRoute(
          builder: (_) => category == null
              ? AddFinanceCategoryScreen(initialType: initialType)
              : FinanceCategoryFormScreen.edit(category: category),
        ),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() {
          _openingForm = false;
          if (category == null && committed != null) {
            _type = committed.type;
            _archived = false;
          }
        });
      }
    }
  }

  Future<void> _onCategoryAction(
    FinanceCategory category,
    FinanceCategoryAction action,
  ) => switch (action) {
    FinanceCategoryAction.edit => _openCategoryForm(category: category),
    FinanceCategoryAction.archive => _changeArchiveStatus(
      category,
      archive: true,
    ),
    FinanceCategoryAction.restore => _changeArchiveStatus(
      category,
      archive: false,
    ),
  };

  Future<void> _changeArchiveStatus(
    FinanceCategory category, {
    required bool archive,
  }) async {
    if (_changingArchiveStatus ||
        _openingForm ||
        category.isArchived == archive ||
        !_canRequestNow()) {
      return;
    }
    final lifecycle = ref.read(userSessionLifecycleProvider);
    setState(() {
      _changingArchiveStatus = true;
      _categoryActionError = null;
    });

    const staleMessage =
        'This category changed. Refresh categories and try again.';
    try {
      final confirmed = await showFinanceCategoryArchiveDialog(
        context,
        name: category.name,
        archive: archive,
      );
      if (!mounted || lifecycle.isClosing || confirmed != true) return;
      if (!_canRequestNow()) {
        setState(
          () => _categoryActionError =
              'A category operation is in progress. Try again.',
        );
        return;
      }
      final stillCurrent = ref
          .read(financeCategoryNotifierProvider)
          .categories
          .any(
            (row) =>
                row.id == category.id &&
                row.updatedAt == category.updatedAt &&
                row.isArchived == category.isArchived,
          );
      if (!stillCurrent) {
        setState(() => _categoryActionError = staleMessage);
        return;
      }
      final notifier = ref.read(financeCategoryNotifierProvider.notifier);
      if (archive) {
        await notifier.archiveCategory(
          category.id,
          expectedUpdatedAt: category.updatedAt,
        );
      } else {
        await notifier.restoreCategory(
          category.id,
          expectedUpdatedAt: category.updatedAt,
        );
      }
    } catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      final message = switch (error) {
        FinanceCategoryValidationError.duplicateNameAndType =>
          'An active category of this type already uses this name.',
        FinanceCategoryUpdateError(
          issue: FinanceCategoryUpdateIssue.stale ||
              FinanceCategoryUpdateIssue.missing,
        ) =>
          staleMessage,
        _ =>
          archive
              ? 'Could not archive the category.'
              : 'Could not restore the category.',
      };
      setState(() => _categoryActionError = message);
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _changingArchiveStatus = false);
      }
    }
  }

  Future<void> _retryDefaults() async {
    if (_changingArchiveStatus || !_canRequestNow()) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    setState(() => _retryingDefaults = true);
    try {
      await ref.read(financeCategoryInitializationProvider.notifier).retry();
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _retryingDefaults = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeCategoryNotifierProvider);
    final status = ref.watch(financeCategoryInitializationProvider).status;
    final canRequest =
        !ref.watch(userSessionLifecycleProvider).isClosing &&
        !_changingArchiveStatus &&
        _canRequest(state, status);
    final activeIncome = state.activeIncomeCategories;
    final activeExpenses = state.activeExpenseCategories;
    final matching = switch ((_type, _archived)) {
      (FinanceCategoryType.income, false) => activeIncome,
      (FinanceCategoryType.expense, false) => activeExpenses,
      (FinanceCategoryType.income, true) => state.archivedIncomeCategories,
      (FinanceCategoryType.expense, true) => state.archivedExpenseCategories,
    };
    final hasSnapshot = state.hasLoadedCategories;
    final isPreparing =
        status == FinanceCategoryInitializationStatus.idle ||
        status == FinanceCategoryInitializationStatus.initializing;
    final showCollection =
        state.categories.isNotEmpty || (hasSnapshot && !isPreparing);
    final showEmpty =
        matching.isEmpty &&
        hasSnapshot &&
        !isPreparing &&
        !state.isRefreshing &&
        state.loadFailure == FinanceCategoryLoadFailure.none;
    final colors = FinanceDashboardColors.of(context);

    return Scaffold(
      backgroundColor: colors.page,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator.noSpinner(
              onRefresh: _refresh,
              notificationPredicate: (notification) =>
                  canRequest &&
                  defaultScrollNotificationPredicate(notification),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          _CategoryHeader(
                            onRefresh: canRequest ? _refresh : null,
                            onAdd: canRequest && !isPreparing && !_openingForm
                                ? _openCategoryForm
                                : null,
                          ),
                          if (hasSnapshot && showCollection)
                            FinanceCategorySummary(
                              activeIncomeCount: activeIncome.length,
                              activeExpenseCount: activeExpenses.length,
                              archivedCount: state.archivedCategories.length,
                            ),
                          if (isPreparing)
                            const _CategoryNotice(
                              icon: Icons.category_outlined,
                              title: 'Preparing your categories…',
                              announce: true,
                            ),
                          if (status ==
                              FinanceCategoryInitializationStatus
                                  .readyWithConflicts)
                            _CategoryNotice(
                              icon: Icons.info_outline_rounded,
                              title: 'Some defaults could not be added',
                              detail:
                                  'Existing categories already use their names or identifiers.',
                              actionLabel: 'Recheck defaults',
                              onAction: canRequest ? _retryDefaults : null,
                              announce: true,
                            ),
                          if (status ==
                              FinanceCategoryInitializationStatus.failed)
                            _CategoryNotice(
                              icon: Icons.error_outline_rounded,
                              title: 'Unable to prepare default categories.',
                              actionLabel: 'Retry defaults',
                              onAction: canRequest ? _retryDefaults : null,
                              isError: true,
                              announce: true,
                            ),
                          if (state.isInitialLoading && !isPreparing)
                            const _CategoryNotice(
                              icon: Icons.sync_rounded,
                              title: 'Loading categories…',
                              announce: true,
                            ),
                          if (state.isRefreshing)
                            const _CategoryNotice(
                              icon: Icons.sync_rounded,
                              title: 'Refreshing categories…',
                              announce: true,
                            ),
                          if (_categoryActionError case final message?)
                            _CategoryNotice(
                              icon: Icons.error_outline_rounded,
                              title: message,
                              isError: true,
                              announce: true,
                            ),
                          if (state.loadFailure !=
                              FinanceCategoryLoadFailure.none)
                            _CategoryNotice(
                              icon: Icons.error_outline_rounded,
                              title:
                                  state.loadFailure ==
                                      FinanceCategoryLoadFailure.initialLoad
                                  ? 'Unable to load categories.'
                                  : 'Unable to refresh categories.',
                              detail: hasSnapshot
                                  ? 'Showing the last available categories.'
                                  : showCollection
                                  ? 'Showing available categories. Totals will appear after a successful load.'
                                  : null,
                              actionLabel: 'Retry loading categories',
                              onAction: canRequest ? _refresh : null,
                              isError: true,
                              announce: true,
                            ),
                          if (showCollection)
                            _buildControls(
                              colors: colors,
                              expenses: hasSnapshot
                                  ? activeExpenses.length
                                  : null,
                              income: hasSnapshot ? activeIncome.length : null,
                              matches: hasSnapshot ? matching.length : null,
                            ),
                          if (showEmpty) _buildEmpty(),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    sliver: _CategoryCollection(
                      categories: matching,
                      layout: _layout,
                      onAction: _onCategoryAction,
                      actionsEnabled:
                          canRequest && !isPreparing && !_openingForm,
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

  Widget _buildControls({
    required FinanceDashboardColors colors,
    required int? expenses,
    required int? income,
    required int? matches,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _ChoiceTrack(
          children: [
            Expanded(
              child: _CategoryChoice(
                label: expenses == null ? 'Expenses' : 'Expenses ($expenses)',
                selected: _type == FinanceCategoryType.expense,
                onPressed: () =>
                    setState(() => _type = FinanceCategoryType.expense),
              ),
            ),
            Expanded(
              child: _CategoryChoice(
                label: income == null ? 'Income' : 'Income ($income)',
                selected: _type == FinanceCategoryType.income,
                onPressed: () =>
                    setState(() => _type = FinanceCategoryType.income),
              ),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  switch (matches) {
                    null => 'Available categories',
                    1 => '1 category',
                    _ => '$matches categories',
                  },
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(color: colors.detail),
                ),
              ),
            ),
            _ChoiceTrack(
              children: [
                _CategoryChoice(
                  label: 'List view',
                  icon: Icons.view_agenda_outlined,
                  selected: _layout == FinanceCategoryLayout.list,
                  onPressed: () =>
                      setState(() => _layout = FinanceCategoryLayout.list),
                ),
                _CategoryChoice(
                  label: 'Grid view',
                  icon: Icons.grid_view_rounded,
                  selected: _layout == FinanceCategoryLayout.grid,
                  onPressed: () =>
                      setState(() => _layout = FinanceCategoryLayout.grid),
                ),
              ],
            ),
          ],
        ),
        _ChoiceTrack(
          children: [
            Expanded(
              child: _CategoryChoice(
                label: 'Active',
                selected: !_archived,
                onPressed: () => setState(() => _archived = false),
              ),
            ),
            Expanded(
              child: _CategoryChoice(
                label: 'Archived',
                selected: _archived,
                onPressed: () => setState(() => _archived = true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmpty() {
    final type = _type.name;
    return _CategoryNotice(
      icon: _archived ? Icons.archive_outlined : Icons.category_outlined,
      title: 'No ${_archived ? 'archived' : 'active'} $type categories.',
      detail: _archived
          ? 'Archived $type categories will appear here.'
          : 'Choose another filter to see other categories.',
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({this.onRefresh, this.onAdd});

  final VoidCallback? onRefresh;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceDashboardColors.of(context);
    final typography = Theme.of(context).textTheme;
    final buttonStyle = IconButton.styleFrom(
      backgroundColor: colors.surface,
      foregroundColor: colors.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 10,
          children: [
            BackButton(style: buttonStyle),
            Expanded(
              child: Text(
                'LIFE SAARTHI / FINANCE',
                style: typography.labelSmall?.copyWith(
                  color: colors.detail,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton.filled(
              tooltip: 'Refresh categories',
              onPressed: onRefresh,
              style: buttonStyle,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton.filled(
              tooltip: 'Add Category',
              onPressed: onAdd,
              style: IconButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: Text(
            'Categories',
            style: typography.headlineMedium?.copyWith(
              color: colors.text,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Text(
          'Give every transaction a purpose.',
          style: typography.bodyMedium?.copyWith(color: colors.detail),
        ),
      ],
    );
  }
}

class _ChoiceTrack extends StatelessWidget {
  const _ChoiceTrack({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: FinanceDashboardColors.of(context).surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({
    required this.label,
    required this.selected,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceDashboardColors.of(context);
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      tapTargetSize: MaterialTapTargetSize.padded,
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      foregroundColor: selected ? colors.text : colors.detail,
      backgroundColor: selected ? colors.selected : null,
    );
    final symbol = icon;
    void activate() {
      if (!selected) onPressed();
    }

    return MergeSemantics(
      child: Semantics(
        label: symbol == null ? null : label,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: symbol == null
            ? TextButton(
                style: style,
                onPressed: activate,
                child: Text(label, textAlign: TextAlign.center),
              )
            : Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: IconButton(
                  onPressed: activate,
                  style: style,
                  icon: Icon(symbol, size: 20),
                ),
              ),
      ),
    );
  }
}

class _CategoryCollection extends StatelessWidget {
  const _CategoryCollection({
    required this.categories,
    required this.layout,
    required this.onAction,
    required this.actionsEnabled,
  });

  final List<FinanceCategory> categories;
  final FinanceCategoryLayout layout;
  final void Function(FinanceCategory, FinanceCategoryAction) onAction;
  final bool actionsEnabled;

  FinanceCategoryCard _card(int index, FinanceCategoryLayout layout) {
    final category = categories[index];
    return FinanceCategoryCard(
      key: ValueKey(category.id),
      category: category,
      layout: layout,
      action: FinanceCategoryActionMenu(
        categoryName: category.name,
        actions: category.isArchived
            ? const [FinanceCategoryAction.restore]
            : const [FinanceCategoryAction.edit, FinanceCategoryAction.archive],
        enabled: actionsEnabled,
        onSelected: (action) => onAction(category, action),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // Reserve enough width for names to wrap comfortably at the current scale.
        final minimumCardWidth = 146 + (scale.scale(16) - 16).clamp(0, 16) * 5;
        final twoColumns =
            layout == FinanceCategoryLayout.grid &&
            constraints.crossAxisExtent >= minimumCardWidth * 2 + 10;
        return SliverList.separated(
          itemCount: twoColumns
              ? (categories.length + 1) ~/ 2
              : categories.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, row) {
            if (!twoColumns) return _card(row, FinanceCategoryLayout.list);
            final first = row * 2;
            // Each visible pair shares a row height measured from its contents.
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Expanded(child: _card(first, layout)),
                  Expanded(
                    child: first + 1 < categories.length
                        ? _card(first + 1, layout)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _CategoryNotice extends StatelessWidget {
  const _CategoryNotice({
    required this.icon,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
    this.isError = false,
    this.announce = false,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Icon(
              icon,
              size: 20,
              color: isError ? theme.colorScheme.error : colors.accent,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: announce,
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.text,
                      ),
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.detail,
                      ),
                    ),
                  if (actionLabel != null)
                    TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.text,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        backgroundColor: colors.selected,
                      ),
                      child: Text(actionLabel!),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
