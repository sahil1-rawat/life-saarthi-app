import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/task_sync_queue_repository.dart';
import '../../data/services/task_sync_engine.dart';
import '../providers/task_sync_controller.dart';
import '../providers/task_sync_status_provider.dart';

class TaskManualSyncCard extends ConsumerWidget {
  const TaskManualSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final syncState = ref.watch(taskSyncControllerProvider);

    final queueState = ref.watch(taskSyncStatusProvider);

    final isSyncing = syncState.isLoading;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_sync_outlined,
                  color: theme.colorScheme.primary,
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Text(
                    'Cloud synchronization',
                    style: theme.textTheme.titleMedium,
                  ),
                ),

                IconButton(
                  tooltip: 'Refresh queue status',
                  onPressed: () {
                    ref.invalidate(taskSyncStatusProvider);
                  },
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),

            const SizedBox(height: 8),

            const Text('Keep your tasks synchronized across devices.'),

            const SizedBox(height: 16),

            // =====================================
            // CURRENT QUEUE STATUS
            // =====================================
            Text('Current status', style: theme.textTheme.titleSmall),

            const SizedBox(height: 8),

            queueState.when(
              skipLoadingOnRefresh: false,
              skipLoadingOnReload: false,

              data: (summary) =>
                  _buildQueueSummary(context, summary, isSyncing: isSyncing),

              loading: () =>
                  const Text('Checking local synchronization queue...'),

              error: (error, stackTrace) => Text(
                'Unable to read local queue status.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),

            const Divider(height: 32),

            // =====================================
            // LAST SYNC ATTEMPT
            // =====================================
            Text('Last sync attempt', style: theme.textTheme.titleSmall),

            const SizedBox(height: 8),

            syncState.when(
              skipLoadingOnRefresh: false,

              data: (result) {
                if (result == null) {
                  return const Text(
                    'No synchronization attempted '
                    'in this session.',
                  );
                }

                return _buildSyncResult(context, result);
              },

              loading: () => const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(),

                  SizedBox(height: 12),

                  Text('Synchronizing your tasks...'),
                ],
              ),

              error: (error, stackTrace) => Text(
                'Synchronization or local refresh failed. '
                'Some changes may already be saved. '
                'Please try again.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),

            const SizedBox(height: 20),

            // =====================================
            // MANUAL SYNC BUTTON
            // =====================================
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isSyncing
                    ? null
                    : () async {
                        await ref
                            .read(taskSyncControllerProvider.notifier)
                            .syncNow();
                      },

                icon: isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),

                label: Text(isSyncing ? 'Synchronizing...' : 'Sync Now'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================
  // CURRENT QUEUE SUMMARY
  // =========================================

  Widget _buildQueueSummary(
    BuildContext context,
    TaskSyncQueueSummary summary, {
    required bool isSyncing,
  }) {
    final theme = Theme.of(context);

    final String message;
    final IconData icon;
    final Color color;

    if (isSyncing) {
      message = 'Synchronization in progress';
      icon = Icons.sync;
      color = theme.colorScheme.primary;
    } else if (summary.hasConflicts) {
      message = 'Conflicting changes need attention';
      icon = Icons.warning_amber_rounded;
      color = Colors.orange;
    } else if (summary.inFlightCount > 0) {
      message = 'Interrupted operations awaiting recovery';
      icon = Icons.sync_problem;
      color = Colors.orange;
    } else if (summary.hasPendingChanges) {
      message = 'Local changes waiting for sync';
      icon = Icons.cloud_upload_outlined;
      color = Colors.orange;
    } else {
      message = 'No local changes waiting';
      icon = Icons.check_circle_outline;
      color = Colors.green;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStatusMessage(message: message, icon: icon, color: color),

        const SizedBox(height: 12),

        _buildCount('Pending operations', summary.pendingCount),

        _buildCount('In-flight operations', summary.inFlightCount),

        _buildCount('Conflicts', summary.conflictCount),

        if (summary.blockedCount > 0)
          _buildCount('Pending behind conflicts', summary.blockedCount),

        const Divider(height: 20),

        _buildCount('Total unresolved operations', summary.totalCount),

        if (summary.hasConflicts) ...[
          const SizedBox(height: 8),

          const Text(
            'Your conflicting local changes '
            'have been preserved.',
          ),
        ],

        if (isSyncing) ...[
          const SizedBox(height: 8),

          Text(
            'Counts refresh when the sync attempt finishes.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  // =========================================
  // LAST SYNC RESULT
  // =========================================

  Widget _buildSyncResult(BuildContext context, TaskSyncResult result) {
    final theme = Theme.of(context);

    final (message, icon, color) = switch (result.status) {
      TaskSyncStatus.completed => (
        'Synchronization completed',
        Icons.cloud_done_outlined,
        Colors.green,
      ),

      TaskSyncStatus.incomplete => (
        'Some operations remained unresolved',
        Icons.cloud_outlined,
        Colors.orange,
      ),

      TaskSyncStatus.retryLater => (
        'Synchronization temporarily unavailable',
        Icons.cloud_off_outlined,
        Colors.orange,
      ),

      TaskSyncStatus.blocked => (
        'Synchronization needs attention',
        Icons.error_outline,
        theme.colorScheme.error,
      ),

      TaskSyncStatus.stopped => (
        'Synchronization stopped',
        Icons.pause_circle_outline,
        theme.colorScheme.onSurfaceVariant,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStatusMessage(message: message, icon: icon, color: color),

        const SizedBox(height: 12),

        _buildCount('Processed uploads', result.uploadedCount),

        if (result.downloadResult != null)
          _buildCount(
            'Downloaded changes',
            result.downloadResult!.changedCount,
          ),

        if (result.errorCode != null) ...[
          const SizedBox(height: 8),

          Text('Error: ${result.errorCode}', style: theme.textTheme.bodySmall),
        ],

        if (result.retryAfter != null) ...[
          const SizedBox(height: 8),

          Text(
            'Retry delay at last attempt: '
            '${(result.retryAfter!.inMilliseconds / 1000).ceil()} seconds.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  // =========================================
  // SHARED UI HELPERS
  // =========================================

  Widget _buildStatusMessage({
    required String message,
    required IconData icon,
    required Color color,
  }) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color),

        const SizedBox(width: 8),

        Expanded(
          child: Text(
            message,
            style: TextStyle(color: color, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  Widget _buildCount(String label, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),

          Text(
            count.toString(),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
