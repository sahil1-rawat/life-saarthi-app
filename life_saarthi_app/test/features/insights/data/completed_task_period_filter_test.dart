import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/insights/data/models/insights_period.dart';
import 'package:life_saarthi_app/features/insights/data/utils/completed_task_period_filter.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';

void main() {
  final now = DateTime(2026, 6, 13, 12);
  Task task(
    String id,
    DateTime? completedAt, {
    TaskStatus status = TaskStatus.completed,
  }) => Task(
    id: id,
    title: id,
    priority: TaskPriority.medium,
    status: status,
    createdAt: DateTime(2025, 1, 1),
    completedAt: completedAt,
  );

  for (final (period, start) in [
    (InsightsPeriod.sevenDays, DateTime(2026, 6, 7)),
    (InsightsPeriod.thirtyDays, DateTime(2026, 5, 15)),
    (InsightsPeriod.allTime, DateTime(2025, 7, 1)),
  ]) {
    test(
      '${period.label} uses inclusive local start and excludes tomorrow',
      () {
        final result = CompletedTaskPeriodFilter.filter(
          [
            task(
              'before start',
              start.subtract(const Duration(milliseconds: 1)),
            ),
            task('start', start.toUtc()),
            task('end of today', DateTime(2026, 6, 13, 23, 59)),
            task('tomorrow', DateTime(2026, 6, 14)),
            task('missing completion', null),
            task('still pending', start, status: TaskStatus.pending),
          ],
          period,
          now: now,
        );
        expect(result.map((item) => item.id), ['start', 'end of today']);
      },
    );
  }
}
