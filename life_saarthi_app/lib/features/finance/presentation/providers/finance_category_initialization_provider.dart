import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/utils/app_logger_utils.dart';

import '../../data/models/finance_category_initialization_result.dart';
import 'finance_category_notifier.dart';
import 'finance_category_repository_provider.dart';

enum FinanceCategoryInitializationStatus {
  idle,
  initializing,
  ready,
  readyWithConflicts,
  failed,
}

final class FinanceCategoryInitializationState {
  const FinanceCategoryInitializationState._(this.status, [this.result]);

  final FinanceCategoryInitializationStatus status;

  /// The most recent committed result, including during a retry or failure.
  final FinanceCategoryInitializationResult? result;
}

final financeCategoryInitializationProvider =
    NotifierProvider<
      FinanceCategoryInitializationController,
      FinanceCategoryInitializationState
    >(FinanceCategoryInitializationController.new);

class FinanceCategoryInitializationController
    extends Notifier<FinanceCategoryInitializationState> {
  Future<void>? _inFlight;
  late UserSessionLifecycle _lifecycle;

  @override
  FinanceCategoryInitializationState build() {
    _lifecycle = ref.read(userSessionLifecycleProvider);
    return const FinanceCategoryInitializationState._(
      FinanceCategoryInitializationStatus.idle,
    );
  }

  /// Runs the seed transaction again, or joins the current attempt.
  /// Transaction failures are reported through [FinanceCategoryInitializationState].
  Future<void> retry() {
    final attemptRef = ref;
    if (!_isActive(attemptRef)) {
      return Future.error(
        StateError('The Finance category session has ended.'),
      );
    }
    final active = _inFlight;
    if (active != null) return active;

    final completion = Completer<void>();
    final attempt = completion.future;
    _inFlight = attempt;
    completion.complete(
      _initialize(attemptRef).whenComplete(() {
        _inFlight = null;
      }),
    );
    return attempt;
  }

  bool _isActive(Ref attemptRef) => attemptRef.mounted && !_lifecycle.isClosing;

  Future<void> _initialize(Ref attemptRef) async {
    final previousResult = state.result;
    state = FinanceCategoryInitializationState._(
      FinanceCategoryInitializationStatus.initializing,
      previousResult,
    );
    if (!_isActive(attemptRef)) return;

    final FinanceCategoryInitializationResult result;
    try {
      result = await attemptRef
          .read(financeCategoryRepositoryProvider)
          .initializeDefaultCategories();
    } catch (error, stackTrace) {
      AppLogger.log(
        'Finance category initialization failed.',
        error: error.runtimeType,
        stackTrace: stackTrace,
        level: LogLevel.error,
      );
      if (_isActive(attemptRef)) {
        state = FinanceCategoryInitializationState._(
          FinanceCategoryInitializationStatus.failed,
          previousResult,
        );
      }
      return;
    }
    if (!_isActive(attemptRef)) return;

    final hasConflicts = result.outcomesById.values.any(
      (outcome) => switch (outcome) {
        FinanceCategoryInitializationOutcome.inserted ||
        FinanceCategoryInitializationOutcome.alreadyInitialized => false,
        _ => true,
      },
    );
    state = FinanceCategoryInitializationState._(
      hasConflicts
          ? FinanceCategoryInitializationStatus.readyWithConflicts
          : FinanceCategoryInitializationStatus.ready,
      result,
    );
    if (_isActive(attemptRef) &&
        attemptRef.exists(financeCategoryNotifierProvider)) {
      await attemptRef.read(financeCategoryNotifierProvider.notifier).refresh();
    }
  }
}
