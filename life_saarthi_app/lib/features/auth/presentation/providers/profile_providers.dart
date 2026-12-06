import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_providers.dart';

/// Overridden in the independent authenticated UserSession container.
final profileSessionUidProvider = Provider<String>((ref) {
  throw StateError('Profile session is not initialized.');
});

class ProfileAccount {
  const ProfileAccount({required this.uid, required this.displayName});

  final String uid;
  final String? displayName;
}

/// Copy immutable profile fields rather than exposing a mutable SDK User.
/// Never expose a different account's name to an old session.
final profileAccountProvider = StreamProvider<ProfileAccount?>((ref) {
  final uid = ref.watch(profileSessionUidProvider);
  final repository = ref.watch(authRepositoryProvider);
  return repository.authStateChanges.map((user) {
    if (user == null || user.uid != uid) {
      return null;
    }
    return ProfileAccount(uid: user.uid, displayName: user.displayName);
  });
});
