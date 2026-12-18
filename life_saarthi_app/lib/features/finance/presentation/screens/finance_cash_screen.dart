import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_cash.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_cash_provider.dart';
import '../widgets/finance_ui.dart';
import 'finance_cash_counts_screen.dart';

class FinanceCashScreen extends ConsumerStatefulWidget {
  const FinanceCashScreen({super.key});
  @override
  ConsumerState<FinanceCashScreen> createState() => _CashState();
}

class _CashState extends ConsumerState<FinanceCashScreen> {
  final _value = TextEditingController();
  final _scroll = ScrollController();
  CashKind _kind = CashKind.note;
  CashDenomination? _original;
  bool _opening = false;
  Future<void> _openCounts() async {
    if (_opening || _busy || ref.read(userSessionLifecycleProvider).isClosing) {
      return;
    }
    _opening = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const FinanceCashCountsScreen()),
      );
    } finally {
      _opening = false;
    }
  }

  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _value.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _edit(CashDenomination? item) {
    setState(() {
      _original = item;
      _kind = item?.kind ?? CashKind.note;
      _value.text = item == null
          ? ''
          : MoneyUtils.toPlainRupees(item.valuePaise);
      _message = null;
    });
    _scroll.jumpTo(0);
  }

  Future<void> _submit({CashDenomination? remove}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing) return;
    final repo = ref.read(financeCashRepositoryProvider);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (remove != null) {
        final yes = await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (dialog) => ResponsiveAlertDialog(
            title: const Text('Remove denomination?'),
            content: Text(remove.label),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (yes != true || !mounted || lifecycle.isClosing) return;
        await repo.remove(remove);
      } else {
        final amount = MoneyUtils.parseRupees(_value.text, allowZero: false);
        await repo.save(_kind, amount, original: _original);
      }
      if (!mounted || lifecycle.isClosing) return;
      ref.invalidate(cashDenominationsProvider);
      if (remove == null || remove.id == _original?.id) _edit(null);
      _message = remove == null
          ? 'Denomination saved.'
          : 'Denomination removed.';
    } on FormatException {
      _message = 'Enter a positive amount with up to two decimal places.';
    } catch (_) {
      _message =
          'Could not save changes. Check for a duplicate or refresh the list.';
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(cashDenominationsProvider);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Cash tracker'),
          actions: [
            IconButton(
              tooltip: 'Refresh denominations',
              onPressed: _busy || rows.isLoading
                  ? null
                  : () => ref.invalidate(cashDenominationsProvider),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.calculate_outlined),
                    onPressed: _busy ? null : _openCounts,
                    label: const Text('Count cash and view history'),
                  ),
                  Text(
                    'Denominations',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text(
                    'Manage note and coin values. These do not change account balances.',
                  ),
                  const SizedBox(height: 12),
                  FinanceSurface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final kind in CashKind.values)
                              ChoiceChip(
                                label: Text(
                                  kind == CashKind.note ? 'Note' : 'Coin',
                                ),
                                selected: _kind == kind,
                                onSelected: _busy
                                    ? null
                                    : (_) => setState(() => _kind = kind),
                              ),
                          ],
                        ),
                        TextField(
                          controller: _value,
                          enabled: !_busy,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: financeFieldDecoration(
                            context,
                            'Face value (₹)',
                            Icons.currency_rupee,
                          ),
                        ),
                        if (_message case final msg?)
                          Semantics(liveRegion: true, child: Text(msg)),
                        FilledButton(
                          onPressed: _busy ? null : () => _submit(),
                          child: Text(
                            _original == null
                                ? 'Add denomination'
                                : 'Update denomination',
                          ),
                        ),
                        if (_original != null)
                          TextButton(
                            onPressed: _busy ? null : () => _edit(null),
                            child: const Text('Cancel edit'),
                          ),
                      ],
                    ),
                  ),
                  if (rows.isLoading)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading denominations',
                    ),
                  if (rows.hasError)
                    FinanceFeedback(
                      message: 'Cannot load denominations.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(cashDenominationsProvider),
                    )
                  else if (rows.value?.isEmpty == true)
                    const Text('No denominations yet.'),
                  for (final item in rows.value ?? const <CashDenomination>[])
                    Row(
                      children: [
                        Expanded(child: Text(item.label)),
                        IconButton(
                          tooltip: 'Edit ${item.label}',
                          onPressed: _busy ? null : () => _edit(item),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Remove ${item.label}',
                          onPressed: _busy ? null : () => _submit(remove: item),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
