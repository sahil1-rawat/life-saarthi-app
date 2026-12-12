import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category_initialization_result.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';

class _ControlledRepository extends FinanceCategoryRepository {
  _ControlledRepository()
    : super(databaseService: DatabaseService.forUser('unused'));

  final attempts = <Completer<FinanceCategoryInitializationResult>>[];
  final reads = <Completer<List<FinanceCategory>>>[];

  @override
  Future<FinanceCategoryInitializationResult> initializeDefaultCategories() {
    final attempt = Completer<FinanceCategoryInitializationResult>();
    attempts.add(attempt);
    return attempt.future;
  }

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) {
    final read = Completer<List<FinanceCategory>>();
    reads.add(read);
    return read.future;
  }
}

void main() {
  final provider = financeCategoryInitializationProvider;
  final category = DefaultFinanceCategories.all.first.toCategory(
    timestamp: DateTime.utc(2026),
  );
  final inserted = FinanceCategoryInitializationResult({
    category.id: FinanceCategoryInitializationOutcome.inserted,
  });
  final conflict = FinanceCategoryInitializationResult({
    category.id: FinanceCategoryInitializationOutcome.archivedNameConflict,
  });

  late _ControlledRepository repository;
  late ProviderContainer container;
  late FinanceCategoryInitializationController controller;
  setUp(() {
    repository = _ControlledRepository();
    container = ProviderContainer.test(
      overrides: [
        financeCategoryRepositoryProvider.overrideWithValue(repository),
      ],
    );
    controller = container.read(provider.notifier);
  });

  test(
    'starts idle and coalesces concurrent requests without loading categories',
    () async {
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.idle,
      );
      final attempt = controller.retry();
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.initializing,
      );
      expect(controller.retry(), same(attempt));
      repository.attempts.single.complete(inserted);
      await attempt;
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.ready,
      );
      expect(container.read(provider).result, same(inserted));
      expect(container.exists(financeCategoryNotifierProvider), isFalse);
    },
  );

  test(
    'distinguishes conflicts, failed rechecks and a successful retry',
    () async {
      final first = controller.retry();
      repository.attempts.single.complete(conflict);
      await first;
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.readyWithConflicts,
      );
      final recheck = controller.retry();
      repository.attempts.last.completeError(StateError('seed failed'));
      await recheck;
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.failed,
      );
      expect(container.read(provider).result, same(conflict));
      final retry = controller.retry();
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.initializing,
      );
      repository.attempts.last.complete(inserted);
      await retry;
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.ready,
      );
      expect(container.read(provider).result, same(inserted));
      expect(repository.attempts, hasLength(3));
    },
  );

  test(
    'an initialized collection supersedes a pending older category read',
    () async {
      container.read(financeCategoryNotifierProvider);
      await Future<void>.value();
      final oldRead = repository.reads.single;
      final attempt = controller.retry();
      repository.attempts.single.complete(inserted);
      await Future<void>.value();
      repository.reads.last.complete([category]);
      await attempt;
      oldRead.complete([]);
      await Future<void>.value();
      expect(container.read(financeCategoryNotifierProvider).categories, [
        category,
      ]);
    },
  );

  test(
    'refresh failure preserves the usable list and committed seed result',
    () async {
      final notifier = container.read(financeCategoryNotifierProvider.notifier);
      final load = notifier.refresh();
      repository.reads.single.complete([category]);
      await load;

      final attempt = controller.retry();
      repository.attempts.single.complete(inserted);
      await Future<void>.value();
      repository.reads.last.completeError(StateError('read failed'));
      await attempt;
      expect(
        container.read(provider).status,
        FinanceCategoryInitializationStatus.ready,
      );
      expect(container.read(provider).result, same(inserted));
      final categoryState = container.read(financeCategoryNotifierProvider);
      expect(categoryState.categories, [category]);
      expect(categoryState.loadFailure, FinanceCategoryLoadFailure.refresh);
    },
  );

  test('closing rejects retries and suppresses an admitted result', () async {
    final attempt = controller.retry();
    container.read(userSessionLifecycleProvider).beginClose();
    await expectLater(controller.retry(), throwsStateError);
    repository.attempts.single.complete(inserted);
    await attempt;
    expect(
      container.read(provider).status,
      FinanceCategoryInitializationStatus.initializing,
    );
    expect(container.read(provider).result, isNull);
  });

  test('disposed coordinator suppresses an obsolete result', () async {
    final statuses = <FinanceCategoryInitializationStatus>[];
    container.listen(provider, (_, next) => statuses.add(next.status));
    final attempt = controller.retry();
    container.dispose();
    repository.attempts.single.complete(inserted);
    await attempt;
    expect(statuses, [FinanceCategoryInitializationStatus.initializing]);
  });
}
