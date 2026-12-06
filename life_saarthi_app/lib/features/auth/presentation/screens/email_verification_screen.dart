import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_toast.dart';
import '../../utils/auth_error_mapper.dart';
import '../providers/auth_controller.dart';
import '../providers/auth_providers.dart';

class EmailVerificationScreen extends ConsumerStatefulWidget {
  const EmailVerificationScreen({super.key, required this.email});

  final String? email;

  @override
  ConsumerState<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState
    extends ConsumerState<EmailVerificationScreen> {
  static const int _cooldownSeconds = 60;

  Timer? _resendTimer;

  int _secondsRemaining = 0;
  bool _emailSent = false;

  bool get _isCooldownActive => _secondsRemaining > 0;

  Future<void> _sendVerificationEmail() async {
    if (_isCooldownActive || ref.read(authControllerProvider).isLoading) {
      return;
    }

    final success = await ref
        .read(authControllerProvider.notifier)
        .sendEmailVerification();

    if (!mounted || !success) return;

    setState(() {
      _emailSent = true;
    });

    _startCooldown();

    AppToast.success(
      context,
      'Check your inbox for the verification link.',
      title: 'Verification email sent',
    );
  }

  void _startCooldown() {
    _resendTimer?.cancel();

    setState(() {
      _secondsRemaining = _cooldownSeconds;
    });

    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        if (_secondsRemaining > 0) {
          _secondsRemaining--;
        }
      });

      if (_secondsRemaining == 0) {
        timer.cancel();
      }
    });
  }

  Future<void> _checkVerification() async {
    if (ref.read(authControllerProvider).isLoading) {
      return;
    }

    final success = await ref
        .read(authControllerProvider.notifier)
        .reloadUser();

    if (!mounted || !success) return;

    final user = ref.read(authRepositoryProvider).currentUser;

    if (user == null) return;

    if (!user.emailVerified) {
      AppToast.warning(
        context,
        'Please open the verification link sent to your email.',
        title: 'Email not verified yet',
      );
    }

    // AuthGate automatically handles a verified user.
  }

  Future<void> _logout() async {
    if (ref.read(authControllerProvider).isLoading) {
      return;
    }

    await ref.read(authControllerProvider.notifier).logout();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final isLoading = ref.watch(authControllerProvider).isLoading;

    ref.listen(authControllerProvider, (previous, next) {
      if (!mounted) return;

      if (next.hasError && !next.isLoading) {
        AppToast.error(
          context,
          AuthErrorMapper.getMessage(next.error!),
          title: 'Unable to complete request',
        );
      }
    });

    final sendButtonText = _isCooldownActive
        ? 'Resend email in ${_secondsRemaining}s'
        : _emailSent
        ? 'Resend verification email'
        : 'Send verification email';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 32,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 32),

                          Center(
                            child: Container(
                              width: 100,
                              height: 100,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.primaryContainer,
                              ),
                              child: Icon(
                                Icons.mark_email_read_outlined,
                                size: 48,
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ),

                          const SizedBox(height: 28),

                          Text(
                            'Verify your email.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),

                          const SizedBox(height: 12),

                          Text(
                            'Verify your email address to continue '
                            'your Life Saarthi journey. '
                            'You can set or change your name later in More > Edit Profile.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.6,
                            ),
                          ),

                          const SizedBox(height: 24),

                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  'Registered email',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),

                                const SizedBox(height: 8),

                                SelectableText(
                                  widget.email ?? 'Email unavailable',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 28),

                          FilledButton(
                            onPressed: isLoading || _isCooldownActive
                                ? null
                                : _sendVerificationEmail,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                sendButtonText,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),

                          OutlinedButton(
                            onPressed: isLoading ? null : _checkVerification,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              "I've verified my email",
                              textAlign: TextAlign.center,
                            ),
                          ),

                          const SizedBox(height: 16),

                          if (isLoading) const LinearProgressIndicator(),

                          const SizedBox(height: 12),

                          Text(
                            "Can't find the email? "
                            'Check your spam or junk folder.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),

                          const SizedBox(height: 24),

                          Divider(color: colors.outlineVariant),

                          const SizedBox(height: 12),

                          TextButton.icon(
                            onPressed: isLoading ? null : _logout,
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Sign out'),
                          ),

                          const SizedBox(height: 24),
                          Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.asset(
                                'assets/icon/life_saarthi_icon.png',
                                width: 48,
                                height: 48,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),
                          Text(
                            'Life Saarthi',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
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
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
