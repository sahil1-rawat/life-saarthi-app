import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/utils/finance_date_utils.dart';

void main() {
  test(
    'day, Monday-start week, month and year build half-open local windows',
    () {
      final date = DateTime(2027, 1, 1, 17, 30);
      for (final (kind, first, last, exclusive) in [
        (
          FinancePeriodKind.day,
          DateTime.utc(2027, 1, 1),
          DateTime.utc(2027, 1, 1),
          DateTime(2027, 1, 2),
        ),
        (
          FinancePeriodKind.week,
          DateTime.utc(2026, 12, 28),
          DateTime.utc(2027, 1, 3),
          DateTime(2027, 1, 4),
        ),
        (
          FinancePeriodKind.month,
          DateTime.utc(2027, 1),
          DateTime.utc(2027, 1, 31),
          DateTime(2027, 2),
        ),
        (
          FinancePeriodKind.year,
          DateTime.utc(2027),
          DateTime.utc(2027, 12, 31),
          DateTime(2028),
        ),
      ]) {
        final period = FinanceReportPeriod.containing(kind, date);
        expect(period.firstDate, first);
        expect(period.lastDate, last);
        expect(
          period.fromInclusive,
          DateTime(first.year, first.month, first.day),
        );
        expect(period.beforeExclusive, exclusive);
        expect(period.previous!.beforeExclusive, period.fromInclusive);
      }
    },
  );

  test(
    'leap months and month comparisons use the same bounds as budgets and history',
    () {
      final leap = FinanceReportPeriod.containing(
        FinancePeriodKind.month,
        DateTime(2028, 2, 1),
      );
      final bounds = FinanceDateUtils.localMonthBounds(DateTime.utc(2028, 2));
      expect(leap.lastDate, DateTime.utc(2028, 2, 29));
      expect(leap.fromInclusive, bounds.fromInclusive);
      expect(leap.beforeExclusive, bounds.beforeExclusive);
      expect(leap.previous!.lastDate, DateTime.utc(2028, 1, 31));
      final query = FinanceSchema.transactionDateBounds(
        fromInclusive: leap.fromInclusive,
        beforeExclusive: leap.beforeExclusive,
      );
      expect(query.conditions, [
        'transaction_date_ms >= ?',
        'transaction_date_ms < ?',
      ]);
      expect(query.arguments, [
        DateTime(2028, 2).millisecondsSinceEpoch,
        DateTime(2028, 3).millisecondsSinceEpoch,
      ]);
    },
  );

  test(
    'custom windows preserve local midnights and compare the same number of civil dates',
    () {
      final period = FinanceReportPeriod.custom(
        DateTime(2027, 3, 13),
        DateTime(2027, 3, 15),
      );
      expect(period.fromInclusive, DateTime(2027, 3, 13));
      expect(period.beforeExclusive, DateTime(2027, 3, 16));
      expect(period.previous!.firstDate, DateTime.utc(2027, 3, 10));
      expect(period.previous!.lastDate, DateTime.utc(2027, 3, 12));
      expect(
        period,
        FinanceReportPeriod.custom(
          DateTime(2027, 3, 13, 10),
          DateTime(2027, 3, 15, 17),
        ),
      );
      expect(
        FinanceReportPeriod.custom(
          DateTime(2027, 3, 13),
          DateTime(2027, 3, 13),
        ).lastDate,
        DateTime.utc(2027, 3, 13),
      );
      expect(
        () => FinanceReportPeriod.custom(
          DateTime(2027, 3, 15),
          DateTime(2027, 3, 13),
        ),
        throwsArgumentError,
      );
      expect(
        FinanceReportPeriod.containing(
          FinancePeriodKind.year,
          DateTime(1),
        ).previous,
        isNull,
      );
    },
  );
}
