import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:life_saarthi_app/features/insights/presentation/insights_screen.dart';
import 'package:life_saarthi_app/features/more/presentation/more_screen.dart';
import 'package:life_saarthi_app/features/tasks/presentation/task_screen.dart';

import '../features/dashboard/presentation/dashboard_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.email, required this.onSignOut});

  final String? email;

  final Future<void> Function() onSignOut;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = 0;
  DateTime? _lastBackPressed;

  static const Duration _exitInterval = Duration(seconds: 2);
  bool _isSigningOut = false;

  final List<Widget> _screens = const [
    DashboardScreen(),
    TaskScreen(),
    InsightsScreen(),
  ];
  Future<void> _handleBack(bool didPop, Object? result) async {
    if (didPop || _isSigningOut) return;

    FocusManager.instance.primaryFocus?.unfocus();

    // Return to Home from any other tab.
    if (_currentIndex != 0) {
      setState(() {
        _currentIndex = 0;
        _lastBackPressed = null;
      });

      return;
    }

    final now = DateTime.now();

    final lastPressed = _lastBackPressed;

    // Exit only when back is pressed twice within 2 seconds.
    if (lastPressed != null && now.difference(lastPressed) < _exitInterval) {
      _lastBackPressed = null;

      await SystemNavigator.pop();
      return;
    }

    _lastBackPressed = now;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Press back again to exit'),
          duration: _exitInterval,
        ),
      );
  }

  Future<void> _signOut() async {
    if (_isSigningOut) return;

    setState(() {
      _isSigningOut = true;
    });

    try {
      await widget.onSignOut();
    } finally {
      if (mounted) {
        setState(() {
          _isSigningOut = false;
        });
      }
    }
  }

  Widget _buildMoreScreen() {
    return MoreScreen(
      email: widget.email,
      isSigningOut: _isSigningOut,
      onSignOut: _signOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _handleBack,

      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
        },
        behavior: HitTestBehavior.translucent,

        child: Scaffold(
          body: _currentIndex == 3
              ? _buildMoreScreen()
              : _screens[_currentIndex],

          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentIndex,

            onDestinationSelected: (index) {
              if (_isSigningOut) return;

              setState(() {
                _currentIndex = index;
              });
            },

            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),

              NavigationDestination(
                icon: Icon(Icons.check_circle_outline),
                selectedIcon: Icon(Icons.check_circle),
                label: 'Tasks',
              ),

              NavigationDestination(
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights),
                label: 'Insights',
              ),

              NavigationDestination(
                icon: Icon(Icons.more_horiz),
                selectedIcon: Icon(Icons.more_horiz),
                label: 'More',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
