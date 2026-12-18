import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_toast.dart';
import '../../utils/auth_error_mapper.dart';
import '../providers/auth_controller.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();

  bool _requestCompleted = false;

  Future<void> _sendResetLink() async {
    if (ref.read(authControllerProvider).isLoading) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();

    final success = await ref
        .read(authControllerProvider.notifier)
        .resetPassword(email: _emailController.text.trim());

    if (!mounted) return;

    final error = ref.read(authControllerProvider).error;

    // Avoid revealing whether an email is registered.
    if (success ||
        (error is FirebaseAuthException && error.code == 'user-not-found')) {
      setState(() {
        _requestCompleted = true;
      });

      AppToast.success(
        context,
        'If an account exists with this email, '
        'you will receive a password reset link.',
        title: 'Reset requested',
      );

      return;
    }

    if (error != null) {
      AppToast.error(
        context,
        AuthErrorMapper.getMessage(error),
        title: 'Unable to reset password',
      );
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final isLoading = ref.watch(authControllerProvider).isLoading;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer,
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                child: Icon(
                                  _requestCompleted
                                      ? Icons.mark_email_read_outlined
                                      : Icons.key_rounded,
                                  size: 44,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            ),

                            const SizedBox(height: 28),

                            Text(
                              _requestCompleted
                                  ? 'Check your inbox.'
                                  : 'Forgot password?',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),

                            const SizedBox(height: 12),

                            Text(
                              _requestCompleted
                                  ? 'If an account exists with this '
                                        'email, you will receive a reset '
                                        'link. Check your spam folder too.'
                                  : "Don't worry. We'll help you "
                                        'get back on track.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                height: 1.6,
                              ),
                            ),

                            const SizedBox(height: 32),

                            TextFormField(
                              controller: _emailController,
                              enabled: !isLoading && !_requestCompleted,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              onFieldSubmitted: (_) {
                                if (!_requestCompleted) {
                                  _sendResetLink();
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Email address',
                                prefixIcon: const Icon(Icons.email_outlined),
                                filled: true,
                                fillColor: colors.surfaceContainerHighest,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 20,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteractionIfError,
                              validator: (value) {
                                final email = value?.trim() ?? '';

                                if (email.isEmpty) {
                                  return 'Please enter your email.';
                                }

                                if (!RegExp(
                                  r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                ).hasMatch(email)) {
                                  return 'Please enter a valid email.';
                                }

                                return null;
                              },
                            ),

                            const SizedBox(height: 24),

                            FilledButton(
                              onPressed: isLoading
                                  ? null
                                  : _requestCompleted
                                  ? widget.onSignIn
                                  : _sendResetLink,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(56),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : Text(
                                      _requestCompleted
                                          ? 'Return to sign in'
                                          : 'Send reset link',
                                    ),
                            ),

                            const SizedBox(height: 16),

                            if (!_requestCompleted)
                              TextButton.icon(
                                onPressed: isLoading ? null : widget.onSignIn,
                                icon: const Icon(Icons.arrow_back_rounded),
                                label: const Text('Back to sign in'),
                              ),

                            const SizedBox(height: 40),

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
              ),
            );
          },
        ),
      ),
    );
  }
}
