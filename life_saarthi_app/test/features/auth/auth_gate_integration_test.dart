import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session_scope.dart';
import 'package:life_saarthi_app/features/auth/data/repositories/auth_repository.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/login_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/widgets/auth_gate.dart';

class _UnverifiedUser extends Fake implements User {
  @override
  String get uid => 'unverified-fixture';

  @override
  String get email => 'unverified@example.test';

  @override
  bool get emailVerified => false;
}

class _AuthRepository extends Fake implements AuthRepository {
  var subscriptions = 0;
  var signOuts = 0;
  late final changes = StreamController<User?>.broadcast(
    onListen: () => subscriptions++,
  );

  @override
  Stream<User?> get authStateChanges => changes.stream;

  @override
  Future<void> logout() async {
    signOuts++;
    changes.add(null);
  }
}

void main() {
  testWidgets(
    'AuthGate retries a failed stream and keeps an unverified user out of the workspace',
    (tester) async {
      final repository = _AuthRepository();
      addTearDown(repository.changes.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      repository.changes.addError(StateError('fixture unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to restore your session.'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      await tester.pump();
      expect(repository.subscriptions, 2);

      repository.changes.add(_UnverifiedUser());
      await tester.pumpAndSettle();
      expect(find.byType(EmailVerificationScreen), findsOneWidget);
      expect(find.byType(UserSessionScope), findsNothing);
      final signOut = find.text('Sign out');
      await tester.ensureVisible(signOut);
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      expect(repository.signOuts, 1);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(UserSessionScope), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(repository.changes.hasListener, isFalse);
    },
  );
}
