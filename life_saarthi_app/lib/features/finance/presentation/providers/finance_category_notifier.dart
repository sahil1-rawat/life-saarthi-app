import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_category.dart';
import '../../data/models/finance_enums.dart';
import '../../data/repositories/finance_category_repository.dart';
import 'finance_category_repository_provider.dart';

enum FinanceCategoryLoadFailure { none, initialLoad, refresh }

final class FinanceCategoryState {
  const FinanceCategoryState._({
    this.categories = const [],
    this.hasLoadedCategories = false,
    this.isInitialLoading = false,
    this.isRefreshing = false,
    this.isMutating = false,
    this.loadFailure = FinanceCategoryLoadFailure.none,
    this.mutationFailed = false,
  });

  final List<FinanceCategory> categories;
  final bool hasLoadedCategories;
  final bool isInitialLoading;
  final bool isRefreshing;
  final bool isMutating;
  final FinanceCategoryLoadFailure loadFailure;
  final bool mutationFailed;

  List<FinanceCategory> get activeCategories => _matching(isArchived: false);
  List<FinanceCategory> get archivedCategories => _matching(isArchived: true);
  List<FinanceCategory> get incomeCategories =>
      _matching(type: FinanceCategoryType.income);
  List<FinanceCategory> get expenseCategories =>
      _matching(type: FinanceCategoryType.expense);
  List<FinanceCategory> get activeIncomeCategories =>
      _matching(type: FinanceCategoryType.income, isArchived: false);
  List<FinanceCategory> get activeExpenseCategories =>
      _matching(type: FinanceCategoryType.expense, isArchived: false);
  List<FinanceCategory> get archivedIncomeCategories =>
      _matching(type: FinanceCategoryType.income, isArchived: true);
  List<FinanceCategory> get archivedExpenseCategories =>
      _matching(type: FinanceCategoryType.expense, isArchived: true);

  List<FinanceCategory> _matching({
    FinanceCategoryType? type,
    bool? isArchived,
  }) {
    return List.unmodifiable(
      categories.where(
        (category) =>
            (type == null || category.type == type) &&
            (isArchived == null || category.isArchived == isArchived),
      ),
    );
  }

  FinanceCategoryState _copyWith({
    List<FinanceCategory>? categories,
    bool? hasLoadedCategories,
    bool? isInitialLoading,
    bool? isRefreshing,
    bool? isMutating,
    FinanceCategoryLoadFailure? loadFailure,
    bool? mutationFailed,
  }) {
    return FinanceCategoryState._(
      categories: categories == null
          ? this.categories
          : List.unmodifiable(categories),
      hasLoadedCategories: hasLoadedCategories ?? this.hasLoadedCategories,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isMutating: isMutating ?? this.isMutating,
      loadFailure: loadFailure ?? this.loadFailure,
      mutationFailed: mutationFailed ?? this.mutationFailed,
    );
  }
}

final financeCategoryNotifierProvider =
    NotifierProvider<FinanceCategoryNotifier, FinanceCategoryState>(
      FinanceCategoryNotifier.new,
    );

final class _CategoryBuild {
  _CategoryBuild(this.ref, this.repository);

  final Ref ref;
  final FinanceCategoryRepository repository;
  bool disposed = false;
  int loadRequest = 0;

  bool get isActive => !disposed && ref.mounted && !repository.isSessionClosing;
}

class FinanceCategoryNotifier extends Notifier<FinanceCategoryState> {
  late _CategoryBuild _build;

  @override
  FinanceCategoryState build() {
    final build = _CategoryBuild(
      ref,
      ref.watch(financeCategoryRepositoryProvider),
    );
    _build = build;
    ref.onDispose(() => build.disposed = true);
    // Publish the initial state before starting the read.
    scheduleMicrotask(() {
      if (build.loadRequest != 0) return;
      final current = _stateFor(build);
      if (current != null) unawaited(_load(build, current));
    });
    return const FinanceCategoryState._(isInitialLoading: true);
  }

  Future<void> refresh() async {
    final (build, current) = _requireActive();
    await _load(build, current);
  }

  Future<FinanceCategory> createCategory(FinanceCategory category) =>
      _mutate((repository) => repository.createCategory(category));

  Future<FinanceCategory> updateCategory(FinanceCategory category) =>
      _mutate((repository) => repository.updateCategory(category));

  Future<FinanceCategory> archiveCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _mutate(
    (repository) =>
        repository.archiveCategory(id, expectedUpdatedAt: expectedUpdatedAt),
  );

  Future<FinanceCategory> restoreCategory(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _mutate(
    (repository) =>
        repository.restoreCategory(id, expectedUpdatedAt: expectedUpdatedAt),
  );

  Future<FinanceCategory?> getCategoryById(String id) async {
    final (build, _) = _requireActive();
    return build.repository.getCategoryById(id);
  }

  Future<bool> hasTransactions(String id) async {
    final (build, _) = _requireActive();
    return build.repository.hasTransactions(id);
  }

  Future<void> _load(_CategoryBuild build, FinanceCategoryState current) async {
    final request = ++build.loadRequest;
    final initial = !current.hasLoadedCategories && current.categories.isEmpty;
    state = current._copyWith(
      isInitialLoading: initial,
      isRefreshing: !initial,
      loadFailure: FinanceCategoryLoadFailure.none,
    );
    if (!build.isActive || request != build.loadRequest) return;

    List<FinanceCategory>? categories;
    try {
      categories = await build.repository.getCategories(
        filter: FinanceCategoryFilter.all,
      );
    } catch (_) {
      categories = null;
    }

    final latest = _stateFor(build);
    if (latest == null || request != build.loadRequest) return;
    state = latest._copyWith(
      categories: categories,
      hasLoadedCategories: categories != null || latest.hasLoadedCategories,
      isInitialLoading: false,
      isRefreshing: false,
      loadFailure: categories != null
          ? FinanceCategoryLoadFailure.none
          : initial
          ? FinanceCategoryLoadFailure.initialLoad
          : FinanceCategoryLoadFailure.refresh,
    );
  }

  Future<FinanceCategory> _mutate(
    Future<FinanceCategory> Function(FinanceCategoryRepository) operation,
  ) async {
    final (build, current) = _requireActive();
    if (current.isMutating) {
      throw StateError('Another Finance category change is in progress.');
    }
    state = current._copyWith(isMutating: true, mutationFailed: false);

    try {
      if (_stateFor(build) == null) throw _sessionEnded();
      final FinanceCategory committed;
      try {
        committed = await operation(build.repository);
      } catch (_) {
        final latest = _stateFor(build);
        if (latest != null) state = latest._copyWith(mutationFailed: true);
        rethrow;
      }

      final latest = _stateFor(build);
      if (latest == null) return committed;

      // Retire reads started before the commit before publishing the saved row.
      ++build.loadRequest;
      final categories = [
        ...latest.categories.where((category) => category.id != committed.id),
        committed,
      ]..sort(FinanceCategoryRepository.compareCategories);
      final merged = latest._copyWith(
        categories: categories,
        isInitialLoading: false,
      );
      state = merged;

      final afterMerge = _stateFor(build);
      if (afterMerge != null) await _load(build, afterMerge);
      return committed;
    } finally {
      final latest = _stateFor(build);
      if (latest != null) state = latest._copyWith(isMutating: false);
    }
  }

  (_CategoryBuild, FinanceCategoryState) _requireActive() {
    final build = _build;
    final current = _stateFor(build);
    if (current == null) throw _sessionEnded();
    return (build, current);
  }

  FinanceCategoryState? _stateFor(_CategoryBuild build) {
    if (!build.isActive) return null;
    try {
      // Reading state can flush pending dependency changes and rebuild this notifier.
      final current = state;
      return build.isActive ? current : null;
    } catch (_) {
      if (!build.isActive) return null;
      rethrow;
    }
  }

  static StateError _sessionEnded() =>
      StateError('The Finance category session has ended.');
}
