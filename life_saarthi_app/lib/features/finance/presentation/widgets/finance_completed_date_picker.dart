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
