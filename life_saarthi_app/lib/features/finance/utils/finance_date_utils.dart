abstract final class FinanceDateUtils {
  static final RegExp _datePattern = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');

  // Preserve calendar components, not the original instant.
  static DateTime dateOnly(DateTime value) {
    if (value.year < 1 || value.year > 9999) {
      throw ArgumentError('Finance date year must be between 1 and 9999.');
    }

    return DateTime.utc(value.year, value.month, value.day);
  }

  static DateTime localDate(DateTime instant) => dateOnly(instant.toLocal());

  // Month identifiers retain calendar fields, independently of the device zone.
  static DateTime monthStart(DateTime date) =>
      dateOnly(DateTime.utc(date.year, date.month));

  static DateTime localMidnight(DateTime calendarDate) =>
      DateTime(calendarDate.year, calendarDate.month, calendarDate.day);

  static ({DateTime fromInclusive, DateTime beforeExclusive}) localMonthBounds(
    DateTime month,
  ) => (
    fromInclusive: localMidnight(monthStart(month)),
    beforeExclusive: localMidnight(DateTime.utc(month.year, month.month + 1)),
  );

  static bool isAfterLocalToday(DateTime date, DateTime now) =>
      dateOnly(date).isAfter(localDate(now));

  static String encodeDate(DateTime value) {
    final date = dateOnly(value);

    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  static DateTime decodeDate(String value) {
    if (!_datePattern.hasMatch(value)) {
      throw const FormatException('Expected a date in YYYY-MM-DD format.');
    }

    final parts = value.split('-');

    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);

    if (year < 1 || year > 9999) {
      throw const FormatException('Invalid finance date year.');
    }

    final date = DateTime.utc(year, month, day);

    // Dart may normalize invalid dates automatically.
    // Reject them instead of silently changing the date.
    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Invalid calendar date.');
    }

    return date;
  }

  static int encodeTimestamp(DateTime value) {
    return value.toUtc().millisecondsSinceEpoch;
  }

  static DateTime decodeTimestamp(int value) {
    return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
  }
}
