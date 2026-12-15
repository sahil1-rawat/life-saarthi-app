import 'package:flutter/material.dart';

import '../../../../core/widgets/layout/centered_scrollable_content.dart';

/// QA-C02: the distinct error state for a failed Insights read.
///
/// This renders only when the task read failed and no previously loaded
/// data exists; a refresh failure with valid data keeps the populated
/// view (TaskNotifier preserves it). The Retry button performs a
/// read-only refresh and an in-flight guard makes repeated taps launch no
/// duplicate operations while a retry is running.
class InsightsErrorState extends StatefulWidget {
  const InsightsErrorState({super.key, required this.onRetry});

  /// Performs one read-only retry. May throw; the failure keeps this
  /// error state visible and re-enables the button.
  final Future<void> Function() onRetry;

  @override
  State<InsightsErrorState> createState() => _InsightsErrorStateState();
}

class _InsightsErrorStateState extends State<InsightsErrorState> {
  bool _retrying = false;

  Future<void> _handleRetry() async {
    // Ignore taps while a retry is in flight so repeated taps cannot
    // launch duplicate read operations.
    if (_retrying) {
      return;
    }

    setState(() {
      _retrying = true;
    });

    try {
      await widget.onRetry();
    } catch (_) {
      // The provider keeps the error state visible, so this state and the
      // re-enabled button are the feedback; no additional surface is
      // required. A successful retry swaps this widget out for the
      // populated view.
    } finally {
      // A successful retry may dispose this widget while the refresh is
      // settling; only re-enable while still mounted.
      if (mounted) {
        setState(() {
          _retrying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CenteredScrollableContent(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 56,
            color: theme.colorScheme.error,
          ),
          const SizedBox(height: 20),
          Text(
            'Couldn\u2019t load insights',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'We couldn\u2019t read your task data just now. '
            'Your data is safe \u2014 try again.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _retrying ? null : _handleRetry,
            icon: _retrying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            label: Text(_retrying ? 'Retrying\u2026' : 'Retry'),
          ),
        ],
      ),
    );
  }
}
