import 'dart:async';

import 'package:flutter/material.dart';

enum AppToastType { success, error, warning, info }

abstract final class AppToast {
  static OverlayEntry? _entry;
  static Timer? _timer;

  static void show(
    BuildContext context, {
    required String message,
    String? title,
    AppToastType type = AppToastType.info,
    Duration? duration,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);

    if (overlay == null) return;

    final theme = Theme.of(context);

    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    // Remove previous toast.
    dismiss();

    late final OverlayEntry entry;

    entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, child) {
                    return Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(0, -24 * (1 - value)),
                        child: child,
                      ),
                    );
                  },
                  child: _ToastCard(
                    theme: theme,
                    title: title,
                    message: message,
                    type: type,
                    onDismiss: () {
                      if (identical(_entry, entry)) {
                        dismiss();
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    _entry = entry;

    final effectiveDuration =
        duration ??
        switch (type) {
          AppToastType.success => const Duration(seconds: 3),
          AppToastType.info => const Duration(seconds: 3),
          AppToastType.warning => const Duration(seconds: 4),
          AppToastType.error => const Duration(seconds: 5),
        };

    _timer = Timer(effectiveDuration, dismiss);
  }

  static void success(BuildContext context, String message, {String? title}) {
    show(context, message: message, title: title, type: AppToastType.success);
  }

  static void error(BuildContext context, String message, {String? title}) {
    show(context, message: message, title: title, type: AppToastType.error);
  }

  static void warning(BuildContext context, String message, {String? title}) {
    show(context, message: message, title: title, type: AppToastType.warning);
  }

  static void info(BuildContext context, String message, {String? title}) {
    show(context, message: message, title: title, type: AppToastType.info);
  }

  static void dismiss() {
    _timer?.cancel();
    _timer = null;

    final entry = _entry;
    _entry = null;

    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.theme,
    required this.title,
    required this.message,
    required this.type,
    required this.onDismiss,
  });

  final ThemeData theme;
  final String? title;
  final String message;
  final AppToastType type;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final accent = switch (type) {
      AppToastType.success =>
        isDark ? const Color(0xFF81C995) : const Color(0xFF217A46),

      AppToastType.error => colors.error,

      AppToastType.warning =>
        isDark ? const Color(0xFFFFC470) : const Color(0xFF946200),

      AppToastType.info => colors.primary,
    };

    final icon = switch (type) {
      AppToastType.success => Icons.check_circle_outline,
      AppToastType.error => Icons.error_outline,
      AppToastType.warning => Icons.warning_amber_rounded,
      AppToastType.info => Icons.info_outline,
    };

    final defaultTitle = switch (type) {
      AppToastType.success => 'Success',
      AppToastType.error => 'Something went wrong',
      AppToastType.warning => 'Warning',
      AppToastType.info => 'Information',
    };

    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: Color.alphaBlend(accent.withValues(alpha: 0.08), colors.surface),
        elevation: 8,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 24),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title ?? defaultTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),

              IconButton(
                tooltip: 'Dismiss notification',
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
