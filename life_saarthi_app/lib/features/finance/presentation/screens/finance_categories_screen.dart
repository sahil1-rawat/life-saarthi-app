import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

typedef _CategoryView = ({
  FinanceCategoryType type,
  FinanceCategoryLayout layout,
  bool archived,
});

final _categoryViewProvider =
    NotifierProvider<_CategoryViewNotifier, _CategoryView>(
      _CategoryViewNotifier.new,
    );

// The authenticated ProviderContainer owns these preferences across routes.
class _CategoryViewNotifier extends Notifier<_CategoryView> {
  @override
  _CategoryView build() => (
    type: FinanceCategoryType.expense,
    layout: FinanceCategoryLayout.grid,
    archived: false,
  );

  void select({
    FinanceCategoryType? type,
    FinanceCategoryLayout? layout,
    bool? archived,
  }) {
    state = (
      type: type ?? state.type,
      layout: layout ?? state.layout,
      archived: archived ?? state.archived,
    );
  }
}

class FinanceCategoriesScreen extends ConsumerStatefulWidget {
  const FinanceCategoriesScreen({super.key});

  @override
  ConsumerState<FinanceCategoriesScreen> createState() =>
      _FinanceCategoriesScreenState();
}

class _FinanceCategoriesScreenState
    extends ConsumerState<FinanceCategoriesScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  bool _showSearch = false;
  bool _retryingDefaults = false;
  bool _openingForm = false;
  bool _changingArchiveStatus = false;
  String? _categoryActionError;
  bool _dismissedLoadError = false;

  String get _searchTerm => _query.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_onSearchFocusChanged);
  }

  void _onSearchFocusChanged() => setState(() {});

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  void _toggleSearch() {
    if (_showSearch) {
      _searchFocus.unfocus();
      _search.clear();
      setState(() {
        _showSearch = false;
        _query = '';
      });
    } else {
      setState(() => _showSearch = true);
      _searchFocus.requestFocus();
    }
  }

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
    final initialType = ref.read(_categoryViewProvider).type;
    _searchFocus.unfocus();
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
        setState(() => _openingForm = false);
        if (category == null && committed != null) {
          ref
              .read(_categoryViewProvider.notifier)
              .select(type: committed.type, archived: false);
          // Reveal a new category even when its name falls outside this search.
          if (!committed.name.toLowerCase().contains(_searchTerm)) {
            _clearSearch();
          }
        }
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
    _searchFocus.unfocus();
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
    final view = ref.watch(_categoryViewProvider);
    final status = ref.watch(financeCategoryInitializationProvider).status;
    final canRequest =
        !ref.watch(userSessionLifecycleProvider).isClosing &&
        !_changingArchiveStatus &&
        _canRequest(state, status);
    final activeIncome = state.activeIncomeCategories;
    final activeExpenses = state.activeExpenseCategories;
    final filtered = switch ((view.type, view.archived)) {
      (FinanceCategoryType.income, false) => activeIncome,
      (FinanceCategoryType.expense, false) => activeExpenses,
      (FinanceCategoryType.income, true) => state.archivedIncomeCategories,
      (FinanceCategoryType.expense, true) => state.archivedExpenseCategories,
    };
    final term = _searchTerm;
    final matching = term.isEmpty
        ? filtered
        : filtered
              .where((category) => category.name.toLowerCase().contains(term))
              .toList();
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
    ref.listen(financeCategoryNotifierProvider, (previous, next) {
      if (next.loadFailure == FinanceCategoryLoadFailure.none) {
        _dismissedLoadError = false;
      }
    });
    final statusNotice = _buildStatusNotice(
      state,
      status,
      canRequest,
      hasSnapshot,
      showCollection,
    );

    return PopScope(
      canPop: !_searchFocus.hasFocus,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searchFocus.hasFocus) _searchFocus.unfocus();
      },
      child: Scaffold(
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
                child: LayoutBuilder(
                  builder: (context, bounds) => Column(
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                12,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 12,
                                  children: [
                                    _CategoryHeader(
                                      onRefresh: canRequest ? _refresh : null,
                                      onAdd:
                                          canRequest &&
                                              !isPreparing &&
                                              !_openingForm
                                          ? _openCategoryForm
                                          : null,
                                      onSearch: showCollection
                                          ? _toggleSearch
                                          : null,
                                      searchOpen: _showSearch,
                                    ),
                                    if (hasSnapshot && showCollection)
                                      FinanceCategorySummary(
                                        activeIncomeCount: activeIncome.length,
                                        activeExpenseCount:
                                            activeExpenses.length,
                                        archivedCount:
                                            state.archivedCategories.length,
                                      ),
                                    if (showCollection) ...[
                                      if (_showSearch)
                                        TextField(
                                          controller: _search,
                                          focusNode: _searchFocus,
                                          onChanged: (value) =>
                                              setState(() => _query = value),
                                          textInputAction:
                                              TextInputAction.search,
                                          decoration: InputDecoration(
                                            labelText: 'Search categories',
                                            filled: true,
                                            fillColor: colors.surface,
                                            prefixIcon: const Icon(
                                              Icons.search,
                                            ),
                                            suffixIcon: _query.isEmpty
                                                ? null
                                                : IconButton(
                                                    tooltip: 'Clear search',
                                                    onPressed: _clearSearch,
                                                    icon: const Icon(
                                                      Icons.clear,
                                                    ),
                                                  ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                        ),
                                      _buildControls(
                                        view: view,
                                        colors: colors,
                                        expenses: hasSnapshot
                                            ? activeExpenses.length
                                            : null,
                                        income: hasSnapshot
                                            ? activeIncome.length
                                            : null,
                                        matches: hasSnapshot
                                            ? matching.length
                                            : null,
                                        searching: term.isNotEmpty,
                                      ),
                                    ],
                                    if (showEmpty)
                                      if (term.isNotEmpty)
                                        const _CategoryNotice(
                                          icon: Icons.search_off_outlined,
                                          title: 'No matching categories',
                                          detail:
                                              'Try a different name or change the filters.',
                                        )
                                      else
                                        _buildEmpty(view),
                                  ],
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              sliver: _CategoryCollection(
                                categories: matching,
                                layout: view.layout,
                                onAction: _onCategoryAction,
                                actionsEnabled:
                                    canRequest && !isPreparing && !_openingForm,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (statusNotice != null)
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
                                  child: statusNotice,
                                ),
                              ),
                              if (_categoryActionError != null ||
                                  state.loadFailure ==
                                          FinanceCategoryLoadFailure.refresh &&
                                      hasSnapshot)
                                IconButton(
                                  tooltip: 'Dismiss category notice',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(() {
                                    if (_categoryActionError != null) {
                                      _categoryActionError = null;
                                    } else {
                                      _dismissedLoadError = true;
                                    }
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
        ),
      ),
    );
  }

  // Keep recovery actions reachable without intercepting the category header.
  Widget? _buildStatusNotice(
    FinanceCategoryState state,
    FinanceCategoryInitializationStatus status,
    bool canRequest,
    bool hasSnapshot,
    bool showCollection,
  ) {
    if (_categoryActionError case final message?) {
      return _CategoryNotice(
        icon: Icons.error_outline_rounded,
        title: message,
        isError: true,
        announce: true,
      );
    }
    if (state.loadFailure != FinanceCategoryLoadFailure.none) {
      if (_dismissedLoadError &&
          hasSnapshot &&
          state.loadFailure == FinanceCategoryLoadFailure.refresh) {
        return null;
      }
      return _CategoryNotice(
        icon: Icons.error_outline_rounded,
        title: state.loadFailure == FinanceCategoryLoadFailure.initialLoad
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
      );
    }
    if (state.isRefreshing) {
      return const _CategoryNotice(
        icon: Icons.sync_rounded,
        title: 'Refreshing categories…',
        announce: true,
      );
    }
    if (status == FinanceCategoryInitializationStatus.idle ||
        status == FinanceCategoryInitializationStatus.initializing) {
      return const _CategoryNotice(
        icon: Icons.category_outlined,
        title: 'Preparing your categories…',
        announce: true,
      );
    }
    if (state.isInitialLoading) {
      return const _CategoryNotice(
        icon: Icons.sync_rounded,
        title: 'Loading categories…',
        announce: true,
      );
    }
    if (status == FinanceCategoryInitializationStatus.failed) {
      return _CategoryNotice(
        icon: Icons.error_outline_rounded,
        title: 'Unable to prepare default categories.',
        actionLabel: 'Retry defaults',
        onAction: canRequest ? _retryDefaults : null,
        isError: true,
        announce: true,
      );
    }
    if (status == FinanceCategoryInitializationStatus.readyWithConflicts) {
      return _CategoryNotice(
        icon: Icons.info_outline_rounded,
        title: 'Some defaults could not be added',
        detail: 'Existing categories already use their names or identifiers.',
        actionLabel: 'Recheck defaults',
        onAction: canRequest ? _retryDefaults : null,
        announce: true,
      );
    }
    return null;
  }

  Widget _buildControls({
    required _CategoryView view,
    required FinanceDashboardColors colors,
    required int? expenses,
    required int? income,
    required int? matches,
    required bool searching,
  }) {
    final select = ref.read(_categoryViewProvider.notifier).select;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _ChoiceTrack(
          children: [
            Expanded(
              child: _CategoryChoice(
                label: expenses == null ? 'Expenses' : 'Expenses ($expenses)',
                selected: view.type == FinanceCategoryType.expense,
                onPressed: () => select(type: FinanceCategoryType.expense),
              ),
            ),
            Expanded(
              child: _CategoryChoice(
                label: income == null ? 'Income' : 'Income ($income)',
                selected: view.type == FinanceCategoryType.income,
                onPressed: () => select(type: FinanceCategoryType.income),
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
                  switch ((matches, searching)) {
                    (null, true) => 'Available matches',
                    (null, false) => 'Available categories',
                    (1, true) => '1 match',
                    (_, true) => '$matches matches',
                    (1, false) => '1 category',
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
                  selected: view.layout == FinanceCategoryLayout.list,
                  onPressed: () => select(layout: FinanceCategoryLayout.list),
                ),
                _CategoryChoice(
                  label: 'Grid view',
                  icon: Icons.grid_view_rounded,
                  selected: view.layout == FinanceCategoryLayout.grid,
                  onPressed: () => select(layout: FinanceCategoryLayout.grid),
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
                selected: !view.archived,
                onPressed: () => select(archived: false),
              ),
            ),
            Expanded(
              child: _CategoryChoice(
                label: 'Archived',
                selected: view.archived,
                onPressed: () => select(archived: true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmpty(_CategoryView view) {
    final type = view.type.name;
    return _CategoryNotice(
      icon: view.archived ? Icons.archive_outlined : Icons.category_outlined,
      title: 'No ${view.archived ? 'archived' : 'active'} $type categories.',
      detail: view.archived
          ? 'Archived $type categories will appear here.'
          : 'Choose another filter to see other categories.',
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({
    this.onRefresh,
    this.onAdd,
    required this.onSearch,
    required this.searchOpen,
  });

  final VoidCallback? onRefresh;
  final VoidCallback? onAdd;
  final VoidCallback? onSearch;
  final bool searchOpen;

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
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                    style: typography.bodyMedium?.copyWith(
                      color: colors.detail,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: searchOpen
                  ? 'Close category search'
                  : 'Search categories',
              onPressed: onSearch,
              style: buttonStyle,
              icon: Icon(searchOpen ? Icons.close : Icons.search),
            ),
          ],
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
            // PF-03: paired cards share the measured row height via _TwinRow —
            // no per-row intrinsic traversals and no fixed heights.
            return _TwinRow(
              spacing: 10,
              children: [
                _card(first, layout),
                if (first + 1 < categories.length)
                  _card(first + 1, layout)
                else
                  const SizedBox.shrink(),
              ],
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

/// Parent data for [_RenderTwinRow]'s children.
class _TwinRowParentData extends ContainerBoxParentData<RenderBox> {}

/// Lays out one or two cards side by side at a shared, measured height (PF-03).
///
/// Replaces the previous `IntrinsicHeight` + stretched `Row` pair: each card
/// receives a single loose layout pass at half the available width, the row
/// height is the tallest card, and only cards shorter than that measured
/// height get a second tight pass. This preserves the equal-height appearance
/// of paired cards without intrinsic-height traversals or fixed heights, so
/// long names or scaled text can never overflow a tile.
class _TwinRow extends MultiChildRenderObjectWidget {
  const _TwinRow({required this.spacing, required super.children});

  final double spacing;

  @override
  _RenderTwinRow createRenderObject(BuildContext context) =>
      _RenderTwinRow(spacing: spacing);

  @override
  void updateRenderObject(BuildContext context, _RenderTwinRow renderObject) =>
      renderObject.spacing = spacing;
}

class _RenderTwinRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TwinRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TwinRowParentData> {
  _RenderTwinRow({required double spacing}) : _spacing = spacing;

  double _spacing;

  double get spacing => _spacing;

  set spacing(double value) {
    if (value != _spacing) {
      _spacing = value;
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TwinRowParentData) {
      child.parentData = _TwinRowParentData();
    }
  }

  double get _columnWidth =>
      math.max(0.0, (constraints.maxWidth - spacing) / 2);

  @override
  void performLayout() {
    final columnWidth = _columnWidth;
    var tallest = 0.0;
    var offset = 0.0;
    RenderBox? child = firstChild;
    while (child != null) {
      final childParentData = child.parentData! as _TwinRowParentData;
      childParentData.offset = Offset(offset, 0);
      child.layout(
        BoxConstraints.tightFor(width: columnWidth),
        parentUsesSize: true,
      );
      offset += columnWidth + spacing;
      if (child.size.height > tallest) tallest = child.size.height;
      child = childParentData.nextSibling;
    }
    size = Size(constraints.maxWidth, tallest);
    // Stretch only the shorter cards; equal-height pairs skip this pass.
    child = firstChild;
    while (child != null) {
      final childParentData = child.parentData! as _TwinRowParentData;
      if (child.size.height < tallest) {
        child.layout(
          BoxConstraints.tightFor(width: columnWidth, height: tallest),
          parentUsesSize: true,
        );
      }
      child = childParentData.nextSibling;
    }
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final columnWidth = math.max(0.0, (width - spacing) / 2);
    var tallest = 0.0;
    RenderBox? child = firstChild;
    while (child != null) {
      final childParentData = child.parentData! as _TwinRowParentData;
      tallest = math.max(tallest, child.getMinIntrinsicHeight(columnWidth));
      child = childParentData.nextSibling;
    }
    return tallest;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final columnWidth = math.max(0.0, (width - spacing) / 2);
    var tallest = 0.0;
    RenderBox? child = firstChild;
    while (child != null) {
      final childParentData = child.parentData! as _TwinRowParentData;
      tallest = math.max(tallest, child.getMaxIntrinsicHeight(columnWidth));
      child = childParentData.nextSibling;
    }
    return tallest;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
