import 'package:flutter/material.dart';

/// Opening dates describe calendar days even when stored in UTC.
DateTime earliestCompletedDate(Iterable<DateTime> openingDates) {
  var first = DateTime(1);
  for (final opening in openingDates) {
    final day = DateUtils.dateOnly(opening);
    if (day.isAfter(first)) first = day;
  }
  return first;
}

Future<DateTime?> showFinanceCompletedDatePicker({
  required BuildContext context,
  required DateTime selected,
  required DateTime today,
  required DateTime first,
}) {
  final day = DateUtils.dateOnly(selected);
  return showDatePicker(
    context: context,
    useRootNavigator: false,
    initialDate: day.isBefore(first)
        ? first
        : day.isAfter(today)
        ? today
        : day,
    firstDate: first,
    lastDate: today,
    currentDate: today,
    cancelText: 'Cancel',
    errorInvalidText: 'Choose a day between the opening date and today.',
    builder: (context, child) {
      final theme = Theme.of(context);
      return Theme(
        data: theme.copyWith(
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            errorMaxLines: 3,
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
            ),
          ),
        ),
        child: child!,
      );
    },
  );
}

/// The Material picker applies lastDate to calendar taps and typed input.
/// A current month/year preset can extend beyond today's calendar day.
Future<DateTimeRange?> pickCompletedRange(
  BuildContext context,
  DateTime now,
  DateTimeRange? range,
) {
  final today = DateUtils.dateOnly(now.toLocal());
  DateTime cap(DateTime day) => day.isAfter(today) ? today : day;
  return showDateRangePicker(
    context: context,
    useRootNavigator: false,
    firstDate: DateTime(1),
    lastDate: today,
    currentDate: today,
    errorInvalidText: 'Choose today or earlier.',
    builder: (context, child) {
      final theme = Theme.of(context);
      return Theme(
        data: theme.copyWith(
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            errorMaxLines: 3,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 8,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        child: child!,
      );
    },
    initialDateRange: range == null
        ? null
        : DateTimeRange(start: cap(range.start), end: cap(range.end)),
  );
}
