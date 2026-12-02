import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/task_sync_engine.dart';
import '../providers/task_sync_controller.dart';

class TaskManualSyncCard extends ConsumerWidget {
  const TaskManualSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final syncState = ref.watch(taskSyncControllerProvider);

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
              ],
            ),

            const SizedBox(height: 12),

            Text(
              'Sync your tasks across devices.',
              style: theme.textTheme.bodyMedium,
            ),

            const SizedBox(height: 16),

            syncState.when(
              data: (result) {
                if (result == null) {
                  return const Text('No synchronization attempted yet.');
                }

                return _buildResult(context, result);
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

            const SizedBox(height: 16),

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

  Widget _buildResult(BuildContext context, TaskSyncResult result) {
    final theme = Theme.of(context);

    final String message;
    final IconData icon;
    final Color color;

    switch (result.status) {
      case TaskSyncStatus.completed:
        message = 'Last synchronization completed';
        icon = Icons.cloud_done_outlined;
        color = Colors.green;

      case TaskSyncStatus.incomplete:
        message = 'Some changes still need synchronization';
        icon = Icons.cloud_outlined;
        color = Colors.orange;

      case TaskSyncStatus.retryLater:
        message = 'Synchronization temporarily unavailable';
        icon = Icons.cloud_off_outlined;
        color = Colors.orange;

      case TaskSyncStatus.blocked:
        message = 'Synchronization needs attention';
        icon = Icons.error_outline;
        color = theme.colorScheme.error;

      case TaskSyncStatus.stopped:
        message = 'Synchronization stopped';
        icon = Icons.pause_circle_outline;
        color = theme.colorScheme.onSurfaceVariant;
    }

    final downloadedChanges = result.downloadResult?.changedCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: color, size: 20),

            const SizedBox(width: 8),

            Expanded(
              child: Text(
                message,
                style: TextStyle(color: color, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        _buildCount('Processed uploads', result.uploadedCount),

        if (downloadedChanges != null)
          _buildCount('Downloaded changes', downloadedChanges),

        _buildCount('Pending operations', result.pendingCount),

        _buildCount('Conflicts', result.conflictCount),

        if (result.errorCode != null) ...[
          const SizedBox(height: 8),

          Text('Error: ${result.errorCode}', style: theme.textTheme.bodySmall),
        ],

        if (result.retryAfter != null) ...[
          const SizedBox(height: 8),

          Text(
            'Try again after approximately '
            '${(result.retryAfter!.inMilliseconds / 1000).ceil()} seconds.',
            style: theme.textTheme.bodySmall,
          ),
        ],

        if (result.conflictCount > 0) ...[
          const SizedBox(height: 8),

          const Text(
            'Conflicting local changes have been '
            'preserved.',
          ),
        ],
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
