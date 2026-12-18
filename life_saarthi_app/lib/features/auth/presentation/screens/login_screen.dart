import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_toast.dart';
import '../../utils/auth_error_mapper.dart';
import '../providers/auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    required this.onCreateAccount,
    required this.onForgotPassword,
  });

  final VoidCallback onCreateAccount;
  final VoidCallback onForgotPassword;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  Future<void> _login() async {
    if (ref.read(authControllerProvider).isLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    await ref
        .read(authControllerProvider.notifier)
        .login(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _AuthPalette(theme.brightness);
    final isLoading = ref.watch(authControllerProvider).isLoading;

    ref.listen(authControllerProvider, (previous, next) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      if (next.hasError && !next.isLoading) {
        AppToast.error(
          context,
          AuthErrorMapper.getMessage(next.error!),
          title: 'Sign-in failed',
        );
      }
    });

    return Scaffold(
      backgroundColor: const Color(0xFF081A36),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, viewport) {
            final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
            final wide = viewport.maxWidth >= 900 && !largeText;
            final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
            final compact = keyboardOpen || viewport.maxHeight < 620;

            if (wide) {
              // Each panel scrolls independently on short desktop windows.
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: _scrollablePanel(
                      child: _JourneyHero(wide: true, compact: compact),
                      background: const Color(0xFF081A36),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: _scrollablePanel(
                      background: palette.surface,
                      child: _formPanel(
                        theme,
                        palette,
                        isLoading,
                        mobile: false,
                        compact: compact,
                      ),
                    ),
                  ),
                ],
              );
            }

            // The hero and lower surface scroll as one page on phones.
            // Minimum heights are flexible: content can grow for accessibility.
            final heroHeight = compact
                ? 172.0
                : (viewport.maxHeight * 0.39).clamp(260.0, 360.0).toDouble();
            final lowerHeight = (viewport.maxHeight - heroHeight)
                .clamp(0.0, double.infinity)
                .toDouble();

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minHeight: heroHeight),
                    child: _JourneyHero(wide: false, compact: compact),
                  ),
                  // Extend the hero color behind the rounded upper corners.
                  ConstrainedBox(
                    constraints: BoxConstraints(minHeight: lowerHeight),
                    child: _formPanel(
                      theme,
                      palette,
                      isLoading,
                      mobile: true,
                      compact: compact,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _scrollablePanel({required Widget child, required Color background}) {
    return ColoredBox(
      color: background,
      child: LayoutBuilder(
        builder: (context, viewport) => SingleChildScrollView(
          primary: false,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: viewport.maxHeight),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _formPanel(
    ThemeData theme,
    _AuthPalette palette,
    bool isLoading, {
    required bool mobile,
    required bool compact,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: mobile
            ? const BorderRadius.vertical(top: Radius.circular(34))
            : BorderRadius.zero,
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) => Padding(
            padding: EdgeInsets.fromLTRB(
              constraints.maxWidth < 360 ? 20 : 28,
              compact ? 24 : 34,
              constraints.maxWidth < 360 ? 20 : 28,
              24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _buildForm(theme, palette, isLoading),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(
    _AuthPalette palette, {
    required String label,
    required String hint,
    Widget? suffix,
  }) {
    OutlineInputBorder outline(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );
    final error = Theme.of(context).colorScheme.error;

    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: palette.muted),
      floatingLabelStyle: TextStyle(color: palette.action),
      hintStyle: TextStyle(color: palette.muted),
      suffixIcon: suffix,
      filled: true,
      fillColor: palette.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: outline(Colors.transparent),
      enabledBorder: outline(Colors.transparent),
      disabledBorder: outline(Colors.transparent),
      focusedBorder: outline(palette.action, 1.6),
      errorBorder: outline(error),
      focusedErrorBorder: outline(error, 1.6),
      errorMaxLines: 3,
    );
  }

  Widget _buildForm(ThemeData theme, _AuthPalette palette, bool isLoading) {
    final fieldStyle = theme.textTheme.bodyLarge?.copyWith(color: palette.text);

    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Welcome back.',
              style: theme.textTheme.headlineMedium?.copyWith(
                color: palette.text,
                fontSize: 32,
                fontWeight: FontWeight.w800,
                height: 1.15,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Sign in to your personal space.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: palette.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            TextFormField(
              controller: _emailController,
              enabled: !isLoading,
              style: fieldStyle,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              decoration: _decoration(
                palette,
                label: 'Email address',
                hint: 'you@example.com',
              ),
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              validator: (value) {
                final email = value?.trim() ?? '';
                if (email.isEmpty) return 'Please enter your email.';
                if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                  return 'Please enter a valid email.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordController,
              enabled: !isLoading,
              style: fieldStyle,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _login(),
              decoration: _decoration(
                palette,
                label: 'Password',
                hint: 'Enter your password',
                suffix: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  onPressed: isLoading
                      ? null
                      : () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 22,
                    color: palette.muted,
                  ),
                ),
              ),
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your password.';
                }
                return null;
              },
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                // Enable with ForgotPasswordScreen in the next iteration.
                onPressed: isLoading ? null : widget.onForgotPassword,
                child: const Text('Forgot password?'),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: isLoading ? null : _login,
              style: FilledButton.styleFrom(
                backgroundColor: palette.action,
                foregroundColor: palette.onAction,
                minimumSize: const Size.fromHeight(58),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: isLoading
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: palette.muted,
                        semanticsLabel: 'Signing in',
                      ),
                    )
                  : const Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        Text('Sign in'),
                        Icon(Icons.arrow_forward_rounded, size: 20),
                      ],
                    ),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'New to Life Saarthi?',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.muted,
                  ),
                ),
                TextButton(
                  onPressed: isLoading ? null : widget.onCreateAccount,
                  child: const Text('Create account'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Full-bleed brand hero. No downloaded illustrations or animation packages.
class _JourneyHero extends StatelessWidget {
  const _JourneyHero({required this.wide, required this.compact});

  final bool wide;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final logoSize = wide ? 152.0 : (compact ? 62.0 : 100.0);

    return ClipRect(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.6, -0.8),
            radius: 1.35,
            colors: [Color(0xFF194A91), Color(0xFF081A36)],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _HorizonPainter()),
              ),
            ),
            Container(
              width: double.infinity,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 40 : 24,
                vertical: wide ? 48 : (compact ? 16 : 26),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/icon/life_saarthi_icon.png',
                      width: logoSize,
                      height: logoSize,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                      errorBuilder: (context, error, stackTrace) => SizedBox(
                        width: logoSize,
                        height: logoSize,
                        child: const Icon(
                          Icons.explore_outlined,
                          color: Color(0xFFF6D58E),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Life Saarthi',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: const Color(0xFFDCE8FB),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                    SizedBox(height: compact ? 12 : 22),
                    Text(
                      'A companion for every step.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: Colors.white,
                        fontSize: wide ? 52 : (compact ? 25 : 36),
                        fontWeight: FontWeight.w800,
                        height: 1.08,
                        letterSpacing: -1.5,
                      ),
                    ),
                    if (!compact || wide) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Organize your life. Find your balance. Grow every day.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFFCADBF3),
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Subtle horizon contours give the original logo room to be the focal point.
class _HorizonPainter extends CustomPainter {
  const _HorizonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final line = Paint()
      ..color = const Color(0xFF9DBDFF).withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (var i = 0; i < 5; i++) {
      final offset = i * 16.0;
      final path = Path()
        ..moveTo(-20, h * 0.78 + offset)
        ..cubicTo(
          w * 0.18,
          h * 0.46 + offset,
          w * 0.38,
          h * 1.02 + offset,
          w * 0.63,
          h * 0.82 + offset,
        )
        ..quadraticBezierTo(
          w * 0.85,
          h * 0.58 + offset,
          w + 20,
          h * 0.66 + offset,
        );
      canvas.drawPath(path, line);
    }
    final starPaint = Paint()
      ..color = const Color(0xFFF6D58E).withValues(alpha: 0.60);
    for (final point in [
      Offset(w * 0.12, h * 0.18),
      Offset(w * 0.88, h * 0.24),
      Offset(w * 0.79, h * 0.10),
    ]) {
      canvas.drawCircle(point, 1.7, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _HorizonPainter oldDelegate) => false;
}

// Only the sign-in screen uses this palette; AppTheme is unchanged.
class _AuthPalette {
  const _AuthPalette(this.brightness);
  final Brightness brightness;
  bool get dark => brightness == Brightness.dark;

  Color get surface => dark ? const Color(0xFF111927) : const Color(0xFFFAFBFE);
  Color get field => dark ? const Color(0xFF202C3D) : const Color(0xFFEDF1F7);
  Color get text => dark ? const Color(0xFFF2F5FC) : const Color(0xFF142036);
  Color get muted => dark ? const Color(0xFFB0BED3) : const Color(0xFF51627B);
  Color get action => dark ? const Color(0xFFADC7FF) : const Color(0xFF2557C7);
  Color get onAction => dark ? const Color(0xFF102342) : Colors.white;
}
