import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/auth/data/repositories/auth_repository.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_controller.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_providers.dart';

class _ResetRepository extends Fake implements AuthRepository {
  var completion = Completer<void>();
  final emails = <String>[];

  @override
  Future<void> resetPassword({required String email}) {
    emails.add(email);
    return completion.future;
  }
}

void main() {
  late _ResetRepository repository;
  late ProviderContainer container;
  late AuthController controller;

  setUp(() {
    repository = _ResetRepository();
    container = ProviderContainer.test(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    controller = container.read(authControllerProvider.notifier);
  });

  test(
    'a pending password reset blocks duplicates and allows retry on failure',
    () async {
      const email = 'person@example.test';
      final first = controller.resetPassword(email: email);
      expect(container.read(authControllerProvider).isLoading, isTrue);
      expect(await controller.resetPassword(email: email), isFalse);
      expect(repository.emails, [email]);

      final failure = StateError('reset unavailable');
      repository.completion.completeError(failure);
      expect(await first, isFalse);
      expect(container.read(authControllerProvider).error, same(failure));

      repository.completion = Completer<void>();
      final retry = controller.resetPassword(email: email);
      repository.completion.complete();
      expect(await retry, isTrue);
      expect(repository.emails, [email, email]);
      expect(container.read(authControllerProvider).hasError, isFalse);
      expect(container.read(authControllerProvider).isLoading, isFalse);
    },
  );

  test(
    'a disposed authentication container does not publish a late result',
    () async {
      final states = <AsyncValue<void>>[];
      container.listen(authControllerProvider, (_, state) => states.add(state));
      final pending = controller.resetPassword(email: 'person@example.test');
      container.dispose();
      repository.completion.complete();
      expect(await pending, isTrue);
      expect(states, hasLength(1));
      expect(states.single.isLoading, isTrue);
    },
  );
}
