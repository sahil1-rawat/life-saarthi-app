import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_figures_provider.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../widgets/finance_dashboard_colors.dart';
import '../widgets/finance_transaction_figures.dart';
import 'finance_transaction_form_screen.dart';
import 'finance_transfer_form_screen.dart';

enum _AddTransactionAction { ordinary, transfer }

class FinanceTransactionsScreen extends ConsumerStatefulWidget {
  const FinanceTransactionsScreen({super.key, this.accountId});

  final String? accountId;

  @override
  ConsumerState<FinanceTransactionsScreen> createState() =>
      _FinanceTransactionsScreenState();
}

class _FinanceTransactionsScreenState
    extends ConsumerState<FinanceTransactionsScreen> {
  FinanceTransactionCursor? _cursor;
  bool _formOpen = false;
  String? _saveMessage;
  final _search = TextEditingController();
  Timer? _searchDebounce;
  String _term = '';
  String? _filterAccount;
  String? _filterCategory;
  FinanceTransactionType? _filterType;
  DateTimeRange? _range;
  bool _rangeOpen = false;

  FinanceTransactionHistoryFilters get _filters {
    final end = _range?.end;
    return (
      accountId: widget.accountId ?? _filterAccount,
      categoryId: _filterCategory,
      type: _filterType,
      fromInclusive: _range?.start,
      beforeExclusive: end == null
          ? null
          : DateTime(end.year, end.month, end.day + 1),
      search: _term,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _queueSearch(String value) {
    _searchDebounce?.cancel();
    final term = value.trim();
    if (term == _term) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted && !lifecycle.isClosing) _changeFilter(() => _term = term);
    });
  }

  void _changeFilter(VoidCallback update) {
    setState(() {
      update();
      _cursor = null;
    });
  }

  Future<void> _pickRange() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_rangeOpen || lifecycle.isClosing) return;
    _rangeOpen = true;
    FocusScope.of(context).unfocus();
    try {
      final range = await showDateRangePicker(
        context: context,
        useRootNavigator: false,
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
        initialDateRange: _range,
      );
      if (mounted && !lifecycle.isClosing && range != null) {
        _changeFilter(() => _range = range);
      }
    } finally {
      _rangeOpen = false;
    }
  }

  List<Widget> _buildFilters(
    BuildContext context,
    Map<String, String> accounts,
    Map<String, String> categories,
  ) {
    final localizations = MaterialLocalizations.of(context);
    final range = _range;
    return [
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _search,
        builder: (_, value, _) => TextField(
          controller: _search,
          onChanged: _queueSearch,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search transactions',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _searchDebounce?.cancel();
                      _search.clear();
                      if (_term.isNotEmpty) _changeFilter(() => _term = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (widget.accountId == null)
        _filterSelect(
          label: 'Filter account',
          selected: _filterAccount,
          options: accounts,
          onChanged: (id) => _changeFilter(() => _filterAccount = id),
        ),
      if (_filterType != FinanceTransactionType.transfer)
        _filterSelect(
          label: 'Filter category',
          selected: _filterCategory,
          options: categories,
          onChanged: (id) => _changeFilter(() => _filterCategory = id),
        ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (type, label) in [
            (null, 'All types'),
            (FinanceTransactionType.income, 'Income'),
            (FinanceTransactionType.expense, 'Expense'),
            (FinanceTransactionType.transfer, 'Transfer'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _filterType == type,
              onSelected: (selected) {
                if (selected && _filterType != type) {
                  _changeFilter(() {
                    _filterType = type;
                    if (type == FinanceTransactionType.transfer) {
                      _filterCategory = null;
                    }
                  });
                }
              },
            ),
          OutlinedButton(
            onPressed: _pickRange,
            child: Text(
              range == null
                  ? 'All dates'
                  : '${localizations.formatShortDate(range.start)} – ${localizations.formatShortDate(range.end)}',
            ),
          ),
          if (range != null)
            IconButton(
              tooltip: 'Clear date filter',
              onPressed: () => _changeFilter(() => _range = null),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      const SizedBox(height: 8),
    ];
  }

  Widget _filterSelect({
    required String label,
    required String? selected,
    required Map<String, String> options,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButton<String?>(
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
    );
  }

  Future<void> _openForm({
    FinanceTransaction? original,
    bool isTransfer = false,
  }) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_formOpen || _rangeOpen || lifecycle.isClosing) return;
    _formOpen = true;
    FocusScope.of(context).unfocus();
    try {
      final accountId = _filters.accountId;
      final source =
          isTransfer &&
              ref
                  .read(financeAccountNotifierProvider)
                  .activeAccounts
                  .any((account) => account.id == accountId)
          ? accountId
          : null;
      final saved = await Navigator.of(context).push<FinanceTransaction>(
        MaterialPageRoute(
          builder: (_) => isTransfer
              ? FinanceTransferFormScreen(sourceId: source, original: original)
              : FinanceTransactionFormScreen(
                  accountId: accountId,
                  original: original,
                ),
        ),
      );
      if (!mounted || lifecycle.isClosing || saved == null) return;
      setState(() {
        _cursor = null;
        _saveMessage = saved.isTransfer
            ? (original == null ? 'Transfer saved.' : 'Transfer updated.')
            : original == null
            ? 'Transaction saved.'
            : 'Transaction updated.';
      });
      ref.invalidate(
        financeTransactionHistoryProvider((filters: _filters, cursor: null)),
      );
      if (!saved.isTransfer) {
        ref.invalidate(financeTransactionSummaryProvider(_filters));
      }
      if (original == null ||
          original.accountId != saved.accountId ||
          original.destinationAccountId != saved.destinationAccountId ||
          (saved.isTransfer &&
              original.transactionDate != saved.transactionDate) ||
          original.amountPaise != saved.amountPaise) {
        final affected = {
          saved.accountId,
          if (original != null) original.accountId,
          ?saved.destinationAccountId,
          ?original?.destinationAccountId,
        };
        for (final accountId in affected) {
          ref.invalidate(financeCurrentBalanceProvider(accountId));
        }
      }
    } finally {
      _formOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = (filters: _filters, cursor: _cursor);
    final provider = financeTransactionHistoryProvider(request);
    final result = ref.watch(provider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((s) => s.accounts),
    );
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((s) => s.categories),
    );
    final accountNames = {
      for (final account in accounts)
        account.id: account.isArchived
            ? '${account.name} (archived)'
            : account.name,
    };
    final categoryNames = {
      for (final category in categories)
        category.id: category.isArchived
            ? '${category.name} (archived)'
            : category.name,
    };
    final colors = FinanceDashboardColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        actions: [
          PopupMenuButton<_AddTransactionAction>(
            tooltip: 'Add transaction',
            icon: const Icon(Icons.add),
            onSelected: (action) =>
                _openForm(isTransfer: action == _AddTransactionAction.transfer),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _AddTransactionAction.ordinary,
                child: Text('Add income or expense'),
              ),
              PopupMenuItem(
                value: _AddTransactionAction.transfer,
                child: Text('Transfer money'),
              ),
            ],
          ),
        ],
      ),
      backgroundColor: colors.page,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_saveMessage case final message?)
                  Semantics(liveRegion: true, child: Text(message)),
                if (widget.accountId != null)
                  Text(
                    accountNames[widget.accountId] ?? 'Selected account',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ..._buildFilters(context, accountNames, categoryNames),
                FinanceTransactionFigures(
                  filters: request.filters,
                  account: accounts
                      .where(
                        (account) => account.id == request.filters.accountId,
                      )
                      .firstOrNull,
                ),
                ...result.when(
                  skipLoadingOnRefresh: false,
                  loading: () => [
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading transactions',
                    ),
                  ],
                  error: (_, _) => [
                    const Text('Unable to load transactions.'),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => ref.invalidate(provider),
                        child: const Text('Retry'),
                      ),
                    ),
                  ],
                  data: (page) => [
                    if (page.entries.isEmpty)
                      const Text('No transactions found'),
                    for (final entry in page.entries)
                      _TransactionRow(
                        key: ValueKey(entry.id),
                        transaction: entry,
                        onEdit: () => _openForm(
                          original: entry,
                          isTransfer: entry.isTransfer,
                        ),
                        destination: entry.isTransfer
                            ? accountNames[entry.destinationAccountId] ??
                                  'Account unavailable'
                            : null,
                        scopedAccountId: request.filters.accountId,
                        account:
                            accountNames[entry.accountId] ??
                            'Account unavailable',
                        category:
                            categoryNames[entry.categoryId] ??
                            'Category unavailable',
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (_cursor != null)
                          TextButton(
                            onPressed: () => setState(() => _cursor = null),
                            child: const Text('First page'),
                          ),
                        if (page.next != null)
                          TextButton(
                            onPressed: () =>
                                setState(() => _cursor = page.next),
                            child: const Text('Next page'),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    super.key,
    required this.transaction,
    required this.account,
    required this.category,
    required this.onEdit,
    this.destination,
    this.scopedAccountId,
  });

  final FinanceTransaction transaction;
  final String account;
  final String category;
  final VoidCallback onEdit;
  final String? destination;
  final String? scopedAccountId;

  @override
  Widget build(BuildContext context) {
    final type = switch (transaction.type) {
      FinanceTransactionType.income => 'Income',
      FinanceTransactionType.expense => 'Expense',
      FinanceTransactionType.transfer =>
        scopedAccountId == null
            ? 'Transfer'
            : scopedAccountId == transaction.accountId
            ? 'Sent'
            : 'Received',
      _ => 'Transaction',
    };
    final date = MaterialLocalizations.of(
      context,
    ).formatShortDate(transaction.transactionDate.toLocal());
    final note = transaction.note;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$type · ${MoneyUtils.formatPaise(transaction.amountPaise)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: transaction.isTransfer
                      ? 'Edit transfer'
                      : 'Edit transaction',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            if (destination case final to?) ...[
              Text('From: $account'),
              Text('To: $to'),
            ] else ...[
              Text(account),
              Text(category),
            ],
            Text(date),
            if (note != null && note.isNotEmpty) Text(note),
          ],
        ),
      ),
    );
  }
}
