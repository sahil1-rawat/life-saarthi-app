import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_savings_goal.dart';
import '../../data/repositories/finance_savings_repository.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_savings_provider.dart';
import '../widgets/finance_ui.dart';
import 'finance_savings_draft_screen.dart';

class FinanceSavingsGoalsScreen extends ConsumerStatefulWidget {
  const FinanceSavingsGoalsScreen({super.key});

  @override
  ConsumerState<FinanceSavingsGoalsScreen> createState() =>
      _FinanceSavingsGoalsScreenState();
}

class _FinanceSavingsGoalsScreenState
    extends ConsumerState<FinanceSavingsGoalsScreen> {
  bool _opening = false;
  String? _feedback;

  Future<void> _open({String? id}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_opening || lifecycle.isClosing) return;
    setState(() => _opening = true);
    try {
      if (id == null) {
        final saved = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const FinanceSavingsDraftScreen.goal(),
          ),
        );
        if (saved == true && mounted && !lifecycle.isClosing) {
          setState(() => _feedback = 'Savings goal added.');
          ref.invalidate(financeSavingsGoalsProvider);
        }
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => _SavingsGoalDetails(id: id)),
        );
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(financeSavingsGoalsProvider);
    final goals = result.value ?? const [];
    final active = goals.where((entry) => !entry.goal.isArchived);
    final archived = goals.where((entry) => entry.goal.isArchived);

    Widget card(FinanceSavingsProgress progress) => FinanceSurface(
      key: ValueKey(progress.goal.id),
      compact: true,
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(progress.goal.name),
          subtitle: Text('${_money(progress.allocatedPaise)} allocated'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _opening ? null : () => _open(id: progress.goal.id),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Savings goals')),
      body: _SavingsContent(
        children: [
          Text(savingsScope, style: Theme.of(context).textTheme.titleMedium),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _opening ? null : () => _open(),
              icon: const Icon(Icons.add),
              label: const Text('Add goal'),
            ),
          ),
          const Text(savingsScopeDescription),
          if (_feedback case final message?) FinanceFeedback(message: message),
          if (result.hasError)
            FinanceFeedback(
              message: 'Could not load savings goals.',
              actionLabel: 'Retry',
              onAction: () => ref.invalidate(financeSavingsGoalsProvider),
            )
          else if (result.isLoading && !result.hasValue)
            const LinearProgressIndicator(
              semanticsLabel: 'Loading savings goals',
            )
          else if (goals.isEmpty)
            const Text('No savings goals yet.'),
          for (final progress in active) card(progress),
          if (archived.isNotEmpty) ...[
            Semantics(
              header: true,
              child: Text(
                'Archived goals',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final progress in archived) card(progress),
          ],
        ],
      ),
    );
  }
}

class _SavingsGoalDetails extends ConsumerStatefulWidget {
  const _SavingsGoalDetails({required this.id});

  final String id;

  @override
  ConsumerState<_SavingsGoalDetails> createState() =>
      _SavingsGoalDetailsState();
}

class _SavingsGoalDetailsState extends ConsumerState<_SavingsGoalDetails> {
  List<FinanceSavingsEvent> _events = const [];
  FinanceSavingsCursor? _cursor;
  bool _busy = false;
  bool _loading = true;
  bool _historyError = false;
  bool _retryAppend = false;
  int _historyRequest = 0;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHistory());
  }

  Future<void> _loadHistory({bool append = false}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || (append && (_cursor == null || _loading))) {
      return;
    }
    final request = ++_historyRequest;
    final cursor = append ? _cursor : null;
    setState(() {
      _loading = true;
      _historyError = false;
    });
    try {
      final page = await ref
          .read(financeSavingsRepositoryProvider)
          .getEvents(widget.id, after: cursor);
      if (!mounted || lifecycle.isClosing || request != _historyRequest) return;
      setState(() {
        _events = append ? [..._events, ...page.entries] : page.entries;
        _cursor = page.next;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || lifecycle.isClosing || request != _historyRequest) return;
      setState(() {
        _loading = false;
        _historyError = true;
        _retryAppend = append;
      });
    }
  }

  void _refreshProgress() {
    ref.invalidate(financeSavingsGoalsProvider);
    ref.invalidate(financeSavingsProgressProvider(widget.id));
  }

  Future<void> _openForm(FinanceSavingsGoal goal, {required bool event}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing) return;
    setState(() => _busy = true);
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => event
              ? FinanceSavingsDraftScreen.event(goal)
              : FinanceSavingsDraftScreen.goal(original: goal),
        ),
      );
      if (saved != true || !mounted || lifecycle.isClosing) return;
      setState(
        () => _feedback = event
            ? 'Savings event recorded.'
            : 'Savings goal updated.',
      );
      _refreshProgress();
      if (event) unawaited(_loadHistory());
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _busy = false);
    }
  }

  Future<void> _archive(FinanceSavingsGoal goal) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: const Text('Archive this goal?'),
          content: const Text(
            'Its allocation history will remain available. Archived goals are read-only.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Archive'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || lifecycle.isClosing) return;
      await ref
          .read(financeSavingsRepositoryProvider)
          .archiveGoal(goal.id, expectedUpdatedAt: goal.updatedAt);
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _feedback = 'Savings goal archived.');
      _refreshProgress();
    } on FinanceSavingsError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() => _feedback = savingsErrorMessage(error));
      _refreshProgress();
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(
          () => _feedback = 'Could not archive the savings goal. Try again.',
        );
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = financeSavingsProgressProvider(widget.id);
    final result = ref.watch(provider);
    final progress = result.value;
    final enabled = !_busy && !result.isLoading && !result.hasError;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Savings goal')),
        body: _SavingsContent(
          children: [
            const Text(savingsScopeDescription),
            if (_feedback case final message?)
              FinanceFeedback(message: message),
            if (result.hasError)
              FinanceFeedback(
                message: 'Could not load the latest goal progress.',
                actionLabel: 'Retry progress',
                onAction: () => ref.invalidate(provider),
              )
            else if (result.isLoading && !result.hasValue)
              const LinearProgressIndicator(
                semanticsLabel: 'Loading goal progress',
              ),
            if (progress != null) ...[
              FinanceSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: FinanceSpacing.small,
                  children: [
                    Text(progress.goal.name, style: theme.textTheme.titleLarge),
                    Text(
                      _money(progress.allocatedPaise),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const Text('Allocated'),
                    Text(
                      'Target ${_money(BigInt.from(progress.goal.targetPaise))}',
                    ),
                    Text('Remaining ${_money(progress.remainingPaise)}'),
                    if (progress.goal.targetDate case final date?)
                      Text(
                        'Target date ${MaterialLocalizations.of(context).formatMediumDate(date)}',
                      ),
                    if (progress.goal.isArchived)
                      const Text('Archived · Read-only'),
                  ],
                ),
              ),
              if (!progress.goal.isArchived)
                Wrap(
                  spacing: FinanceSpacing.small,
                  runSpacing: FinanceSpacing.small,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: enabled
                          ? () => _openForm(progress.goal, event: true)
                          : null,
                      icon: const Icon(Icons.add),
                      label: const Text('Record event'),
                    ),
                    TextButton(
                      onPressed: enabled
                          ? () => _openForm(progress.goal, event: false)
                          : null,
                      child: const Text('Edit goal'),
                    ),
                    TextButton(
                      onPressed: enabled ? () => _archive(progress.goal) : null,
                      child: const Text('Archive goal'),
                    ),
                  ],
                ),
            ],
            Semantics(
              header: true,
              child: Text(
                'Allocation history',
                style: theme.textTheme.titleMedium,
              ),
            ),

            for (final event in _events)
              FinanceSurface(
                compact: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: FinanceSpacing.small,
                  children: [
                    Text(
                      '${savingsEventLabel(event.type)}  ${event.deltaPaise > 0 ? '+' : ''}${_money(BigInt.from(event.deltaPaise))}',
                    ),
                    Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatMediumDate(event.recordedAt.toLocal()),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            if (_historyError)
              FinanceFeedback(
                message: 'Could not load allocation history.',
                actionLabel: 'Retry history',
                onAction: () => _loadHistory(append: _retryAppend),
              )
            else if (_loading)
              const LinearProgressIndicator(
                semanticsLabel: 'Loading allocation history',
              )
            else if (_events.isEmpty)
              const Text('No allocation events yet.'),
            if (_cursor != null && !_historyError)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _loading ? null : () => _loadHistory(append: true),
                  child: const Text('Load older events'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _money(BigInt paise) => MoneyUtils.formatAggregatePaise(paise);

class _SavingsContent extends StatelessWidget {
  const _SavingsContent({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView.separated(
          padding: const EdgeInsets.all(FinanceSpacing.large),
          itemCount: children.length,
          itemBuilder: (_, index) => children[index],
          separatorBuilder: (_, _) =>
              const SizedBox(height: FinanceSpacing.small),
        ),
      ),
    ),
  );
}
