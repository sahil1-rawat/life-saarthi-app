import 'dart:async';
import 'dart:io';

// QA-C01.02.2: the COMPLETE authenticated sign-out flow — real AuthGate,
// AuthController, AuthRepository, UserSessionScope, UserSession,
// TaskNotifier and TaskRepository against real SQLite. The Firebase auth
// boundary is SIMULATED at the platform layer (stubbed FirebaseAuthPlatform
// with a controllable auth-state stream); actual Firebase sign-out and
// physical-device verification remain separate and pending.
//
// Harness facts established by probe while writing this test:
// * SQLite runs through a noIsolate FFI factory so database operations
//   complete inside the widget test's fake-async zone (the mechanism the
//   Finance integration tests use).
// * sqflite's OPEN path additionally awaits real dart:io file I/O
//   (existence check + parent directory creation), which cannot complete in
//   the fake-async zone alone. Waits that cover session initialization
//   therefore interleave tester.runAsync (real event-loop turns) with
//   frames; waits after the database is open need only fake pumps.
// * Timer-based waits (Future.delayed, including Duration.zero) never
//   complete in the fake-async zone without elapsed-time pumps; every wait
//   here is a bounded fake-time pump loop, never an unbounded pumpAndSettle
//   or a bare fake-zone await.
// * The app lifecycle is set to inactive (not paused): paused/hidden/
//   detached disable frame scheduling so no tree would mount, while
//   TaskAutoSyncLifecycle treats inactive as background, keeping automatic
//   sync paused so this test never requests Firestore.
// ignore: depend_on_referenced_packages
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/app_shell.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_scope.dart';
import 'package:life_saarthi_app/features/auth/presentation/screens/login_screen.dart';
import 'package:life_saarthi_app/features/auth/presentation/widgets/auth_gate.dart';
import 'package:life_saarthi_app/features/more/presentation/more_screen.dart';
import 'package:life_saarthi_app/features/tasks/data/models/task.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_notifier.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _uid = 'authgate-signout-user';

class _LocalAuth extends FirebaseAuthPlatform {
  final StreamController<UserPlatform?> _userChanges =
      StreamController<UserPlatform?>.broadcast();

  @override
  UserPlatform? currentUser;

  void authenticate(String uid) {
    currentUser = _VerifiedUser(this, uid);
  }

  @override
  Stream<UserPlatform?> userChanges() async* {
    final user = currentUser;
    if (user != null) yield user;
    yield* _userChanges.stream;
  }

  @override
  Future<void> signOut() async {
    currentUser = null;
    _userChanges.add(null);
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;
}

class _NoMultiFactor extends MultiFactorPlatform {
  _NoMultiFactor(super.auth);
}

class _VerifiedUser extends UserPlatform {
  _VerifiedUser(FirebaseAuthPlatform auth, String uid)
    : super(
        auth,
        _NoMultiFactor(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(
            uid: uid,
            isAnonymous: false,
            isEmailVerified: true,
          ),
          providerData: [],
        ),
      );
}

Task _createTask(String id, {String title = 'Original title'}) {
  return Task(
    id: id,
    title: title,
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: DateTime.utc(2026, 12, 14),
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder target, {
  bool realIo = false,
}) async {
  for (var turn = 0; turn < 200; turn++) {
    if (target.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 20));
    if (realIo) {
      // Give the real event loop a turn so pending dart:io futures (the
      // sqflite open path) can complete; fake pumps alone cannot.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
  }
  expect(target, findsWidgets, reason: 'Timed out waiting for $target');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final auth = _LocalAuth();
  late DatabaseFactory? previousFactory;
  late Directory directory;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
    // Keep automatic Task sync paused so this test never requests Firestore:
    // TaskAutoSyncLifecycle treats every state except resumed as background.
    // Use inactive rather than paused because the test binding disables frame
    // scheduling for paused/hidden/detached (no widget tree would mount),
    // while inactive keeps frames enabled.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  });

  setUp(() async {
    previousFactory = databaseFactoryOrNull;
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_authgate_signout_',
    );
    // noIsolate so real SQLite futures complete inside the fake-async zone.
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    await factory.setDatabasesPath(directory.path);
    databaseFactory = factory;
    auth.currentUser = null;
  });

  tearDown(() async {
    databaseFactory = previousFactory;
    await directory.delete(recursive: true);
  });

  testWidgets(
    'complete authenticated sign-out drains an in-flight task write and reaches the sign-in screen',
    (tester) async {
      auth.authenticate(_uid);
      ProviderContainer? sessionContainer;
      final entered = Completer<void>();
      final release = Completer<void>();
      // A held transaction must never survive a failed run.
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });

      try {
        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: AuthGate())),
        );

        // The simulated auth stream delivers the verified user and the real
        // UserSessionScope begins initializing the real session.
        await _pumpUntil(tester, find.byType(UserSessionScope));

        // The session container is the UncontrolledProviderScope INSIDE the
        // UserSessionScope. The root ProviderScope renders its own internal
        // UncontrolledProviderScope, which must not be mistaken for it.
        final sessionScope = find.descendant(
          of: find.byType(UserSessionScope),
          matching: find.byType(UncontrolledProviderScope),
        );
        await _pumpUntil(tester, sessionScope, realIo: true);
        final container = tester
            .widget<UncontrolledProviderScope>(sessionScope)
            .container;
        sessionContainer = container;

        final repository = container.read(taskRepositoryProvider);
        final task = _createTask('signout-A');
        await repository.insertTask(task);
        await container.read(taskNotifierProvider.future);

        // Hold the database so the update stays accepted-but-uncommitted.
        final database = container.read(databaseProvider);
        final held = database.runOperation(
          (db) => db.transaction((_) async {
            entered.complete();
            await release.future;
          }),
        );
        var heldCompleted = false;
        held.whenComplete(() => heldCompleted = true);
        // Bounded deterministic wait for the hold to engage; never await a
        // fake-zone future without pumping when timers may be involved.
        for (var turn = 0; turn < 100 && !entered.isCompleted; turn++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(
          entered.isCompleted,
          isTrue,
          reason: 'The held transaction must engage.',
        );

        // The user-driven update runs through the real TaskNotifier.
        final update = container
            .read(taskNotifierProvider.notifier)
            .updateTask(task.copyWith(title: 'Renamed during sign-out'));
        Object? updateError;
        var updateCompleted = false;
        update.then(
          (_) => updateCompleted = true,
          onError: (Object error) {
            updateError = error;
          },
        );

        // Let the accepted write reach the queued database handler. Fake
        // time only: Future.delayed(Duration.zero) is timer-based and never
        // completes in the fake-async zone without elapsed-time pumps.
        for (var turn = 0; turn < 5; turn++) {
          await tester.pump(const Duration(milliseconds: 10));
        }

        // Drive sign-out through the real UI chain: More tab -> Sign out ->
        // confirm. This runs the real AuthController.logout() and
        // AuthRepository.logout() into the simulated auth boundary.
        await tester.tap(find.text('More'));
        await _pumpUntil(tester, find.byType(MoreScreen));
        final signOutTile = find.text('Sign out');
        await tester.scrollUntilVisible(
          signOutTile,
          160,
          scrollable: find
              .descendant(
                of: find.byType(MoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(signOutTile);
        // Bounded waits instead of unbounded pumpAndSettle: any endless
        // animation (e.g. the signing-out spinner) would spin forever.
        final confirmButton = find.widgetWithText(FilledButton, 'Sign out');
        await _pumpUntil(tester, confirmButton);
        for (var turn = 0; turn < 5; turn++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        await tester.tap(confirmButton);

        // The auth stream emits null; AuthGate rebuilds to the signed-out
        // flow and disposes UserSessionScope, closing the session while the
        // update drains.
        await _pumpUntil(tester, find.byType(LoginScreen));

        // Release the hold: the accepted update commits and the drain
        // completes. A committed write must never report failure, and the
        // retired session must never surface as a StateError.
        release.complete();
        for (
          var turn = 0;
          turn < 300 && !updateCompleted && updateError == null;
          turn++
        ) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        // Let the retirement chain (container disposal, database close)
        // finish so no database handle outlives this test.
        for (var turn = 0; turn < 20; turn++) {
          await tester.pump(const Duration(milliseconds: 10));
        }

        expect(
          updateError,
          isNull,
          reason: 'A drained write must commit cleanly.',
        );
        expect(updateCompleted, isTrue);
        expect(heldCompleted, isTrue);

        // The signed-in workspace is gone; only the sign-in screen remains.
        expect(find.byType(UserSessionScope), findsNothing);
        expect(find.byType(AppShell), findsNothing);
        expect(find.byType(LoginScreen), findsOneWidget);

        // The committed write survived the complete sign-out path, kept its
        // atomic outbox bookkeeping (insert + drained update, no
        // duplicates), and stays isolated from another user.
        await tester.runAsync(() async {
          final db = DatabaseService.forUser(_uid);
          try {
            final rows = await db.runOperation(
              (d) =>
                  d.query('tasks', where: 'id = ?', whereArgs: ['signout-A']),
            );
            expect(rows, hasLength(1));
            expect(rows.single['title'], 'Renamed during sign-out');

            final outbox = await db.runOperation(
              (d) => d.query(
                'task_sync_outbox',
                where: 'task_id = ? AND status = ?',
                whereArgs: ['signout-A', 'pending'],
              ),
            );
            expect(outbox, hasLength(2));

            final other = DatabaseService.forUser('authgate-signout-other');
            try {
              final otherRows = await other.runOperation(
                (d) => d.query('tasks'),
              );
              expect(otherRows, isEmpty);
            } finally {
              await other.close();
            }
          } finally {
            await db.close();
          }
        });

        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        // Best effort: unblock any held write and close a session database
        // a failed run leaked, so the temp directory can be deleted.
        if (!release.isCompleted) release.complete();
        try {
          await tester.pumpWidget(const SizedBox.shrink());
        } catch (_) {
          // The tree may already be partially torn down after a failure.
        }
        final container = sessionContainer;
        if (container != null) {
          try {
            var closeCompleted = false;
            container
                .read(databaseProvider)
                .close()
                .then(
                  (_) => closeCompleted = true,
                  onError: (Object _) => closeCompleted = true,
                );
            for (var turn = 0; turn < 100 && !closeCompleted; turn++) {
              await tester.pump(const Duration(milliseconds: 10));
            }
          } catch (_) {
            // The session may already be closed by the sign-out path.
          }
        }
      }
    },
  );
}
