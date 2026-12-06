import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_providers.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, void>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<void> {
  @override
  void build() {}

  Future<bool> register({
    required String email,
    required String password,
    required String fullName,
  }) {
    return _execute(() async {
      await ref
          .read(authRepositoryProvider)
          .register(email: email, password: password, fullName: fullName);
    });
  }

  Future<bool> login({required String email, required String password}) {
    return _execute(() async {
      await ref
          .read(authRepositoryProvider)
          .login(email: email, password: password);
    });
  }

  Future<bool> logout() {
    return _execute(() async {
      await ref.read(authRepositoryProvider).logout();
    });
  }

  Future<bool> resetPassword({required String email}) {
    return _execute(() async {
      await ref.read(authRepositoryProvider).resetPassword(email: email);
    });
  }

  Future<bool> sendEmailVerification() {
    return _execute(() async {
      await ref.read(authRepositoryProvider).sendEmailVerification();
    });
  }

  Future<bool> reloadUser() {
    return _execute(() async {
      await ref.read(authRepositoryProvider).reloadUser();
    });
  }

  Future<bool> _execute(Future<void> Function() operation) async {
    if (state.isLoading) return false;

    state = const AsyncLoading();

    final result = await AsyncValue.guard(operation);

    if (ref.mounted) {
      state = result;
    }

    return !result.hasError;
  }
}
