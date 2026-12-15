import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/features/insights/data/models/completion_trend_calculator.dart';
import 'package:life_saarthi_app/features/insights/data/models/insights_period.dart';
import 'package:life_saarthi_app/features/insights/data/models/overdue_analysis_calculator.dart';
import 'package:life_saarthi_app/features/insights/data/models/priority_breakdown_calculator.dart';
import 'package:life_saarthi_app/features/insights/data/models/productivity_summary_calculator.dart';
import 'package:life_saarthi_app/features/insights/data/utils/insights_task_filter.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/completion_trend_card.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insights_empty_state.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/insights_error_state.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/overdue_analysis_card.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/priority_breakdown_card.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/productivity_consistency_card.dart';
import 'package:life_saarthi_app/features/insights/presentation/widgets/productivity_summary_card.dart';
import 'package:life_saarthi_app/features/insights/providers/insights_period_provider.dart';
import 'package:life_saarthi_app/features/insights/providers/productivity_consistency_provider.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/utils/task_statistics_calculator.dart';

import '../providers/weekly_productivity_provider.dart';
import 'widgets/insight_card.dart';
import 'widgets/weekly_productivity_chart.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weeklyProductivity = ref.watch(weeklyProductivityProvider);
    final summary = ProductivitySummaryCalculator.calculate(weeklyProductivity);
    final selectedPeriod = ref.watch(insightsPeriodProvider);
    final taskState = ref.watch(taskNotifierProvider);
    final tasks = taskState.when(
      data: (tasks) => tasks,
      loading: () => <Task>[],
      error: (_, _) => <Task>[],
    );
    final filteredTasks = InsightsTaskFilter.filter(tasks, selectedPeriod);
    final statistics = TaskStatisticsCalculator.calculate(filteredTasks);
    final priorityBreakdown = PriorityBreakdownCalculator.calculate(
      filteredTasks,
    );
    final consistency = ref.watch(productivityConsistencyProvider);
    final overdueAnalysis = OverdueAnalysisCalculator.calculate(tasks);
    final completionTrend = CompletionTrendCalculator.calculate(
      weeklyProductivity,
      period: selectedPeriod,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: SafeArea(
        top: false,
        // QA-C02: four distinct states. The error branch is checked FIRST:
        // riverpod 3.4.3 emits a build failure as a composite state that
        // keeps isLoading true alongside the error, so checking isLoading
        // first would mask the error with the spinner forever. The branch
        // renders only when the read failed and no previously loaded data
        // exists; a refresh failure with valid data keeps the populated
        // view because TaskNotifier preserves the last valid snapshot.
        child: taskState.hasError && !taskState.hasValue
            ? InsightsErrorState(
                onRetry: () =>
                    ref.read(taskNotifierProvider.notifier).refreshTasks(),
              )
            : taskState.isLoading && !taskState.hasValue
            ? const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading insights',
                ),
              )
            : tasks.isEmpty
            ? InsightsEmptyState()
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<InsightsPeriod>(
                    initialValue: selectedPeriod,
                    isExpanded: true,
                    itemHeight: null,
                    decoration: const InputDecoration(
                      labelText: 'Time Period',
                      border: OutlineInputBorder(),
                    ),
                    items: InsightsPeriod.values.map((period) {
                      return DropdownMenuItem(
                        value: period,
                        child: Text(period.label),
                      );
                    }).toList(),
                    onChanged: (period) {
                      if (period == null) {
                        return;
                      }

                      ref.read(insightsPeriodProvider.notifier).state = period;
                    },
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        InsightCard(
                          icon: Icons.task_alt,
                          label: 'Total Tasks',
                          value: statistics.total.toString(),
                        ),
                        InsightCard(
                          icon: Icons.check_circle_outline,
                          label: 'Completed',
                          value: statistics.completed.toString(),
                        ),
                        InsightCard(
                          icon: Icons.pending_actions_outlined,
                          label: 'Pending',
                          value: statistics.pending.toString(),
                        ),
                        InsightCard(
                          icon: Icons.warning_amber_rounded,
                          label: 'Overdue',
                          value: overdueAnalysis.totalOverdue.toString(),
                        ),
                      ];

                      final useColumns =
                          constraints.maxWidth >= 272 &&
                          MediaQuery.textScalerOf(context).scale(16) <= 22;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: useColumns
                            ? [
                                for (var i = 0; i < cards.length; i += 2)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 12,
                                    children: [
                                      Expanded(child: cards[i]),
                                      Expanded(child: cards[i + 1]),
                                    ],
                                  ),
                              ]
                            : cards,
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  InsightCard(
                    icon: Icons.percent,
                    label: 'Completion Rate',
                    value: '${statistics.completionRate.toStringAsFixed(0)}%',
                  ),
                  const SizedBox(height: 20),
                  WeeklyProductivityChart(
                    productivity: weeklyProductivity,
                    period: selectedPeriod,
                  ),
                  const SizedBox(height: 12),

                  ProductivitySummaryCard(
                    summary: summary,
                    period: selectedPeriod,
                  ),
                  const SizedBox(height: 12),

                  PriorityBreakdownCard(
                    breakdown: priorityBreakdown,
                    period: selectedPeriod,
                  ),
                  const SizedBox(height: 12),
                  ProductivityConsistencyCard(
                    consistency: consistency,
                    period: selectedPeriod,
                  ),
                  const SizedBox(height: 12),

                  OverdueAnalysisCard(analysis: overdueAnalysis),
                  if (completionTrend.hasEnoughData) ...[
                    const SizedBox(height: 12),
                    CompletionTrendCard(
                      trend: completionTrend,
                      period: selectedPeriod,
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
