import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'user_session.dart';

class UserSessionScope extends StatefulWidget {
  const UserSessionScope({
    super.key,
    required this.userId,
    required this.child,
    required this.onSignOut,
  });

  final String userId;
  final Widget child;
  final VoidCallback? onSignOut;

  @override
  State<UserSessionScope> createState() => _UserSessionScopeState();
}

class _UserSessionScopeState extends State<UserSessionScope> {
  late Future<UserSession> _sessionFuture;
  final _navigatorKey = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();

    _sessionFuture = _initializeSession();
  }

  Future<UserSession> _initializeSession() {
    return UserSession.initialize(userId: widget.userId);
  }

  void _retry(Future<UserSession> failedFuture) {
    // Prevent multiple initialization attempts.
    if (!identical(_sessionFuture, failedFuture)) {
      return;
    }

    setState(() {
      _sessionFuture = _initializeSession();
    });
  }

  Future<void> _releaseSession(Future<UserSession> sessionFuture) async {
    final UserSession session;

    try {
      session = await sessionFuture;
    } catch (_) {
      // Initialization failed.
      // UserSession.initialize handles its cleanup.
      return;
    }

    try {
      await session.close();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Life Saarthi',
          context: ErrorDescription('while closing a user session'),
        ),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_releaseSession(_sessionFuture));

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessionFuture = _sessionFuture;

    return FutureBuilder<UserSession>(
      future: sessionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),

                    const SizedBox(height: 24),

                    const Text(
                      'Preparing your personal workspace...',
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 16),

                    TextButton(
                      onPressed: widget.onSignOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.storage_rounded,
                        size: 56,
                        color: Theme.of(context).colorScheme.error,
                      ),

                      const SizedBox(height: 24),

                      const Text(
                        'Unable to prepare your workspace.',
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        'Please try again.',
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 24),

                      FilledButton(
                        onPressed: () => _retry(sessionFuture),
                        child: const Text('Try again'),
                      ),

                      const SizedBox(height: 12),

                      TextButton(
                        onPressed: widget.onSignOut,
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final session = snapshot.data!;

        return UncontrolledProviderScope(
          container: session.container,
          child: NavigatorPopHandler<Object?>(
            onPopWithResult: (result) {
              _navigatorKey.currentState?.maybePop(result);
            },
            child: Navigator(
              key: _navigatorKey,
              onGenerateRoute: (settings) {
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => widget.child,
                );
              },
            ),
          ),
        );
      },
    );
  }
}
