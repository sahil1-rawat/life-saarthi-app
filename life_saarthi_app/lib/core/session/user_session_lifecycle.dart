import 'package:flutter_riverpod/flutter_riverpod.dart';

final userSessionLifecycleProvider = Provider<UserSessionLifecycle>(
  (ref) => UserSessionLifecycle(),
);

/// Signals shutdown while the session still owns an open database.
class UserSessionLifecycle {
  bool _isClosing = false;

  bool get isClosing => _isClosing;

  void beginClose() {
    _isClosing = true;
  }
}
