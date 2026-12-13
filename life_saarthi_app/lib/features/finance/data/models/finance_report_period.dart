import '../../utils/finance_date_utils.dart';

enum FinancePeriodKind { day, week, month, year, custom }

/// Period boundaries are civil dates. Query bounds convert each to local
/// midnight independently, so a day can span fewer or more than 24 hours.
class FinanceReportPeriod {
  const FinanceReportPeriod._(this.kind, this.firstDate, this._afterLastDate);

  final FinancePeriodKind kind;
  final DateTime firstDate;
  final DateTime _afterLastDate;

  DateTime get lastDate => _afterLastDate.subtract(const Duration(days: 1));
  DateTime get fromInclusive => FinanceDateUtils.localMidnight(firstDate);
  DateTime get beforeExclusive =>
      FinanceDateUtils.localMidnight(_afterLastDate);

  factory FinanceReportPeriod.containing(
    FinancePeriodKind kind,
    DateTime date,
  ) {
    final day = FinanceDateUtils.dateOnly(date);
    final weekStart = day.subtract(
      Duration(days: day.weekday - DateTime.monday),
    );
    final (start, end) = switch (kind) {
      FinancePeriodKind.day => (day, day.add(const Duration(days: 1))),
      FinancePeriodKind.week => (
        weekStart,
        weekStart.add(const Duration(days: 7)),
      ),
      FinancePeriodKind.month => (
        FinanceDateUtils.monthStart(day),
        DateTime.utc(day.year, day.month + 1),
      ),
      FinancePeriodKind.year => (
        DateTime.utc(day.year),
        DateTime.utc(day.year + 1),
      ),
      FinancePeriodKind.custom => throw ArgumentError(
        'Choose both custom report dates.',
      ),
    };
    return FinanceReportPeriod._(kind, start, end);
  }

  factory FinanceReportPeriod.custom(DateTime first, DateTime last) {
    final start = FinanceDateUtils.dateOnly(first);
    final end = FinanceDateUtils.dateOnly(last);
    if (start.isAfter(end)) {
      throw ArgumentError('The end date must be on or after the start date.');
    }
    return FinanceReportPeriod._(
      FinancePeriodKind.custom,
      start,
      end.add(const Duration(days: 1)),
    );
  }

  FinanceReportPeriod? get previous {
    if (kind == FinancePeriodKind.custom) {
      final length = _afterLastDate.difference(firstDate);
      final previousStart = firstDate.subtract(length);
      if (previousStart.year < 1) return null;
      return FinanceReportPeriod._(kind, previousStart, firstDate);
    }
    final dayBefore = firstDate.subtract(const Duration(days: 1));
    return dayBefore.year < 1
        ? null
        : FinanceReportPeriod.containing(kind, dayBefore);
  }

  FinanceReportPeriod? get next {
    if (_afterLastDate.year > 9999) return null;
    if (kind == FinancePeriodKind.custom) {
      final length = _afterLastDate.difference(firstDate);
      final nextEnd = _afterLastDate.add(length);
      if (nextEnd.subtract(const Duration(days: 1)).year > 9999) {
        return null;
      }
      return FinanceReportPeriod._(kind, _afterLastDate, nextEnd);
    }
    return FinanceReportPeriod.containing(kind, _afterLastDate);
  }

  @override
  bool operator ==(Object other) =>
      other is FinanceReportPeriod &&
      other.kind == kind &&
      other.firstDate == firstDate &&
      other._afterLastDate == _afterLastDate;

  @override
  int get hashCode => Object.hash(kind, firstDate, _afterLastDate);
}

/// A null account includes every recorded account, including archived history.
typedef FinanceReportRequest = ({
  FinanceReportPeriod period,
  String? accountId,
});
