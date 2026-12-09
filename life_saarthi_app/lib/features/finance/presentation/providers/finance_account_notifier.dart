import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_account.dart';
import '../../data/repositories/finance_account_repository.dart';
import 'finance_account_repository_provider.dart';

enum FinanceAccountLoadFailure { none, initialLoad, refresh }

class FinanceAccountState {
  const FinanceAccountState._({
    this.accounts = const [],
    this.hasLoadedAccounts = false,
    this.isInitialLoading = false,
    this.isRefreshing = false,
    this.isMutating = false,
    this.loadFailure = FinanceAccountLoadFailure.none,
    this.mutationFailed = false,
  });

  final List<FinanceAccount> accounts;
  final bool hasLoadedAccounts;
  final bool isInitialLoading;
  final bool isRefreshing;
  final bool isMutating;
  final FinanceAccountLoadFailure loadFailure;
  final bool mutationFailed;

  List<FinanceAccount> get activeAccounts =>
      List.unmodifiable(accounts.where((account) => !account.isArchived));

  List<FinanceAccount> get archivedAccounts =>
      List.unmodifiable(accounts.where((account) => account.isArchived));

  FinanceAccountState _copyWith({
    List<FinanceAccount>? accounts,
    bool? hasLoadedAccounts,
    bool? isInitialLoading,
    bool? isRefreshing,
    bool? isMutating,
    FinanceAccountLoadFailure? loadFailure,
    bool? mutationFailed,
  }) {
    return FinanceAccountState._(
      accounts: accounts == null ? this.accounts : List.unmodifiable(accounts),
      hasLoadedAccounts: hasLoadedAccounts ?? this.hasLoadedAccounts,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isMutating: isMutating ?? this.isMutating,
      loadFailure: loadFailure ?? this.loadFailure,
      mutationFailed: mutationFailed ?? this.mutationFailed,
    );
  }
}

final financeAccountNotifierProvider =
    NotifierProvider<FinanceAccountNotifier, FinanceAccountState>(
      FinanceAccountNotifier.new,
    );

class FinanceAccountNotifier extends Notifier<FinanceAccountState> {
  late FinanceAccountRepository _repository;
  int _loadRequest = 0;

  @override
  FinanceAccountState build() {
    _repository = ref.watch(financeAccountRepositoryProvider);
    final lifecycle = ref;
    final request = ++_loadRequest;
    // Publish the initial state before starting asynchronous work.
    scheduleMicrotask(() {
      if (lifecycle.mounted && request == _loadRequest) {
        unawaited(_load(initial: true));
      }
    });
    return const FinanceAccountState._(isInitialLoading: true);
  }

  Future<void> refresh() async {
    _activeRepository();
    await _load();
  }

  Future<void> _load({bool initial = false}) async {
    final lifecycle = ref;
    final repository = _repository;
    if (!lifecycle.mounted || repository.isSessionClosing) return;

    final request = ++_loadRequest;
    state = state._copyWith(
      isInitialLoading: initial,
      isRefreshing: !initial,
      loadFailure: FinanceAccountLoadFailure.none,
    );

    List<FinanceAccount> accounts;
    try {
      accounts = await repository.getAccounts(filter: FinanceAccountFilter.all);
    } catch (_) {
      if (lifecycle.mounted &&
          !repository.isSessionClosing &&
          request == _loadRequest) {
        state = state._copyWith(
          isInitialLoading: false,
          isRefreshing: false,
          loadFailure: initial
              ? FinanceAccountLoadFailure.initialLoad
              : FinanceAccountLoadFailure.refresh,
        );
      }
      return;
    }

    if (lifecycle.mounted &&
        !repository.isSessionClosing &&
        request == _loadRequest) {
      state = state._copyWith(
        accounts: accounts,
        hasLoadedAccounts: true,
        isInitialLoading: false,
        isRefreshing: false,
        loadFailure: FinanceAccountLoadFailure.none,
      );
    }
  }

  Future<FinanceAccount> createAccount(FinanceAccount account) =>
      _mutate((repository) => repository.createAccount(account));

  Future<FinanceAccount> updateAccount(FinanceAccount account) =>
      _mutate((repository) => repository.updateAccount(account));

  Future<FinanceAccount> archiveAccount(String id) =>
      _mutate((repository) => repository.archiveAccount(id));

  Future<FinanceAccount> restoreAccount(String id) =>
      _mutate((repository) => repository.restoreAccount(id));

  Future<FinanceAccount?> getAccountById(String id) async =>
      _activeRepository().getAccountById(id);

  Future<bool> hasTransactions(String id) async =>
      _activeRepository().hasTransactions(id);

  FinanceAccountRepository _activeRepository() {
    if (!ref.mounted || _repository.isSessionClosing) {
      throw StateError('The Finance account session has ended.');
    }
    return _repository;
  }

  Future<FinanceAccount> _mutate(
    Future<FinanceAccount> Function(FinanceAccountRepository) operation,
  ) async {
    final lifecycle = ref;
    final repository = _activeRepository();
    if (state.isMutating) {
      throw StateError('Another Finance account change is in progress.');
    }

    state = state._copyWith(isMutating: true, mutationFailed: false);
    try {
      final FinanceAccount committed;
      try {
        committed = await operation(repository);
      } catch (_) {
        if (lifecycle.mounted && !repository.isSessionClosing) {
          state = state._copyWith(mutationFailed: true);
        }
        rethrow;
      }

      if (lifecycle.mounted && !repository.isSessionClosing) {
        ++_loadRequest;
        final updatedAccounts = [
          ...state.accounts.where((account) => account.id != committed.id),
          committed,
        ]..sort(_compareAccounts);
        state = state._copyWith(
          accounts: updatedAccounts,
          isInitialLoading: false,
        );
        await _load();
      }
      return committed;
    } finally {
      if (lifecycle.mounted && !repository.isSessionClosing) {
        state = state._copyWith(isMutating: false);
      }
    }
  }

  static int _compareAccounts(FinanceAccount first, FinanceAccount second) {
    if (first.isArchived != second.isArchived) {
      return first.isArchived ? 1 : -1;
    }

    // Match SQLite NOCASE (ASCII only), followed by its binary ID ordering.
    final byName = _compareSqliteText(first.name, second.name, noCase: true);
    return byName != 0 ? byName : _compareSqliteText(first.id, second.id);
  }

  static int _compareSqliteText(
    String first,
    String second, {
    bool noCase = false,
  }) {
    final left = utf8.encode(first);
    final right = utf8.encode(second);
    int fold(int byte) => noCase && byte >= 65 && byte <= 90 ? byte + 32 : byte;

    for (var index = 0; index < left.length && index < right.length; index++) {
      final a = left[index];
      final b = right[index];
      // SQLite's NOCASE collation treats an embedded NUL as a terminator.
      if (noCase && a == 0 && b == 0) break;
      final order = fold(a).compareTo(fold(b));
      if (order != 0) return order;
    }
    return left.length.compareTo(right.length);
  }
}
