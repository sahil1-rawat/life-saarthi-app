import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/time_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';

import '../../data/repositories/review_inbox_repository.dart';
import 'finance_transaction_repository_provider.dart';

/// Feature gate for the durable review inbox (AT-06 sub-step 4, D12).
///
/// **Disabled by default.** While disabled the durable subsystem is inert:
/// the controller performs no database access, no retention work and no
/// admission, and the review-only transient pilot remains the production
/// behavior. Enabling durable recording additionally requires the explicit
/// session-scoped consent exposed by [ReviewInboxController] and a valid
/// session; the native notification sources stay unqualified and disabled
/// (empty certificate pins fail closed) and the UUIDv3-to-SHA-256 delivery
/// contract incompatibility stays fail-closed until sub-step 6.
final reviewInboxFeatureEnabledProvider = Provider<bool>((ref) => false);

/// Injectable clock for the durable review inbox (repository timestamps and
/// retention scheduling). Mirrors [financeTransactionClockProvider]; tests
/// override it with a controllable clock.
final reviewInboxClockProvider = Provider<DateTime Function()>((ref) {
  return () => TimeService.instance.nowUtc;
});

/// The session-scoped durable review inbox repository. One instance per
/// authenticated session container, wired from the session database, the
/// session transaction repository and the session lifecycle — the same
/// dependency-injection and disposal conventions as
/// [financeTransactionRepositoryProvider]. Never a global instance.
final reviewInboxRepositoryProvider = Provider<ReviewInboxRepository>((ref) {
  final database = ref.watch(databaseProvider);
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  return ReviewInboxRepository(
    databaseService: database,
    transactions: ref.watch(financeTransactionRepositoryProvider),
    clock: ref.watch(reviewInboxClockProvider),
    isSessionClosing: () => lifecycle.isClosing,
  );
});
