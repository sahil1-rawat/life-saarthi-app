import 'dart:async';
import 'package:flutter/material.dart';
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

  setUp(() {
    calls.clear();
    granted = true;
    batch = [];
    drainDelay = null;
    session = ProviderContainer(
      overrides: [
        financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
      ],
    );
    messenger.setMockMethodCallHandler(ReviewPilot.control, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'status':
          return {'trusted': true, 'granted': granted, 'connected': granted};
        case 'begin':
          token = call.arguments['token'] as String;
          return granted;
        case 'drain':
          await drainDelay?.future;
          return granted ? {'alerts': batch, 'overflow': false} : null;
        case 'preview':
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
      // scrollUntilVisible stops once the label is built and ensureVisible only
      // aligns leading edges, so at 2x text an action can still straddle the
      // fold. Move the scroll until the full action bounds are on-screen,
      // assert reachability, then exercise the tap.
      Future<void> tapReachable(Finder target) async {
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
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapReachable(find.text('Try synthetic alerts'));
      expect(session.read(reviewPilotProvider), hasLength(1));
      await tapReachable(find.text('Stop and clear inbox'));
      expect(session.read(reviewPilotProvider), isEmpty);
      expect(calls, isNot(contains('settings')));
      expect(tester.takeException(), isNull);
    },
  );
}
