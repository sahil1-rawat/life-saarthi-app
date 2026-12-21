import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_enums.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../providers/review_pilot.dart';

class ReviewPilotScreen extends ConsumerStatefulWidget {
  const ReviewPilotScreen({super.key});
  @override
  ConsumerState<ReviewPilotScreen> createState() => _ReviewPilotScreenState();
}

class _ReviewPilotScreenState extends ConsumerState<ReviewPilotScreen>
    with WidgetsBindingObserver {
  late String source;
  bool granted = false,
      connected = false,
      trusted = false,
      consent = false,
      busy = false;
  String? feedback;
  int check = 0;
  @override
  void initState() {
    super.initState();
    source =
        ref.read(reviewPilotProvider.notifier).source ??
        reviewSources.keys.first;
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final request = ++check;
    Map<String, dynamic>? status;
    try {
      status = await ReviewPilot.control.invokeMapMethod<String, dynamic>(
        'status',
        {'source': source},
      );
    } on PlatformException {
      status = null;
    } on MissingPluginException {
      status = null;
    }
    if (!mounted ||
        request != check ||
        ref.read(userSessionLifecycleProvider).isClosing) {
      return;
    }
    final pilot = ref.read(reviewPilotProvider.notifier);
    if (pilot.active &&
        (status?['granted'] != true ||
            status?['connected'] != true ||
            status?['trusted'] != true)) {
      pilot.stop();
    }
    setState(() {
      granted = status?['granted'] == true;
      connected = status?['connected'] == true;
      trusted = status?['trusted'] == true;
    });
  }

  Future<void> _activate() async {
    if (busy || !consent) return;
    setState(() => busy = true);
    try {
      if (!granted) {
        final opened = await ReviewPilot.control.invokeMethod<bool>('settings');
        if (!mounted) return;
        setState(
          () => feedback = opened == true
              ? null
              : 'Notification access settings are unavailable.',
        );
      } else {
        final ok = await ref.read(reviewPilotProvider.notifier).start(source);
        if (!mounted) return;
        setState(
          () => feedback = ok
              ? null
              : 'Access or source verification changed. Refresh status.',
        );
      }
    } on PlatformException {
      if (mounted) {
        setState(() => feedback = 'Notification access is unavailable.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _compare(ReviewItem item) async {
    if (busy || item.account == null) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    final t = item.alert.time.toLocal();
    setState(() => busy = true);
    try {
      final page = await ref
          .read(financeTransactionRepositoryProvider)
          .getHistory(
            accountId: item.account,
            type: item.alert.credit
                ? FinanceTransactionType.income
                : FinanceTransactionType.expense,
            fromInclusive: DateTime(t.year, t.month, t.day),
            beforeExclusive: DateTime(t.year, t.month, t.day + 1),
            limit: 100,
          );
      if (!mounted || lifecycle.isClosing) return;
      final matches = page.entries
          .where((e) => e.amountPaise == item.alert.paise)
          .toList();
      final selected = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Compare existing entries'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                matches.isEmpty
                    ? 'No matching amount in the first 100 entries for this account, direction and day.'
                    : 'Select only an entry you recognize. This marks the alert as already recorded for this session.',
              ),
            ),
            for (final match in matches)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, match.id),
                child: Text(
                  '${MoneyUtils.formatPaise(match.amountPaise)} · ${match.transactionDate.toLocal()}\n${match.note ?? match.id}',
                ),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep for review'),
            ),
          ],
        ),
      );
      if (mounted && !lifecycle.isClosing && selected != null) {
        ref
            .read(reviewPilotProvider.notifier)
            .mark(item.alert.id, ReviewStatus.recorded, ledgerId: selected);
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => feedback = 'Could not read Finance history. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(reviewPilotProvider);
    final pilot = ref.read(reviewPilotProvider.notifier);
    final accounts = ref
        .watch(financeAccountNotifierProvider.select((s) => s.accounts))
        .where((a) => !a.isArchived)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Automatic tracking')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Review-only Android pilot',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Android grants access to notifications across apps. While your session is active, including in the background, this pilot checks only the source you select. Amount, direction, masked account, reference, time and counterparty stay in memory on this device. Nothing is posted to Finance. Signing out or restarting clears the inbox.',
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: source,
              items: [
                for (final entry in reviewSources.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: pilot.active || busy
                  ? null
                  : (v) {
                      if (v == null) return;
                      setState(() {
                        source = v;
                        trusted = false;
                        consent = false;
                        feedback = null;
                      });
                      _refresh();
                    },
            ),
            Text(
              'Notification access: ${granted ? "granted" : "off"} · Listener: ${connected ? "connected" : "disconnected"}',
            ),
            Text(
              trusted
                  ? 'Installed source identity verified. Alert formats are under review.'
                  : 'Source unavailable or publisher certificate unverified for this build.',
            ),
            if (!pilot.active)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: consent,
                onChanged: (v) => setState(() => consent = v ?? false),
                title: Text(
                  'Allow local review of notifications from ${reviewSources[source]}',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (pilot.active)
                  OutlinedButton(
                    onPressed: pilot.stop,
                    child: const Text('Stop detection'),
                  )
                else
                  FilledButton(
                    onPressed:
                        !pilot.synthetic &&
                            consent &&
                            trusted &&
                            !busy &&
                            (!granted || connected)
                        ? _activate
                        : null,
                    child: Text(
                      granted ? 'Start detection' : 'Open notification access',
                    ),
                  ),
                TextButton(
                  onPressed: _refresh,
                  child: const Text('Refresh status'),
                ),
                if (granted)
                  TextButton(
                    onPressed: () async {
                      try {
                        await ReviewPilot.control.invokeMethod<bool>(
                          'settings',
                        );
                      } on PlatformException {
                        if (mounted) {
                          setState(() => feedback = 'Settings unavailable.');
                        }
                      }
                    },
                    child: const Text('Manage Android access'),
                  ),
                if (items.isNotEmpty || pilot.active)
                  TextButton(
                    onPressed: () {
                      pilot.clear();
                      setState(() => consent = false);
                    },
                    child: const Text('Stop and clear inbox'),
                  ),
              ],
            ),
            if (feedback != null) Text(feedback!),
            if (pilot.clipped)
              const Text('Inbox capacity reached. Some alerts were skipped.'),
            if (items.isEmpty && !pilot.active)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        try {
                          await pilot.preview(source);
                        } on PlatformException {
                          if (mounted) {
                            setState(() => feedback = 'Sample unavailable.');
                          }
                        } finally {
                          if (mounted) setState(() => busy = false);
                        }
                      },
                child: const Text('Try synthetic alerts'),
              ),
            if (pilot.synthetic)
              const Text(
                'Synthetic examples. Clear the inbox before starting live detection.',
              ),
            const Divider(),
            Semantics(
              header: true,
              child: Text(
                'Detected transactions',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (items.isEmpty)
              const Text(
                'No alerts to review. Manual entry is available in Finance.',
              ),
            for (final item in items)
              Card(
                key: ValueKey(item.alert.id),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${MoneyUtils.formatPaise(item.alert.paise)} · ${item.alert.action}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${reviewSources[item.alert.source]} · ${item.status == ReviewStatus.reviewRequired ? "review required" : item.status.name}',
                      ),
                      Text(
                        '${item.alert.eventTime == null ? "Notification time" : "Transaction time"}: ${item.alert.time.toLocal()}',
                      ),
                      if (item.alert.suffix != null)
                        Text('Account ending ${item.alert.suffix}'),
                      if (item.alert.party != null) Text(item.alert.party!),
                      if (item.alert.reference != null)
                        Text('Reference ${item.alert.reference}'),
                      if (item.status != ReviewStatus.ignored &&
                          item.status != ReviewStatus.recorded) ...[
                        DropdownButton<String>(
                          isExpanded: true,
                          hint: const Text('Choose Finance account'),
                          value: accounts.any((a) => a.id == item.account)
                              ? item.account
                              : null,
                          items: [
                            for (final a in accounts)
                              DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (id) {
                            if (id == null) return;
                            final suffix = item.alert.suffix;
                            final eligible = accounts.where(
                              (a) =>
                                  suffix != null && a.lastFourDigits == suffix,
                            );
                            pilot.mapAccount(
                              item.alert.id,
                              id,
                              reuse:
                                  eligible.length == 1 &&
                                  eligible.first.id == id,
                            );
                          },
                        ),
                        Wrap(
                          children: [
                            if (!pilot.synthetic &&
                                item.alert.ordinary &&
                                accounts.any((a) => a.id == item.account))
                              TextButton(
                                onPressed: busy ? null : () => _compare(item),
                                child: const Text('Compare Finance history'),
                              ),
                            TextButton(
                              onPressed: () => pilot.mark(
                                item.alert.id,
                                ReviewStatus.ignored,
                              ),
                              child: const Text('Ignore'),
                            ),
                          ],
                        ),
                      ] else
                        TextButton(
                          onPressed: () => pilot.mark(
                            item.alert.id,
                            ReviewStatus.reviewRequired,
                          ),
                          child: const Text('Return to review'),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
