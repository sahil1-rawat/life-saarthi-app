import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/review_pilot.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/review_pilot_screen.dart';

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [];
  @override
  bool get isSessionClosing => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final source = reviewSources.keys.first, bank = reviewSources.keys.last;
  late ProviderContainer session;
  late String token;
  late List<Map<String, Object?>> batch;
  late bool granted;
  Completer<void>? drainDelay;
  bool overflowFlag = false,
      beginFails = false,
      drainFails = false,
      untrusted = false;
  Completer<void>? previewDelay;
  final calls = <String>[];
  Map<String, Object?> fields({
    String? pkg,
    String amount = '1,23,456.01',
    String ref = '000000000001',
    String delivery = 'key',
  }) => {
    'source': pkg ?? source,
    'action': pkg == bank ? 'debited' : 'paid',
    'amount': amount,
    'posted': 1797811200000,
    'delivery': delivery,
    'suffix': '3456',
    'reference': ref,
    'party': 'Fixture',
  };
  Future<void> event(String generation, String method) async {
    await messenger.handlePlatformMessage(
      '${ReviewPilot.control.name}/$generation',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
      (_) {},
    );
  }

  // scrollUntilVisible stops once the label is built and ensureVisible only
  // aligns leading edges, so at 2x text an action can still straddle the
  // fold. Move the scroll until the full action bounds are on-screen,
  // assert reachability, then exercise the tap (AGENTS.md §16).
  Future<void> tapReachable(
    WidgetTester tester,
    Finder target, {
    bool tap = true,
  }) async {
    final height =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    for (var step = 0; step < 24; step++) {
      if (target.evaluate().isEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();
        continue;
      }
      final rect = tester.getRect(target);
      if (rect.top >= 0 && rect.bottom <= height) break;
      await tester.drag(
        find.byType(ListView),
        Offset(0, rect.bottom > height ? -100 : 100),
      );
      await tester.pumpAndSettle();
    }
    expect(target, findsOneWidget);
    final rect = tester.getRect(target);
    expect(
      rect.top,
      greaterThanOrEqualTo(0),
      reason: 'action must be reachable',
    );
    expect(
      rect.bottom,
      lessThanOrEqualTo(height),
      reason: 'action must be reachable',
    );
    if (tap) {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
  }

  setUp(() {
    calls.clear();
    granted = true;
    batch = [];
    drainDelay = null;
    overflowFlag = false;
    beginFails = false;
    drainFails = false;
    untrusted = false;
    previewDelay = null;
    session = ProviderContainer(
      overrides: [
        financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
      ],
    );
    messenger.setMockMethodCallHandler(ReviewPilot.control, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'status':
          return {
            'trusted': !untrusted,
            'granted': granted,
            'connected': granted,
          };
        case 'begin':
          if (beginFails) throw PlatformException(code: 'unavailable');
          token = call.arguments['token'] as String;
          return granted;
        case 'drain':
          await drainDelay?.future;
          if (drainFails) throw PlatformException(code: 'unavailable');
          return granted ? {'alerts': batch, 'overflow': overflowFlag} : null;
        case 'preview':
          await previewDelay?.future;
          return [fields(), fields()];
        default:
          return null;
      }
    });
  });
  tearDown(() {
    session.dispose();
    messenger.setMockMethodCallHandler(ReviewPilot.control, null);
  });
  test(
    'rejects invalid grouping, bounds and dates and preserves one paise',
    () {
      for (final amount in [
        '0',
        '0.001',
        '1,2,300',
        '-1',
        '90071992547409.92',
      ]) {
        expect(ReviewAlert.fromMap(fields(amount: amount)), isNull);
      }
      expect(ReviewAlert.fromMap(fields(amount: '0.01'))!.paise, 1);
      expect(
        ReviewAlert.fromMap({...fields(), 'eventTime': '2026-02-30T00:00:00Z'}),
        isNull,
      );
      expect(ReviewAlert.fromMap(fields(pkg: 'com.example.other')), isNull);
    },
  );
  test(
    'deduplicates delivery, reconciles scoped bank matches after explicit mapping and preserves conflicting evidence',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      expect(await pilot.start(source), isTrue);
      batch = [fields(), fields(), fields(pkg: 'com.example.other')];
      await event(token, 'available');
      var items = session.read(reviewPilotProvider);
      expect(items, hasLength(1));
      expect(items.single.alert.paise, 12345601);
      expect(items.single.account, isNull);
      pilot.mapAccount(items.single.alert.id, 'account-A', reuse: true);
      pilot.stop();
      expect(await pilot.start(bank), isTrue);
      batch = [fields(pkg: bank, delivery: 'bank')];
      await event(token, 'available');
      items = session.read(reviewPilotProvider);
      expect(items.first.status, ReviewStatus.reviewRequired);
      pilot.mapAccount(items.first.alert.id, 'account-A', reuse: true);
      expect(
        session.read(reviewPilotProvider).first.status,
        ReviewStatus.duplicate,
      );
      batch = [fields(pkg: bank, amount: '5.00', delivery: 'bank')];
      await event(token, 'available');
      expect(
        session.read(reviewPilotProvider).first.status,
        ReviewStatus.reviewRequired,
      );
      batch = [
        fields(
          pkg: bank,
          amount: '5.00',
          ref: '000000000002',
          delivery: 'another',
        ),
      ];
      await event(token, 'available');
      items = session.read(reviewPilotProvider);
      expect(items, hasLength(4));
      expect(items.first.status, ReviewStatus.detected);
      pilot.mark(items.first.alert.id, ReviewStatus.ignored);
      expect(
        session.read(reviewPilotProvider).first.status,
        ReviewStatus.ignored,
      );
      pilot.clear();
      expect(session.read(reviewPilotProvider), isEmpty);
    },
  );
  test(
    'records only mapped alerts with a ledger reference and keeps distinct equal payments separate',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      expect(await pilot.start(source), isTrue);
      batch = [fields()];
      await event(token, 'available');
      pilot.mapAccount(
        session.read(reviewPilotProvider).first.alert.id,
        'account-A',
        reuse: true,
      );
      // recorded is rejected without a ledger reference, then accepted with one.
      pilot.mark(
        session.read(reviewPilotProvider).first.alert.id,
        ReviewStatus.recorded,
      );
      expect(
        session.read(reviewPilotProvider).first.status,
        isNot(ReviewStatus.recorded),
      );
      pilot.mark(
        session.read(reviewPilotProvider).first.alert.id,
        ReviewStatus.recorded,
        ledgerId: 'ledger-1',
      );
      expect(
        session.read(reviewPilotProvider).first.status,
        ReviewStatus.recorded,
      );
      expect(session.read(reviewPilotProvider).first.ledgerId, 'ledger-1');
      // Distinct equal payments with fresh delivery keys and references stay separate events.
      batch = [
        fields(ref: '000000000009', delivery: 'second'),
        fields(ref: '000000000010', delivery: 'third'),
      ];
      await event(token, 'available');
      final items = session.read(reviewPilotProvider);
      expect(items, hasLength(3));
      expect(items.first.status, ReviewStatus.detected);
      expect(items[1].status, ReviewStatus.detected);
      expect(items.first.alert.paise, 12345601);
      expect(items.last.status, ReviewStatus.recorded);
      // After clear, mappings are gone and an unmapped alert cannot be recorded.
      pilot.clear();
      expect(await pilot.start(source), isTrue);
      batch = [fields(delivery: 'fourth')];
      await event(token, 'available');
      final unmapped = session.read(reviewPilotProvider).first;
      expect(unmapped.account, isNull);
      pilot.mark(
        unmapped.alert.id,
        ReviewStatus.recorded,
        ledgerId: 'ledger-2',
      );
      expect(
        session.read(reviewPilotProvider).first.status,
        isNot(ReviewStatus.recorded),
      );
      pilot.clear();
      expect(session.read(reviewPilotProvider), isEmpty);
    },
  );
  test(
    'revocation stops intake and a late callback cannot reach a replacement session',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      await pilot.start(source);
      final old = token;
      granted = false;
      await event(old, 'available');
      expect(pilot.active, isFalse);
      expect(await pilot.start(source), isFalse);
      granted = true;
      await pilot.start(source);
      drainDelay = Completer<void>();
      batch = [fields()];
      final pending = event(token, 'available');
      await Future<void>.delayed(Duration.zero);
      session.read(userSessionLifecycleProvider).beginClose();
      pilot.clear();
      final replacement = ProviderContainer();
      addTearDown(replacement.dispose);
      expect(
        await replacement.read(reviewPilotProvider.notifier).start(source),
        isTrue,
      );
      drainDelay!.complete();
      await pending;
      await event(old, 'available');
      expect(session.read(reviewPilotProvider), isEmpty);
      expect(replacement.read(reviewPilotProvider), isEmpty);
    },
  );
  testWidgets(
    'review preview at 2x requires no access and clears transient rows',
    (tester) async {
      tester.view.physicalSize = const Size(320, 550);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: session,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: const ReviewPilotScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('begin')));
      await tapReachable(tester, find.text('Try synthetic alerts'));
      expect(session.read(reviewPilotProvider), hasLength(1));
      await tapReachable(tester, find.text('Stop and clear inbox'));
      expect(session.read(reviewPilotProvider), isEmpty);
      expect(calls, isNot(contains('settings')));
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'start guards reject double activation, synthetic runs and unknown sources',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      expect(await pilot.start(source), isTrue);
      // A second source cannot start while one generation is active.
      expect(await pilot.start(bank), isFalse);
      // Preview is ignored while live intake is active.
      await pilot.preview(bank);
      expect(session.read(reviewPilotProvider), isEmpty);
      pilot.stop();
      expect(pilot.active, isFalse);
      // Synthetic preview occupies the pilot until it is cleared.
      await pilot.preview(source);
      expect(session.read(reviewPilotProvider), hasLength(1));
      expect(await pilot.start(source), isFalse);
      // Unknown sources are rejected for both start and preview.
      expect(await pilot.start('com.example.other'), isFalse);
      pilot.clear();
      await pilot.preview('com.example.other');
      expect(session.read(reviewPilotProvider), isEmpty);
    },
  );
  test(
    'begin and drain failures stop intake instead of failing silently',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      beginFails = true;
      expect(await pilot.start(source), isFalse);
      expect(pilot.active, isFalse);
      beginFails = false;
      expect(await pilot.start(source), isTrue);
      drainFails = true;
      batch = [fields()];
      await event(token, 'available');
      expect(pilot.active, isFalse);
      expect(session.read(reviewPilotProvider), isEmpty);
    },
  );
  test(
    'native stopped event detaches and repeat drains never duplicate admissions',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      expect(await pilot.start(source), isTrue);
      batch = [fields()];
      await event(token, 'available');
      expect(session.read(reviewPilotProvider), hasLength(1));
      // Re-delivering the same delivery key never duplicates an admission.
      await event(token, 'available');
      expect(session.read(reviewPilotProvider), hasLength(1));
      // A native stop detaches intake; a fresh generation can start again.
      await event(token, 'stopped');
      expect(pilot.active, isFalse);
      expect(await pilot.start(source), isTrue);
    },
  );
  test(
    'native overflow flag marks clipping while the batch is admitted',
    () async {
      final pilot = session.read(reviewPilotProvider.notifier);
      expect(await pilot.start(source), isTrue);
      overflowFlag = true;
      batch = [fields(), fields(ref: '000000000002', delivery: 'k2')];
      await event(token, 'available');
      expect(pilot.clipped, isTrue);
      expect(session.read(reviewPilotProvider), hasLength(2));
      pilot.clear();
      expect(pilot.clipped, isFalse);
    },
  );
  test('inbox caps at one hundred alerts and skips the rest', () async {
    final pilot = session.read(reviewPilotProvider.notifier);
    expect(await pilot.start(source), isTrue);
    batch = [
      for (var i = 0; i < 101; i++)
        fields(ref: i.toString().padLeft(12, '0'), delivery: 'd$i'),
    ];
    await event(token, 'available');
    expect(session.read(reviewPilotProvider), hasLength(100));
    expect(pilot.clipped, isTrue);
    pilot.clear();
    expect(session.read(reviewPilotProvider), isEmpty);
  });
  test('clearing a suffix mapping leaves later alerts unmapped', () async {
    final pilot = session.read(reviewPilotProvider.notifier);
    expect(await pilot.start(source), isTrue);
    batch = [fields()];
    await event(token, 'available');
    final id = session.read(reviewPilotProvider).first.alert.id;
    pilot.mapAccount(id, 'account-A', reuse: true);
    pilot.mapAccount(id, 'account-A', reuse: false);
    // The removed mapping must not apply to future admissions.
    batch = [fields(ref: '000000000002', delivery: 'k2')];
    await event(token, 'available');
    final later = session.read(reviewPilotProvider).first;
    expect(later.account, isNull);
    expect(later.status, ReviewStatus.reviewRequired);
  });
  test('preview completing after session close publishes nothing', () async {
    final pilot = session.read(reviewPilotProvider.notifier);
    previewDelay = Completer<void>();
    final pending = pilot.preview(source);
    await Future<void>.delayed(Duration.zero);
    session.read(userSessionLifecycleProvider).beginClose();
    previewDelay!.complete();
    await pending;
    expect(session.read(reviewPilotProvider), isEmpty);
    expect(pilot.synthetic, isFalse);
  });
  testWidgets(
    'dark theme keeps pilot actions and review controls reachable at 320x550 and 2x text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 550);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: session,
          child: MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: ThemeMode.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: const ReviewPilotScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(ReviewPilotScreen))).brightness,
        Brightness.dark,
      );
      // Touch targets stay at least 40 px tall at 2x text. The button sits
      // below the fold at this geometry, so bring it on-screen first.
      await tapReachable(
        tester,
        find.widgetWithText(TextButton, 'Refresh status'),
        tap: false,
      );
      expect(
        tester
            .getSize(find.widgetWithText(TextButton, 'Refresh status'))
            .height,
        greaterThanOrEqualTo(40),
      );
      await tapReachable(tester, find.text('Try synthetic alerts'));
      expect(session.read(reviewPilotProvider), hasLength(1));
      // The review action is reachable, labeled and exposes a tap action.
      await tapReachable(
        tester,
        find.widgetWithText(TextButton, 'Ignore'),
        tap: false,
      );
      final ignoreData = tester
          .getSemantics(find.widgetWithText(TextButton, 'Ignore'))
          .getSemanticsData();
      expect(ignoreData.label, 'Ignore');
      expect(ignoreData.hasAction(SemanticsAction.tap), isTrue);
      expect(find.text('Choose Finance account'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Ignore'));
      await tester.pumpAndSettle();
      expect(
        session.read(reviewPilotProvider).first.status,
        ReviewStatus.ignored,
      );
      expect(find.text('Return to review'), findsOneWidget);
      // The clear action sits at the top of the list and was evicted from
      // the cache extent while the card was on-screen; sweep back up until
      // it is built again, then align and tap it.
      final clearButton = find.widgetWithText(
        TextButton,
        'Stop and clear inbox',
      );
      for (var step = 0; step < 30 && clearButton.evaluate().isEmpty; step++) {
        await tester.drag(find.byType(ListView), const Offset(0, 300));
        await tester.pumpAndSettle();
      }
      await tapReachable(tester, clearButton);
      expect(session.read(reviewPilotProvider), isEmpty);
      handle.dispose();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'activation requires explicit consent and exposes accessible stop control',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: session,
          child: MaterialApp(home: const ReviewPilotScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Start detection');
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(
        tester.getSemantics(start).getSemanticsData().label,
        'Start detection',
      );
      // The detected-transactions landmark is exposed to screen readers.
      expect(
        tester
            .getSemantics(find.text('Detected transactions'))
            .getSemanticsData()
            .label,
        'Detected transactions',
      );
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('begin')));
      expect(calls, isNot(contains('settings')));
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
      expect(
        tester
            .getSemantics(start)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(calls, contains('begin'));
      expect(session.read(reviewPilotProvider.notifier).active, isTrue);
      final stop = find.widgetWithText(OutlinedButton, 'Stop detection');
      expect(
        tester
            .getSemantics(stop)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(session.read(reviewPilotProvider.notifier).active, isFalse);
      handle.dispose();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'unverified publisher certificate fails closed and blocks activation',
    (tester) async {
      untrusted = true;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: session,
          child: MaterialApp(home: const ReviewPilotScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Source unavailable or publisher certificate unverified for this build.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Start detection');
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('begin')));
      expect(session.read(reviewPilotProvider.notifier).active, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'native overflow surfaces a capacity notice that clearing resets',
    (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: session,
          child: MaterialApp(home: const ReviewPilotScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Start detection'));
      await tester.pumpAndSettle();
      expect(session.read(reviewPilotProvider.notifier).active, isTrue);
      overflowFlag = true;
      batch = [fields()];
      await event(token, 'available');
      await tester.pumpAndSettle();
      expect(
        find.text('Inbox capacity reached. Some alerts were skipped.'),
        findsOneWidget,
      );
      expect(session.read(reviewPilotProvider), hasLength(1));
      await tester.tap(find.widgetWithText(TextButton, 'Stop and clear inbox'));
      await tester.pumpAndSettle();
      expect(session.read(reviewPilotProvider), isEmpty);
      expect(
        find.text('Inbox capacity reached. Some alerts were skipped.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
