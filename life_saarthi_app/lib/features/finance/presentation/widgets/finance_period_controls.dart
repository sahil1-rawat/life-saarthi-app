import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_report_period.dart';
import '../../utils/finance_date_utils.dart';
import '../providers/finance_transaction_repository_provider.dart';
import 'finance_completed_date_picker.dart';
import 'finance_ui.dart';

DateTimeRange financePeriodRange(FinanceReportPeriod period) => DateTimeRange(
  start: period.fromInclusive,
  end: FinanceDateUtils.localMidnight(period.lastDate),
);

String financePeriodLabel(BuildContext context, FinanceReportPeriod period) {
  final format = MaterialLocalizations.of(context);
  return switch (period.kind) {
    FinancePeriodKind.day => format.formatShortDate(period.firstDate),
    FinancePeriodKind.month => format.formatMonthYear(period.firstDate),
    FinancePeriodKind.year => period.firstDate.year.toString(),
    FinancePeriodKind.week || FinancePeriodKind.custom =>
      '${format.formatShortDate(period.firstDate)} – ${format.formatShortDate(period.lastDate)}',
  };
}

class FinancePeriodControls extends ConsumerStatefulWidget {
  const FinancePeriodControls({
    super.key,
    required this.period,
    required this.onChanged,
    this.enabled = true,
  });

  final FinanceReportPeriod period;
  final ValueChanged<FinanceReportPeriod> onChanged;
  final bool enabled;

  @override
  ConsumerState<FinancePeriodControls> createState() =>
      _FinancePeriodControlsState();
}

class _FinancePeriodControlsState extends ConsumerState<FinancePeriodControls> {
  bool _picking = false;

  Future<void> _selectKind(FinancePeriodKind kind) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_picking || !widget.enabled || lifecycle.isClosing) return;
    final period = widget.period;
    if (kind != FinancePeriodKind.custom) {
      final today = FinanceDateUtils.localDate(
        ref.read(financeTransactionClockProvider)(),
      );
      final includesToday =
          !today.isBefore(period.firstDate) && !today.isAfter(period.lastDate);
      widget.onChanged(
        FinanceReportPeriod.containing(
          kind,
          includesToday ? today : period.firstDate,
        ),
      );
      return;
    }
    setState(() => _picking = true);
    try {
      final range = await pickCompletedRange(
        context,
        ref.read(financeTransactionClockProvider)(),
        financePeriodRange(period),
      );
      if (range != null && mounted && !lifecycle.isClosing) {
        widget.onChanged(FinanceReportPeriod.custom(range.start, range.end));
      }
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _picking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final period = widget.period;
    final previous = period.previous;
    final next = period.next;
    final today = FinanceDateUtils.localDate(
      ref.watch(financeTransactionClockProvider)(),
    );
    final canAdvance =
        next != null &&
        !(next.kind == FinancePeriodKind.custom
                ? next.lastDate
                : next.firstDate)
            .isAfter(today);
    final enabled = widget.enabled && !_picking;
    return Column(
      spacing: FinanceSpacing.small,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: FinanceSpacing.small,
          runSpacing: 4,
          children: [
            for (final (kind, label) in const [
              (FinancePeriodKind.day, 'Day'),
              (FinancePeriodKind.week, 'Week'),
              (FinancePeriodKind.month, 'Month'),
              (FinancePeriodKind.year, 'Year'),
              (FinancePeriodKind.custom, 'Custom'),
            ])
              ChoiceChip(
                showCheckmark: false,
                label: Text(label),
                selected: period.kind == kind,
                onSelected: enabled ? (_) => _selectKind(kind) : null,
              ),
          ],
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous period',
              onPressed: enabled && previous != null
                  ? () => widget.onChanged(previous)
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  financePeriodLabel(context, period),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next period',
              onPressed: enabled && canAdvance
                  ? () => widget.onChanged(next)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    );
  }
}
