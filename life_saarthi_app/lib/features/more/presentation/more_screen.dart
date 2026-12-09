import 'package:flutter/material.dart';
import 'package:life_saarthi_app/core/widgets/layout/responsive_alert_dialog.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_manual_sync_card.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_bulk_actions.dart';
import 'package:life_saarthi_app/features/auth/presentation/widgets/profile_name_widgets.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.email,
    required this.isSigningOut,
    required this.onSignOut,
  });

  final String? email;
  final bool isSigningOut;
  final Future<void> Function() onSignOut;

  Future<void> _confirmSignOut(BuildContext context) async {
    if (isSigningOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) {
        return ResponsiveAlertDialog(
          title: const Text('Sign out?'),

          content: const Text(
            'Your locally saved data will remain '
            'on this device. You can access it again '
            'by signing in with the same account.',
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Cancel'),
            ),

            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Sign out'),
            ),
          ],
        );
      },
    );

    if (!context.mounted || confirmed != true) return;

    await onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'More',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            'Manage your personal workspace.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 24),

          // User account
          Card(
            elevation: 0,
            color: colors.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      Icons.person_outline_rounded,
                      size: 30,
                      color: colors.onPrimaryContainer,
                    ),
                  ),

                  const SizedBox(width: 16),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Your account',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),

                        const SizedBox(height: 6),

                        SelectableText(
                          email ?? 'Email unavailable',
                          style: theme.textTheme.bodyMedium,
                        ),

                        const SizedBox(height: 8),

                        Row(
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                              color: colors.primary,
                            ),

                            const SizedBox(width: 6),

                            Flexible(
                              child: Text(
                                'Email verified',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 28),

          ProfileNameCard(enabled: !isSigningOut),

          const SizedBox(height: 28),

          _buildSectionTitle(context, 'DATA & STORAGE'),

          const SizedBox(height: 12),

          Card(
            elevation: 0,
            color: colors.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Column(
              children: [
                ListTile(
                  leading: Icon(Icons.storage_rounded),
                  title: Text('Local storage'),
                  subtitle: Text('Personal SQLite database'),
                  trailing: Icon(Icons.check_circle_outline),
                ),

                Divider(height: 1, indent: 16, endIndent: 16),

                TaskManualSyncCard(),
                Divider(height: 1, indent: 16, endIndent: 16),
                DeleteAllTasksTile(),
              ],
            ),
          ),

          const SizedBox(height: 28),

          _buildSectionTitle(context, 'ACCOUNT'),

          const SizedBox(height: 12),

          Card(
            elevation: 0,
            color: colors.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ListTile(
              enabled: !isSigningOut,

              leading: isSigningOut
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.logout_rounded, color: colors.error),

              title: Text(
                isSigningOut ? 'Signing out...' : 'Sign out',
                style: TextStyle(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),

              trailing: isSigningOut
                  ? null
                  : Icon(Icons.chevron_right_rounded, color: colors.error),

              onTap: isSigningOut ? null : () => _confirmSignOut(context),
            ),
          ),

          const SizedBox(height: 40),

          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                'assets/icon/life_saarthi_icon.png',
                width: 56,
                height: 56,
              ),
            ),
          ),

          const SizedBox(height: 12),

          Text(
            'Life Saarthi',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            'A companion for every step.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}
