import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_report_period.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_report_provider.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_period_controls.dart';
import '../widgets/finance_ui.dart';
import 'finance_transactions_screen.dart';

class FinanceReportsScreen extends ConsumerStatefulWidget {
  const FinanceReportsScreen({super.key});

  @override
  ConsumerState<FinanceReportsScreen> createState() =>
      _FinanceReportsScreenState();
}

class _FinanceReportsScreenState extends ConsumerState<FinanceReportsScreen> {
  late FinanceReportPeriod _period;
  String? _accountId;
  bool _openingRoute = false;

  DateTime get _today =>
      FinanceDateUtils.localDate(ref.read(financeTransactionClockProvider)());

  @override
  void initState() {
    super.initState();
    _period = FinanceReportPeriod.containing(FinancePeriodKind.month, _today);
  }

  Future<void> _viewTransactions() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_openingRoute || lifecycle.isClosing) return;
    setState(() => _openingRoute = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => FinanceTransactionsScreen(
            accountId: _accountId,
            initialDateRange: financePeriodRange(_period),
          ),
        ),
      );
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _openingRoute = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = (period: _period, accountId: _accountId);
    final provider = financeReportComparisonProvider(request);
    final result = ref.watch(provider);
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((state) => state.accounts),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Financial reports')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(FinanceSpacing.large),
              children: [
                FinanceSurface(
                  compact: true,
                  child: Column(
                    spacing: FinanceSpacing.small,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FinancePeriodControls(
                        period: _period,
                        enabled: !_openingRoute,
                        onChanged: (period) => setState(() => _period = period),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _accountId,
                        isExpanded: true,
                        hint: const Text('All accounts'),
                        decoration: financeFieldDecoration(
                          context,
                          'Account scope',
                          Icons.account_balance_wallet_outlined,
                        ),
                        items: [
                          const DropdownMenuItem(child: Text('All accounts')),
                          if (_accountId != null &&
                              !accounts.any(
                                (account) => account.id == _accountId,
                              ))
                            DropdownMenuItem(
                              value: _accountId,
                              child: const Text('Account unavailable'),
                            ),
                          for (final account in accounts)
                            DropdownMenuItem(
                              value: account.id,
                              child: Text(
                                account.isArchived
                                    ? '${account.name} (archived)'
                                    : account.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _openingRoute
                            ? null
                            : (value) => setState(() => _accountId = value),
                      ),
                      if (_accountId == null)
                        const Text('Includes archived accounts'),
                    ],
                  ),
                ),
                const SizedBox(height: FinanceSpacing.medium),
                ...result.when(
                  skipLoadingOnReload: true,
                  loading: () => [
                    const LinearProgressIndicator(
                      semanticsLabel: 'Loading report',
                    ),
                  ],
                  error: (_, _) => [
                    FinanceFeedback(
                      message: 'Could not load this report.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(provider),
                    ),
                  ],
                  data: (report) => report.current.accountCount == 0
                      ? [
                          Text(
                            _accountId == null
                                ? 'Create a Finance account to see its report.'
                                : 'This account is unavailable. Select another account.',
                          ),
                        ]
                      : [
                          _ReportFigures(comparison: report),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _openingRoute
                                  ? null
                                  : _viewTransactions,
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('View transactions'),
                            ),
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

class _ReportFigures extends StatelessWidget {
  const _ReportFigures({required this.comparison});

  final FinanceReportComparison comparison;

  String _money(BigInt? amount) =>
      amount == null ? 'Unavailable' : MoneyUtils.formatAggregatePaise(amount);

  String _percentage(BigInt amount) {
    final magnitude = amount.abs();
    final hundreds = BigInt.from(100);
    final fraction = (magnitude % hundreds).toString().padLeft(2, '0');
    return '${amount.isNegative ? '-' : ''}${magnitude ~/ hundreds}.$fraction%';
  }

  @override
  Widget build(BuildContext context) {
    final report = comparison.current;
    final theme = Theme.of(context);
    Widget line(String label, String value) => Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: FinanceSpacing.medium,
      children: [
        FinanceSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: FinanceSpacing.small,
            children: [
              Text('Closing balance', style: theme.textTheme.titleMedium),
              FinanceAmount(
                _money(report.closingBalancePaise),
                prominent: true,
              ),
              if (report.closingBalancePaise == null)
                Text(
                  // Cause-accurate: unsupported (legacy) entries and a
                  // derived balance beyond the supported amount range are
                  // distinct reasons; neither ever renders as a zero.
                  report.unsupportedEntries > 0
                      ? 'Legacy entries prevent full balance reconciliation.'
                      : 'The balance exceeds the supported amount range.',
                ),
              if (report.futureDatedEntries > 0)
                Text(
                  'Includes ${report.futureDatedEntries} future-dated ${report.futureDatedEntries == 1 ? 'entry' : 'entries'}.',
                ),
              if (report.entryCount == 0)
                Text(
                  report.accountId == null
                      ? 'No transactions in this period. Try another period.'
                      : 'No transactions for this account in this period. Change the account or period.',
                ),
              if (report.entryCount > 0 &&
                  report.unsupportedEntries == 0 &&
                  report.ordinarySurplusPaise == BigInt.zero)
                const Text(
                  'Activity recorded. Net income after expenses is zero.',
                ),
              line('Opening balance', _money(report.openingBalancePaise)),
              line('Opening capital', _money(report.openingCapitalPaise)),
              line('Income', _money(report.incomePaise)),
              line('Expenses', _money(report.expensePaise)),
              line('Incoming transfers', _money(report.incomingTransfersPaise)),
              line('Outgoing transfers', _money(report.outgoingTransfersPaise)),
              if (report.savingsRateHundredths case final rate?)
                line('Savings rate', _percentage(rate)),
            ],
          ),
        ),
        if (comparison.previous case final previous?)
          FinanceSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: FinanceSpacing.small,
              children: [
                Text('Previous period', style: theme.textTheme.titleMedium),
                Text(financePeriodLabel(context, previous.period)),
                line('Previous income', _money(previous.incomePaise)),
                line('Previous expenses', _money(previous.expensePaise)),
                line(
                  'Income change',
                  _money(report.incomePaise - previous.incomePaise),
                ),
                line(
                  'Expense change',
                  _money(report.expensePaise - previous.expensePaise),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
