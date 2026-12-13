import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/insights/presentation/insights_screen.dart';
import 'package:life_saarthi_app/features/more/presentation/more_screen.dart';
import 'package:life_saarthi_app/features/tasks/presentation/task_screen.dart';

import '../features/dashboard/presentation/dashboard_screen.dart';

enum _AppDestination {
  home(
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home),
      label: 'Home',
    ),
  ),
  tasks(
    NavigationDestination(
      icon: Icon(Icons.check_circle_outline),
      selectedIcon: Icon(Icons.check_circle),
      label: 'Tasks',
    ),
  ),
  finance(
    NavigationDestination(
      icon: Icon(Icons.account_balance_wallet_outlined),
      selectedIcon: Icon(Icons.account_balance_wallet),
      label: 'Finance',
    ),
  ),
  insights(
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights),
      label: 'Insights',
    ),
  ),
  more(
    NavigationDestination(
      icon: Icon(Icons.more_horiz),
      selectedIcon: Icon(Icons.more_horiz),
      label: 'More',
    ),
  );

  const _AppDestination(this.destination);

  final NavigationDestination destination;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.email, required this.onSignOut});

  final String? email;

  final Future<void> Function() onSignOut;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  _AppDestination _currentDestination = _AppDestination.home;
  final _tabScrollControllers = {_AppDestination.home: ScrollController()};
  late final _dashboard = DashboardScreen(
    onOpenFinance: () => _selectDestination(_AppDestination.finance),
  );
  DateTime? _lastBackPressed;

  static const Duration _exitInterval = Duration(seconds: 2);
  bool _isSigningOut = false;

  void _selectDestination(_AppDestination destination) {
    if (_isSigningOut || _currentDestination == destination) return;

    setState(() {
      _currentDestination = destination;
      _tabScrollControllers.putIfAbsent(destination, ScrollController.new);
      _lastBackPressed = null;
    });
  }

  Future<void> _handleBack(bool didPop, Object? result) async {
    if (didPop || _isSigningOut) return;

    FocusManager.instance.primaryFocus?.unfocus();

    // Return to Home from any other tab.
    if (_currentDestination != _AppDestination.home) {
      _selectDestination(_AppDestination.home);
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
  void dispose() {
    for (final controller in _tabScrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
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
          body: IndexedStack(
            index: _currentDestination.index,
            children: [
              for (final destination in _AppDestination.values)
                if (_tabScrollControllers[destination] case final controller?)
                  TickerMode(
                    enabled: destination == _currentDestination,
                    child: ExcludeFocus(
                      excluding: destination != _currentDestination,
                      child: PrimaryScrollController(
                        controller: controller,
                        child: switch (destination) {
                          _AppDestination.home => _dashboard,
                          _AppDestination.tasks => const TaskScreen(),
                          _AppDestination.finance =>
                            const FinanceAccountsScreen(),
                          _AppDestination.insights => const InsightsScreen(),
                          _AppDestination.more => _buildMoreScreen(),
                        },
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
            ],
          ),

          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentDestination.index,

            onDestinationSelected: (index) =>
                _selectDestination(_AppDestination.values[index]),

            destinations: [
              for (final tab in _AppDestination.values) tab.destination,
            ],
          ),
        ),
      ),
    );
  }
}
