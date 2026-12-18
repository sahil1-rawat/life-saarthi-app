import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/auth/data/repositories/auth_repository.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_controller.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/profile_providers.dart';
import 'package:life_saarthi_app/features/auth/presentation/widgets/profile_name_widgets.dart';
import 'package:life_saarthi_app/features/auth/utils/auth_error_mapper.dart';
import 'package:life_saarthi_app/features/auth/utils/profile_name.dart';

class _User extends Fake implements User {
  _User(this.uid, {String? name}) : displayName = name;

  @override
  final String uid;
  @override
  String? displayName;
  int writes = 0;
  bool failUpdate = false;

  @override
  Future<void> updateDisplayName(String? displayName) async {
    writes++;
    if (failUpdate) {
      throw FirebaseAuthException(code: 'network-request-failed');
    }
    this.displayName = displayName;
  }
}

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);
  @override
  final User? user;
}

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this.currentUser);
  @override
  User? currentUser;
  int creates = 0;
  String? registeredEmail;
  final createdUser = _User('new-user');

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    creates++;
    registeredEmail = email;
    currentUser = createdUser;
    return _Credential(createdUser);
  }

  @override
  Stream<User?> userChanges() => Stream<User?>.value(currentUser);
}

void main() {
  group('Profile name rules', () {
    test('trims and collapses whitespace', () {
      expect(ProfileName.normalize('  Sahil   Singh  '), 'Sahil Singh');
    });
    test('rejects blank names', () {
      expect(ProfileName.validate('  '), isNotNull);
      expect(ProfileName.validate(null), isNotNull);
    });
    test('rejects email addresses', () {
      expect(ProfileName.validate('sahiluk.singh.1233@gmail.com'), isNotNull);
    });
    test('supports international and single-word names', () {
      expect(ProfileName.validate('साहिल सिंह'), isNull);
      expect(ProfileName.greeting('साहिल सिंह'), 'साहिल');
      expect(ProfileName.greeting('Sahil'), 'Sahil');
      expect(ProfileName.validate("Anne-Marie O'Neil"), isNull);
    });
    test('enforces maximum length and rejects control characters', () {
      expect(ProfileName.validate(List.filled(80, 'a').join()), isNull);
      expect(ProfileName.validate(List.filled(81, 'a').join()), isNotNull);
      expect(ProfileName.validate('A\u0000B'), isNotNull);
    });
    test('uses first name and Friend without reading email', () {
      expect(ProfileName.greeting('  Sahil   Singh '), 'Sahil');
      expect(ProfileName.greeting(null), 'Friend');
      expect(ProfileName.greeting(''), 'Friend');
      expect(ProfileName.greeting('a@example.com'), 'Friend');
    });
  });

  group('AuthRepository profile operations', () {
    test('registration creates account and saves normalized name', () async {
      final auth = _Auth(null);
      final repo = AuthRepository(firebaseAuth: auth);
      await repo.register(
        email: ' a@example.com ',
        password: 'Abcd123!',
        fullName: '  Sahil Singh ',
      );
      expect(auth.creates, 1);
      expect(auth.registeredEmail, 'a@example.com');
      expect(auth.createdUser.displayName, 'Sahil Singh');
      expect(auth.createdUser.writes, 1);
    });
    test('invalid registration name does not create account', () async {
      final auth = _Auth(null);
      final repo = AuthRepository(firebaseAuth: auth);
      await expectLater(
        repo.register(
          email: 'a@example.com',
          password: 'Abcd123!',
          fullName: ' ',
        ),
        throwsArgumentError,
      );
      expect(auth.creates, 0);
    });
    test(
      'registration name failure identifies already-created account',
      () async {
        final auth = _Auth(null);
        auth.createdUser.failUpdate = true;
        final repo = AuthRepository(firebaseAuth: auth);
        await expectLater(
          repo.register(
            email: 'a@example.com',
            password: 'Abcd123!',
            fullName: 'Sahil',
          ),
          throwsA(isA<RegistrationNameSaveException>()),
        );
        expect(auth.creates, 1);
        expect(auth.currentUser?.uid, 'new-user');
        expect(
          AuthErrorMapper.getMessage(const RegistrationNameSaveException()),
          contains('account was created'),
        );
        auth.createdUser.failUpdate = false;
        await repo.updateDisplayName(
          expectedUid: 'new-user',
          fullName: 'Sahil',
        );
        expect(auth.createdUser.displayName, 'Sahil');
        expect(auth.creates, 1);
      },
    );
    test('existing account can edit name', () async {
      final user = _User('a', name: 'Old name');
      final repo = AuthRepository(firebaseAuth: _Auth(user));
      await repo.updateDisplayName(expectedUid: 'a', fullName: ' New   Name ');
      expect(user.displayName, 'New Name');
    });
    test('wrong UID cannot modify another account', () async {
      final user = _User('b', name: 'Account B');
      final repo = AuthRepository(firebaseAuth: _Auth(user));
      await expectLater(
        repo.updateDisplayName(expectedUid: 'a', fullName: 'Wrong'),
        throwsStateError,
      );
      expect(user.writes, 0);
      expect(user.displayName, 'Account B');
    });
    test('signed-out user cannot edit name', () async {
      final repo = AuthRepository(firebaseAuth: _Auth(null));
      await expectLater(
        repo.updateDisplayName(expectedUid: 'a', fullName: 'New'),
        throwsStateError,
      );
    });
    test('failed profile update retains previous name in fake', () async {
      final user = _User('a', name: 'Old')..failUpdate = true;
      final repo = AuthRepository(firebaseAuth: _Auth(user));
      await expectLater(
        repo.updateDisplayName(expectedUid: 'a', fullName: 'New'),
        throwsA(isA<FirebaseAuthException>()),
      );
      expect(user.displayName, 'Old');
    });
  });

  group('Registration controller', () {
    test('passes name to repository and completes successfully', () async {
      final auth = _Auth(null);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository(firebaseAuth: auth),
          ),
        ],
      );
      addTearDown(container.dispose);
      final result = await container
          .read(authControllerProvider.notifier)
          .register(
            email: 'a@example.com',
            password: 'Abcd123!',
            fullName: 'Sahil Singh',
          );
      expect(result, isTrue);
      expect(auth.createdUser.displayName, 'Sahil Singh');
      expect(container.read(authControllerProvider).hasError, isFalse);
    });
    test(
      'partial registration failure is reported without recreating account',
      () async {
        final auth = _Auth(null);
        auth.createdUser.failUpdate = true;
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              AuthRepository(firebaseAuth: auth),
            ),
          ],
        );
        addTearDown(container.dispose);
        final result = await container
            .read(authControllerProvider.notifier)
            .register(
              email: 'a@example.com',
              password: 'Abcd123!',
              fullName: 'Sahil',
            );
        expect(result, isFalse);
        expect(
          container.read(authControllerProvider).error,
          isA<RegistrationNameSaveException>(),
        );
        expect(auth.creates, 1);
      },
    );
  });

  group('Session-specific profile provider', () {
    test('emits matching account profile', () async {
      final container = ProviderContainer(
        overrides: [
          profileSessionUidProvider.overrideWithValue('a'),
          authRepositoryProvider.overrideWithValue(
            AuthRepository(
              firebaseAuth: _Auth(_User('a', name: 'Sahil Singh')),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      // Riverpod 3 pauses providers without active listeners.
      final subscription = container.listen(profileAccountProvider, (_, _) {});
      addTearDown(subscription.close);
      final result = await container
          .read(profileAccountProvider.future)
          .timeout(const Duration(seconds: 5));
      expect(result?.uid, 'a');
      expect(result?.displayName, 'Sahil Singh');
    });
    test('never exposes other account profile', () async {
      final container = ProviderContainer(
        overrides: [
          profileSessionUidProvider.overrideWithValue('a'),
          authRepositoryProvider.overrideWithValue(
            AuthRepository(firebaseAuth: _Auth(_User('b', name: 'Account B'))),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(profileAccountProvider, (_, _) {});
      addTearDown(subscription.close);
      expect(
        await container
            .read(profileAccountProvider.future)
            .timeout(const Duration(seconds: 5)),
        isNull,
      );
    });
  });

  group('Profile widgets', () {
    Future<void> openEditor(
      WidgetTester tester,
      Future<void> Function(String) onSave, {
      String initialName = '',
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ProfileNameEditor(
                      initialName: initialName,
                      onSave: onSave,
                    ),
                  ),
                  child: const Text('Open editor'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
    }

    testWidgets('greeting follows profile stream and missing-name fallback', (
      tester,
    ) async {
      final stream = StreamController<ProfileAccount?>.broadcast();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            profileAccountProvider.overrideWith((ref) => stream.stream),
          ],
          child: const MaterialApp(home: Scaffold(body: ProfileGreeting())),
        ),
      );
      expect(find.text('Friend 👋'), findsOneWidget);
      stream.add(const ProfileAccount(uid: 'a', displayName: 'Sahil Singh'));
      await tester.pumpAndSettle();
      expect(find.text('Sahil 👋'), findsOneWidget);
      stream.add(const ProfileAccount(uid: 'a', displayName: 'New Name'));
      await tester.pumpAndSettle();
      expect(find.text('New 👋'), findsOneWidget);
      stream.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Friend 👋'), findsOneWidget);
      // Unmount the consumer before closing the stream. Do not await a
      // controller close directly in the widget test's fake-async zone.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      unawaited(stream.close());
      await tester.pump();
    });
    testWidgets('editor rejects empty input and saves normalized name', (
      tester,
    ) async {
      final saved = <String>[];
      await openEditor(tester, (name) async {
        saved.add(name);
      });
      await tester.tap(find.text('Save name'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your name.'), findsOneWidget);
      expect(saved, isEmpty);
      await tester.enterText(
        find.byKey(const Key('profile-full-name')),
        '  Sahil   Singh ',
      );
      await tester.pumpAndSettle();
      expect(find.text('Please enter your name.'), findsNothing);
      expect(saved, isEmpty);
      await tester.tap(find.text('Save name'));
      await tester.pumpAndSettle();
      expect(saved, ['Sahil Singh']);
      expect(find.text('Edit Profile'), findsNothing);
    });
    testWidgets('failed update displays error and permits retry', (
      tester,
    ) async {
      var calls = 0;
      await openEditor(tester, (_) async {
        calls++;
        if (calls == 1) {
          throw FirebaseAuthException(code: 'network-request-failed');
        }
      }, initialName: 'Sahil');
      await tester.tap(find.text('Save name'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please check your internet connection and try again.'),
        findsOneWidget,
      );
      expect(find.text('Edit Profile'), findsOneWidget);
      await tester.tap(find.text('Save name'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Edit Profile'), findsNothing);
    });
    testWidgets('active save disables duplicate submission and cancel', (
      tester,
    ) async {
      final completion = Completer<void>();
      var calls = 0;
      await openEditor(tester, (_) {
        calls++;
        return completion.future;
      }, initialName: 'Sahil');
      await tester.tap(find.text('Save name'));
      await tester.pump();
      expect(calls, 1);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Saving…'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
            .onPressed,
        isNull,
      );
      completion.complete();
      await tester.pumpAndSettle();
      expect(find.text('Edit Profile'), findsNothing);
    });
    testWidgets('cancel makes no profile write', (tester) async {
      var calls = 0;
      await openEditor(tester, (_) async {
        calls++;
      }, initialName: 'Sahil');
      await tester.enterText(
        find.byKey(const Key('profile-full-name')),
        'Other',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });
  });
}
