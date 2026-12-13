import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/app/app_shell.dart';
import 'package:life_saarthi_app/core/session/user_session_scope.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/core/widgets/layout/centered_scrollable_content.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_controller.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/login_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/registration_screen.dart';
import 'package:life_saarthi_app/features/auth/utils/auth_error_mapper.dart';

import '../providers/auth_providers.dart';

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);

    return authState.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),

      error: (error, stackTrace) => Scaffold(
        body: SafeArea(
          child: CenteredScrollableContent(
            child: Column(
              children: [
                const Text(
                  'Unable to restore your session.',
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 16),

                OutlinedButton(
                  onPressed: () {
                    ref.invalidate(authStateProvider);
                  },
                  child: const Text('Try Again'),
                ),
              ],
            ),
          ),
        ),
      ),

      data: (user) {
        if (user == null) {
          return const _SignedOutFlow();
        }

        if (!user.emailVerified) {
          return EmailVerificationScreen(
            key: ValueKey(user.uid),
            email: user.email,
          );
        }

        final isLoading = ref.watch(
          authControllerProvider.select((state) => state.isLoading),
        );

        Future<void> signOut() async {
          if (!context.mounted) return;

          final currentUser = ref.read(authRepositoryProvider).currentUser;

          if (currentUser?.uid != user.uid) return;

          if (ref.read(authControllerProvider).isLoading) {
            return;
          }

          final success = await ref
              .read(authControllerProvider.notifier)
              .logout();

          if (!context.mounted || success) return;

          final error = ref.read(authControllerProvider).error;

          if (error != null) {
            AppToast.error(
              context,
              AuthErrorMapper.getMessage(error),
              title: 'Sign out failed',
            );
          }
        }

        return UserSessionScope(
          key: ValueKey(user.uid),
          userId: user.uid,
          onSignOut: isLoading ? null : signOut,
          child: AppShell(email: user.email, onSignOut: signOut),
        );
      },
    );
  }
}

// Sign out flow
enum _AuthScreen { login, registration, forgotPassword }

class _SignedOutFlow extends StatefulWidget {
  const _SignedOutFlow();

  @override
  State<_SignedOutFlow> createState() => _SignedOutFlowState();
}

class _SignedOutFlowState extends State<_SignedOutFlow> {
  _AuthScreen _currentScreen = _AuthScreen.login;

  void _showScreen(_AuthScreen screen) {
    setState(() {
      _currentScreen = screen;
    });
  }

  @override
  Widget build(BuildContext context) {
    return switch (_currentScreen) {
      _AuthScreen.login => LoginScreen(
        onCreateAccount: () {
          _showScreen(_AuthScreen.registration);
        },
        onForgotPassword: () {
          _showScreen(_AuthScreen.forgotPassword);
        },
      ),

      _AuthScreen.registration => RegistrationScreen(
        onSignIn: () {
          _showScreen(_AuthScreen.login);
        },
      ),

      _AuthScreen.forgotPassword => ForgotPasswordScreen(
        onSignIn: () {
          _showScreen(_AuthScreen.login);
        },
      ),
    };
  }
}
