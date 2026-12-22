# Life Saarthi — Development Log

The owner accepts the NG-132 signer blocker and defers physical Android QA until the compatible signing identity is available. Step 9.24.04 stays open. AT-02 through AT-05 and applicable AT-07 through AT-09 may proceed now as a local, review-only pilot. PhonePe, Google Pay India and YONO SBI remain unqualified until consented physical trials. Preserve the installation, schema v11 and manual Finance ledger. SMS, automatic posting and durable inbox storage require separate approval.

Baseline recorded on 2026-12-08 from local Git history through `84f693e` and the working tree on `main` tracking `origin/main`.

## Verified repository history

| Commit | Recorded change |
| --- | --- |
| `aa59e4d` | Initial Flutter application. |
| `82d4e0d` | Backend requirements file added. |
| `55d706f` | Task loading skeleton added. |
| `0c7ee63` | Task creation and editing. |
| `c15103c` | Dashboard foundation. |
| `aed5d82` | Basic task filtering and sorting, plus a keyboard fix. |
| `9b2a070` | Bhagavad Gita Shlok dashboard card. |
| `8651c89` | Dashboard refresh and task notifier updates. |
| `2013590`, `5279031` | Insights cards and period-aware completion and productivity calculations. |
| `a59b505` | Task insights screen improvements. |
| `51cc27b` | Unified overdue logic and unit tests. |
| `0c2533c` | Task Module MVP and reliability improvements. |
| `b1dbb28` | Firebase Authentication. |
| `55208db` | Automatic task synchronization and tests. |
| `7f819fd` | Firebase Auth and offline-first task synchronization with conflict resolution. |
| `dffb448` | Profile name integration. |
| `7963304` | Incremental Firestore synchronization and live retry countdown. |
| `574616c` | Bulk task creation, selection, editing and deletion with atomic sync support. |
| `1cdc8c3` | Immutable Finance models and validation. |
| `d66dd32` | Precise money utilities and monetary validation. |
| `72d0008` | SQLite v6 Finance schema migration. |
| `d6a55ad` | Finance account repository, serialization and CRUD operations, with archive and restore. |
| `fef758b` | Safe database operation lifecycle and tests. |
| `4705695` | Non-blocking multi-source time synchronization and enhanced AppLogger. |
| `84f693e` | Removed the accidental empty `life_saarthi_app/format` file. |

## Architecture

- The Material Flutter application organizes startup, shell and theme in `lib/app` and `lib/main.dart`, shared services in `lib/core`, and feature code in `lib/features`. The Python backend resides in `life_saarthi_backend/`.
- The app starts in a Riverpod `ProviderScope`. Firebase Auth feeds `AuthGate` through a Riverpod stream. Verified users enter a UID-keyed `UserSessionScope` with a dedicated provider container overriding database, profile UID, and task sync dependencies. Session shutdown drains task work, disposes the container, and closes SQLite.
- SQLite is the local source of truth. `DatabaseService` opens `life_saarthi_<uid>.db`, enables foreign keys, and manages schema version 6. `runOperation()` rejects new work once closure starts and tracks accepted operations until they finish.
- Firestore client persistence is disabled. Tasks sync from SQLite through an outbox and use revision tracking, conflict handling, and incremental pulls. Firestore security rules enforce per-user task access and validate task writes. Bulk task mutations use atomic local writes with corresponding sync work.
- Tasks provide basic filtering and sorting and feed Insights calculations. Finance has models, SQLite account/category/transaction tables, integer-paise money utilities and an account repository.
- Time initialization runs asynchronously and tries the primary API, Google NTP, then the device clock. Lifecycle and connectivity changes trigger resynchronization, with retries when needed. The centralized debug-only `AppLogger` supports severity levels and significant events.

## Verification baseline and gaps

- Developer-reported prior baseline: Flutter analyzer reported no issues and the Flutter regression suite passed **295 tests**. The exact revision for those runs was not supplied.
- The developer reported successful manual time synchronization verification. AppLogger implementation is present in commit `4705695`.
- This documentation task inspected source, Git history and test files. It did not rerun the analyzer, Flutter tests, Firestore emulator tests, or Android verification.
- Current test structure includes 21 Dart test files covering database lifecycle, Auth, Tasks, Insights and Finance, including widget and SQLite FFI tests. A separate Node suite covers Firestore rules. The uncommitted FinanceCategory mapping and copyWith changes have no execution evidence in this baseline.
- The empty tracked `life_saarthi_app/test/features/finance/data/models/finance_moddart` is still present. Commit `84f693e` removed a different file.

## Implementation status register

Paths in this table are relative to `life_saarthi_app/`. Verification for completed rows refers to the cited source, history and available prior evidence.

| Feature or milestone | Status | Relevant source and commit | Verification evidence | Limitations and pending work |
| --- | --- | --- | --- | --- |
| Flutter shell and Dashboard | COMPLETED_AND_VERIFIED | `lib/main.dart`, `lib/app/app_shell.dart`, `lib/features/dashboard/` · `aa59e4d`, `c15103c`, `9b2a070`, `8651c89` | Source and history inspected | Finance entry points planned in 9.14. |
| Task MVP, basic sorting/filtering and Insights | COMPLETED_AND_VERIFIED | `lib/features/tasks/`, `lib/features/insights/` · `aed5d82`, `51cc27b`, `0c2533c` | Source and Task/Insights test files inspected | Protection, structured imports and advanced sorting/filtering remain planned. |
| Firebase Auth, profile and user session | COMPLETED_AND_VERIFIED | `lib/features/auth/`, `lib/core/session/` · `b1dbb28`, `7f819fd`, `dffb448` | Source and profile test inspected. Finance session isolation verified with stubbed Firebase and SQLite in 9.14.03. | Live Firebase sign-out still pending. |
| SQLite v6 and safe operation lifecycle | COMPLETED_AND_VERIFIED | `lib/core/services/database_service.dart`, `lib/features/finance/data/database/finance_schema.dart` · `72d0008`, `fef758b` | Existing database lifecycle tests passed in 9.14.03. | Finance uses the existing operation drain. |
| Task synchronization and Firestore rules | COMPLETED_AND_VERIFIED | `lib/features/tasks/data/`, `firestore.rules` · `55208db`, `7f819fd`, `7963304` | Sync reliability, conflict, retry, delta pull and rules suites present | No new emulator run recorded. |
| Atomic bulk tasks | COMPLETED_AND_VERIFIED | `lib/features/tasks/data/repositories/task_bulk_repository.dart` · `574616c` | Bulk repository and widget tests present | Advanced structured/CSV import remains planned. |
| Finance models, money utilities and account repository | COMPLETED_AND_VERIFIED | `lib/features/finance/` · `1cdc8c3`, `d66dd32`, `d6a55ad` | Model, money, mapping and SQLite repository tests present | Account UI and provider wiring remain planned. |
| Finance Category model serialization and validation | COMPLETED_AND_VERIFIED | `lib/features/finance/data/models/finance_category.dart` · working-tree change | 16 new mapping tests, including a real SQLite v6 round trip. 69 focused tests and 461 regression tests passed. | Legacy icon values are preserved. New-write icon policy and identity uniqueness belong to later steps. |
| Default Finance Category definitions | COMPLETED_AND_VERIFIED | `lib/features/finance/data/constants/default_finance_categories.dart` · working-tree change | 5 new tests, 74 focused tests, and 466 regression tests passed. The analyzer reported zero issues. | Default categories are not yet automatically inserted into user databases. |
| Time synchronization | COMPLETED_AND_VERIFIED | `lib/core/services/time_initializer.dart`, `lib/core/services/app_lifecycle_service.dart` · `4705695` | Source inspected and developer reported successful manual verification | Manual verification details were not supplied. |
| Enhanced AppLogger | IMPLEMENTED_VERIFICATION_PENDING | `lib/core/utils/app_logger_utils.dart` · `4705695` | Committed implementation inspected | Dedicated runtime verification was not supplied. |
| Finance account repository provider | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/providers/finance_account_repository_provider.dart` · working tree | Six focused tests passed, analyzer clean, 301 regression tests passed | Uses the existing session database override. |
| Reactive Finance account state | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/providers/finance_account_notifier.dart` · working tree | 16 focused tests passed, analyzer clean, 317 regression tests passed | Android and live sign-out verification remain pending. |
| Finance session integration and safe lifecycle | COMPLETED_AND_VERIFIED | `lib/core/session/`, `lib/features/finance/` · working tree | Five new integration tests passed with real SQLite and stubbed Firebase. Full suite passed 322 tests. | Live Firebase sign-out and Android verification remain pending. |
| Finance Accounts screen | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/finance_accounts_screen.dart`, `lib/features/finance/presentation/widgets/finance_account_card.dart` · working tree | 13 new widget tests passed, analyzer clean, 335 regression tests passed | Connected to app navigation in 9.14.09. |
| Add Account form | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/add_finance_account_screen.dart` · working tree | 16 new widget tests and one SQLite integration test passed, analyzer clean, 352 regression tests passed | Additional validation landed in 9.14.05A. |
| Finance navigation integration | COMPLETED_AND_VERIFIED | `lib/app/app_shell.dart`, `lib/features/dashboard/presentation/dashboard_screen.dart` · working tree | Nine navigation widget tests passed, analyzer clean, 361 regression tests passed. Developer reported eight initial Android checks passed. | Later Finance actions remain pending. |
| Finance account UI and validation improvements | COMPLETED_AND_VERIFIED | `lib/features/finance/data/repositories/finance_account_repository.dart`, `lib/features/finance/presentation/screens/add_finance_account_screen.dart` · working tree | 164 focused checks and 375 regression tests passed, analyzer clean | Legacy duplicates and future dates remain visible. Manual Android verification of this fix remains pending. |
| Add Finance Account redesign | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/add_finance_account_screen.dart`, `lib/features/finance/presentation/widgets/` · working tree | 47 focused checks and 379 regression tests passed, analyzer clean | Visual review on a physical Android device remains pending. |
| Finance Accounts visual refinement | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/finance_accounts_screen.dart`, `lib/features/finance/presentation/widgets/finance_account_card.dart` · working tree | Local Flutter render reviewed. 72 focused checks and 388 regression tests passed, analyzer clean. | Layout preference is scoped to the screen. Manual Android review of the refinement remains pending. |
| Opening balance summary | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/widgets/finance_opening_balance_summary.dart` · working tree | Widget tests covered zero, signed balances, archived exclusion, duplicate records, reactive updates, and overflow. | Summary covers active accounts' opening balances. |
| Add Account visual refinement | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/add_finance_account_screen.dart`, `lib/features/finance/presentation/widgets/` · working tree | Local light and dark Flutter renders reviewed. 58 focused checks and 390 regression tests passed, analyzer clean. | Developer visual approval on Android remains pending. |
| M-07 responsive layout and safe areas | COMPLETED_AND_VERIFIED | `lib/core/widgets/layout/`, Tasks and Insights presentation, affected dialogs | 110 focused checks and 402 regression tests passed, analyzer clean. | Developer reported Android verification complete. Individual scenario results were not separately reported. |
| Edit Finance Account | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/screens/finance_account_form_screen.dart`, Edit entry points and update errors · working tree | 219 focused checks and 421 regression tests passed, analyzer clean. Light and dark Flutter renders reviewed. | Developer reported that all nine manual Android Edit Account checks passed. |
| Finance Account Archive and Restore | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/widgets/finance_account_archive_dialog.dart`, account menus and repository restore validation | 235 focused checks and 437 regression tests passed, analyzer clean. | Developer reported Android verification complete. Individual scenario results were not separately reported. |
| Finance category repository | COMPLETED_AND_VERIFIED | `lib/features/finance/data/repositories/finance_category_repository.dart` · working-tree change | 27 new repository tests, 103 focused tests, and 493 regression tests passed. The analyzer reported zero issues. | See 9.15.05 for the finalized business rules and archive and restore version checks. |
| Idempotent default Finance Category initialization | COMPLETED_AND_VERIFIED | `lib/features/finance/data/repositories/finance_category_repository.dart` and `lib/features/finance/data/models/finance_category_initialization_result.dart` · working-tree changes | 11 new initialization tests, 85 focused tests, and 504 regression tests passed. The analyzer reported zero issues. | Automatic authenticated-session initialization remains pending in 9.15.07. |
| Finance Category business rules and data protection | COMPLETED_AND_VERIFIED | `lib/features/finance/data/models/finance_category_eligibility.dart` and `lib/features/finance/data/repositories/finance_category_repository.dart` · working-tree changes | 13 new tests, 98 focused tests, and 517 regression tests passed. The analyzer reported zero issues. | The future Transaction Repository must load and validate categories within its write transactions. |
| Finance Category Riverpod providers and reactive state | COMPLETED_AND_VERIFIED | `lib/features/finance/presentation/providers/finance_category_repository_provider.dart` and `lib/features/finance/presentation/providers/finance_category_notifier.dart` · `93a99d8` | 28 new tests, 116 focused tests, and 545 regression tests passed. The analyzer reported zero issues. | Session orchestration is covered by 9.15.07. |
| Finance Category authenticated session integration | COMPLETED_AND_VERIFIED | `user_session.dart` and `finance_category_initialization_provider.dart` · working-tree changes | 10 new tests, 536 focused tests, and 555 regression tests passed. The analyzer reported zero issues. The developer confirmed 10 of 10 Android smoke checks passed. | The Category Management UI is tracked in 9.15.08. |
| Premium Finance Categories screen | COMPLETED_AND_VERIFIED | `finance_categories_screen.dart`, its summary, card, and icon widgets, and `finance_accounts_screen.dart` · working-tree changes | 20 new tests, 30 targeted tests, 373 focused tests, and 575 regression tests passed. The analyzer reported zero issues. The developer confirmed 17 of 17 physical Android checks passed, including List and Grid. | Later category workflows remain pending. |
| Finance transaction repository | NEEDS_CONFIRMATION | Finance models and schema under `lib/features/finance/data/` | The schema and transaction models are present. | Repository scope and timing require confirmation. |
| Finance cloud synchronization | DEFERRED | Existing task sync under `lib/features/tasks/data/` | No Finance cloud sync found | Wait for an approved milestone. |
| M-04, M-05 and M-06 | PLANNED | [ROADMAP.md](ROADMAP.md) | Existing task features checked against planned enhancements | Execution order requires approval. |
| 9.30-A and 9.30-B | PLANNED | [ROADMAP.md](ROADMAP.md) | No payment implementation verified | Razorpay and UPI are separate learning milestones requiring explicit approval. |

## Working tree and current milestone

- An earlier unpublished edit to `finance_category.dart` added mapping and immutable updates. It was absent from checkpoint `98dcddc`. Step 9.15.01 started from the published constructor and added verified mapping and immutable updates.
- Root `AGENTS.md`, `docs/ROADMAP.md`, and this log record the project's development standards and verification history.
- The Finance Account Management milestone is **9.14 — Finance Account Providers, UI & Navigation**. Steps 9.14.01 through 9.14.09 and Steps 9.14.05A, 9.14.05B and 9.14.04A are complete. The approved sequence from 9.14.05 is **9.14.05 → 9.14.09 → 9.14.05A → 9.14.05B → 9.14.04A → 9.14.08 → 9.14.06 → 9.14.07 → 9.14.10 → 9.14.11 → 9.14.12**. The developer reported passing all nine Edit Account Android checks and completing M-07 and Archive and Restore Android verification. Steps 9.14.10 through 9.14.12 are complete. The final evidence appears in the entries below. See [ROADMAP.md](ROADMAP.md) for the full requirements and acceptance criteria.
- M-04, M-05, M-06, 9.30-A and 9.30-B remain planned. The roadmap retains every original substep.
- **9.15 — Finance Category Management** is functionally complete. The full Android run reported 11 of 11 functional passes and zero failures. Quantitative cold startup and memory measurements carry forward to the [future performance audit](ROADMAP.md#future-application-performance-audit).
- **9.16 — Finance Transaction Repository** is functionally complete. The user reported six Android smoke passes and zero failures. Device APK checksum verification remains pending. See the [Android smoke record](QA_ANDROID_9_16.md).

## 9.14.01 — Finance Account Repository Provider

Verified on 2026-12-08.

- Added the Finance account repository provider and injectable clock under `life_saarthi_app/lib/features/finance/presentation/providers/`.
- The provider watches the session's `databaseProvider` and passes a callable clock backed by `TimeService.nowUtc` into the existing repository. The authenticated session retains ownership of database shutdown.
- Added six tests under `life_saarthi_app/test/features/finance/presentation/providers/` for the database override, repository reuse, separate user databases, timestamp injection, missing scope, and database ownership during disposal.
- Formatted both new Dart files. The focused suite passed all six tests, `flutter analyze --no-pub` reported no issues, and `flutter test --no-pub` passed all 301 tests. Flutter used the installed SDK and existing package resolution.
- Tests exercised real SQLite via FFI and separate provider containers. No Android or Firebase sign-in smoke test was run for this provider-only step.

## 9.14.02 — Reactive Finance Account State

Verified on 2026-12-08.

- Added a session-scoped Riverpod `Notifier` using `financeAccountRepositoryProvider`. State holds one immutable account list, derives active and archived accounts, and tracks loading, refreshing, mutation progress and recoverable failures independently.
- Initial and manual loads request all accounts. Create, update, archive, restore, account lookup and transaction-history lookup delegate to the repository.
- Overlapping mutations return a `StateError`. The notifier merges committed results, preserves SQLite ordering and invalidates older reads before reloading. A failed reload keeps the committed result and exposes a recoverable refresh failure. A failed write is rethrown to the caller and does not alter the collection.
- The installed Riverpod lifecycle guard prevents publishing after disposal or provider rebuild. Accepted SQLite operations retain the existing database lifecycle and the authenticated session owns database shutdown. No additional shutdown hook was required for this step.
- Added 16 SQLite FFI and controlled-async tests in `test/features/finance/presentation/providers/finance_account_notifier_test.dart`. Dart formatting and `git diff --check` passed. All 16 focused tests passed, `flutter analyze --no-pub` reported no issues and `flutter test --no-pub` passed all 317 tests, up from the verified 301-test baseline.
- Lifecycle verification used separate provider containers and SQLite databases. No live Firebase sign-out or Android UI check was run. Step 9.14.03 can verify the production sign-out path when wiring the remaining Finance session integration.

## 9.14.03 — Finance Session Integration and Safe Lifecycle

Verified on 2026-12-08.

- The auth stream drives a UID-keyed `UserSessionScope`. Each real `UserSession` owns an independent Riverpod container and that user's SQLite database. Finance already uses that database and initializes lazily. The gap was the interval between `UserSession.close()` and `DatabaseService.close()`, when Task work could still be draining and old Finance references could admit new work.
- Added `lib/core/session/user_session_lifecycle.dart`. `UserSession.close()` marks that session as closing synchronously and still returns its cached shutdown future. The Finance repository provider passes the session flag to the repository, which checks it before handing every database operation to `DatabaseService.runOperation()`. The notifier uses the same flag and Riverpod's mounted check to reject new calls and skip publication or reconciliation once shutdown starts.
- Task conflict, bulk, scheduled and active sync work still shuts down in its existing order. The session then disposes the provider container and closes the shared database. The existing database lifecycle waits for accepted operations to commit or roll back. No auth flow, Task sync implementation, or database lifecycle code changed.
- Added five integration tests under `test/core/session/finance_session_lifecycle_test.dart`. They exercise the production `UserSession` with real SQLite and stubbed Firebase platform calls. Coverage includes lazy initialization, early rejection of new Finance work, an accepted write across shutdown, a failed SQLite write, repeated close, switching users during a pending load, restoring persisted accounts after reopening, and startup failure followed by retry and shutdown with no Finance provider created.
- Formatted all six changed Dart files. The focused Finance and database lifecycle run passed 33 tests, including all six existing database lifecycle tests. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 322 tests (five above the 317-test baseline), and `git diff --check` passed.
- The integration tests exercised session initialization, switching and closure with stubbed authentication. They did not exercise the live Firebase sign-out flow or Android UI.

## 9.14.04 — Finance Accounts Screen

Verified on 2026-12-08.

- Added a scrollable Finance Accounts screen and reusable account card with the shared Material 3 theme. The screen watches the session notifier and keeps the selected active or archived filter in widget state. Counts and cards derive from the notifier, which retains loaded accounts after a recoverable error.
- Cards display the name, account type and icon, optional bank and masked digits, archived status, opening balance in INR using MoneyUtils, and the opening calendar date. The screen supports initial loading, empty states, inline errors with retry, pull-to-refresh, and refresh and mutation progress. Refresh is unavailable while an operation is in progress.
- The heading and list are separate layout sections, and account cards are separate widgets. These provide insertion points for add and summary UI and future card actions. No placeholders or enabled inactive actions were added.
- Formatted all three new Dart files. All 13 widget tests passed using the existing notifier with a controlled repository override. Tests cover filters, counts, empty states, retry, refresh, account formatting and accessibility, both themes, reactive updates, and a 320-logical-pixel viewport at 2× text scale. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed 335 tests (13 above the 322-test baseline), and `git diff --check` passed.
- Add and Edit forms, archive and restore controls, aggregate balance, bottom navigation, and the dashboard entry remain deferred. Widget tests mounted the screen directly. No manual Android verification was performed.

## 9.14.05 — Add Account Form

Verified on 2026-12-08.

- Added a scrollable Add Account route and an Add Account action on the Finance Accounts screen. The action uses the nearest authenticated session Navigator and works from an empty account list. The date picker also uses that Navigator.
- The form requires a trimmed name and one of the five supported account types. Opening balance defaults to zero and is parsed as signed integer paise with MoneyUtils. Excess precision and values outside the supported limit are rejected. The injected TimeService-backed clock supplies the initial local calendar date and UTC timestamps. Blank bank details become null, and optional account digits are validated as four ASCII digits without stripping leading zeros or truncating overlong input.
- Submission uses a UUID and the session notifier. The form keeps every field mounted for validation while scrolling, shows progress, and blocks duplicate submissions and conflicting interactions. A failed write leaves inputs intact and displays a retryable message. Successful creation returns to the active list with success feedback, including when a post-commit refresh fails. Mounted and session-closing checks suppress late navigation and feedback.
- Formatted the four changed Dart files. The focused Finance form and screen run passed 30 tests, including 16 new widget tests and one SQLite FFI integration test. The widget tests used the nested session Navigator and real notifier with a controlled repository. The SQLite test verified signed paise, date storage, repository clock timestamps, and an empty transaction table after creation. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 352 tests (17 above the 335-test baseline), and `git diff --check` passed.
- Manual Android verification remains pending. The app-shell and dashboard entry points, Edit Account, archive and restore controls, and the balance summary remain deferred.

## 9.14.09 — Finance Navigation Integration

Verified on 2026-12-08.

- `AppShell` now uses one typed destination mapping for Home, Tasks, Finance, Insights and More. The Dashboard Expense action calls the same destination selection as the navigation bar, highlighting Finance and displaying the existing Accounts screen on the shell route.
- Finance retains its loaded account state in the authenticated session container across tab changes. Add Account opens on the existing session Navigator. Back returns from the form to Finance, then from Finance to Home. The shell still dismisses focus on back and preserves the two-back exit rule on Home.
- Formatted the three changed Dart files. All 44 focused navigation and Finance checks passed, including nine new navigation widget tests and the existing session lifecycle tests with real SQLite. Tests covered the existing tabs, Dashboard Expense, the connected account creation flow, back handling, container switching, and all five destinations at 320 logical pixels in both themes. The analyzer reported no issues, all 361 regression tests passed (nine above the 352-test baseline), and `git diff --check` passed.
- Manual Android verification remains pending. The Dashboard Expense entry opens Accounts. Expense entry and the later Finance actions remain deferred.

## 9.14.05A — Finance Account UI and Validation Improvements

Verified on 2026-12-08. The developer reported all eight initial Android checks passed before this corrective step and identified duplicate account names and future opening dates during manual use.

- The repository now compares account names after trimming, collapsing internal whitespace and lowercasing. It checks the normalized name, type and user database in the existing SQLite write transaction, including archived rows and excluding the account being updated. Bank details and visual spelling do not affect the match. Archived-only matches surface a restoration suggestion in the form.
- The existing sqflite write transaction reserves the SQLite writer before the check and keeps validation and persistence atomic. Schema v6 remains in place. Uniqueness is enforced on repository writes, so a direct SQL write outside the repository could bypass it.
- Legacy duplicates and future dates remain visible and intact, including their transaction references. Unrelated edits can leave a legacy duplicate key or date in place. A changed name-and-type key must be unique, and a changed opening date must be today or earlier. Existing transaction-history restrictions run first.
- Creation and changed opening dates are validated using the injected clock and the device's local calendar day. Add Account uses the same calculation for the picker maximum and submit validation. If a selected date becomes invalid, the picker safely opens at today while the entered date is retained until the user replaces it. Validation errors appear beside the name or date without clearing other inputs.
- Formatted eight Dart files. All 164 focused Finance and session tests passed, including ten new SQLite repository tests and four new widget tests. `flutter analyze --no-pub` reported no issues, `flutter test --no-pub` passed all 375 tests (14 above the 361-test baseline), and `git diff --check` passed.
- Manual Android verification of the corrective changes remains pending. Edit Account and archive or restore UI remain outside this step.

## 9.14.05B — Add Finance Account Redesign

Verified on 2026-12-08.

- Redesigned Add Account around a theme-colored live preview, responsive account-type tiles with selected-state semantics, and separately grouped account and optional bank details. The preview formats valid opening balances with MoneyUtils, shows a placeholder for unavailable amounts, and displays only masked, validated last four digits.
- Added a calendar control and a fixed Create Account action above the keyboard. Theme-derived surfaces and borders provide visual hierarchy. Short preview, selection and button transitions honor reduced-motion settings.
- The repository, schema and session write flow were outside the presentation change. Existing tests continued to exercise duplicate and archived-account messages, date rules, signed paise, leading zeros, duplicate-submit protection, and committed-save handling.
- Formatted six changed Dart files. All 47 focused Finance-screen and navigation checks passed, including four new tests for the preview, invalid input, icon tiles and reduced motion. The layout was exercised in light and dark themes and at 320 logical pixels with 2× text and a keyboard inset. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 379 tests (four above the verified 375-test baseline), and `git diff --check` passed.
- Manual Android visual verification remains pending.

## 9.14.04A — Finance Accounts List Redesign

Verified on 2026-12-08.

- Updated the Finance heading, Add Account action, counted filters and empty states to match the Add Account redesign. The reusable cards place the opening balance beside the account name in List view when space allows. Full names, bank details, amounts and dates can wrap. The cards reuse the five account-type icons and use subtle accents from the app's ColorScheme.
- Added a List/Grid selector backed by screen state. Both views use the same filtered collection from the session notifier. Grid uses two columns when there is room, with naturally sized rows and a single-column fallback for narrow screens and larger text. The selection transition respects reduced motion.
- The screen has an insertion point for the future opening balance summary, and both layouts use the same card for future account actions. This step is presentation-only and keeps refresh, validation, navigation and account creation covered by regression tests.
- Formatted three Dart files. All 52 focused widget and navigation checks passed, including five new checks for compact geometry, layout switching, filters, responsive fallback and reduced motion. `flutter analyze --no-pub` reported no issues, `flutter test --no-pub` passed all 384 tests (five above the verified 379-test baseline), and `git diff --check` passed.
- Manual Android visual verification remains pending.

## 9.14.04A — Finance Accounts Visual Refinement

Verified on 2026-12-08 after the developer supplied an Android screenshot of the prior design.

- Applied a Finance-specific navy and lavender palette to the page, filled account cards and selected controls in both themes. The header now holds refresh and add icon actions on one row, with separate tooltip and accessibility labels.
- Added a My accounts heading and custom icon-only List/Grid controls. The Active and Archived filters share a filled track. Grid uses responsive natural-height cards with icons above names, while List keeps the amount and date beside the account identity when space permits.
- Inspected a local dark-theme Flutter render using the SDK fonts and sample accounts. The test suite also covered the header and controls at 320 logical pixels with 2× text, both layouts, reduced motion, navigation, and the existing save flow. Manual Android review of the revised screen remains pending.
- Formatted the eight changed Dart files. All 72 focused Finance, notifier and navigation tests passed, including four new layout and summary tests. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 388 tests (four above the verified 384-test baseline), and `git diff --check` passed.

## 9.14.08 — Opening Balance Summary

Completed early with the visual refinement and verified on 2026-12-08.

- The summary displays the exact signed total of active-account opening balances and separate active and archived counts. It includes each active record, even legacy duplicates. Changing filters or layouts does not alter the total or request another read.
- Accumulates integer paise in BigInt before checking the final signed result against MoneyUtils' supported range. This permits cancellation even when an intermediate subtotal exceeds that range. A final result outside the supported range shows an unavailable message while retaining both counts.
- The summary appears after the first successful account snapshot and uses the last successful data during recoverable refresh failures. Tests covered empty, signed, archived, duplicate, reactive and overflow cases.

## 9.14.05B — Add Account Visual Refinement

Verified on 2026-12-08 after Step 9.14.08.

- Added a compact New Account header and a Finance-specific navy and lavender palette for both themes. The live preview shows Life Saarthi branding and the formatted opening balance, with masked digits only when valid. MoneyUtils continues to parse and format exact integer paise, and invalid amounts show an unavailable placeholder.
- Grouped required fields on a filled surface with an INR input and a compact calendar row. Account-type tiles use one row where space permits and wrap on narrower screens. The scrollable form keeps Create Account visible above the keyboard, and short transitions honor reduced-motion settings.
- Optional bank details start collapsed and retain their entered values. Invalid digits reopen the group on submission so the inline error is visible. Widget tests verify that valid details, including leading zeros, save while collapsed, and that invalid digits block the save until corrected.
- Reviewed local Flutter renders in light and dark themes. Formatted five changed Dart files. All 58 focused Finance screen and navigation tests passed. Coverage includes a 320-logical-pixel viewport with 2× text and a keyboard inset, large balances, reactive preview, and the existing successful and failed save flows. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 390 tests (two above the verified 388-test baseline), and `git diff --check` passed.
- At verification, manual Android review remained pending and Step 9.14.06 was awaiting authorization.

## M-07 — Application-wide Responsive Layout and Safe Area Fixes

Automated verification completed on 2026-12-08.

- Reviewed `LifeSaarthiApp`, the system-themed `MaterialApp`, `AppShell`, and the authenticated session's nested Navigator. The installed Flutter Gradle configuration targets Android SDK 36. The activity uses `adjustResize`, and the shell's Material NavigationBar already handles its own side and bottom safe area.
- Task Details used explicit ListView padding, so Flutter's automatic scroll padding did not reserve the system bar or side cutout area. The body now consumes those insets once below the app bar. Both status actions remain at the end of the scrollable details. The Tasks list and sync conflict screen now respect the same content boundary, and the Tasks list can scroll its last item clear of the floating Add action.
- Removed the filter sheet's fixed minimum panel height. Bulk selection scrolls its actions with its content when the keyboard leaves little space, and large-text toolbar actions have a compact labeled icon. The Add and Edit Task sheets share one keyboard and bottom-inset layout and use wrapping priority controls. Long bulk, task deletion, sign-out, and conflict confirmations and the profile editor scroll their actions when the available height is short.
- Insights now uses naturally sized cards with a single-column layout at large text sizes, an expanded period selector, and a scrollable empty state. The AuthGate recovery and session preparation and retry states can scroll if space runs out.
- The audit found that Login, Registration, Forgot Password, Email Verification, Home, Finance Accounts, Add Finance Account, the main More page and sync status card, and Bulk Add already used appropriate safe or scrollable layouts. The shell and both Finance routes passed the new integrated inset test. The remaining dialog audit covered Flutter date pickers, task menus, bulk and single delete, conflict resolution, profile editing, and sign-out.
- Shared widgets under `lib/core/widgets/layout/` provide centered scrolling states, keyboard-safe modal scrolling, and responsive dialogs. Section 16 of `AGENTS.md` records requirements for future screens and layout tests.
- Formatted 20 Dart files. All 110 focused tests passed, including 12 new regression tests. Coverage exercises 0, 24, and 48 logical pixel bottom insets, side and top cutouts, view insets with a keyboard, 320-logical-pixel portrait layouts, short landscape layouts, and 2× text. Tests verify action bounds and exercise taps for task status changes, task creation and editing, filters, bulk confirmation, the profile editor and Finance form validation. `flutter analyze --no-pub` reported no issues, `flutter test --no-pub` passed all 402 tests (12 above the verified baseline of 390), and `git diff --check` passed.

### Manual Android checklist

The developer reported M-07 Android verification complete on 2026-12-09. Individual checklist results and device details were not separately reported.

- Switch between gesture and three-button navigation. In portrait and landscape, check Task Details with a long description. Scroll to the end and tap Mark as Complete, then Mark as Pending. Check that the entire action sits above the system bar.
- On a small display or cutout emulator, set font size to 2×. Check both themes. Open the Tasks filters, Add and Edit Task sheets, due-date picker, and bulk selection. With the keyboard open, scroll to and tap the applicable Save, Apply, or Cancel action.
- Check the five navigation tabs, the Finance Add Account keyboard layout, and the signed-out forms. In More, open the profile editor and confirm the sync conflict and sign-out confirmation controls are reachable. Use a test account for actions that write data.

## 9.14.06 — Edit Finance Account

Automated verification completed on 2026-12-08. The developer's Step 9.14.06 brief authorized implementation after M-07. At the start of Step 9.14.07, the developer reported that all nine manual Android Edit Account checks passed.

- Added an accessible Edit action to active account cards in both List and Grid. Add and Edit share the same responsive form, navy and lavender palette, branded live preview, type tiles, collapsible bank details, and keyboard-aware primary action. Edit uses the M-07 responsive dialog for discard and reload confirmation.
- The form fetches the latest account by ID through the session notifier and initializes its draft after a successful read. It handles loading, lookup failure, missing and archived records. The saved draft keeps the original ID, currency, creation timestamp, archive flag, and update version. Optional bank details can be cleared, and valid last four digits retain leading zeros.
- Opening balance and date stay read-only until the history lookup succeeds. A lookup failure offers retry, and an account with history still permits changes to its other fields. The existing SQLite write transaction checks history and the original update version again. If history arrives during editing, the form preserves the draft and offers to restore the saved opening values explicitly. A stale update preserves the draft and requires confirmation before reloading.
- Reused MoneyUtils, the injected clock and the existing repository validation. Legacy duplicate identities and future dates can remain during unrelated edits. Changing an identity or date requires the existing checks to pass. A successful write updates the account cards and opening balance summary even if refreshing subsequently fails. Session closure and route disposal suppress late feedback and navigation.
- Reviewed local light and dark Flutter renders, including the protected opening balance state. Formatted nine Dart files. All 219 focused Finance, navigation and session tests passed. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 421 tests (19 above the verified 402-test baseline), and `git diff --check` passed.

### Edit Account Android visual review

- From both List and Grid, open an active sample account and check the preview, form spacing, collapsed bank details and Save Changes in both themes. Try Back with a draft and verify that Keep editing leaves the draft intact.
- Repeat on a narrow screen or in landscape with large text and the keyboard open. Check that Save Changes and confirmation actions remain reachable.
- If a sample account with transaction history is available, verify both lock indicators and confirm that descriptive fields can still be edited.

The developer confirmed these nine Android results for Step 9.14.06 at the 2026-12-09 checkpoint.

1. Passed. Edit Account matches the Add Account design.
2. Passed. Existing account details are prefilled correctly.
3. Passed. Saving an edit updates the account card and opening balance summary.
4. Passed. Duplicate account name and type combinations are rejected.
5. Passed. Future opening balance dates cannot be selected.
6. Passed. Optional bank details can be edited or cleared.
7. Passed. Back navigation asks for confirmation before discarding unsaved changes.
8. Passed. Save Changes is accessible above the keyboard and system navigation.
9. Passed. The screen renders correctly in light and dark themes.

## 9.14.07 — Finance Account Archive and Restore

Automated verification completed on 2026-12-08.

- Account cards in both List and Grid use theme-aware action menus. Active accounts offer Edit and Archive. Archived accounts offer Restore. The matched confirmation dialogs name the account, describe its destination and its effect on the active opening balance summary, and keep Cancel and the primary action reachable on narrow and short layouts.
- The existing notifier and session-owned repository perform both operations. SQLite updates the archive flag and update version while preserving the account identity, the original opening amount and date, and historical transaction references. Accounts with transaction history remain eligible for archiving. An already-applied request returns the current record.
- Restoring checks the normalized name and type against other active accounts in the same database, inside the SQLite write transaction. Case and whitespace normalization match creation and edit validation. Existing duplicate active records can be archived individually. If several archived records share an identity, only one can be active at a time. Another can be restored after the active match is renamed or archived. A rejected restore keeps the archived record and shows how to resolve the conflict.
- The UI blocks conflicting actions during a mutation and verifies the account snapshot after confirmation. Session closure rejects new operations, drains accepted writes, and suppresses late feedback. A committed change remains visible if the subsequent refresh fails.
- Reviewed and reran the existing Step 9.14.08 summary tests for empty accounts, signed amounts, duplicates, archived exclusion, and aggregate overflow. The existing BigInt paise sum and range check are used for both operations. New widget tests show that archiving or restoring one paise clears or reinstates an overflow state and that totals and counts respond to negative and zero balances.
- Formatted 10 Dart files. All 235 focused Finance, navigation and session tests passed. `flutter analyze --no-pub` found no issues, `flutter test --no-pub` passed all 437 tests (16 above the verified 421-test baseline), and `git diff --check` passed.

### Archive and Restore Android checklist

The developer reported Archive and Restore Android verification complete on 2026-12-09. Individual checklist results and device details were not separately reported.

- In List and Grid and in both themes, open the menu on an active and an archived account. Use Cancel on both confirmation dialogs and check that the accounts stay in place.
- Archive a sample account and restore it. Check the list, both counts, and the active opening balance summary after each operation. If a sample account has transaction history, check that it can be archived and restored.
- Check menu and dialog buttons at large text sizes with gesture and three-button navigation. Rotate to landscape and verify that both confirmation actions are reachable.
- If legacy duplicate data is available, archive one active duplicate and try restoring it while its match is active. Verify the conflict message and the archived state.

## 2026-12-09 — Development checkpoint

- Completed Finance Steps 9.14.01 through 9.14.09, including the 9.14.04A, 9.14.05A and 9.14.05B corrective steps. The authenticated session owns the Finance repository and user-specific SQLite database. Riverpod keeps account cards, filters, counts and summary reactive, rejects stale read results and retains committed updates during refresh failures.
- The Finance tab and Dashboard Expense action open Finance Accounts within the authenticated navigator. The light and dark layouts share a premium Add and Edit form with a live preview, exact INR formatting, optional masked bank details, and actions reachable above the keyboard. Repository checks enforce normalized name and type uniqueness and validate changed opening dates. Editing checks the original update version and protects opening details once there is transaction history.
- Archive and Restore confirm the action and preserve historical transaction references. SQLite checks active identity conflicts when restoring. Legacy duplicates can be archived individually, and another archived duplicate can become active once the current match is renamed or archived. The summary adds active opening balances using integer paise and checks the final signed total for overflow. Regression tests cover archived exclusion, signed balances, and recovery when signed amounts bring the total back into range.
- M-07 applies system insets to Task Details and other affected screens, keeps form and modal actions reachable, and supports cutouts, short viewports and large text. The permanent standards are in `AGENTS.md`. The original M-07 run passed 110 focused checks and 402 regression tests. The standalone M-07 snapshot on the pre-Finance base passed 306 tests and had zero analyzer issues.
- The full checkpoint snapshot passed **437 Flutter regression tests**, an increase of **142** from the developer-reported 295 before Finance UI development. The 235 focused Finance, navigation and session tests passed again. Flutter analyzer reported zero issues. Formatting checked all 49 checkpoint Dart files, and Git whitespace checks passed. The isolated verification excluded the separate, unfinished `finance_category.dart` edit.
- The developer confirmed all nine Edit Account Android results listed above and reported that M-07 and Archive and Restore Android verification is complete. Device details and individual M-07 and Archive and Restore scenario results were not separately reported. Milestone-wide Android verification and live Firebase sign-out coverage remain outstanding.
- The checkpoint's application commits are `896dfd4` for M-07 responsive layouts and `7213c2c` for Finance account management.
- At this checkpoint, the remaining sequence was **9.14.10 — Automated Finance Integration Tests**, **9.14.11 — Final Android Verification**, and **9.14.12 — Final Finance Milestone Closure**.

## 9.14.10 — Automated Finance Integration Tests

Verified on 2026-12-10 on the personal PC from checkpoint `25113de` using Flutter 3.47.5 and Dart 3.13.4.

- Reviewed the existing Finance repository, schema, money, provider, notifier, screen, navigation, and session tests. The new coverage connects production routes and forms to persisted SQLite state, including errors and recovery paths that had previously been exercised with repository doubles or at a single layer.
- Added seven widget integration tests in `life_saarthi_app/test/features/finance/integration/finance_account_integration_test.dart`. The Dashboard Expense action opens Finance, and the session Navigator presents Add and Edit. The tests verify account creation, edit, archive, database reopen and restore, stable IDs and original account metadata, exact paise totals and overflow recovery, normalized duplicate and future-date rejection, transfer history arriving during editing, and stale draft recovery after a concurrent committed update.
- Tested committed create and archive operations with a targeted failure of the next repository read. Both writes use the real SQLite path. The screen retains the committed result and recovers through Retry. The widget harness runs production Finance providers and notifier with an injected clock and a temporary SQLite database via sqflite FFI. The shell test substitutes the unrelated Task and profile boundaries.
- Added one test to `life_saarthi_app/test/core/session/finance_session_lifecycle_test.dart`. It uses production `UserSession` with the existing Firebase platform stubs, proves that two authenticated users can save the same account identity in separate database files and containers, and reloads the original user's edited record after reopening their session.
- On the final test sources, both consecutive integration and session runs passed **15 tests** each, including the eight new tests. The focused Finance, navigation, responsive layout and session run passed **243 tests**. `flutter analyze` reported zero issues. `flutter test` passed **445 tests**, eight above the 437-test baseline. Dart formatting verification and Git whitespace checks passed.
- The change is limited to tests and development records. No production defect required a fix. These checks ran on the host with SQLite FFI and stubbed Firebase. Git reported three pre-existing generated plugin entries, and their bytes matched the checkpoint. At this verification checkpoint, Steps 9.14.11 and 9.14.12 were pending.

## 9.14.11 — Final Android Verification

The developer reported the following results from real Android testing. **20 passed, 0 failed, 0 skipped (100%).** No additional observations were reported. Device and Android version details were not supplied.

1. PASS — Application launches without crashing.
2. PASS — Firebase login works correctly.
3. PASS — Dashboard Expense shortcut opens Finance.
4. PASS — Finance tab and Android Back navigation work correctly.
5. PASS — Create Account works correctly.
6. PASS — Edit Account works correctly.
7. PASS — Archive and Restore work with confirmation.
8. PASS — Duplicate account name and type are rejected.
9. PASS — Future opening balance dates are rejected.
10. PASS — Opening balance summary updates after every operation.
11. PASS — Negative, zero and decimal balances display correctly.
12. PASS — List and Grid layouts work correctly.
13. PASS — Account data persists after app restart.
14. PASS — Finance operations work offline within an authenticated session.
15. PASS — Separate authenticated users have isolated financial records.
16. PASS — Light and dark themes render correctly.
17. PASS — Keyboard does not obstruct Create Account or Save Changes.
18. PASS — Gesture and three-button navigation do not obstruct buttons.
19. PASS — Large text and landscape layouts remain usable.
20. PASS — Existing Task Module functionality works correctly.

## 9.14.12 — Final Finance Milestone Closure

Milestone **9.14 — Finance Account Providers, UI & Navigation** was closed on **2026-12-10**. The previous published checkpoint was `25113de`. Published implementation history includes `7213c2c` for Finance Account Management and `896dfd4` for M-07 responsive layout and Safe Area fixes.

- Completed the repository provider (9.14.01), reactive account state (9.14.02), authenticated session wiring (9.14.03), Accounts screen (9.14.04), Add (9.14.05), Edit (9.14.06), Archive and Restore (9.14.07), opening balance summary (9.14.08), navigation (9.14.09), automated integration (9.14.10), and final Android verification (9.14.11). Corrective steps 9.14.04A, 9.14.05A, and 9.14.05B cover the premium account layouts and form, normalized duplicate checks, and opening date restrictions.
- Acceptance review confirmed Finance tab and Dashboard Expense entry, active and archived account views, create and edit, confirmed archive and restore, accurate active opening totals, persistence across restart, and isolation between authenticated users.
- The implementation preserves integer paise, aggregate overflow protection, normalized identity and future date validation, transaction history and its references, optimistic concurrency, and safe session disposal. The screens prevent duplicate submissions and handle loading, empty, error and success states. M-07 and the Finance refinements support light and dark themes, insets, keyboards, and responsive layouts.
- Final host verification on Flutter 3.47.5 and Dart 3.13.4 passed **445 regression tests**, compared with the developer-reported pre-Finance baseline of **295** and the published baseline of **437**. The analyzer found zero issues. Both changed Dart files passed formatting verification, and Git whitespace checks passed. Step 9.14.10 previously passed **243 focused tests** and two consecutive runs of **15 integration and session tests** each, including **eight new tests**. These tests use real SQLite via FFI and stubbed Firebase boundaries. The separate Android results are developer-reported.
- The checkpoint contains the two test files and the roadmap and development log. Production code, dependencies, the SQLite schema, and AGENTS.md remain at the published baseline. The closure checkpoint targets GitHub `origin/main`.

### Finance scope and remaining work

The summary totals the recorded opening balances of active accounts. Current balances derived from transactions and net worth are outside this milestone. Future work includes the Finance Category and Transaction repositories, income and expense entry, transfers, monthly budgeting, financial analytics, bank statement imports, Finance cloud synchronization, Razorpay, and UPI. Future transaction UI workflows require their own end-to-end verification.

## 9.15.01 — Finance Category Model Serialization and Validation

Verified on 2026-12-11. The starting checkout was clean at `98dcddc` on `main`, with no divergence from its tracked `origin/main`. The constructor already supplied defaults, trimmed names, rejected blank IDs and names, and normalized timestamps to UTC.

- The model now maps all eight `finance_categories` columns, using enum names, integer flags, and the shared `FinanceDateUtils` epoch millisecond conversion. A real SQLite FFI test wrote the mapped model to the existing v6 table and decoded rows using both explicit values and SQLite defaults.
- Decoding accepts only integer 0 and 1 for each flag. Required fields reject missing or wrongly typed values, and enum decoding rejects unknown names. The constructor still enforces nonblank identities. Existing icon strings, including empty and unknown values, round-trip unchanged.
- `copyWith` updates the name, icon key, archive flag, and caller-supplied update time. It preserves the ID, category type, system flag, creation time, original object, and omitted values. Default definitions, new-write icon validation, icon fallback, type and system identity policies, and repository-level uniqueness belong to later steps.
- The initial clean-checkout regression run passed 443 tests and found two Dashboard Expense navigation test failures. Both used a tap target obscured by the bottom navigation bar. The shared test helper now brings Expense into view and verifies it can receive the tap. The pre-model rerun passed all 445 tests.
- All 16 new Category mapping tests and 69 focused model, schema and navigation tests passed. The full Flutter suite passed **461 tests**, 16 above the 445-test baseline. The analyzer reported zero issues. Dart formatting and `git diff --check` passed. Step 9.15.02 — Default Category Definitions is the next planned step.

## 9.15.02 — Default Finance Category Definitions

Verified on 2026-12-11. The [default catalog](../life_saarthi_app/lib/features/finance/data/constants/default_finance_categories.dart) contains 22 initial system categories for SQLite v6. Each definition has a stable ID, display name, category type, and icon key. The `income` and `expense` collections hold constant definitions, and the `all` collection combines the two constant lists in order.

- **Income (8)** — Salary, Freelancing, Business, Interest, Dividends, Gifts, Rental Income, and Other Income.
- **Expense (14)** — Food & Dining, Groceries, Transport, Shopping, Housing, Bills & Utilities, Healthcare, Education, Entertainment, Travel, Insurance, Subscriptions, Fitness, and Other Expenses.
- The `system_income_` and `system_expense_` prefixes are reserved for predefined category identities. IDs are explicit persistent strings independent of user, time, locale, and display name. A display name change keeps the same stable ID.
- Icon keys are stable lowercase strings with underscores where needed. A future presentation registry will resolve them to icons. The existing model continues to round-trip empty and unknown legacy icon keys.
- `toCategory(timestamp: ...)` creates an active system `FinanceCategory` with the definition's fields. The model normalizes the supplied timestamp to UTC for both creation and update. Future initialization will supply the session clock.
- Default categories are not yet automatically inserted into any user's database. Step 9.15.03 will add repository operations, and Step 9.15.04 will handle idempotent initialization by distinguishing missing defaults from persisted records and preserving existing identities, names, archive status, and timestamps.
- All **5 new catalog tests** passed. They cover the exact entries and grouping, unique stable IDs and normalized names per type, immutable access, conversion, and serialization round trips. The **74 focused tests** included existing Finance model and Category mapping tests, SQLite schema tests, and Finance navigation tests. The full Flutter suite passed **466 tests**, five above the 461-test baseline. The analyzer reported zero issues. Dart formatting and Git whitespace checks passed.

## 9.15.03 — Finance Category Repository and CRUD Operations

Verified on 2026-12-11. `FinanceCategoryRepository` uses the existing per-user `DatabaseService`, SQLite v6, and `FinanceCategory` mapping. It accepts an optional clock and a session-closing callback. Every database operation runs through `DatabaseService.runOperation()`. Shutdown rejects new work and drains accepted operations before closing SQLite.

- `createCategory` saves an active custom category and takes both timestamps from the repository clock. Public creation rejects archived or system categories, duplicate IDs, and custom IDs with `system_income_` or `system_expense_` prefixes, including case and whitespace variants. New icon keys must be nonblank. Unknown nonblank keys are allowed.
- `getCategories` defaults to active categories, and its archive filter can be combined with an optional income or expense type. Results are immutable and sort active first, then by case-insensitive name and exact ID. `getCategoryById` looks up active and archived categories by their exact stored IDs and returns `null` for missing records. Decode failures propagate to the caller.
- Creation and identity-changing edits check normalized name and type in the same SQLite transaction as the write. Normalization trims and collapses whitespace and lowercases the name. Separate errors identify active and archived conflicts. Existing duplicate records remain accessible and support unrelated edits or a rename to resolve the conflict. Matching names across income and expense are allowed.
- `updateCategory` allows active system and custom categories to change their name and icon key. The stored ID, type, system flag, and creation time are preserved. Unchanged legacy icon keys are preserved. The caller's original `updatedAt` must match the stored epoch millisecond value. Meaningful writes advance the version by at least one millisecond even when the clock repeats or moves backwards. No-op edits keep the stored timestamp.
- `archiveCategory` and `restoreCategory` apply to system and custom categories and are idempotent. Restoration checks only active categories for the same identity. Both operations preserve historical category references. `hasTransactions` requires an existing category and uses the SQLite category index for a parameterized existence query.
- The repository enforces duplicate policy on its writes. Legacy duplicates and direct writes outside the repository can still exist in v6. Step 9.15.04 owns explicit default insertion, and Step 9.15.05 owns broader category rules and data protection. Automatic session wiring is tracked in 9.15.07.
- All **27 new SQLite repository tests** passed, including concurrent writes, stale edits, archive and restore, transaction history, user isolation, session shutdown, and rollback. The **103 focused tests** also covered the Category mapping, default catalog, SQLite schema, and Account repository. The full Flutter suite passed **493 tests**, 27 above the 466-test baseline. The analyzer reported zero issues. Dart formatting and Git whitespace checks passed.

## 9.15.04 — Idempotent Default Finance Category Initialization

Verified on 2026-12-11. `FinanceCategoryRepository.initializeDefaultCategories()` checks the 22 catalog entries and inserts eligible defaults in one SQLite v6 write transaction through `DatabaseService.runOperation()`. New rows use the existing model conversion and share one repository-clock timestamp at UTC millisecond precision. The public custom-category creation rules still apply to ordinary creation.

- The immutable `FinanceCategoryInitializationResult.outcomesById` records one outcome per default ID in catalog order. Outcomes are `inserted`, `alreadyInitialized`, `activeNameConflict`, `archivedNameConflict`, and `incompatibleId`. The result contains catalog IDs and outcomes only.
- A matching stable ID, category type, and system flag identifies an existing default. Initialization preserves its name, icon, archive status, timestamps, and historical references, including when a renamed category's original name is available again. A reserved ID with a different type or a non-system record is reported as `incompatibleId`. The existing row is preserved.
- Missing IDs use the repository's normalized name and type lookup. An existing active or archived category of the same type blocks insertion, with an active conflict reported first if both exist. A different type can use the same name. Custom categories and legacy duplicates are preserved. Every explicit call rechecks previously skipped defaults, so a resolved conflict can be followed by insertion.
- SQLite serializes concurrent initialization calls using the same user database. Calls recheck persisted rows inside the transaction, so repository recreation and database reopening use the same rules. Matching system IDs are independent across user databases. An unexpected SQLite error propagates and rolls back the whole attempt before a result is returned. Session shutdown rejects new initialization and drains admitted work.
- Initialization runs when called explicitly. Automatic authenticated-session initialization remains pending in Step 9.15.07. The broader business rule review remains pending in Step 9.15.05.
- All **11 new SQLite initialization tests** passed, including a trigger-induced failure after earlier inserts, full rollback, and successful retry. The **85 focused tests** also covered the existing Category repository, mapping, default catalog, schema, database lifecycle, and Finance session lifecycle. The full Flutter suite passed **504 tests**, 11 above the 493-test baseline. The analyzer reported zero issues. Dart formatting and `git diff --check` passed.

## 9.15.05 — Finance Category Business Rules and Data Protection

Verified on 2026-12-11. The review found gaps in ordinary income and expense category eligibility and in version checks for archive and restore. The existing repository already enforced immutable identity fields, reserved system IDs, normalized uniqueness, icon validation, and user-specific database admission. The existing initialization result still covers compatible defaults and ID and name conflicts.

- System and custom categories share permissions. Either can be viewed, renamed, assigned an icon while active, archived, and restored. Archived categories remain retrievable by ID and in archived results. Restore is required before ordinary editing. The repository preserves persistent IDs, income or expense type, system status, and creation timestamps and offers no permanent deletion operation.
- Normalized name and type checks trim and collapse whitespace and compare names case-insensitively. New categories and identity-changing edits check active and archived rows within the write transaction. Restore checks active conflicts only. The same name can exist across income and expense. Legacy duplicates stay accessible and can receive non-identity edits or be renamed to resolve a conflict.
- `evaluateOrdinaryTransactionCategory` checks a supplied snapshot. Ordinary income and expenses require an existing active category of the matching type, with the same rules for system and custom categories. The helper distinguishes missing, archived, and mismatched categories. The future Transaction Repository must re-read and validate the category within the same SQLite transaction that creates or changes a transaction. A standalone eligibility result is informational.
- The ordinary eligibility check returns `notApplicable` for transfers, balance adjustments, expense refunds, and income reversals. Transfers and balance adjustments have no ordinary category. Future refund and reversal processing must follow the original transaction's classification and can require an archived category referenced by that transaction. Category operations preserve existing amounts, dates, types, category IDs, and original transaction links.
- `archiveCategory` and `restoreCategory` accept an optional `expectedUpdatedAt`. Without it, a category already in the requested state returns unchanged. With it, the repository compares epoch milliseconds inside the write transaction and rejects stale requests before checking for a no-op. A matching version with no state change preserves the timestamp. A meaningful change advances `updatedAt` even if the clock repeats or moves backwards.
- New or changed icon keys must be nonblank. Unchanged legacy empty and unknown keys remain valid on read and during unrelated edits. The future UI will need a fallback. Explicit default initialization preserves archived and customized defaults, reports incompatible IDs and normalized name conflicts, and rechecks skipped defaults on subsequent calls.
- Category operations retain the per-user `DatabaseService` and SQLite transaction boundaries. Closing sessions reject new operations and drain accepted work. Regression tests covered competing rename, restore, initialization, and creation, and a queued version check during shutdown.
- All **13 new tests** passed. The **98 focused tests** covered eligibility, Category repository and initialization, mapping, default definitions, schema, database lifecycle, and Finance session lifecycle. The full Flutter suite passed **517 tests**, 13 above the 504-test baseline. The analyzer reported zero issues. Dart formatting and `git diff --check` passed.

## 9.15.06 — Finance Category Riverpod Providers and Reactive State

Verified on 2026-12-11. The Category repository provider watches the existing database and session lifecycle providers. It passes the closing callback and the injectable `financeCategoryClockProvider` to `FinanceCategoryRepository`. The default clock calls `TimeService.instance.nowUtc` at the time of each write. The session retains ownership of the database.

- `FinanceCategoryState` holds a single immutable, ordered collection. Active and archived views and all income and expense views derive from that collection. Unqualified income and expense views include both archive states. Committed rows and complete repository reads use the same comparator for archive status, case-insensitive names, and IDs, including non-ASCII names.
- The notifier publishes initial loading before scheduling an unrestricted `FinanceCategoryFilter.all` read. `hasLoadedCategories` distinguishes an empty successful read from an initial failure or a partial collection. Refresh preserves existing data and clears the previous load error on retry. An initial read failure and a refresh failure have separate states.
- The notifier admits one mutation at a time in the active provider build. It forwards typed errors and the caller's archive and restore `expectedUpdatedAt` unchanged. Successful mutations merge the committed model by ID and refresh from SQLite. A failed reconciliation leaves the committed row and its timestamp visible, returns the successful write, and exposes a refresh error for retry. A merged row alone does not satisfy the full-load flag.
- Each load carries a request number scoped to its provider build. Newer loads and committed merges retire earlier reads. The notifier captures the repository and Riverpod lifecycle for each build, rejects new calls after closure or disposal, and suppresses state publication from obsolete reads, writes, and cleanup. The database can finish admitted operations during shutdown.
- Default initialization remains an explicit repository operation. Provider construction, loads, refreshes, and mutations leave initialization orchestration to Step 9.15.07. Category UI work remains in its later milestones.
- All **28 new tests** passed, including 6 repository provider tests and 22 notifier tests. The **116 focused tests** also covered Category data operations and eligibility, Finance Account providers and notifier, and database and Finance session lifecycle. The full Flutter suite passed **545 tests**, 28 above the 517-test baseline. The analyzer reported zero issues. Dart formatting and `git diff --check` passed.

## 2026-12-11 — Finance Category development checkpoint

Steps **9.15.01 through 9.15.06** are complete. Category Management has completed six of 15 roadmap steps (40% by step count). The checkpoint builds on `98dcddc`.

- The Category data layer includes SQLite v6 mapping and validation, 22 stable defaults, per-user repository operations, explicit transactional initialization, historical reference protection, and optional version checks for archive and restore.
- The Riverpod providers use the session database and injectable UTC clock. The notifier derives its views from one immutable collection, preserves committed writes after a refresh failure, and guards state from stale reads and provider rebuilds.
- The Dashboard Expense navigation test helper now brings the tap target into view, waits for scrolling to settle, and asserts that it can receive the tap. The test still checks the original navigation outcomes.
- The checkpoint passed **545 Flutter regression tests**, compared with the **445-test published baseline**, and **116 focused tests**. The 100 new tests cover the Category data layer and reactive state. `flutter analyze` reported zero issues. All 17 changed Dart files passed formatting verification, and `git diff --check` passed.

### Remaining scope

- Step **9.15.07 — Authenticated Session Integration** is next. Default category initialization currently requires an explicit repository call. Automatic initialization and production startup orchestration belong to that step.

## 9.15.07 — Finance Category Authenticated Session Integration

- `UserSession.initialize()` starts one category seed attempt after opening the verified user's database, establishing the session container and lifecycle, and starting automatic Task synchronization. The session returns while the seed runs. Database-opening and workspace startup failures still follow the existing session recovery path.
- `financeCategoryInitializationProvider` exposes immutable `idle`, `initializing`, `ready`, `readyWithConflicts`, and `failed` states and the latest committed `FinanceCategoryInitializationResult`, when available. The session's repository owns the SQLite transaction. Its `outcomesById` distinguishes inserted and previously initialized defaults from incompatible IDs and normalized name conflicts. Existing records, including archived defaults, keep their persisted values.
- The controller's `retry()` joins an active attempt or runs the transaction again, including after conflicts are resolved. A seed failure rolls back and leaves existing categories and the workspace usable. The state exposes a failure status and debug diagnostics record the error type and stack trace.
- A committed seed refreshes an existing category notifier using its regular request-generation and mutation protections. A category notifier first read later loads the committed rows normally. Refresh failures are reported through the category notifier's load state, and the seed retains its committed result.
- Closing the session immediately rejects retries and suppresses result publication. Provider disposal retires pending coordinator work, and the existing database shutdown drains accepted SQLite operations. The Task shutdown ordering is retained. Each authenticated session owns its database, controller, result, and reactive category state.
- Added six coordinator tests in `finance_category_initialization_provider_test.dart` and four scenarios in `finance_session_lifecycle_test.dart`. The production `UserSession` scenarios use SQLite FFI and stubbed Firebase platform boundaries to verify non-blocking startup with a deliberately paused query, 22 defaults, isolation across users, preservation on reopening, Finance Account and local Task access, conflict recheck, rollback and retry, and closing during a seed.
- The targeted coordinator and session run passed **18 tests**. The broader Finance, navigation, database lifecycle, authentication, and Task run passed **536 tests**. The full Flutter suite passed **555 tests**, 10 above the published baseline of 545. Flutter analysis reported zero issues. Formatting passed on all four changed Dart files, and `git diff --check` passed.
- The implementation builds on published checkpoint `93a99d8` and remains local. The Category Management screen and visible retry control are tracked in Step 9.15.08.
- The developer confirmed **10 of 10 physical Android smoke checks passed**, with zero failures, zero skips, and no additional observations. The checks covered application upgrade, cold startup, authentication, offline relaunch, offline Finance operations, offline Task operations, Task synchronization, user isolation, return to the original user, and rapid session transitions.
- The Finance Transaction Repository and Finance cloud synchronization remain future work. Ordinary category eligibility is informational until the Transaction Repository re-reads and validates the category within the financial write transaction. SQLite remains at schema version 6, with normalized category uniqueness enforced through repository operations.

## 9.15.08 — Premium Finance Categories Screen

- `FinanceCategoriesScreen` uses the existing authenticated category notifier and initialization controller. Local Expenses/Income, Active/Archived, and List/Grid selections update the current collection without SQLite reads. The screen opens with active expenses in Grid view.
- `FinanceCategorySummary` shows the active total, active counts per type, and archived total from the latest successful load. The static two-color ring shows the active income and expense proportions and provides a screen-reader equivalent. The ring has a neutral zero-count track, supports either type alone, and yields space to the count legend on constrained layouts. Partial data remains visible while totals wait for a complete load.
- The screen uses the shared Finance light and dark palette, a navy summary, filled cards, and pastel icon tiles. `FinanceCategoryCard` shows default or custom origin and an archive label. `FinanceCategoryIcons` maps all 22 default keys to Material icons and resolves unknown, empty, and generic keys to a safe fallback.
- Both layouts use one scroll view. Grid rows use the cards' content height and switch to a single-column presentation when width and text scale call for it. Tests cover long names, 320/360/390-pixel phones, tablet and short landscape layouts, side and bottom insets, 2× text, reduced motion, icon contrast, selected semantics, and reachable controls.
- Initialization progress and conflicts preserve available rows. Recheck and Retry defaults call the initialization controller. The header refresh, pull-to-refresh, and load Retry call the category notifier. A failed refresh after a committed seed shows the load error and retains the available snapshot.
- The Categories icon in Finance Accounts opens a route on the existing authenticated Navigator. Back returns to Accounts, and the route shares the existing session container. The navigation tests cover returning to Accounts, opening Add Account, and switching to a new provider container.
- Added 13 screen tests, six card, summary, and icon tests, and one session navigation test. The targeted Categories and navigation run passed **30 tests**, the focused Finance, navigation, responsive layout, and session suite passed **373 tests**, and the full Flutter suite passed **575 tests**, 20 above the 555-test baseline. Analysis reported zero issues. Dart formatting and `git diff --check` passed.
- Host-side visual review used Flutter-rendered screen captures with the SDK Roboto and Material icon fonts and the default catalog. The inspected views covered light Grid, dark List, and dark 320-pixel layout at 2× text. Add, edit, archive and restore, icon picker, search, and the final Finance navigation remain assigned to later steps.

### Final Android QA

The developer confirmed physical-device verification of Step 9.15.08.

| Result | Reported outcome |
|---|---:|
| Total tests | 17 |
| Passed | 17 |
| Failed | 0 |
| Skipped | 0 |
| List view | PASS |
| Grid view | PASS |

Individual outcomes for the other checks and device details were not supplied. The broader milestone Android verification in Step 9.15.14 remains pending.

### Local checkpoint review

- The new Categories route, initialization coordinator, and repository call path use the existing session container, a cached or device clock, and the user's SQLite database. Source review found no added API calls, Firestore reads or writes, or Firestore listeners. Widget tests verify that changing filters and layouts does not query the repository and that refreshing the list does not rerun default seeding.
- Lifecycle review found no retained route-owned resources or new manual subscriptions. The session disposes its provider container and drains accepted database work. Automated coverage exercises provider disposal, pending requests, and switching sessions. This review used source and automated tests. Android heap and live network profiling were outside this run.
- Tapping an already selected filter or layout now leaves the screen state unchanged. The screen test verifies that the summary widget is retained across those taps.
- Final checkpoint verification on 2026-12-12 passed all **575 Flutter regression tests**. `flutter analyze --no-pub` reported zero issues. Dart formatting and Git whitespace checks passed. The checkpoint includes the local Step 9.15.07 session prerequisite and Step 9.15.08, based on `93a99d8`.

## 9.15.09 — Add Custom Category and Icon Selection

Implementation builds on local checkpoint `1d5522b9d32d702f3664681e5c97e36a931011a4`.

- The Add Category route starts with the current Income or Expense filter and a generic icon. The form, icon sheet, and discard dialog use the existing authenticated session Navigator. The sheet offers all 22 catalog icons plus the generic choice with explicit labels and selected states. The registry retains constant Material icons and existing persisted string keys, including the fallback for unknown legacy keys.
- Draft values stay local. The form confirms discard only when a name, type, or icon differs from its initial value. It preserves draft values after validation and write failures. Active and archived name conflicts get separate messages. User Back and repeated Save taps are guarded during a pending write, and mounted and session checks suppress late navigation.
- Saving uses the existing UUID dependency, category notifier, and SQLite v6 repository transaction. The form returns the committed row and Categories selects its Active type while keeping the List/Grid preference. The notifier merges the row before reconciliation, so a failed list refresh exposes its own retry and leaves the save successful. No schema, Firebase, networking, or dependency changes were needed.
- Regression coverage exercises draft discard and cancellation, picker and route guards, a refresh failure after commit, retry after a rejected write, account switching, persisted icon keys, narrow and short displays, keyboard and system insets, and 2× text. The production session integration tests use SQLite FFI and stubbed Firebase platform boundaries.
- Added **11 tests**. The Categories, navigation, and SQLite session run passed **47 tests**. The final focused Finance, navigation, responsive layout, session, and database lifecycle run passed **390 tests**. The full `flutter test --no-pub` suite passed **586 tests**, up from 575. `flutter analyze --no-pub` reported zero issues. Dart formatting and `git diff --check` passed.
- `flutter build apk --release --no-pub` produced a local 56.9 MB APK using the existing signing configuration. Android SDK tools verified the APK signature and the arm64-v8a, armeabi-v7a, and x86_64 libraries. Release icon tree shaking reduced Material Icons from 1,645,184 to 16,664 bytes. Flutter reported future support warnings for the existing Gradle 8.14.0 and Android Gradle Plugin 8.11.1.
- Source review confirmed that the route disposes its text controller, guards late modal callbacks, and keeps draft changes out of the category provider. All 22 stored keys, icon constants, and accents match the stable checkpoint.

### Final Android QA

The developer reported **19 physical Android cases**, with **18 passed, 0 failed, 1 skipped, and 0 pending** for this run.

| Case | Reported outcome |
|---|---|
| TC-09 — Archived duplicate | Skipped. Physical verification deferred to Step 9.15.11. |
| TC-11 — Rapid taps | Pass |
| TC-13 — Offline creation | Pass |
| TC-14 — Persistence | Pass |
| TC-15 — Account isolation | Pass |
| TC-18 — Navigation stack | Pass |

The other passing cases are recorded in the reported aggregate. TC-09 retains automated coverage in the category repository and Add Category widget tests. During Step 9.15.11, archive a category on Android and attempt to add a category with the same normalized name and type. Verify the archived-specific error, retention of the form values, and absence of a new row. Record the physical result against TC-09.

**TC-09 follow-up.** The developer confirmed a physical pass for this scenario as TC-14 in the combined Step 9.15.10 and 9.15.11 Android run. The original Step 9.15.09 run totals and skipped result remain recorded above. See [combined physical Android QA](#combined-physical-android-qa).

### Local checkpoint verification

- The full Flutter regression rerun passed **586 tests**. `flutter analyze --no-pub` reported zero issues. Dart formatting passed on all seven changed Dart files, and `git diff --check` passed.
- Review against `1d5522b9d32d702f3664681e5c97e36a931011a4` found no added API requests, Firestore operations, dependencies, SQLite schema changes, or Firebase rules changes. The Add form uses the existing session-scoped category notifier and SQLite path. The three pre-existing generated plugin entries were kept outside the checkpoint.

## 9.15.10 — Edit Category

- The existing Add route delegates to a shared Add/Edit form. Active system and custom cards offer Edit in both layouts. The form preserves legacy icon keys until the user chooses a replacement and shows the category type as read-only.
- A changed draft passes the original `updatedAt` to the existing transactional repository update. Unchanged and reverted drafts make no mutation call. A stale edit retains the draft and requires an explicit reload confirmation before continuing with a newer version. An archived or missing category cannot be saved.
- The category notifier keeps a committed edit visible if its reconciliation read fails. Edit preserves the current category filters and List/Grid preference. Physical coverage was confirmed in the [combined Android run](#combined-physical-android-qa).
- The intermediate implementation checkpoint adds three tests. The focused Finance and lifecycle suite passed **393 tests**. The full suite passed **589 tests**, including the 586-test baseline. Analysis, five-file formatting verification, and Git whitespace checks passed. The Android release build completed with icon tree shaking enabled.

## 9.15.11 — Archive and Restore Categories

- Implemented on top of the Edit checkpoint `69a5ab1094848dad5267c26c27509ce940bd7fa9`. List and Grid share the category action menu. Active cards offer Edit and Archive. Archived cards offer Restore. Both archive-status actions use session-scoped confirmations.
- The screen rechecks the displayed ID, state and version after confirmation and passes the snapshot version to the existing SQLite transaction. Stale actions and restore conflicts remain visible for recovery. A committed action moves the row between views and retains the source filters and layout. A failed reconciliation offers a list refresh and does not repeat the write.
- The real SQLite lifecycle test verifies unchanged historical transaction values and references, archived-category ineligibility, reactivation after restore, persistence, and account isolation. Reopening the original session preserves renamed and archived defaults and keeps the catalog at its original count. A real concurrent edit/archive test verifies that only one mutation succeeds against the same version.
- Widget tests cover archive cancellation, repeat confirmation taps, stale archive, restore conflicts, post-commit refresh failures, session replacement, and responsive menus and form actions with 2× text. The earlier assertion that Categories had no action menu now asserts the intended menu presence.
- Phase B adds eight tests. The targeted Categories and session run passed **46 tests**, and the full combined regression run passed **597 tests**, 11 above the stable 586-test baseline. `flutter analyze --no-pub` reported zero issues. Formatting passed on all seven changed Dart files, and `git diff --check` passed. Source review found no added API calls, Firestore operations, dependencies, schema changes, or Firebase rules changes.
- The final Android release APK signature verified. The APK includes arm64-v8a, armeabi-v7a, and x86_64. Material Icons tree shaking reduced the font from 1,645,184 to 16,664 bytes. The build uses the existing local signing configuration. The existing Gradle and Android Gradle Plugin future-support warnings remain.
- The concurrency and forced failure tests use isolated fixtures.

### Combined physical Android QA

The developer confirmed **TC-01 through TC-24 all passed** on a physical Android device. Total **24**, passed **24**, failed **0**, skipped **0**, pending **0**.

| Coverage | Result |
|---|---:|
| Add and Edit Category | 9/9 passed |
| Archive and Restore | 9/9 passed |
| Persistence, account isolation, responsive UI, and regression | 6/6 passed |

**TC-14 — Archived duplicate passed physically**, closing the TC-09 deferral from Step 9.15.09. The earlier Android run retains its original results.

The final checkpoint rerun passed **597 Flutter tests**. Analysis reported zero issues, all seven changed Dart files passed formatting verification, and Git whitespace checks passed. Review against `feed0fe70b75648919bda59350c9b06fe7aefc83` confirmed that the implementation uses the existing local repository and session architecture. The intermediate Edit checkpoint is retained in history.

## 2026-12-12 — Parent-level Android QA and app-wide coverage

- Approved sub-steps now finish with focused and full host verification, source review, and a local implementation checkpoint. Physical Android testing is requested once at the parent roadmap gate, after approved implementation and integration work. The parent gate includes the full automated suites, a security and data-integrity review, a verified release APK, and a consolidated physical checklist. The final stable checkpoint follows recorded physical verification.
- The [test coverage matrix](TEST_COVERAGE_MATRIX.md) inventories implemented app modules, shared SQLite and session infrastructure, Firestore, and the Python backend. It distinguishes existing host coverage, open gaps, and physical or external verification. Prior Android evidence remains in its original entries, including the combined 24/24 result for 9.15.10 and 9.15.11.
- This checkpoint adds host regressions for authentication duplicate submission and disposal, the time API and backend UTC timestamp contract, and Insights local date boundaries. The tests use fakes, a mock HTTP client, or the local handler. No API requests, Firestore operations, dependencies, schema changes, or Firebase rules changes were introduced.
- The existing Firestore emulator suite was inventoried. Its Node test dependencies and emulator were not provisioned in this checkout. No physical test was requested for this policy checkpoint. Parent-level Android QA for 9.15 remains pending.
- Verification passed for **8 focused Flutter tests**, **605 full Flutter regression tests** (597 baseline plus eight new cases), and **1 Python backend test** with `python -B -m unittest -v` from `life_saarthi_backend/`. `flutter analyze --no-pub` reported zero issues. Formatting passed on all three new Dart files, and Git whitespace checks passed.

## 9.15.12 — Search, Filtering and Navigation

- The Categories heading opens a local name search with a clear action. Matching trims the query and compares case-insensitively. It intersects the selected Income/Expense and Active/Archived filters in both layouts. Typing performs no repository operation. Summary and type totals retain their existing meanings, while the collection reports its search matches separately.
- Query state belongs to the Categories route. Filter and layout preferences belong to the authenticated session and survive an Accounts round trip. Back dismisses search focus first. Edit, Archive, and Restore preserve the query and re-evaluate it against committed rows. Add retains a matching query and clears a query that would hide the new category.
- The **57 focused Flutter tests** and **608 full regression tests** passed, including three new search and navigation tests. Analysis reported zero issues. Formatting and Git whitespace checks passed. Physical Android verification remains at the 9.15 parent gate.

## 9.15.13 — Automated Integration Tests

- Added a SQLite-backed UI test that travels from Accounts to Categories, searches, creates, edits, archives, restores, and edits again. The same category ID, type, and creation timestamp survive throughout, and the existing Finance Account row remains unchanged. Existing production-session tests still cover reopen, isolation, historical references, concurrent edits, and reconciliation failures.
- Added shell integration across Dashboard, Tasks, Insights, and More. The test demonstrates shared local task state after a refresh, period filtering and completion totals, and cancel/confirm handling in the session-owned sign-out dialog. AuthGate integration covers failed stream recovery, exclusion of unverified users from the workspace, unverified sign-out, and subscription disposal.
- Extended the isolated v5 SQLite collision fixture to verify both the original rollback assertions and the preservation of task and outbox rows after a successful retry. Added a deterministic HTTP timeout, a FastAPI ASGI time-route test, and a search/Clear regression with a narrow dark layout, keyboard inset, and 2× text.
- The focused Flutter suite passed **73 tests**. The Python suite passed **2 tests**, and the existing Firestore rules suite passed **28 tests**. The emulator ran against `demo-life-saarthi` on loopback with copied rules and locked test dependencies under ignored build output. After port 8080 became occupied, the rerun used 18080 by updating only the temporary emulator config and copied harness endpoint. Rules and test assertions remained unchanged.
- The final Flutter suite passed **613 tests**, eight above the 605-test baseline across both steps. Analysis reported zero issues. Formatting on seven changed Dart files and Git whitespace checks passed. The diff adds no runtime API calls or Firestore operations, production dependencies, schema migrations, or Firebase rules changes.
- The [coverage matrix](TEST_COVERAGE_MATRIX.md) records remaining host gaps and device limitations. The final release APK and consolidated physical QA checklist belong to the 9.15.14 parent verification gate. The 9.15.15 closure follows physical results and any push remains separately authorized.

## 9.15.14 — Parent Milestone Verification

Reviewed 9.15.01–9.15.13 against the source, acceptance criteria, and prior verification records. Model validation and the system catalog still feed idempotent SQLite initialization in the authenticated session. Transactional version checks, duplicate prevention, and archive/restore protect category identity and historical references. The notifier reconciles committed writes without repeating them after a failed refresh. The session navigator owns Finance routes and guards duplicate submissions. Categories use route-local search and session-owned view preferences. Filtering, summary counts, and List/Grid rendering use loaded data, including when the keyboard has focus or an action updates the collection.

The app-wide audit covered AuthGate and profile, the authenticated shell, Home, Tasks and sync, Insights, More, Finance, SQLite upgrades, the time service and the local backend route. Added a regression for replacing a session during category search and a test for malformed timestamp data in a successful HTTP response. The earlier 24/24 Android evidence for Steps 9.15.10 and 9.15.11, including the resolved archived-duplicate follow-up, remains in the original QA entries.

| Automated check | Passed | Failed | Skipped |
|---|---:|---:|---:|
| Full Flutter regression | 615 | 0 | 0 |
| Focused Flutter navigation, Finance, time, SQLite and session checks, included in the full suite | 50 | 0 | 0 |
| Flutter SQLite-backed integration directory, included in the full suite | 8 | 0 | 0 |
| Python backend unit and ASGI route | 2 | 0 | 0 |
| Firestore rules, isolated loopback emulator with `demo-life-saarthi` | 28 | 0 | 0 |

`flutter analyze --no-pub` reported zero issues. Dart formatting passed for both changed Dart files and Git whitespace checks passed. No app runtime, dependency, SQLite schema, Android build configuration, or Firebase rules changes were needed. Source review found that typing uses local category state, session shutdown retires publications and drains accepted work, and the search route disposes its controller and focus node. The host result does not establish device startup latency, memory behavior, or live service costs.

### Android release APK

- Built with `flutter build apk --release --no-pub`. Local artifact `life_saarthi_app/build/app/outputs/flutter-apk/app-release.apk`, 59,729,301 bytes.
- APK SHA-256 `8d83ba23a5bbf7a1a081eb3b4f1e8ab22d9b8c2da84d3d117b754f8c54886788`.
- `com.lifesaarthi.app`, version `1.0.0` (code `1`), minimum API 24 and target API 36. Native release libraries for `arm64-v8a`, `armeabi-v7a`, and `x86_64`.
- `apksigner` verified the v2 signature with the existing Android Debug certificate, SHA-256 `8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a`. This signer is for QA. Install-over requires a compatible installed build signed by the same certificate.
- Material icon tree shaking reduced `MaterialIcons-Regular.otf` from 1,645,184 to 16,664 bytes (99.0%). The archived APK entry size agrees with the build output. The build reported upcoming Flutter support changes for Gradle 8.14.0 and Android Gradle Plugin 8.11.1. No build configuration changes were needed.

The host migration and persistence coverage passed. At this checkpoint, the in-place Android upgrade, process recreation, TalkBack, real IME/Back behavior, startup and memory observations were pending in the [11-case consolidated Android checklist](QA_ANDROID_9_15.md). Live Firebase auth and reconnect require an isolated QA environment. There was no production Firebase data access in host verification. App-level two-client replay and other gaps remain tracked in the [coverage matrix](TEST_COVERAGE_MATRIX.md). See the closure entry below for the reported device results.

## 9.15.15 — Final Milestone Closure

Finance Category Management closed functionally on **2026-12-12** after the user reported **TC-01 through TC-11 functionally passed, zero failed** on a **Moto Edge Fustion 70** running **Android 17**, with gesture and three-button navigation. The device model and OS are user-reported. Device APK checksum verification was reported as pending and remains **unverified**. The earlier Android results, including the 24/24 Edit and Archive/Restore run and the archived-duplicate follow-up, retain their original records. See the [consolidated Android results](QA_ANDROID_9_15.md#reported-android-results).

TC-11 retains its functional pass. Online cold startup timing, offline cold startup timing, and memory profiling before and after repeated navigation were deferred without measurements. The [future performance audit](ROADMAP.md#future-application-performance-audit) owns those follow-ups.

| Closure rerun | Passed | Failed | Skipped |
|---|---:|---:|---:|
| `flutter test --no-pub` | 615 | 0 | 0 |
| Firestore rules on the `demo-life-saarthi` loopback emulator | 28 | 0 | 0 |
| Python backend unit and local ASGI route | 2 | 0 | 0 |

`flutter analyze --no-pub` reported zero issues. Dart formatting verification passed for all 38 Dart files changed during 9.15. Git whitespace checks passed. This closure changes documentation only. The verified APK remains the artifact built at the parent gate.

At the 9.15 closure, the Finance Transaction Repository was future work with scope and timing to be confirmed. The approved 9.16 work is recorded below.

## 9.16.01 — SQLite mapping and validation

Added `FinanceTransaction` SQLite row encoding and decoding with the existing v6 column names, integer paise and UTC millisecond helpers. The shared model still accepts existing special transaction rows. New ordinary-only operations are the responsibility of the repository. Tests verify both ordinary types, nullable notes, exact maximum paise, offset conversion, malformed rows and preservation of special-type fields.

Host verification passed 31 focused model and schema tests and 617 full Flutter tests. Analysis reported zero issues. Formatting passed on both changed Dart files and Git whitespace checks passed. Physical verification remains at the parent gate.

## 9.16.02 — Atomic creation and editing

Implemented ordinary transaction creation and edits using the session database operation boundary and SQLite transactions. Commands supply a stable ID for retry. A repeated ID is a typed conflict. Amounts remain positive integer paise and the persisted clock version advances monotonically. Creation checks account and category eligibility in the write transaction. Archived references and transactions referenced by refunds or reversals allow note amendments. New, moved or redated rows must satisfy the target account opening date. Failed or stale mutations preserve the committed row.

Eight focused real SQLite cases passed, including duplicate and stale concurrency, archive ordering, opening-balance protection, and rejected changes. The full Flutter suite passed 625 tests, with zero analysis issues. Formatting and Git whitespace checks passed.

## 9.16.03 — Lookup, filtered history, and pagination

Lookup and history cover ordinary transactions, including rows whose references have been archived. History combines exact account and category IDs, type and a half-open UTC millisecond date range. It uses a bounded keyset page ordered by date and ID descending. Reuse the cursor with the same filters. Pages read current data independently, so intervening edits can move rows across the cursor. Refresh from the first page after a known mutation. Local-day callers convert each midnight separately across offset changes.

The SQLite tests capture production queries and verify use of the existing account/date, category/date, and date indexes against 1,600 rows. Focused coverage includes stable date ties, parameter binding, archived history, and 23- and 25-hour local-day bounds.

Passed 12 focused SQLite tests and 629 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.16.04 — Derived account balance

The new read derives a balance from the account opening amount and committed ordinary rows in one SQLite snapshot. Income adds and Expense subtracts. A bounded cursor queries the indexed account and destination keys and is released on completion or error. BigInt accumulation preserves exact paise even when intermediate totals exceed SQLite's signed integer range. The final value can be negative. A final out-of-range value or an existing special transaction on either side of the account produces a typed error. No balance column or write was added.

SQLite coverage checks amount changes, reassignment in both directions, an injected database failure, positive and negative overflow, the cancellation of 2,050 large entries to one paise, and all existing special transaction types.

Passed 17 focused SQLite tests and 634 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.16.05 — Session integration and parent verification

The lazy repository provider uses the authenticated session's database, clock and closing signal. The draft factory uses the existing UUID dependency to assign an identity once, and the caller can retry the same draft. A production-session SQLite test queues a write behind an active database operation, closes the session, checks rejection of new operations, and verifies that the accepted write drains. Reopening under a second session with the same account ID exposes only that session's balance and history. Reopening the original owner restores the committed row and detects a duplicate draft retry.

The scope review found no change to app navigation, dependencies, SQLite schema, Firebase rules, sync or API interfaces. See the [coverage matrix](TEST_COVERAGE_MATRIX.md) for implemented cases and current app-wide host coverage gaps. History pages observe current committed rows at each request, and balance reads scan only the account's relevant rows in one snapshot. Cross-client Task sync replay and larger-ledger performance measurements remain open.

The consolidated host run passed 78 focused model, SQLite, session, and Finance integration tests and 635 full Flutter tests. The loopback Firestore emulator passed 28 rules tests using `demo-life-saarthi`, and the Python backend passed both local tests. All suites reported zero failures and zero skips. Analysis reported zero issues. All seven changed Dart files passed formatting verification, and Git whitespace checks passed. No production Firebase data was accessed.

The release build passed. The local smoke artifact is `life_saarthi_app/build/qa-916/app-release.apk`, 59,729,301 bytes, SHA-256 `8d83ba23a5bbf7a1a081eb3b4f1e8ab22d9b8c2da84d3d117b754f8c54886788`. It is byte-identical to the host-built 9.15 APK because this repository has no caller in the release UI. This host comparison leaves the 9.15 device checksum status unverified. The v2 signature verifies with the existing Android Debug QA certificate. Package `com.lifesaarthi.app`, version `1.0.0` code `1`, minimum API 24, target API 36, and ABIs `arm64-v8a`, `armeabi-v7a` and `x86_64` were verified. The packaged Material icon font is 16,664 bytes. The build retained the existing upcoming-support warnings for Gradle 8.14.0 and Android Gradle Plugin 8.11.1.

The parent smoke checklist covered APK checksum verification, installation, offline startup, persistence of existing Task and Finance data, and force-stop and relaunch. See the [reported results](QA_ANDROID_9_16.md).

## 9.16 — Final Milestone Closure

The repository milestone closed functionally after the user reported **6 passed, 0 failed, 0 skipped, 1 pending** in the seven-case Android smoke run. TC-02 through TC-07 passed as reported. TC-01 remains pending and the device APK checksum is unverified. The host release signature and SHA-256 are recorded separately above. The [9.15 Android history](QA_ANDROID_9_15.md#reported-android-results) and [deferred performance measurements](ROADMAP.md#future-application-performance-audit) retain their original status.

The closure rerun passed 635 Flutter regression tests, 28 rules tests using the isolated Firestore emulator with `demo-life-saarthi`, and 2 Python backend tests. Each suite had zero failures and zero skips. Flutter analysis reported zero issues, formatting verification passed on all seven Dart files from Step 9.16, and Git whitespace checks passed. The closure updates documentation only. Proposed Step 9.17 is awaiting plan approval.

## 9.17.01 — History and Navigation

Transaction history opens from Finance or the account name in List and Grid. Archived labels remain readable. The session route displays one bounded page at a time and provides loading, empty, error and retry states. The account edit, archive and restore menu retains its existing actions.

Passed 49 focused tests and 637 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.17.02 — Add Income and Expense

The session-owned Add form uses MoneyUtils for exact paise, refreshes category eligibility when type changes, and checks the local opening date before save. It preserves the draft and ID on errors, rejects duplicate submissions, confirms discard, and refreshes the first history page after the committed save. The success notice belongs to the history route.

Passed 21 focused tests and 639 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.17.03 — Edit Transaction

The Add form also edits ordinary transactions using the original update version and exact stored instant when the local date stays the same. Reverted drafts produce no write. Archived and referenced entries expose note-only editing, and stale edits require confirmed reload. The reference check uses the existing v6 index; the write transaction still verifies all restrictions.

Passed 24 focused tests and 642 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.17.04 — Search, Filtering and Pagination

Search uses bound SQLite substring predicates across notes and referenced account and category names. Literal wildcard characters retain their meaning as text. Account, category, type and local date filters intersect search. History keeps one bounded page and resets the cursor after filters or committed mutations. Query keys isolate old results, and the route disposes its debouncer and text controller.

Passed 26 focused tests and 644 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.17.05 — Live Balances and Summary

History displays the selected account's live derived balance separately from opening balance and filtered Income and Expense totals. Totals stream all matching ordinary rows through a bounded SQLite cursor and use BigInt. A mutation invalidates history and totals plus the old and new affected account balances when their contributions change. A committed save stays acknowledged if a read fails. Read retries are explicit.

Passed 28 focused tests and 646 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.17.06 — Integration and Parent QA

The real SQLite UI fixture creates an ordinary expense, updates and reassigns it, checks both derived balances and the filtered totals, finds it by a literal note search, and reopens the same session database. A widget fixture replaces the session while a history read and debounced input are pending. Responsive fixtures check long account and category labels, save reachability and validation at 2× text with keyboard insets in both themes. Keeping the whole short form mounted preserves validation of fields outside the viewport.

Review against the 9.16 baseline found no changes to SQLite schema, dependencies, Firebase rules, Android configuration, existing API contracts or Task synchronization. The new repository reads are session-local. History results remain bounded to one page, and totals use a bounded cursor with exact paise arithmetic. Search follows SQLite's built-in case-folding behaviour. The [coverage matrix](TEST_COVERAGE_MATRIX.md) retains larger-ledger performance, cross-client Task replay and other open checks. The 9.16 device checksum and earlier performance measurements retain their recorded limitations.

The parent gate passed 650 full Flutter tests, including 62 focused widget, SQLite integration and session tests. The isolated loopback Firestore demo emulator passed 28 rules tests, and the Python backend passed 2 tests. Every suite reported zero failures and zero skips. Analysis found zero issues. Formatting verification passed for all 11 changed Dart files, and Git whitespace checks passed. The [single Android checklist](QA_ANDROID_9_17.md) covers release identity, in-place upgrade, the full transaction UI and the relevant app-wide smoke checks.

The verified host release is `life_saarthi_app/build/qa-917/app-release.apk`, 60,253,705 bytes, SHA-256 `29c1898aeb4edd91ed9665fec12fdb243cebe1b26404a0eb8fe3af5208470c74`. The APK uses the existing Android Debug QA certificate and verified v2 signature. Package `com.lifesaarthi.app`, version `1.0.0` (code `1`), minimum API 24 and target API 36. It contains `arm64-v8a`, `armeabi-v7a` and `x86_64`. Material icon tree shaking reduced the font from 1,645,184 to 16,840 bytes. The existing upcoming-support warnings for Gradle 8.14.0 and Android Gradle Plugin 8.11.1 remain. Device verification is pending for all ten checklist cases.

## 9.18.01 — Atomic transfer creation

The user deferred all ten pending 9.17 Android cases to the combined 9.17–9.18 gate. Step 9.17 remains host-verified at its original implementation checkpoint. Transfer creation now validates both active endpoints and opening dates in the SQLite write transaction. A stable draft ID recovers an identical committed payload and rejects a conflicting one. SQLite tests cover concurrent retries, invalid endpoints and rollback.

Host verification passed 33 focused and 652 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.18.02 — Balances, history and summaries

Transfers affect both balances with exact signed paise and remain outside ordinary Income and Expense figures. Opt-in transfer history matches either endpoint and both account names. History preserves literal search and bounded keyset pagination. Transfer-only views omit ordinary totals. A populated SQLite fixture verifies both endpoint balance indexes and indexed history.

Host verification passed 34 focused and 653 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.18.03 — Transfer entry and navigation

Transactions now opens one add menu for ordinary entries and Transfer Money. The transfer form prefills an eligible scoped source, excludes the opposite endpoint, and preserves the draft through a failed save. Route-owned controls validate exact paise and keep success independent from history and balance reads. Widget tests cover invalid precision, stable ID retry, scoped history and too few eligible accounts.

Host verification passed 23 focused and 655 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.18.04 — Safe transfer editing

Version-checked edits preserve identity, creation time and the exact timestamp for an unchanged day. Reassigned endpoints are validated together in SQLite. Archived or referenced history permits note-only changes, and unchanged edits write nothing. The form preserves stale drafts until an explicit reload. History refresh after note edits leaves balances alone. The balance fixture verifies exact conservation after a swap and third-account reassignment.

Host verification passed 40 focused and 659 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

## 9.18.05 — Integration and parent QA

The real SQLite UI test creates a transfer, searches for a literal note, swaps and reassigns endpoints, verifies exact balance conservation and zero ordinary totals, then reopens storage and verifies user isolation. Additional fixtures cover accepted writes draining during session shutdown, typed overflow and rollback, responsive light and dark layouts with 2× text and keyboard insets, and a committed transfer acknowledged despite a history read failure.

Host verification passed 77 focused and 664 full Flutter tests. Analysis, Dart formatting and Git whitespace checks passed.

The separately run Finance SQLite integration suite passed 10 tests, AuthGate integration passed 1, the isolated loopback Firestore demo emulator passed 28, and the Python backend passed 2. The integration counts are included in the full Flutter total. Every suite reported zero failures and zero skips. Formatting verification covered all nine changed Dart files.

Repository and dependency review found no new API requests, Firestore operations, listeners, dependencies, SQLite schema changes, or Firebase rules changes. History is bounded by a keyset cursor. The balance query uses both endpoint indexes and streams paise in bounded batches. Transfer controllers and cursors have explicit disposal. Query plans and source lifecycle review provide host evidence. Larger and skewed ledger timing, cold startup, and device memory profiling remain deferred.

The host-verified release candidate is `life_saarthi_app/build/qa-918/app-release.apk`, 60,417,589 bytes. SHA-256 `2ed388181cc2f6ec00b66c901aa1f29d8cec22a8331ed7fbdd427a45a43de94d`. `apksigner` verified APK Signature Scheme v2 with the same Android Debug QA certificate as 9.17, SHA-256 `8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a`. Package `com.lifesaarthi.app`, version `1.0.0` (code `1`), minimum API 24 and target API 36. ABIs are `arm64-v8a`, `armeabi-v7a` and `x86_64`. Material icon tree shaking reduced the font from 1,645,184 to 16,924 bytes. Existing Gradle 8.14.0 and Android Gradle Plugin 8.11.1 support warnings remain. Install-over compatibility with existing data awaits the device run. The original 9.17 APK retains its recorded host checksum.

The [consolidated Android checklist](QA_ANDROID_9_18.md) maps all ten original 9.17 cases to one combined device run. All original 9.17 and combined cases are pending. The 9.16 device checksum and previous performance deferrals retain their recorded status.

## 9.18.06 — Shared Finance design system

The refinement begins from the verified transfer checkpoint, with the combined Android run still pending. Finance summary surfaces, exact amount typography, icon containers, spacing and inline retry feedback use shared theme-driven components. The existing history figures consume the shared components without changes to repository reads. Host verification passed 18 focused tests, all 664 Flutter tests, analysis, Dart formatting and Git whitespace checks.

## 9.18.06 — Finance dashboard

The dashboard gives Income, Expense, Transfer and History their own quick actions. Cards derive current balances through session-scoped indexed reads and label opening balances separately. The aggregate remains explicitly scoped to opening balances of active accounts. Account changes and retries refresh relevant figures while preserving List/Grid and Active/Archived navigation. Host verification passed 43 focused tests and all 665 Flutter tests, plus analysis, formatting and Git whitespace checks.

## 9.18.06 — Transaction history

History groups each bounded page by its local calendar date and preserves literal search, type filters, cursor resets and stale-result protection. The advanced sheet stages account, category and date changes until Apply. Applied chips support individual clearing, and totals show their scope. Host verification passed 29 focused tests and all 666 Flutter tests, plus analysis, Dart formatting and Git whitespace checks.

## 9.18.06 — Income and Expense forms

The shared amount-first ordinary form uses a prominent exact amount field, compact account and category selection controls, and type-specific save labels. Add and Edit continue to use the same guarded save and draft lifecycle. The responsive tests assert amount order alongside keyboard reachability and invalid-category feedback. Host verification passed 52 focused and all 666 Flutter tests, analysis, Dart formatting and Git whitespace checks.

## 9.18.06 — Transfer Money form

Transfers share the amount-first control and use account type icons for eligible From and To selections. Swap is available when both endpoints are active. Exact balance estimates use session-scoped balance providers and reverse the saved contribution before applying a financial edit. Fixtures assert the before-and-after math for creation and swapping, no reads on typing, and unchanged note-only lifecycle. Host verification passed 54 focused tests and all 666 Flutter tests, analysis, Dart formatting and Git whitespace checks.

## 9.18.06 — Completed financial dates

Income, Expense and Transfer validate local completed dates in forms and SQLite write transactions using the injected clock. Entry pickers and typed input use the applicable opening dates and today's date. Financial changes require correction of future-dated legacy history, while reads and eligible note-only edits preserve the exact timestamp. Test fixture clocks were moved to keep existing history scenarios valid under the newly approved rule. Host verification passed 74 focused tests and all 669 Flutter tests, analysis, Dart formatting and Git whitespace checks.

## 9.18.06 — Responsive and accessibility verification

The responsive filter suite sends real taps at 360, 390, 430 and 900 logical pixels and in short landscape, using both themes, 1× and 2× text and simulated system insets. Existing 320-pixel and IME fixtures cover the amount-first forms, long labels and navigation. Theming uses the text role matched to each finance surface. Host verification passed 227 focused tests and all 674 Flutter tests, analysis, formatting and Git whitespace checks.

## 9.18.06 — Emulator layout refinement

The first emulator review found that the entry forms centered their content vertically on tall displays. Both forms now align to the top while retaining scrolling for short and keyboard-constrained views. Host verification after the change passed 35 focused tests, all 674 Flutter tests, analysis, formatting and Git whitespace checks.

## 9.18.06 — Final host and Android release

Final host verification passed all 674 Flutter tests, 10 Finance SQLite integration cases, 1 AuthGate integration case, 28 isolated Firestore rules cases and 2 Python backend cases. The Flutter total includes both integration suites. The final presentation change passed 58 focused tests, zero analyzer issues, Dart formatting for all 17 changed files and Git whitespace checks. The broader responsive run passed 227 focused tests.

The emulator review used isolated SQLite fixtures and captured 13 actual Flutter PNGs on the Pixel 8 API 36 emulator, including the wrapped future-date error above the keyboard and narrow dark mode with the Android font scale set to 2.0 and three-button navigation. Outlined actions now use the surface text color in both themes. The emulator's original APK and display settings were restored and verified. The screenshot archive is `life_saarthi_app/build/qa-91806/finance-emulator-screenshots.zip`.

The release candidate is `life_saarthi_app/build/qa-91806/app-release.apk`, 60,450,613 bytes. SHA-256 `889c39bf64ba03f9297dc47d0d44cbd48e9686cc1ad1fb7fa6ab86e963832a74`. APK Signature Scheme v2 verified with the existing Android Debug QA certificate, SHA-256 `8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a`. Package `com.lifesaarthi.app`, version `1.0.0` (code `1`), minimum API 24, target API 36, and ABIs `arm64-v8a`, `armeabi-v7a`, and `x86_64`. Material icon tree shaking reduced the font from 1,645,184 to 17,340 bytes. The existing Gradle 8.14.0 and Android Gradle Plugin 8.11.1 support warnings remain.

The change adds no API requests, Firestore operations, SQLite schema changes, dependencies or Firebase rules changes. Current balances use the existing scoped reads, and transfer typing and filter-sheet drafts require no extra balance or history reads. Larger-ledger performance and previously deferred quantitative measurements remain open. All original 9.17 physical cases and the [combined Android run](QA_ANDROID_9_18.md) remain pending.

## 9.18.07 — Final Finance visual polish

The dashboard leads with exact current balances for all active accounts and shows opening balances separately. Its aggregate reuses the account cards' session-scoped reads and reports loading, failed reads and values outside the supported range explicitly. Icon actions retain the existing destinations. History uses compact dated rows with category or transfer titles and directional amounts. The entry screens share restrained fields and a Save area that moves into the scroll on short viewports.

After the unexpected shutdown, the working-tree edits and prior checkpoints were intact. The original focused run completed 436 Finance and session tests. The interrupted full-suite log stops at 437 tests and was kept separate. The recovery run completed all 675 Flutter tests with zero failures or skips. Analysis found zero issues, formatting passed on all 12 changed Dart files, and Git whitespace checks passed. The confirmed pre-shutdown isolated Firestore and Python runs passed 28 and 2 tests respectively.

The release APK is `life_saarthi_app/build/qa-91807/app-release.apk`, 60,466,997 bytes. SHA-256 `61d8b50896c969be4f2e4790293b0442760a77bcb6e47aaba63c91b4ffa225a7`. APK Signature Scheme v2 verified with the existing Android Debug QA certificate. Package `com.lifesaarthi.app`, version `1.0.0` (code `1`), minimum API 24 and target API 36. ABIs are `arm64-v8a`, `armeabi-v7a` and `x86_64`. Material icon tree shaking reduced the font to 17,340 bytes. The release uses the production entry point and the screenshot fixture is absent. The existing Gradle and Android Gradle Plugin support warnings remain.

The 13 actual emulator screenshots are packaged at `life_saarthi_app/build/qa-91807/finance-emulator-screenshots.zip`. They use an offline SQLite fixture on the Pixel 8 API 36 AVD and cover both layouts, populated and empty history, forms, advanced filters, dark mode and 320-pixel 2× text. The ₹43.27 transfer preview shows ₹1,44,795.98 and ₹1,585.77 before swapping, then ₹1,499.23 and ₹1,44,882.52 with the endpoints swapped. The keyboard capture shows Save above the keyboard. The fixture transfer remained uncommitted. The original emulator APK checksum, display size and density, theme, font scale, gesture navigation and airplane mode were verified before and after capture.

There are no dependency, SQLite schema, Finance repository, Firebase rules or API changes. The [combined physical checklist](QA_ANDROID_9_18.md) remains pending, along with the prior device checksum limitation and deferred performance measurements.

## 9.19.01 — Trash rules and SQLite v7

SQLite v7 adds a nullable deletion timestamp and partial trash index. Fresh and upgraded databases keep all existing transactions live. The v6 fixture preserves task and outbox rows, ledger amounts and references and verifies failed upgrade rollback, retry, and reopen. Schema-version assertions move to v7 and the exact transaction mapping assertion includes the new nullable marker. Combined physical verification remains pending.

Host verification passed 284 focused and 676 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.19.02 — Atomic deletion and restoration

Recoverable deletion uses a single version-checked ledger write. Deleted rows stay available for reference protection and are excluded from live history, totals and both sides of account balance calculations. Restoration validates the original accounts, category and date without reactivating archived records. SQLite tests exercise exact transfer debit and credit, historical dependents, stale versions and legacy future dates. Physical verification remains pending.

Host verification passed 207 focused and 678 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.19.03 — Recently Deleted and transaction history

Transaction history now confirms deletion, warns about restoration of future-dated entries and links to a session-scoped Recently Deleted screen. Recovery reads bounded pages, keeps original references visible and refreshes history and affected balances after commit. Widget coverage exercises cancellation, duplicate action guards, read-only retry after a commit and the future-date warning at 2× text in a narrow dark layout. Physical verification remains pending.

Host verification passed 44 focused and 680 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.19.04 — Recovery integration and reconciliation

SQLite widget integration confirms recovery persists across reopening, remains isolated by user and restores the exact two-sided transfer balance while ordinary totals stay unchanged. The current app rejects a newer database version. Forward recovery accepts an intact v7 schema when a legacy SQLite open lowered only its version marker. Continued use of a v6 app on migrated data is unsupported. The Android emulator passed the fresh and migrated v7 fixture, including forced rollback, retry, task and outbox preservation, foreign-key checks, and forward reopening. The four visually reviewed captures are in life_saarthi_app/build/qa-finance-roadmap/9.19-emulator-screenshots.zip. The isolated package was removed and the original package hash and display settings matched their before-run records. The actual older APK audit and combined physical QA remain pending.

Host verification passed 43 focused and 683 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.20.01 — Budget periods and SQLite v8

SQLite v8 adds budget limits without rewriting Tasks, outbox rows, Finance references or transaction tombstones. Partial unique indexes reserve one overall slot and one slot per expense category for each local calendar month, including archived budgets. Writes are version-checked, current-month only and idempotent for unchanged commands. Restore validates the original expense category in the same SQLite transaction. Existing schema-version assertions move to v8 while retaining their lifecycle and data assertions. The host fixture passed v7 migration, collision rollback and retry, retained data, and forward reopen. The Android v8 fixture remains due at 9.20.04.

Host verification passed 116 focused and 688 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.20.02 — Exact spending calculations

Budget limits and spending now share a local SQLite snapshot. The calculation streams live expense rows inside the selected half-open calendar month, sums with BigInt and leaves transfers, income, legacy refunds and tombstones out. Matching transaction history uses the same SQL date predicates. Archives retain their original limits and still reflect ledger corrections. Tests check exact 80%, 100% and overspent thresholds, archived references, recovery and an aggregate larger than signed SQLite integer range. Budget UI and Android v8 verification remain pending.

Host verification passed 248 focused and 690 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.20.03 — Budget dashboard and forms

Finance tools opens Budgets inside the authenticated Navigator. Current-month forms use exact paise and retain the draft and stable ID across errors. Archived budgets keep their original slots, spending and limits. Past-month limits remain read-only. A session-scoped message confirms commits even when the list is scrolled or reconciliation fails. Budget reads refresh for expense changes without rereading on income, transfers or typing. Five targeted budget widgets passed on the final code. The earlier focused navigation and history run passed 46 tests. Host SQLite and Android v8 milestone integration continue in 9.20.04.

Host verification passed 5 focused and 695 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.20.04 — Budget reconciliation

The real SQLite widget workflow reconciled expense creation, note and amount edits, deletion, and restoration with the budget. The integration and migration run passed 34 focused tests. The final contrast change passed five targeted widget tests and the full standalone run. An earlier concurrent run timed out in an existing Finance integration test and was superseded by the successful standalone run. The SDK 36 emulator verified v8 creation, migration, rollback and retry, Tasks and outbox preservation, intact references and tombstones, and forward reopen. Six final captures are in life_saarthi_app/build/qa-finance-roadmap/9.20-emulator-screenshots.zip. The disposable fixture was removed and the emulator's original APK and settings matched. Combined physical verification remains pending.

Host verification passed 5 focused and 696 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.21.01 — Calendar periods and report scope

Financial reports now use canonical civil-date periods for daily, Monday-start weekly, monthly, yearly, and custom ranges. Both query bounds use their own local midnight and the end is exclusive. Prior-period comparison preserves the calendar period or the number of custom days. A null account scope represents every recorded account, including archived history. Leap-month, cross-year, and date boundary tests passed. No schema or network changes were made.

Host verification passed 38 focused and 699 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.21.02 — Report and statement queries

Financial reports stream one chronological SQLite snapshot across disjoint calendar periods. Each period reconciles exact opening balance, opening capital, ordinary totals, transfer directions and closing balance. Archived history remains in the default scope. Tombstones are excluded, future-dated legacy entries are counted explicitly, and unsupported historical movements make the affected balances unavailable. SQLite tests verify direct reconciliation, scoped transfers, gaps, large aggregates and session isolation. No schema, dependency or network changes were made.

Host verification passed 36 focused and 703 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.21.03 — Reports and comparisons

The authenticated Finance tools menu now opens Financial reports with period controls, all-account and account-specific statements, exact closing and component figures, previous-period comparisons, and visible future-entry and unavailable balance states. The history link carries the selected account and matching date range. Widget coverage verifies custom dates and narrow dark presentation. The linked SQLite workflow and emulator captures continue in 9.21.04.

Host verification passed 21 focused and 706 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.21.04 — Report reconciliation

A real SQLite workflow verified that reports, budgets and linked history agree after expense editing, deletion and restoration. It retained the original transfer and archived account history. Narrow dark and short landscape controls passed at 2× text. Six actual SDK 36 emulator captures show current and previous statements, archived account scope, future-entry disclosure and matching history. The screenshots are in life_saarthi_app/build/qa-finance-roadmap/9.21-emulator-screenshots.zip. The disposable fixture was removed and the original APK and settings matched. Physical testing remains pending at the combined gate.

Host verification passed 20 focused and 707 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.22.01 — Verified series and drill-down filters

Analytics uses one batch of verified reports for prior-period comparison and a bounded series of current-period windows. Category totals and budget comparisons derive from those same expense results. Monthly budgets contribute saved limits without a separate ledger scan. SQLite coverage reconciles the category, trend, scoped account and budget figures with source reports, including archived history, legacy future rows, transfers and tombstones.

Host verification passed 14 focused and 708 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.22.02 — Accessible charts and details

Spending analytics is available from Finance tools and reuses the report period controls. Category bars, spending and savings trends, previous-period comparisons and budget figures expose exact readable amounts. Expense chart links carry the matching period, type and category to History. Widget coverage verifies chart interaction in a narrow dark 2× layout and that switching the trend is local. SQLite drill-down and emulator verification continue in 9.22.03.

Host verification passed 46 focused and 709 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.22.03 — Query and refresh verification

A real SQLite widget workflow opens Analytics after reconciling an expense and drills down to the matching category, type, and dates in History. A query spy verifies one report batch and one budget-limit read. Transfers stay outside ordinary totals. The chart now uses a neutral track so zero spending is distinguishable from the filled amount. Six SDK 36 emulator screenshots record the fixture, category distribution, matching History, savings trend, budget comparison, and dark theme. The disposable app was removed and the original emulator APK and settings matched. Physical QA remains pending at 9.24.

Host verification passed 22 focused and 709 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.23.01 — Virtual allocations and SQLite v9

SQLite v9 adds goal and immutable contribution event tables, a history index, and database guards for invalid event kinds, signs, references, and attempted history replacement. Existing Tasks, outbox, Finance references, budget values, and deletion timestamps survived interruption, retry, repeat open and direct host upgrades through v9. Historical-shaped fixtures now remove Finance tables unavailable at their declared versions. Version-only expectations were advanced from v8 to v9 while preserving the existing data assertions. Native v9 verification is due before 9.24.

Host verification passed 130 focused and 711 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.23.02 — Goal and contribution lifecycle

Goal metadata changes, archival, and allocation events use the authenticated DatabaseService and transactionally advance the goal version. Duplicate event IDs acknowledge the same payload without a second write. Concurrent changes and conflicting replays are rejected. Immutable history survives archive and reopen, progress is exact even beyond SQLite's integer aggregate range, and remaining is zero above target. The same SQLite fixtures confirmed budgets, ordinary reports, ledger rows and balances were unchanged. The analyzer was rerun after correcting three block-style findings.

Host verification passed 41 focused and 717 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.23.03 — Goals UI and ledger integrity

Savings Goals is available in Finance tools. The authenticated routes support an optional target date, contributions, releases, corrections, exact progress, and read-only archived history. Widget checks caught and verified corrections for tap feedback and the Add goal action in short landscape at 2× text. SQLite integration reconciles all goal activity with unchanged ledger revisions and balances. The isolated SDK 36 emulator verified v8-to-v9 rollback, retry, Tasks/outbox and Finance preservation, foreign keys, and forward reopening. Seven distinct screenshots show the migration, goal list, progress and history, event and goal forms, read-only archive, and the dark overview. The original emulator APK and settings matched after fixture removal. Physical QA remains pending at 9.24.

Host verification passed 39 focused and 720 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.24.01 — Cross-feature integration and migrations

The cross-feature SQLite integration reconciles ordinary income, changed expenses, transfer edits, tombstones and restoration with History, both balances, budgets, reports, analytics and virtual goals. Tasks outbox, exact identifiers and archived references are preserved. On SDK 36, an isolated QA APK staged the v9 database, an APK built from the approved v6 storage source opened it without application writes, and the current APK recovered the v9 version marker. Row snapshots matched before and after, including Tasks and outbox, the ledger, budgets, savings goals and allocation history. Foreign keys and repeat reopening passed. The older app compatibility exercise used disposable data only. The three captures and original emulator state checks are retained under the QA build directory.

Host verification passed 123 focused and 721 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.24.02 — Performance, security and lifecycle audit

The [audit](FINANCE_PERFORMANCE_9_24.md) records the defined thresholds, three SQLite sizes, query plans, exact totals and channel read counts. A bounded cursor batch of 1,024 retains exact balance arithmetic and reduced the 100,000-row worst case from 4,817 ms to 2,722 ms. One rebuild and zero repository reads were measured for the local Analytics trend switch. The fresh disposable Android emulator passed online and offline cold startup, Analytics frame timing, and both settled PSS protocols. The original AVD stopped responding after its pre/post compatibility state matched and could not be reopened while its process held the ports. Its saved image was preserved. Source review and host checks confirmed SQLite session ownership, balanced disposal and no changes to dependencies, signing configuration, production API access or Firebase rules. Physical measurements remain pending.

Host verification passed 65 focused and 721 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## 9.24.03 — Host gate and final QA APK

The focused run included 15 SQLite Finance integrations and one AuthGate integration. The first full attempt stopped on a Dart VM out-of-memory error. After closing the disposable emulator, the full suite passed with serial execution. All 28 Firestore rules cases passed against the isolated demo project on loopback, and both Python backend cases passed. The three explicit SQLite performance cases passed in Step 9.24.02. The completed suites reported zero failures and zero skips. Formatting verified all 52 Dart files changed since the master baseline. The combined review found the approved v7–v9 SQLite migrations and no changes to packages, Firebase rules, Android configuration, backend source, or production network access.

| Release verification | Result |
| --- | --- |
| Candidate | `life_saarthi_app/build/qa-finance-roadmap/9.24-release.apk` |
| SHA-256 | `913611A4243A75C546ECEACC5D791D94B36114543CEC0770C1940EECAA3FB6AC` |
| Package and version | `com.lifesaarthi.app`, `1.0.0+1` |
| Android and architectures | Minimum SDK 24, target SDK 36, compile SDK 36. `arm64-v8a`, `armeabi-v7a`, `x86_64`. |
| Size | 61,450,141 bytes, approximately 58.6 MiB. |
| Signature | APK Signature Scheme v2 verified. The Android Debug QA signer matches the 9.18.07 release. Certificate SHA-256 `8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a`. |
| Release checks | The production entry was built in release mode. The APK is non-debuggable. Material icons reduced from 1,645,184 to 17,652 bytes. Existing Gradle 8.14 and Android Gradle Plugin 8.11.1 support warnings were recorded. |

The SDK 36 emulator archive at `life_saarthi_app/build/qa-finance-roadmap/9.24-emulator-screenshots.zip` contains seven actual Finance screens and one actual capture from the signed candidate. The signed production entry opened the sign-in screen with no active default network. Both fixture packages were removed and the disposable emulator's settings matched baseline. The original saved AVD was preserved after its guest became unresponsive.

The [combined Android checklist](QA_ANDROID_9_24.md) has 19 pending cases and maps the original 9.17 and 9.18 cases. The emulator audit and APK host checksum are recorded independently from device evidence. The prior checksum limitations and physical startup and memory deferrals remain recorded. Step 9.24.04 awaits the physical results.

Host verification passed 16 focused and 721 full Flutter tests. Analysis, formatting and Git whitespace checks passed.

## Post-9.24.03 rendering stability audit

The audit resumed from `d28cbfdba0a48080577774eb0055fa314f23ab4a`. The corrective patch preserves same-scope Finance figures and rows through refresh. The balance headline waits for a complete refreshed aggregate, and the existing refresh control shows pending account reads without moving the cards. Visited session tabs retain their scroll and view state. Hidden tabs pause their clock and countdown work, task mutation updates are observed by row, and Insights waits for its first task query before showing its empty state.

Serial Flutter regression passed 725 cases, including the original 721 and the existing AuthGate and SQLite-backed Finance integrations. The final focused run passed 47 cases. The explicit SQLite benchmark passed all three sizes. The isolated demo Firestore rules suite passed 28 cases and both Python tests passed. Analysis, formatting and Git whitespace checks passed. The emulator recordings show that a 37-pixel card shift and the balance flash are gone for the captured refresh. In the matched host sample, one ordinary Home clock tick went from one scroll-widget rebuild to zero. See the [rendering stability audit](RENDERING_STABILITY_AUDIT.md) for screen-level findings, isolated emulator evidence and verification boundaries. Physical Android verification of all 19 cases remains pending under 9.24.04.

## Continuity corrections - 2026-12-14

Starting documentation checkpoint `8217dc5532a26a5f09e9d83cbf0c2d5916d175fe`. The [root guide](../README.md), [session protocol](../AGENTS.md), [handoff](AI_HANDOFF.md), [state](CURRENT_STATE.md), [decisions](DECISIONS.md) and [roadmap](ROADMAP.md#corrective-tasks) cover onboarding, recovery and independent QA-C01 through QA-C07 identifiers. The [9.24 checklist](QA_ANDROID_9_24.md#physical-qa-candidate) owns the pending candidate record. Prior APKs are historical. All 19 device cases remain pending.

The [coverage matrix](TEST_COVERAGE_MATRIX.md#qa-c07-reconciliation-pending) preserves the unresolved integration count difference and whole-tree formatting failure. No application tests, build or physical checks were run for documentation. QA-C01 requires explicit approval.

Read-only continuity audit checked 218 relative links across 16 Markdown files, 17 index commit references, the seven corrective IDs, approval boundaries, the pending candidate fields and TC-01 through TC-19. All resolved as expected. Git whitespace passed on tracked edits. Review found no exposed credentials in the documentation changes. The application revision remains `d8a2062`.

## QA-C01 — TaskNotifier shutdown safety (2026-12-14)

QA-C01 was owner-approved on 2026-12-14 and completed regression-first. The [audit](PRE_REDESIGN_QA_AUDIT.md) defect: a task mutation (add, update, toggle or delete) in flight while the session container was disposed during sign-out threw a `StateError`/`StateController ... after dispose` after the repository had already committed the row and outbox entry, surfacing to the user as a false write-failure error.

The fix guards post-commit publication and mutation bookkeeping in all four [TaskNotifier](../life_saarthi_app/lib/features/tasks/presentation/providers/task_notifier.dart) mutation paths with `ref.mounted`, Riverpod's recommended check. Committed rows and outbox entries survive disposal; only the meaningless in-memory publication is skipped and the caller future completes without error. `runBulk` and `refreshTasks` already used equivalent guards. A repository-wide review confirmed the `mutationState` post-await pattern exists only in `TaskNotifier`; `TaskSyncController` and `AuthController` do not use it and were unchanged.

Host verification on the Windows workstation:

- Pre-fix focused run reproduced the defect — toggle/update/delete threw `StateController ... after dispose`, add threw `Cannot use the Ref ... after it has been disposed`; all 15 existing tests passed.
- Post-fix focused run passed 19/19 (15 existing plus four new QA-C01 regressions). Each regression pauses a write through a new `FakeTaskRepository` gate, disposes the session container, releases the write, and asserts the caller future completes and the committed row persists.
- Full serial regression `flutter test --no-pub --concurrency=1` passed **729/729** (725 baseline plus the four new cases) with zero failures. The first attempt was interrupted by a session restart near test 395 (395 passed, zero failed); its processes were terminated, IDE tooling left untouched, and the suite rerun to completion with a persistent log at `life_saarthi_app/build/qa_c01_full_regression.log`.
- `flutter analyze --no-pub` found no issues. `dart format` on the three changed Dart files reported zero changes. `git diff --check` and `git diff --cached --check` passed.
- Source-tree formatting (`dart format --output=none --set-exit-if-changed lib test`) covered 245 files and flagged only the two pre-existing QA-C03 files (`task_conflicts_screen_test.dart`, `task_sync_retry_button_test.dart`). A root-level `dart format .` additionally fails on broken paths inside `build/` emulator-harness artifacts; this environmental limitation is recorded separately from the QA-C03 source debt.

Review confirmed no new security surface (the guard removes a crash vector), one boolean check per mutation with no new queries, API calls or Firestore operations, committed writes preserved before the guard, session-container-scoped `ref.mounted`, and no access to disposed providers.

Scope boundaries: Firestore rules, sync contracts, schema and dependencies are unchanged, so the Firestore emulator and Python suites were not run for this fix. Physical Android verification is unaffected and remains pending at the 9.24 gate. QA-C02, QA-C03 and D09 remain unauthorized.

## QA-C01 acceptance verification — full sign-out path (2026-12-14)

The QA-C01 checkpoint was reviewed against the original acceptance criteria. The pre-redesign audit required the fix to "exercise the complete sign-out path"; the four original regressions disposed a bare `ProviderContainer` with a fake repository only. This verification round closed that gap with test-only changes — no application source was modified.

Added coverage:

- `FakeTaskRepository` gained `shouldFailUpdate` (pre-gate failure, mirroring insert) and `failGatedWrites` (post-gate failure simulating a commit-time database error).
- Three new `TaskNotifier` shutdown-safety regressions: a genuine repository failure during disposal reaches the caller without a `StateError`; a failed toggle while mounted resets the per-task mutation flag and preserves state; a disposed session write cannot leak into a replacement session.
- New `test/core/session/task_session_shutdown_test.dart` with two real `UserSession` integration tests (stubbed Firebase auth boundary, real SQLite via FFI): an accepted-but-uncommitted update during a complete `session.close()` with a held writer fails with the genuine `database_closed` error — never a `StateError` — close completes normally, the closed session rejects new operations with `StateError('Database session is closed.')`, the row stays unchanged, and another user's session sees only its own storage. A committed update survives sign-out, reopens for its owner with the notifier view and a pending outbox upsert, and stays isolated from another user.

A temporary probe (deleted after use) established deterministic host behavior: five identical runs reported `update=ERROR SqfliteDatabaseException(database_closed)`, `close=CLOSED`, and an unchanged row.

**Finding — pre-existing, recorded, not fixed:** `TaskRepository` accesses `_databaseService.database` directly instead of `DatabaseService.runOperation()` (AGENTS.md §5; the Finance repositories comply through the `isSessionClosing` callback plus `_runOperation` pattern). Consequence: task writes are not drain-tracked at close; an in-flight uncommitted write is aborted with a genuine error rather than drained. No `StateError` reaches the caller and no corruption was observed. Five sibling Tasks components share the bypass (`TaskSyncQueueRepository`, `TaskCloudApplyRepository`, `TaskConflictResolutionRepository`, `TaskSyncConflictRepository`, `TaskDeltaPullService`; `TaskBulkRepository` has its own close-drain layer). All are recorded as investigation-only findings; none may change without further authorization.

Owner-approved follow-up: **QA-C01.02** — bring `TaskRepository` under the `runOperation()` lifecycle contract. The plan was accepted on 2026-12-14 with twelve mandatory conditions; implementation begins after this checkpoint.

Verification results (host, Windows workstation):

- Focused run: 24/24 passed (22 notifier cases plus 2 session integration cases).
- Full serial `flutter test --no-pub --concurrency=1`: **734/734 passed** (729 plus the five new cases), zero failures. Log: `life_saarthi_app/build/qa_c01_verification_full_regression.log`.
- `flutter analyze --no-pub`: clean (one unused import found and removed in the new test).
- Explicit source-tree formatting (`dart format --output=none --set-exit-if-changed lib test`): 246 files; only the two known QA-C03 files changed; all four touched test files clean.
- Python backend suite rerun on the local venv: 2/2 OK (0.215 s). The stray `__pycache__` artifact from the run was removed; the tracked `main.cpython-314.pyc` was left untouched.
- Firestore emulator: not applicable and blocked — rules and sync contracts are unchanged; `firebase-tools` is absent system-wide and the harness `node_modules` are not installed; installing the toolchain is a network operation requiring separate authorization. The new session tests keep automatic sync paused and issue no Firestore calls.
- `git diff --check` and `git diff --cached --check`: passed.

## QA-C01.02.1 — TaskRepository runOperation lifecycle (2026-12-14)

Approved follow-up **QA-C01.02** sub-step 1 implements the recorded finding: `TaskRepository` now complies with the AGENTS.md §5 draining contract, mirroring the Finance `isSessionClosing` + `_runOperation` pattern.

- `task_repository.dart`: optional `isSessionClosing` callback plus a private `_runOperation` gate — after shutdown begins every operation rejects with `StateError('Database session is closed.')` (identical to the `DatabaseService` contract); otherwise it admits through `DatabaseService.runOperation()`. All four public methods (`insertTask`, `getTasks`, `updateTask`, `deleteTask`) route through it. Transaction boundaries, payloads, `ConflictAlgorithm.abort`, outbox enqueue logic, error types/messages and post-commit notification timing are unchanged.
- `task_repository_provider.dart`: wires `isSessionClosing: () => lifecycle.isClosing` from `userSessionLifecycleProvider` — the same lifecycle instance `UserSession.close()` marks via `beginClose()` synchronously before any await, so admission closes exactly at the shutdown boundary.
- `task_session_shutdown_test.dart`: the drain-assertion test flipped from abort semantics (genuine `database_closed`, row unchanged) to drain semantics — an update accepted during complete sign-out now commits cleanly with exactly two pending outbox upserts (insert + drained update, no duplicates); the closed session still rejects new operations and owner reopen shows the committed title.

Host verification (Windows workstation): focused run **43/43 passed** (2 session shutdown + 25 notifier + finance schema + finance reconciliation — the real-`TaskRepository` suites confirm the wrap is transparent). Full serial `flutter test --no-pub --concurrency=1`: **734/734 passed, zero failures** (count unchanged; one test renamed from abort to drain semantics); log: `life_saarthi_app/build/qa_c01_02_substep1_full_regression.log`. `flutter analyze --no-pub`: clean. Explicit source-tree formatting: 246 files; only the two known QA-C03 files changed. `git diff --check`: passed.

Local implementation checkpoint: `e066292` (4 files, +137/−105). No push or publish.

## QA-C01.02.2 — Lifecycle, drain, atomicity and complete sign-out tests (2026-12-14)

Sub-step 2 adds twelve tests over the new lifecycle contract. No application source was modified in this sub-step.

- New `test/features/tasks/data/repositories/task_repository_lifecycle_test.dart` — ten real-SQLite cases: the gate rejects every operation once shutdown begins; admission closes exactly at the `beginClose()` boundary; accepted updates drain and commit while the database closes (close cannot finish while accepted work is pending); a genuine update failure during shutdown propagates unchanged (`Task does not exist.`, never a `StateError`); concurrent accepted operations complete without deadlock; a failed update leaves no partial task or outbox mutations; a duplicate insert aborts atomically without duplicate outbox entries; successful mutations keep task and outbox rows consistent (insert + update + delete outbox accounting); post-commit notification fires once per committed mutation and never for no-ops; a retired change notifier cannot fail a committed write.
- `task_session_shutdown_test.dart` +1: a new task operation is rejected once sign-out begins while accepted work drains, and the drained update commits exactly once (owner reopen proves it).
- New `test/features/auth/auth_gate_signout_session_test.dart` — the **complete authenticated sign-out flow**: real AuthGate → AuthController → AuthRepository → UserSessionScope → UserSession → TaskNotifier → TaskRepository against real SQLite, driven through the real UI chain (More tab → Sign out tile → confirm dialog). The Firebase auth boundary is **simulated** at the platform layer (stubbed `FirebaseAuthPlatform` with a controllable auth-state stream); actual Firebase sign-out and physical-device verification remain separate and pending at the 9.24 gate. An update accepted but held uncommitted when sign-out begins drains and commits cleanly (no `StateError`, no false failure); the workspace unmounts to the sign-in screen; the committed title, the atomic outbox pair (insert + drained update) and other-user storage isolation are asserted from storage.

Harness diagnosis (probe evidence; all probes deleted; no production code changed). Three root causes, each confirmed by staged probes before fixing:

1. **Lifecycle state:** the test binding disables frame scheduling for `paused`/`hidden`/`detached`, so no tree mounts. `AppLifecycleState.inactive` keeps frames enabled while `TaskAutoSyncLifecycle` treats it as background — automatic sync stays paused and the test issues no Firestore calls.
2. **Container retrieval:** riverpod 3.4.3 `ProviderScope.build` returns an internal `UncontrolledProviderScope`, so `find.byType(UncontrolledProviderScope)` grabs the root container (no session overrides). The test targets the session scope as a descendant of `UserSessionScope`; the post-sign-out assertion checks `UserSessionScope findsNothing` for the same reason.
3. **Two fake-async hazards:** (a) `UserSession.initialize` never completes because sqflite's open path (`openPlatform`) awaits real `dart:io` file I/O (`file.exists()`, `file.parent.create()`), which cannot complete in the fake-async zone — probes showed direct `openDatabase` hanging while `getDatabasesPath` (same lock path) completed and SQL on an already-opened database completed (synchronous FFI, microtask-only); the Finance integration tests only ever open their database in `setUp` (real-async zone). Session-readiness waits now interleave `tester.runAsync` (real event-loop turns) with frames; post-open waits need only fake pumps. (b) Timer-based waits (`Future.delayed`, including `Duration.zero`) never complete without elapsed-time pumps — a bare `await Future<void>.delayed(Duration.zero)` caused a 10-minute timeout. Every wait is now a bounded fake-time pump loop; the unbounded `pumpAndSettle` was replaced with a bounded `_pumpUntil(confirmButton)`. A stale hung test process holding `build/native_assets/windows/sqlite3.dll` was stopped (IDE tooling untouched). Teardown releases any held transaction (`addTearDown` + `finally`) and drains the session close with bounded pumps.

Host verification (Windows workstation): focused run **37/37 passed** (10 lifecycle + 3 session shutdown + 1 complete-AuthGate-sign-out + task notifier + auth gate integration; log: `life_saarthi_app/build/qa_c01_02_substep2_focused.log`; widget test log: `life_saarthi_app/build/qa_c01_02_widget_test.log`). Full serial `flutter test --no-pub --concurrency=1`: **746/746 passed, zero failures** (734 plus the twelve new cases); log: `life_saarthi_app/build/qa_c01_02_substep2_full_regression.log`. `flutter analyze --no-pub`: clean. `dart format` on the three changed test files: zero changes; new files converted to the repo CRLF convention. Explicit source-tree formatting: 248 files; only the two known QA-C03 files changed (scoped pass; whole-tree debt preserved). `git diff --check`: passed. Local implementation checkpoint: `b9f3e5a` (8 files, +890/−9). No push or publish.

## QA-C01.02.3 — Final verification and reconciliation (2026-12-14)

Sub-step 3 closes QA-C01.02 with the remaining host checks, honest dispositions and final documentation reconciliation. No application source was modified.

- **Python backend suite:** `.venv\Scripts\python.exe -m unittest test_main -v` from `life_saarthi_backend/` → **2/2 OK** (0.158 s): the UTC server-time handler and the actual FastAPI ASGI GET route. The stray untracked `__pycache__/test_main.cpython-314.pyc` was removed; the tracked `main.cpython-314.pyc` was untouched; the backend tree is clean.
- **SQLite performance:** the only host performance harness — the explicit Finance ledger benchmark (`test/benchmarks/finance_performance.dart`, outside ordinary test discovery) — was rerun: `flutter test --no-pub --reporter expanded` → **3/3 passed** (1,000/10,000/100,000 rows; 01:22; log: `life_saarthi_app/build/qa_c01_02_substep3_finance_benchmark.log`). All six operations at every size stayed within the recorded review ceilings with identical SELECT counts (2/1/4/2/2/3) and index plans; the 100,000-row medians/maxima were history 4.35/6.20 ms, search 4.15/4.82 ms, balances 1,791.44/1,850.41 ms, budget 67.73/84.39 ms, report 2,202.38/2,328.59 ms, analytics 1,990.32/2,345.30 ms. QA-C01.02 changed no Finance query path; the rerun confirms the shared `DatabaseService.runOperation` path still meets its ceilings with the Tasks lifecycle gate in place. Results appended to the [performance record](FINANCE_PERFORMANCE_9_24.md).
- **Firestore disposition:** not applicable to QA-C01.02. `git diff` across the whole sub-step range shows zero changes to `firestore.rules` (untouched since `b1dbb28`) or to any of the five sibling sync components; outbox payloads, transaction semantics and sync contracts are unchanged and asserted by the new tests. The host-side sync-adjacent suites (outbox reliability, conflict resolution, delta pull, retry, scheduler) all passed inside the 746/746 regression. The 28-case emulator rules suite was not rerun: the rules and sync contracts are byte-identical to the last verified emulator state, and the host lacks firebase-tools (CLI absent, no node_modules at app or root) — installation requires separate authorization. Recorded as blocked/not-applicable with this explanation.
- **Physical Android and actual-Firebase sign-out** remain separate and pending at the combined 9.24 gate; the complete sign-out flow is covered here with a simulated Firebase auth platform boundary and clearly disclaimed.
- Final documentation reconciliation: CURRENT_STATE recovery note closed; DEVELOPMENT_LOG QA-C01.02.1/.02.2/.02.3 entries; TEST_COVERAGE_MATRIX session/Tasks/More-profile rows; ROADMAP QA-C01 row marks QA-C01.02 complete; AI_HANDOFF finding status; performance-record rerun note.
- Local final checkpoint: this commit. QA-C02, QA-C03 and D09 remain unauthorized. No push or publish.

## Risk-based testing policy (2026-12-15)

The owner authorized the risk-based testing policy as a documentation-only change. No application functionality, source, test or schema was modified, and QA-C02 was not started.

- AGENTS.md §10 gained the **Risk-based testing policy** subsection: classify every task before implementation and document the testing level and justification in the recovery note and completion report; escalate when risks increase. **Level 1 (low risk)** — isolated UI, text, styling, formatting and minor changes — runs focused tests for the affected area; the complete regression is not required. **Level 2 (medium risk)** — ordinary feature changes — runs affected-module and dependent-module regression tests. **Level 3 (high risk)** requires full application regression for authentication and session lifecycle, database migrations and financial integrity, security and synchronization, shared infrastructure, changes with uncertain cross-module impact, major milestone completion and release candidate verification. The nine mandatory rules are recorded verbatim, including preserving all existing meaningful tests, never reporting unexecuted tests as passed, maintaining project memory and local checkpoints, preserving the consolidated physical QA policy and preserving unrelated working-tree changes. Documentation-only changes carry no application test run; applicable analysis, formatting and Git whitespace checks still apply wherever code is touched.
- Conflicting instructions replaced: the mandatory checkpoint paragraph no longer demands "focused and full Flutter regression" for every sub-step but the test scope required by the classified risk level; sub-step rule 2 now maps each level to its concrete run (integration suites still apply at any level when rules or sync contracts are affected); the major roadmap completion gate is explicitly Level 3 with the consolidated physical QA approach unchanged.
- Project memory reconciled: DECISIONS.md records **D10** (Approved 2026-12-15); the ROADMAP workflow paragraph and the AI_HANDOFF verification note reference the policy; DEVELOPMENT_LOG carries this entry; CURRENT_STATE carries the recovery note. TEST_COVERAGE_MATRIX.md was reviewed and contains no conflicting instruction — unchanged.
- Verification (task classified Level 1 — documentation only): `git diff --check` passed; only the intended documentation files changed; application test runs not applicable because no code was touched; every existing test and assertion preserved.

## QA-C02 — Insights failed-read handling and read-only retry (2026-12-15)

QA-C02 was owner-approved on 2026-12-15 and classified **Level 2 (medium risk)** per D10 before implementation. The [audit](PRE_REDESIGN_QA_AUDIT.md) defect: `InsightsScreen` mapped a database read error to an empty list (`error: (_, _) => <Task>[]`), so an unavailable result was indistinguishable from an empty one and no recovery existed.

- **Fix:** new `InsightsErrorState` widget (`lib/features/insights/presentation/widgets/insights_error_state.dart`) mirrors the empty-state layout with a cloud-off icon, distinct copy and a `FilledButton.icon` 'Retry' guarded by an in-flight `_retrying` flag (repeated taps launch no duplicate operations; the button disables with a spinner during retry and re-enables after failure). `InsightsScreen` gained one body branch — `hasError && !taskState.hasValue` → `InsightsErrorState(onRetry: refreshTasks())` — checked **before** the loading branch. Retry calls the existing read-only `TaskNotifier.refreshTasks()` (`getTasks()` only; preserves the last valid snapshot, so a refresh failure with data keeps the populated view). `FakeTaskRepository` gained additive per-method call counters for the read-only/single-operation assertions.
- **Key discoveries (probe-verified against riverpod 3.4.3 source):** a failed provider build is emitted as a **composite state** (`AsyncLoading` with `isLoading=true` and `hasError=true` simultaneously), so checking loading before error masks the error behind a spinner forever — the Dashboard's `_buildTaskContent` uses the opposite order and is recorded as a potential identical masking defect (finding only; out of QA-C02 scope). riverpod also has a **default auto-retry** for failed builds (up to 10 attempts, exponential backoff 200 ms → 6.4 s, `Timer`-scheduled; plain `Exception`s retry, `Error` subtypes such as the session-closed `StateError` skip retries; manual `state = AsyncError` does not schedule retries). Production behavior is acceptable — transient failures self-heal and the error branch shows immediately — and changing the default would be shared-infrastructure work (Level 3 + approval), so it was left untouched. The fake-repository tests disable retries (`ProviderContainer(retry: ...)`) for deterministic counts; production keeps the default policy.
- **Tests:** new `test/features/insights/presentation/insights_screen_test.dart` — 10 tests: four distinct states (loading held by a gate, empty, populated, error); read-only single-operation retry (all write counters zero); repeated taps under a held gate → exactly one `getTasks`; failed retry keeps the error and re-enables the button for a later successful tap; screen-level refresh-failure data preservation (no spinner/empty/error flash); and a real dual-session isolation test (stubbed auth platform + real SQLite, session A with tasks followed by empty session B — A's data never appears).
- **Verification (host, Windows workstation):** focused run **10/10 passed**; Level 2 affected-module regression (`test/features/insights/**`, `task_notifier_test.dart`, `finance_navigation_test.dart`, `responsive_layout_test.dart`) **72/72 passed**; `flutter analyze --no-pub` — no issues; `dart format` scoped to the four changed Dart files (clean) and the whole-tree check flags only the two known QA-C03 debt files; `git diff --check` passed. Logs: `life_saarthi_app/build/qa_c02_insights_focused.log`, `build/qa_c02_level2_regression.log` (gitignored).
- Scope boundaries: no shared infrastructure, session lifecycle, sync, schema or dependency changes; every existing test and assertion preserved. Physical Android verification is unaffected and remains pending at the 9.24 gate. QA-C03 and D09 remain unauthorized.

## QA-C03 — Whole-tree Dart formatting correction (2026-12-15)

QA-C03 was owner-approved on 2026-12-15 and classified **Level 1 (low risk)** per D10 before implementation: a formatting-only correction of the two Tasks test files flagged since the pre-redesign audit.

- **Change:** `dart format` applied to `test/features/tasks/presentation/screens/task_conflicts_screen_test.dart` and `test/features/tasks/presentation/widgets/task_sync_retry_button_test.dart` only — argument rewrapping, single-line block expansion and `testWidgets` signature reflow (117 and 226 diff lines). No application functionality touched; the three generated plugin registrant files preserved uncommitted.
- **Semantic equivalence verified mechanically before accepting the diff:** `expect(` counts 22→22 and 34→34, test-block counts 6→6 and 9→9, and every string literal identical to HEAD. `task_conflicts_screen_test.dart` had been LF in the working tree (dart format preserves the input's line endings); converted to the repo CRLF convention — both files now check out clean and format-clean.
- **Verification (host, Windows workstation):** both affected test files **15/15 passed** (6 conflicts-screen + 9 retry-button; log: `life_saarthi_app/build/qa_c03_formatting_tests.log`). Whole-tree `dart format --output=none --set-exit-if-changed lib test` → **250 files, 0 changed, exit 0 — the first fully clean whole-tree run**; the formatting debt recorded in the audit and every subsequent QA log is now closed. `flutter analyze --no-pub` → no issues; `git diff --check` → passed.
- **Findings kept documented for separate targeted verification (not this task):** the Dashboard `_buildTaskContent` loading-before-error masking hazard and riverpod 3.4.3's default failed-build auto-retry (both recorded in AI_HANDOFF Open risks and the QA-C02 entry above).
- Scope boundaries: test-only formatting; no logic, assertions, dependencies, sync, schema or behavior changes. Physical Android verification is unaffected. QA-C04, D09 and any separate targeted verification await explicit owner authorization.

## Physical-device feedback investigation (2026-12-15)

The owner forwarded six physical-device feedback items plus six proposed improvements and requested investigation and a numbered implementation plan before proceeding. Investigation-only: no application source, test or schema was modified. QA-C03 was accepted complete; QA-C04 through QA-C07 are preserved unchanged.

- **Deliverable:** [PHYSICAL_FEEDBACK_INVESTIGATION](PHYSICAL_FEEDBACK_INVESTIGATION.md) records the findings, the review of prior rendering corrections, the six recorded improvements, and the PF-01 through PF-14 plan (root causes/hypotheses, affected files, corrections, acceptance criteria, D10 classifications, required verification, recommended order). No PF item is authorized for implementation.
- **APK identity:** no device connected. The `app-release.apk` artifact (built 2026-12-13 21:48) maps to commit `d8a2062` — it includes the rendering-stability corrections but excludes all QA-C01/C01.02/C02/C03 work; both APKs are `1.0.0+1`. Device feedback on Insights therefore reflects pre-QA-C02 behavior. The definitive on-device check is plan item PF-01 with exact adb commands.
- **Confirmed root causes:** Categories flicker/displacement is the `_CategoryNotice` stack inserted above the keyed grid on every refresh and post-mutation reload (plus per-row `IntrinsicHeight` amplifying relayout); the displacement mechanism repeats across 13 surfaces, the largest being the Transactions screen's family-keyed provider replacement of the whole list on every filter/search/page change; Transaction History and Reports/Analytics date pickers allow year 9999 while creation clamps to today; the Dashboard checks loading before error, so riverpod's composite failed-build state masks the error behind skeletons for the ~38.6 s auto-retry window; `refreshTasks()` does not cancel riverpod's pending retry timer, so manual Retry can race scheduled build retries (extra reads).
- **Why prior corrections did not remove the symptom:** `d8a2062` fixed data-loss mechanisms (verified host/emulator only; all 19 physical cases pending per the rendering audit). The reported symptom is layout insertion and family-key replacement, which those corrections never addressed; no existing test pins content-bounds stability across refresh on any screen except the audited Dashboard account-figure case.
- **Recorded improvements (owner-proposed, unauthorized):** premium Finance dashboard; account carousel with icon-only layout selector; improved Categories and Transaction screens; premium forms and filter bottom sheets; Cash Denomination Tracker (notes and coins); physical cash counts separate from ledger balances. The last two imply additive schema migrations (v9 → v10) and are classified Level 3 with milestone approval required.
- **Project memory:** ROADMAP gained a pointer paragraph (QA-C04–C07 rows untouched); AI_HANDOFF Open risks updated with the investigation reference; CURRENT_STATE recovery note closed; TEST_COVERAGE_MATRIX unchanged (no test coverage changed).
- **Verification (investigation/documentation task):** no application code touched, so no application test runs were applicable; `git diff --check` passed; only documentation files changed.

## PF-01 — APK identity verification and baseline preparation (2026-12-15)

The owner accepted the physical-feedback investigation and PF roadmap for planning purposes, authorized **PF-01 only**, decided PF-07 (Option A), and set binding acceptance requirements for all subsequent rendering corrections.

- **Owner decision D11 (PF-07 Option A):** completed transaction history, transaction reports and historical analytics date filters are restricted to today or earlier; both calendar selection and manual input are validated; legitimate future dates are preserved for tasks, budgets, savings goals and other planning features. Recorded in DECISIONS.md and the investigation document; implementation remains unauthorized (Level 2 when authorized).
- **Binding rendering-correction requirements (owner, 2026-12-15):** every rendering-correction item (PF-03/04/05/06 and downstream) must verify, with bounds/position assertions: zero unintended content displacement during refresh; stable scroll position; preservation of valid loaded data; no loading/empty/error-state flashing; no stale filter results presented as current results; no cross-session data leakage. Recorded in PHYSICAL_FEEDBACK_INVESTIGATION section 5.
- **PF-01 host-side verification (completed):** no device connected (`adb devices` empty), so host-side identity was recorded and the on-device procedure recorded as pending. Release APK SHA-256 `E4BE076FD396B58BAAAB5A424B3A4B0B74E72F624A585EAD7D44E8CD5E6407AF` (61,450,141 B, built 2026-12-13 21:48, timeline-maps to `d8a2062`); debug APK SHA-256 `BE4C36CBA014F70B8E40314FBCF4A38ED39062085711D5997185A4ADD56D755A` (114,009,978 B, built 14:13, timeline-maps to `0ef0528`); package `com.lifesaarthi.app` 1.0.0+1, minSdk 24, targetSdk 36 (aapt2 36.1.0 badging); build-type evidence: release = AOT `libapp.so` for three ABIs, debug = `kernel_blob.bin` + isolate snapshot. Timestamps were explicitly not treated as definitive proof; checksums are the identity anchors and the on-device proof requires pulling and hashing the installed APK.
- **Data-preservation constraint:** any future installation uses `adb install -r` only — never uninstall or clear application data. PF-01 is targeted baseline verification; the consolidated physical QA policy (D08) and the 9.24 gate are unchanged.
- **Improvement cross-reference:** owner improvements 1–2 (premium Finance dashboard; account carousel with icon-only layout selector) align with the existing proposed decision D09 and are cross-referenced in the investigation document.
- **Verification (PF-01, verification-only task):** no application code touched — no application test runs applicable; `git diff --check` passed; no schema change (owner constraint); only documentation files changed.

## PF-02 — Dashboard loading-before-error masking correction (2026-12-15)

Owner-authorized after PF-01 host-side acceptance. D10 classification: **Level 2** (ordinary screen change; affected + dependent-module regression). Requirements: correct the loading-before-error branch ordering; handle the Riverpod composite loading/error state; error state + Retry when no valid data; preserve loaded data; prevent loading/empty/error flashing; preserve layout stability and session isolation; keep Retry read-only; do not modify the shared Riverpod retry policy; keep the auto/manual retry interaction documented for PF-08.

- **Root cause (source-verified):** `_buildTaskContent` checked `isLoading && !hasValue` (skeletons) before `hasError && !hasValue` (error + Retry). riverpod 3.4.3 `element.dart` `triggerRetry` emits a composite `AsyncLoading` carrying the error while the default policy schedules a retry (`isLoading=true`, `hasError=true`, `hasValue=false`), so a persistent first-read failure was masked behind skeletons for the whole ~38.6 s retry window. A plain root container uses `ProviderContainer.defaultRetry` (`element.dart:772` — `origin.retry ?? container.retry ?? defaultRetry`); a null retry result yields a plain `AsyncError`.
- **Change:** `dashboard_screen.dart` — the error branch is now checked before the loading branch (the QA-C02 Insights pattern); the Retry button gained the InsightsErrorState-style in-flight guard (`_retryInFlight`): disabled with a busy label/spinner while a retry runs, repeated taps launch no duplicate operations, failure keeps the error card visible and re-enables the button. Retry remains read-only (`refreshTasks()` only reads). The shared retry policy is unchanged; the auto/manual retry interaction stays documented for PF-08 characterization ([PHYSICAL_FEEDBACK_INVESTIGATION](PHYSICAL_FEEDBACK_INVESTIGATION.md) section 2.6).
- **Tests:** new `test/features/dashboard/presentation/dashboard_screen_test.dart` — 9 cases: first-load skeletons (gated read); the actual defect reproduced under the production default retry policy (composite-state premise asserted — `hasError` + `isLoading` + `!hasValue`; error + Retry visible immediately with no skeleton; the unchanged auto-retry then recovers to the populated view with exactly two reads); settled-error distinctness; read-only single-operation retry (zero writes); in-flight duplicate-tap guard; successful retry swap; failed-retry re-enable; refresh-failure data preservation with no state flash; real dual-session isolation (session A's tasks never appear in session B). Harness facts: `profileAccountProvider.overrideWith((ref) => Stream.value(null))` (established pattern); bounded pumps only; the AppToast confirmation timer is dismissed inside the test body because the binding's pending-timer invariant runs before tearDown.
- **Verification (host, Windows workstation):** focused **9/9 passed**; Level 2 dependent regression **228/228 passed** (`finance_navigation_test.dart`, QA-C02 `insights_screen_test.dart`, the full Tasks module folder, `task_session_shutdown_test.dart`, `auth_gate_signout_session_test.dart`, `finance_account_integration_test.dart` — every test consuming DashboardScreen or TaskNotifier); `flutter analyze --no-pub` — no issues; `dart format` on the two changed Dart files (test reflowed; screen already clean) then source-tree check `dart format --output=none --set-exit-if-changed lib test` — **251 files, 0 changed**; `git diff --check` — passed. Root-level `dart format .` still fails on broken paths inside `build/` emulator-harness artifacts (recorded environmental limitation, separate from source formatting). Physical re-check of the error state remains pending at the 9.24 gate.
- **Boundaries:** PF-03 and later items not started; no database schema change; no push or publish.

## PF-03 — Categories refresh displacement and flickering correction (2026-12-15)

Owner-authorized after PF-02 host-side acceptance. D10 classification: **Level 2** (ordinary screen change; affected + dependent-module regression — no shared infrastructure changes were required). Requirements: eliminate vertical displacement from the conditional loading/refreshing/error notices; non-displacing feedback or stable reserved area without unnecessary permanent whitespace; replace the expensive per-row `IntrinsicHeight` where appropriate; preserve cards, scroll position, filters, selection and valid loaded data; verify stability across manual refresh, automatic refresh, creation, editing, archive, restore, failed refresh, repeated attempts and navigation away/back; preserve accessibility, light/dark themes, narrow screens and 2× text; prove stability with bounds-capturing tests (zero unintended displacement, not presence-only); preserve session isolation and business logic; no artificial delays, animations or fixed card heights.

- **Root cause (source-verified):** all seven `_CategoryNotice` states (preparing, readyWithConflicts, init-failed, initial-loading, refreshing, action error, load failure) were inserted in the header column between the summary and the search/controls/collection, so every notice insert/remove shifted the search field, controls and the entire keyed grid; `_mutate` re-runs `_load` after every create/edit/archive/restore commit, toggling the refreshing notice during mutations as well. Separately, each two-card grid row used `IntrinsicHeight` (two intrinsic traversals per row per layout).
- **Change:** `finance_categories_screen.dart` — the seven inline notices moved into a single-slot overlay status banner (`_buildStatusNotice`; priority: action error → load failure → refreshing → preparing → initial loading → init failed → conflicts) positioned at the top inside a `Stack` over the scroll view (AppToast position). Zero layout impact on scroll content; the banner exists only while a notice is active (no permanent reserved whitespace); no animations. The originally planned bottom anchor above `viewInsets` was rejected by existing archive/restore tests (list-layout action menus fall in the bottom band of the 800×600 test viewport and `_tap`'s hitTestable requirement failed); the top anchor overlays the header row only, keeping summary, search, filters, cards, menus and pull-to-refresh reachable. Empty states stay inline (content-area states that displace no valid content). `IntrinsicHeight` replaced by `_TwinRow` (MultiChildRenderObjectWidget + RenderBox with `ContainerRenderObjectMixin`/`RenderBoxContainerDefaultsMixin`): one loose layout pass per card at half width, row height = tallest card, only shorter cards get a second tight pass — equal-height pairs preserved without intrinsic traversals or fixed heights; `computeMin/MaxIntrinsicHeight` delegated. Render-object plumbing required a direct `import 'package:flutter/rendering.dart'` (`material.dart` does not re-export the container mixins). No provider, notifier, repository, schema, retry-policy or dependency changes.
- **Tests:** nine PF-03 bounds-capturing tests appended to `finance_categories_screen_test.dart` (`_pinnedBounds` captures real rects of every visible card + summary + both filter tracks + both view toggles; `_scrollOffset` captures the scroll position): manual refresh cycle with gated read (strict zero movement of every bound + scroll offset, notice perceivable, no empty/loading flash over valid data); refresh appending a category (existing bounds untouched, appended card appears at the end); failed refresh (failure notice + reachable Retry, pinned bounds, repeated Retry single-flight with header button disabled, recovery); archiving the last card through the pending write + post-mutation reload (survivors pinned, summary archivedCount updates); creating a category (existing bounds pinned through write + reload); editing a category (same slot, same bounds — only the name text changes); navigation away and back while the failure notice shows (selection, layout mode, data, notice and bounds survive); dual-session isolation (session A's failure notice never appears in session B); 2× text in the grid at 640×1650 (paired cards equal-height with a long wrapping name — `_TwinRow` stretch proven; bounds pinned through refresh). Harness facts: `WidgetTester.pop()` does not exist — use `tester.state<NavigatorState>(find.byType(Navigator)).pop()`; a bottom-anchored overlay banner breaks hit-testable taps on content near the viewport bottom; a direct `container.read(notifier).createCategory(...)` call run in the background across guarded `pumpAndSettle` trips `TestAsyncUtils.guardSync` (the repository fixture's `expect` then runs in the test-body zone — "Guarded function conflict"), so create/edit use a plain awaited mutation + `pumpAndSettle` (net stability; the transient refreshing-notice stability is covered by the UI-triggered refresh/archive tests); at 2× text the 640×1200 content exceeds the viewport, so the `_tap` helper's `ensureVisible` scrolls the list 20–24px — a harness artifact that masquerades as displacement (the tall 640×1650 viewport removes the scroll extent; the banner is a pure overlay and scrolling never reflows cards).
- **Verification (host, Windows workstation):** focused Categories suite **43/43 passed** (34 existing unchanged + 9 new); Level 2 dependent regression **510/510 passed** (`flutter test test/features/finance test/app/finance_navigation_test.dart test/core/session/finance_session_lifecycle_test.dart` — the full finance folder plus the two suites that import the Categories screen or notifier); `flutter analyze --no-pub` — no issues; `dart format` on the two changed Dart files then source-tree check `dart format --output=none --set-exit-if-changed lib test` — **251 files, 0 changed**; `git diff --check` — passed. Root-level `dart format .` still fails on broken paths inside `build/` emulator-harness artifacts (recorded environmental limitation, separate from source formatting). Physical re-check of the displacement correction remains pending at the 9.24 gate.
- **Boundaries:** PF-04 and later items not started; no database schema change; no push or publish.

## Before implementation

1. Read `AGENTS.md`, `docs/ROADMAP.md` and this log.
2. Inspect Git status and the relevant source and tests.
3. Identify existing functionality and report discrepancies with the documentation.
4. Check architecture, schema versions, provider dependencies, navigation, session lifecycle and synchronization contracts for conflicts.
5. Reuse existing components and preserve backward compatibility and user data.
6. Preserve unrelated uncommitted changes and existing development records.
7. Implement only the approved milestone. After verification, update the roadmap, this log and the corresponding Life Saarthi task entries with actual results.

- PF-04 (D10 L2, host) retain transaction rows and totals during query changes. 511 passed in 04b.log including gated row geometry and session tests. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-05.

- PF-05 (D10 L2, host) stabilize notices, budget cards, balances and bulk actions. Finance and Tasks presentation + navigation/session 297 passed, 2 fixture failures corrected. Four-file retry 59 passed, 1 scroll finder corrected. Accounts retry 25/25. All affected cases passed across runs. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-06.

- PF-06 (D10 L2, host) keep transaction and transfer fields stable during reference checks. 70/70 transactions, SQLite account integration, navigation and responsive tests including gated note bounds. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-07.

- PF-07 (D10 L2, host) limit completed date selection to today. 59 passed with two new tooltip finder failures, fixed. Transactions and reports rerun 36/36 including calendar tap and manual rejection on all three surfaces. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-08.1.

- PF-08 (D10 L2, host) characterize scheduled reads during and after manual retry. 54/54 Insights, notifier and Dashboard plus 12/12 Insights after lint fix. PF-08.1 only, three reads in both cases, policy pending. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next consolidated verification.

- PF-09 (D10 L2, host) emphasize current totals above opening balances. 52/52 account, archive and navigation tests after preserving borderless cards and header height. Includes light/dark hierarchy checks. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-10.

- PF-10 (D10 L2, host) add accessible swipeable account carousel. 52 passed with one new test scroll failure then accounts 26/26. Narrow 2x gestures, 48px targets, per-tab state via mounted shell and per-filter selection. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-11.

- PF-11 (D10 L2, host) compact category cards and emphasize transaction date and amount. 89/89 categories, transactions and navigation with stable geometry and accessible actions. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-12.

- PF-12 (D10 L2, host) unify Finance form fields and inset-aware filters. 193 passed then corrected two typed range error overflows. 36/36 transaction and report rerun, keyboard and responsive coverage retained. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-13 L3.

- PF-13 (D10 L3, host) persist note and coin denominations in schema v10. Focused 36 passed plus corrected widget 1/1. Full Flutter 781 passed and 4 stale version assertions failed. Only version expectations changed, both lifecycle files 23/23 on rerun. All cases passed across runs. Source format 256 clean. No ledger writes or sync. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-14 L3 and full consolidated verification.

## PF-14 · 2026-12-18

The owner approved PF-08.2 with Riverpod defaults, the PF-09–12 Finance design, and separate PF-13 and PF-14 gates. This supersedes the earlier design hold for these items. Default retry may still issue one extra local read after manual success.

PF-13 introduced per-user note and coin values in v10. PF-14 adds finance_cash_counts and finance_cash_lines plus the account/date index in v11. Version 9 in the original project instructions was the starting version. The upgrades add objects without replacing account, task, savings, budget or transaction rows. Open Finance tools → Cash tracker → Count cash and view history. Archived cash accounts are history-only. Empty counts require an explicit zero. Each intentional save creates an independent snapshot, even on the same day.

The count repository uses the authenticated database and lifecycle. Within one transaction it validates the active cash account and opening date, confirms current denominations, reads the ledger up to the next local midnight and commits the header and quantities together. Both transfer endpoints use the same exclusive cutoff. The variance equals counted minus ledger paise. All quantities and values use integers with BigInt for products and variance. Denomination values are copied into history. No count updates the ledger or Firestore. History reads one page plus a lookahead and loads breakdowns on expansion.

PF-14 host gate, 2026-12-18, D10 Level 3 for schema and financial integrity. Independent PF-13 worktree at 8f1f5c5 passed 785/785, analysis, 256-file format check and Git whitespace. Removed temporary worktree after verifying it was clean. PF-14 focused 67/67 and schema 22/22 after adding concurrency. Full flutter test --no-pub --reporter expanded --concurrency=2 passed 804/804. Removed an unused invalid override from the test fake after analysis. Only test code changed. Counts and explicit SQLite integration rerun 30/30. Flutter analysis clean. Dart format verification on lib and test, 258 files unchanged. Git whitespace clean.

Windows host benchmark 3/3. At 100k rows, maxima in milliseconds and SELECT counts were history 7.327/2, search 7.198/1, balances 1137.746/4, budget 20.378/2, report 905.609/2, analytics 1257.583/3. All within review limits. Backend unittest 2/2. Firestore emulator 28/28 using JDK 17, checked-in test source and matching rules and lockfile in the cached demo harness. No production Firebase traffic. Logs in build/agent_reports (isolated13-*, 14-focused, 14-schema, pf14-*, firestore). No Android hardware evidence. PF-01–14 and 19 TC cases remain pending together at 9.24.04.

Implementation paths include DatabaseService, FinanceSchema, finance_cash model/repository/provider, the transaction balance reader, Cash tracker and counts screens. Updated schema expectations in lifecycle, task sync, category and migration tests. See this checkpoint for the complete file list.

### Single release APK for the combined physical gate

2026-12-18 · PF-14 host candidate from d2652d86bc3f1362f144f225ae8af4090297a7a6. One flutter build apk --release --no-pub, 61,696,097 bytes. life_saarthi_app/build/qa-pf-d2652d8/app-release.apk matches the build output, SHA-256 728BBF73CEFA3C8E7D842B10137A9E038886897FB14835E1136C3B3A294FCAD2. Manifest com.lifesaarthi.app 1.0.0+1, min SDK 24, target 36. apksigner v2 verified Android Debug QA certificate SHA-256 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a. zipalign -c 4 passed. Flutter warns of future Gradle 8.14 and AGP 8.11.1 support changes. No install, push or publish.

Next 9.24.04: verify installed identity and run PF-01–14 plus TC-01–19 in [QA_ANDROID_9_24.md](QA_ANDROID_9_24.md) on compatible hardware. Record results against this exact digest before stable closure.

- 9.24.04 A · L2 filter layout. Five Finance chip groups keep stable widths. Income/All frame assertions at 490 and 320 px (2×) went red then green. Host qa-a 60 passed, analysis clean, changed Dart formatted. Device pending. Next B account preview and errors.

- 9.24.04 B · L2 account form. Local preview listeners, no amount fade, revalidate corrected fields and retain normalized duplicate errors. Three red cases now green, qa-b2 add/edit/navigation 62 passed, analysis clean and changed Dart formatted. Device pending. Next C dashboard feedback and balances.

- 9.24.04 C · L2 dashboard. A rejected duplicate could be retried before rebuild and the notifier failure followed Back. Guard unchanged rejected names and keep feedback on its route. Bound notices below scrolling content. Pin even implicit carousel choices by ID. Preserve same-scope totals during missing-value reloads, signal pending balances. Host qa-c2 132 passed, analysis clean, changed Dart formatted. Exact physical flash and reset still need device confirmation. Next D related form/notice audit.

- 9.24.04 D · L2 related presentation audit. Confirmed stale profile/task validation and blocked Categories Refresh. Use field-local revalidation on existing errors and a bounded category status area. No changes to credentials, session lifecycle, repositories or v11. Host qa-d 275 passed, qa-d2 43 passed after brace cleanup and repeat dismissal coverage. Changed Dart formatted, analysis clean. Physical pending. Next Level 3 release verification.

## 9.24.04 correction candidate

9.24.04 · 2026-12-18 · D10 Level 3 release candidate c3ab6e9bb176761280d61d8f31df18be1424fd21. Full Flutter 811 passed including SQLite integration. Targeted reconciliation 1, benchmark 3, Firestore emulator 28 and Python 2 passed. Analysis clean, lib/test format verification 259 files unchanged, Git whitespace clean. Local QA only. Owner Android retesting pending using QA_ANDROID_9_24.md. PF-13/14 physical checks deferred.

life_saarthi_app/build/qa-pf-c3ab6e9/app-release.apk (61712481 bytes), SHA-256 3F331F1353F8E1F4038AB4140484F96ADAC17767BB5FB77A21C56E252973D618. Manifest com.lifesaarthi.app 1.0.0+1, SDK 24–36 (min/target). Android Debug QA signer SHA-256 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a. v2 signature, zipalign and byte hash of copy verified. Flutter warned of upcoming Gradle 8.14.0 and AGP 8.11.1 support changes.

Median host times for 100,000 transactions in milliseconds — history 3.451, literal search 2.817, two balances 2143.504, budget 24.846, report 815.991 and analytics 775.029. No device timing claims. Logs in build/agent_reports/qa-*.

## 2027 product roadmap · 2026-12-18 · proposed

[NG-001–145](PRODUCT_ROADMAP_2027.md) records the inventory, proposed light and dark design, D10 estimates, sequencing and reserved decisions. Planning only from 6acdee5. No design or implementation approval inferred. Retain the current 9.24.04 gate and PF-13/14 deferral. Record physical gate disposition, design and implementation authorization separately. No change to D01–D11.

## 2026-12-18 · First slice and future module planning

The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started.

[Future module roadmap](FUTURE_MODULES_ROADMAP.md) expands NG-133–145 and related proposals. FM-M1–M6 are planning only. No authority to implement future modules or approve new storage, permissions, data sharing, subscriptions or external services. Inspected session, schema, dependencies, Tasks and Finance ownership and platform declarations. Documentation only. No application tests or new build. See Git history for this checkpoint.

## 9.30-B · UPI priority revision

**Historical priority · superseded 2026-12-21.** [9.30-B UPI feasibility and architecture](UPI_MILESTONE_9_30_B.md) (FM-04 / NG-145) is the highest-priority future module. First finish the authorized Home, Finance and Tasks slice and its combined physical gate, including the deferred 9.24.04 cases. Keep 9.24.04 open pending evidence. Then conduct formal UPI feasibility before any other new major module. Only the planning priority changed. Payment implementation, integrations, permissions, spending and schema changes remain unapproved.

The existing 9.30-B learning checklist maps to the dedicated twenty-item planning register. Keep external initiation, user-approved ledger reconciliation, direct payment processing and automatic bank feeds distinct. No verified status from a launch or client return. No PIN handling, automatic posting or new Finance sync. The existing v11 contract stands. Desk review from dede436 covers NPCI, RBI, banks, mobile platforms and payment-provider documentation. No live tests or application changes.

## Automatic transaction detection · 2026-12-21

**Owner priority · 2026-12-21.** Complete the approved Home, Finance and Tasks slice and combined physical gate, including outstanding 9.24.04 cases. [Automatic financial transaction detection, AT-01–09](AUTOMATIC_TRANSACTION_DETECTION.md) takes first priority after that gate, followed by 9.30-B UPI feasibility and the other future modules. The owner approved AT-01 and authorized the review-only pilot independently of the deferred physical gate. Qualify PhonePe first, Google Pay India second and YONO SBI third through consented physical Android trials using sanitized evidence. Use synthetic fixtures and transient local review. No raw sensitive payload storage, automatic posting, SMS ingestion or migration. After pilot verification, present one consolidated AT-06 durable inbox and recording proposal.

NG-017/023a host complete. Dashboard shortcut, daily Geeta heading and navigation/integration expectations updated. Home/navigation/SQLite 40 passed, analyze clean, four changed Dart files formatted. Whole-tree format deferred to combined gate. No provider, database or session changes. Next NG-081/086, D10 Level 1 for Finance copy and hierarchy.

NG-081/086 host complete from 30f6842. Report and analytics empty guidance, zero-net notice and explicit archived row labels. Updated four Finance display files and their four test files. Focused 95/95, eight changed Dart files formatted, analysis clean. No ledger calculations, callbacks or queries changed. Device and whole-tree verification pending combined gate. Next NG-033/051 (D10 Level 1, task presentation only).

NG-033/051 host complete. Task cards put due and priority above description and label the toggle; details expose a heading and pending/completed status. Responsive test targets a reachable description after reordering. Focused 53/53, three changed Dart files formatted, analysis clean. Next NG-131/132 Level 3 major release gate; run full suite, benchmark, backend, Firestore emulator, format and APK checks serially. Device pending.

NG-131/132 host release gate passed on 5ec4a20 (Flutter 3.47.5, Dart 3.13.4). Full Flutter including SQLite 812/812, Finance benchmark 3/3, Python 2/2, demo Firestore emulator 28/28, static analysis clean, format lib/test 259 unchanged, Git whitespace clean. One release APK built, copied, package, SHA-256, v2 signer and zipalign verified; see [combined device checklist](QA_ANDROID_9_24.md). Digest BA0AF33988D76EDBFEDCACBDEE0FA4BB51C52926B8F434F854F377F91FA3B579. Gradle 8.14.0 and AGP 8.11.1 support warnings. Signer differs from historical c3ab6e9. No device attached. No physical passes or stable closure. Next verify installed identity and execute combined physical QA on a compatible device. After gate clearance, begin authorized transient AT review pilot with PhonePe, Google Pay India and YONO SBI in order. Keep AT-06 pending the post-pilot consolidated proposal.

NG-132 upgrade signer blocked, 2026-12-21. Both available Android debug identities match the existing 5ec4a20 candidate, neither matches historical c3ab6e9. Rechecked file hash, manifest, v2 signature and 16 KiB alignment. No rebuild or device operations. Retain 65b398f regression evidence. Next rebuild on original QA workstation with matching certificate and register its artifact before in-place verification. See [candidate register](QA_ANDROID_9_24.md).

AT-02–05/07–09 review-only pilot host verification, 2026-12-21. Resumed the interrupted Codex implementation from 4d8fda9 without discarding work. Fixed the test-fake override error and 14 brace-lint findings; the interrupted widget test failed on harness fold geometry (scrollUntilVisible stops at built-not-visible; ensureVisible aligns leading edges only) and now asserts full action bounds before tapping at 320x550 with 2x text. Added AT-05 recorded-state coverage. Host gates: parser fixtures 90/90 (javac/java), pilot focused 5/5, session/security regression 39/39, full Level 3 Flutter regression 817/817 (812 baseline + 5 pilot tests), analyzer clean, whole-tree format 262 files unchanged, git diff --check clean, Android manifest/Kotlin/Java compile BUILD SUCCESSFUL with BuildConfig cert pins empty (fail-closed). Verified exported=false listener declaration matches the current official NotificationListenerService sample and AOSP UserHandle overrides equals. No storage, ledger writes, SMS, logging of notification content, new permissions or APK. Physical device verification pending (owner-deferred); PhonePe, Google Pay India and YONO SBI unqualified until consented trials and verified publisher pins. Step 9.24.04 open; NG-132 signer blocker stands. See [pilot status](AUTOMATIC_TRANSACTION_DETECTION.md#pilot-implementation-status--2026-12-21-host-verified).

AT Phase A host-gap closure + AT-06 proposal, 2026-12-21. Owner accepted 29c38e2 as the host-verified review-only baseline and approved Phase A (close host-testable pilot gaps) and Phase B (AT-06 proposal only), D10 Level 3. Extracted the fail-closed publisher pin comparison into ReviewAlertParser.pinTrusted (called by ReviewIntake.trusted; behavior identical) with 8 new host fixture checks (98/98 total). Added 11 tests: dark-theme 320x550 2x reachability, semantics labels/tap actions for activation and review controls, native overflow flag and inbox cap 100 clipping, repeat-drain dedup, begin/drain failure stops, native stopped event, mapping removal, preview-after-close isolation, consent gating and untrusted fail-closed UI. Harness lessons: MaterialApp needs an explicit darkTheme for deterministic themeMode.dark resolution in tests; SemanticsHandle must be disposed inside the test body (addTearDown runs after end-of-test verification); ListView cache extent evicts top-of-list actions after scrolling to a card, so sweep back up before tapping. Host gates: focused 16/16, full Level 3 828/828, analyzer clean, format 262 unchanged, whitespace clean, Android compile successful with empty pins. AT-06 architecture proposal written to AT06_RECORDING_PROPOSAL.md (decision D12, Proposed) covering the durable inbox, additive v12 migration, state machine, idempotency, cross-source dedup, atomic recording, retention/purge, session isolation, performance and Level 3 acceptance criteria - proposal only; no implementation, no migration, v11 preserved. No storage, ledger writes, SMS, APK or push. NG-132 blocked; 9.24.04 open.

AT-06 D12 refinement, 2026-12-21 (documentation-only). Owner accepted 54d2b6c as the host-verified pilot baseline and approved six D12 decisions in principle. Refined the AT-06 proposal after source verification, correcting two draft assumptions: ledger deletion is soft-only (derived trashed/edited reconciliation replaces the FK SET NULL design, and delete/restore round-trips need no inbox writes), and createTransaction cannot participate in an outer transaction because sqflite_common 2.5.13's lock is non-reentrant (solution: behavior-preserving insertInTransaction extraction following the readLedgerBalance precedent). Added: SHA-256 delivery identity with replay-verification protocol, notification-key-reuse handling, tombstone dedup guard (120-day TTL proposed) preventing duplicate recording after expiry/purge, claim-first atomic recording with concurrency and double-tap protection, refund reference_transaction_id requirement, own-account transfer handling, backup feasibility finding (table-level exclusion infeasible; Option A accept-inclusion recommended), verified no-encryption state, trusted-origin vs verified-settlement distinction, populated-v11 migration and migration-failure tests, refined 16-criterion Level 3 acceptance list and 7-step sub-step plan. D12 kept as conditionally approved architecture; implementation not authorized; no code, schema, APK, physical QA or push. Remaining owner inputs: backup option choice, tombstone purge mode/TTL, refund candidate window. NG-132 blocked; 9.24.04 open.

AT-06 sub-step 1: schema v12 migration, 2026-12-21 (D10 Level 3; owner authorized controlled host-side implementation after the final D12 approvals: backup Option A with conditions, 120-day tombstone retention, 7-day refund suggestion window with manual search, claim-first recording, insertInTransaction extraction, user-confirmed recording). Implemented FinanceSchema.addReviewInbox using the established additive _addObjects pattern: review_inbox (delivery identity + content fingerprint SHA-256 hex CHECKs, integer paise bounds 1..maxAbsPaise, source/action/status/suffix allowlists, partial unique ledger index, FKs), review_account_map (source+suffix PK, account RESTRICT), review_dedup_tombstones (source+delivery_key PK, ledger FK); wired into _onCreate/_onUpgrade; _databaseVersion 11 -> 12. New review_inbox_schema_test.dart: 11 SQLite-backed cases covering fresh v12 install, populated v11 migration (14 legacy tables byte-identical incl. all six transaction types, refund/reversal references, soft-deleted row, budgets/savings/denominations/cash/tasks/sync state; summaries unchanged), idempotent repeated opens, migration failure rollback + retry recovery, downgrade refusal without destruction, per-user isolation, delivery/ledger uniqueness + FK enforcement, paise/classification/key-format constraints, mapping and tombstone constraints, closed-session rejection + persistence. Updated 20 version assertions (11 -> 12) in 6 existing test files; fixture versions untouched; no test weakened. Host gates: focused 96/96, full Level 3 839/839 (828 + 11), analyzer clean, format 263 files unchanged, whitespace clean, Finance benchmark 3/3 on v12. No repository/notifier/ingestion code; no notification activation; installed application remains v11 (host test databases only); no APK or push. NG-132 blocked; 9.24.04 open; sources unqualified.

AT-06 sub-step 2: insertInTransaction extraction, 2026-12-21 (D10 Level 3; financial integrity path / shared repository infrastructure; owner authorized after accepting checkpoint f4e0879 as the sub-step 1 baseline). Behavior-preserving extraction per approved proposal section 8.1: FinanceTransactionRepository.createTransaction keeps its public API (same _requireOrdinary/_requireLive guards in the same positions, same _runOperation + db.transaction structure) and delegates to the new public insertInTransaction(Transaction txn, FinanceTransaction draft), which contains the former transaction body verbatim (duplicate-id guard, _requireEligibleReferences, _requireOpeningDate, _writeTimestamp(validateCompletedDate: true), txn.insert with ConflictAlgorithm.abort). Never opens a nested transaction (sqflite's lock is non-reentrant); exceptions propagate to the caller's transaction, which rolls them back; no duplicated financial validation. New transaction_insert_composition_test.dart: 11 SQLite-backed composition cases (caller-owned commit; rollback after ledger insertion on subsequent application- and database-level failures; eight validation issues with zero partial writes + same-transaction duplicate rollback; concurrent serialization incl. duplicate-ID race and concurrent-rollback isolation; public createTransaction byte-parity + unchanged guards; all six ledger types; refund/reversal reference integrity incl. same-transaction FK and referenced-original protection; transfer + readLedgerBalance snapshot consistency inside caller transactions; session-close drain of an in-flight caller transaction with persistence across reopen; timeout-guarded no-deadlock guard; per-user isolation). Owner-authorized AGENTS.md section 5 correction: source schema v12 / physical installation v11 / device migration pending approved release (only that line changed). Host gates: focused 74/74 (new file 11/11), full Level 3 850/850 (839 + 11), analyzer clean, format 264 files unchanged, whitespace clean, Finance benchmark 3/3 with query plans byte-identical to sub-step 1 (timing variance = host noise on the untouched read path). Finding recorded for sub-step 3 (proposal section 17 item 5): no public creation path exists for expenseRefund/incomeReversal/balanceAdjustment; section 8.2 step 2 needs an owner decision on the refund/reversal insertion path. No further schema changes; no ingestion code; no notification activation; installed application remains v11; no APK or push. NG-132 blocked; 9.24.04 open; sources unqualified.

AT-06 sub-step 3 Phase 3A: financial correction foundation, 2026-12-21 (D10 Level 3; financial integrity path; owner decision recorded 2026-12-21 resolving proposal section 17 item 5: dedicated type-specific creation paths for expense refunds and income reversals instead of expanding createTransaction; balance adjustments remain explicit manual corrections with no new public creation feature; transfer-related refunds stay review-only until their accounting semantics are explicitly resolved). Implemented in FinanceTransactionRepository: newRefundDraft/newReversalDraft factories (type pinned, one UUID per command, injected clock), createRefund/createReversal public wrappers (type pin + _requireLive + _runOperation + db.transaction, mirroring createTransfer), and public insertCorrectionInTransaction(Transaction, FinanceTransaction) for claim-first recording composition (sub-step 3B). Rules enforced inside the caller's transaction: correction type pinned; identical retried commands resolve to the committed row (createTransfer precedent; conflicting same-ID reuse -> duplicate); the original must exist, be live, and be the required ordinary direction (transfers, adjustments and other corrections are ineligible — refunding a transfer stays review-only, and correction chains and circular references are impossible by construction); the correction keeps the original's account (accountMismatch) and category (categoryTypeMismatch); the original's account must be active; shared eligibility via _requireEligibleReferences with a new optional categoryType parameter (behavior-preserving for existing callers); opening-date and future-date rules; cumulative corrections capped at the original amount via the index-backed (idx_finance_tx_reference) in-transaction SUM with BigInt comparison — SQLite writer serialization makes check-then-insert atomic (correctionLimitExceeded). Three new FinanceTransactionIssue values (ineligibleOriginal, accountMismatch, correctionLimitExceeded); all presentation switch expressions use wildcard defaults (verified compile-safe). Reporting/balance semantics preserved: corrections remain invisible to getHistory/getSummary (structural ordinary filter), count as unsupported entries in FinanceReportRepository (derived balances nulled), and readLedgerBalance stays fail-closed (balanceUnavailable; the figures UI already renders that state) — accounts with corrections show balance-unavailable until a separately approved correction-aware balance/reporting task. New transaction_correction_test.dart: 18 SQLite-backed cases (partial refund happy path with stored-row, foreign_key_check and dependent-protection verification; reversal happy path; draft factory pinning; multiple partials reaching exactly the original amount then one-paise rejection with zero writes; single over-cap rejection; concurrent over-cap race — exactly one 6000 refund commits and the remaining 4000 headroom still accepts a refund; direction enforcement both ways; transfer/adjustment/correction original ineligibility; self-reference (model-level) and missing originals; deleted original rejected / restored original eligible / refund-backed original protected from deletion; archived account and archived category blocks; account/category/opening-date/future-date rules; idempotent retry + conflicting duplicate; correction immutability through update/delete APIs; wrong-type pinning across every path incl. category-less adjustment drafts and the extracted helper; caller-transaction composition (same-transaction original+refund commit; same-transaction over-cap rolls back the whole transaction); reporting/balance preservation (summary excludes corrections, default history excludes correction rows, explicit correction filter -> unsupportedType, getAccountBalancePaise -> balanceUnavailable, report unsupportedEntries=1 + null closing balance + entryCount=2); public ordinary/transfer paths unchanged incl. refund drafts pinned out of createTransaction/createTransfer). Host gates: focused 18/18, full Level 3 868/868 (850 + 18), analyzer clean, whole-tree format 265 files 0 changed, whitespace clean, Finance benchmark 3/3 on a clean re-run (the first run exited 1 with a truncated log mid-100k-run and no error marker — transient host failure; re-run 100k medians: balances 503.8ms, budget 10.4ms, report 504.9ms, analytics 510.6ms, consistent with the sub-step 2 baseline; query-plan shapes unchanged). No schema changes (v12 stands); no ingestion code; no notification activation; installed application remains v11; no APK or push. NG-132 blocked; 9.24.04 open; sources unqualified.

AT-06 sub-step 3 Phase 3B: durable review inbox repository, 2026-12-21 (D10 Level 3; financial integrity path; owner authorized continuing through sub-step 3 after accepting the 3A checkpoint 48ecda3; no production wiring — that is sub-step 4; no native/ingestion changes; feature gate untouched). Implemented: (1) pure-Dart SHA-256 utility `features/finance/utils/sha256_utils.dart` (no crypto dependency exists in pubspec and none is authorized) with 9 NIST/known-answer vector tests, vectors independently cross-verified against host `Get-FileHash`. (2) Behavior-preserving `insertTransferInTransaction(Transaction, draft)` extraction from `createTransfer` (proposal section 8.2): `createTransfer` delegates; identical-retry resolution, transfer-account eligibility including the opening-date rule, and future-date validation preserved; a boundary type-pin `_requireTransfer` added inside the extraction (matching the `insertCorrectionInTransaction` precedent — without it a non-transfer draft fails with a null-dereference on `destinationAccountId!` instead of `unsupportedType`); new `transfer_insert_composition_test.dart` (13 cases: caller-owned commit with both-account balance movement; rollback after ledger insertion with ID reuse afterwards; public-API parity incl. identical-duplicate resolution and conflicting-duplicate rejection; non-transfer pinning on both paths; in-caller-transaction retry/conflict; missing and archived account validation; opening-date rule; future-date rejection; concurrent serialization). (3) New models: `ReviewAdmission` (fail-closed admission contract: 3-source + 8-action allowlists, 64-char lowercase-hex delivery key, 4-digit suffix, paise bounds 1..maxAbsPaise, non-blank reference — synthetic and non-contract inputs are rejected before any write, so synthetic previews are never durable) + `ReviewRecording` (explicit user-confirmed payload); `ReviewInboxStatus`/`ReviewLinkState`/`ReviewInboxEntry` (derived link state via LEFT JOIN at read time, section 5.3); `ReviewInboxError`/`ReviewInboxIssue` (14 issues). (4) `ReviewInboxRepository` (DatabaseService + FinanceTransactionRepository + injectable clock + optional isSessionClosing; all public methods async, mirroring FinanceTransactionRepository so validation and session errors surface as failed futures): `admit` (one transaction per batch, section 6.2 — tombstone hit → duplicate row with no match, never recordable; same (source, delivery_key) + same fingerprint → times-only update, never operator state; different fingerprint → key-reuse second row with extended identity SHA-256(delivery_key U+0000 content_fingerprint), key_reused=1, review_required; fresh row → mapping revalidation (account exists + non-archived), ordinary action → detected else review_required; same-source reference matching: compatible → duplicate + matched_id, conflict → review_required; section 7 cross-source internal-transfer pattern — debit on source A vs credit on source B with exact reference/amount/local-day — forces both sides to review_required and blocks ordinary recording until resolved; recorded/ignored rows never flipped); content fingerprint = SHA-256 over the version-tagged NUL-separated canonical (source, action, amount, reference, suffix, party) — times excluded, so re-post time updates never change identity. `getInbox` (bounded; derived link states); `mapAccount` (account exists + non-archived + (source, suffix) unique — the unique-last-four guard enforced at repository level; pilot-parity status re-evaluation); `removeAccountMapping`; `ignore`/`returnToReview` (explicit re-review); `reReview` (section 5.3: recorded → review_required, ledger_id/recorded_at released; the linked ledger entry is untouched); `recordConfirmed` (section 8.2 claim-first: tombstone check → status dispatch (recorded → alreadyRecorded; ignored → invalidState) → action-pinned type dispatch (paid/sent/debited → expense; received/credited → income; refunded → expenseRefund with the required original; reversed → incomeReversal with the required original; transferred → transfer with a distinct destination — never ordinary income/expense) → guarded claim UPDATE → ledger insertion via insertInTransaction/insertTransferInTransaction/insertCorrectionInTransaction in the SAME caller transaction → link UPDATE (partial unique index backstop) → single commit; any failure rolls the claim back too); `linkMatched` (explicit cross-source link re-verifying the section 7 exact join condition — reference, amount, direction, local day, both ordinary; never automatic); `duplicateCandidates` (same reference, any status, never merged); `correctionCandidates` (delegates to getHistory on the entry's mapped account — refunded → expense originals, reversed → income originals; default 7-local-day window ending on the event day per D12 decision 3; explicit manual from/before range for older entries); `runRetentionSweep` (injectable clock; one bounded transaction: recorded rows past 90 days from recorded_at_ms → tombstone + delete atomically; unresolved rows past 30 days from updated_at_ms → delete; tombstones past 120 days → delete; at most 200 rows per class via select-then-delete since DELETE LIMIT needs a SQLite compile flag the platform lacks); `purgeReviewHistory({removeDedupGuards})` (normal: tombstone recorded rows first, delete inbox + mappings, keep existing tombstones; complete privacy deletion: also remove tombstones — documented residual risk that a manually re-posted alert could re-admit and re-record, bounded by Android not re-delivering old notifications; the ledger is never touched in any variant). (5) `review_inbox_repository_test.dart`: 47 SQLite-backed cases (admission contract incl. rejected synthetic/UUIDv3-style keys with zero persistence; restart-replay idempotency; in-batch duplicate collapse; key-reuse rows never rewriting recorded originals; tombstone admission/expiry with the documented 120-day limitation; 30/90-day boundaries at exact inclusive ages; 200-row sweep bound + second sweep; mapping guard/removal/revalidation incl. archived accounts; same-source dedup/conflict; cross-source never-auto-merge + linkMatched join-condition re-verification + internal-transfer blocking with claim rollback; claim-first recording across all five action dispatches; category/reference/destination requirements; concurrent racers → exactly one ledger entry; retry-after-commit alreadyRecorded; DB-trigger failure at the link step rolling back claim + ledger; ignored → return-to-review gating; state machine; derived trashed/restored/edited link states; session-closure guard; per-user isolation; normal vs complete purge with ledger preservation and duplicate protection after purge; correction-candidate window boundaries, manual range and delegation parity). Two documented interpretations are flagged for owner review (recorded as notes in proposal sections 5.3 and 6.3): (a) the section 6.3 extended identity is derived from the stored delivery identity because the raw notification key never crosses the native boundary by design (deterministic, source-scoped, restart-stable, collision-resistant); (b) a delete→restore round-trip derives the informational "changed after recording" hint because the soft-delete lifecycle necessarily bumps the ledger version and this sub-step must not touch the Level 3 delete path or the frozen v12 schema — a conservative over-warning (the safe direction; under-warning real edits would be dangerous, and content comparison would miss category-only edits); the no-inbox-write property holds and is tested. Host gates: targeted 98/98 (sha256 9 + transfer composition 13 + insert composition 11 unchanged + correction 18 + review 47), full Level 3 regression 937/937 (868 + 69), analyzer clean, whole-tree format 273 files 0 changed, whitespace clean, Finance benchmark 3/3 (100k medians: balances 466.0ms, budget 10.2ms, report 502.2ms, analytics 507.5ms — consistent with or better than the 3A baseline; query-plan shapes unchanged). No schema changes (v12 stands); no ingestion code; no notification activation; installed application remains v11 (host test databases only); no APK or push. NG-132 blocked; 9.24.04 open; sources unqualified.

AT-06 sub-step 3 Phase 3C: correction-aware financial integrity, 2026-12-21 (D10 Level 3; financial integrity path; owner accepted the 3A/3B checkpoints, accepted the two flagged 3B interpretations, deferred ignored-reason persistence (no schema v13) and directed this prerequisite task before sub-step 4 wiring; decision D13; no schema changes, no new dependencies, no production wiring, no ingestion activation). Event-period (as-recorded) correction semantics implemented across every Finance calculation path (proposal section 18): a correction is attributed to the period of its own `transaction_date_ms` — historical reports never change retroactively. `FinanceTransactionRepository`: `readLedgerBalance` nets refunds (+) and reversals (-) per account; `_historyTypes`/`_ledgerHistoryTypes`/`_isQueryableHistoryType` make corrections visible in default history, explicit type filters and deleted history while balance adjustments stay rejected everywhere (`unsupportedType`/`balanceUnavailable`); `getSummary` gained a netting accumulator bounded by `abs() <= maxAbsPaise` with a fail-closed default for unknown types; correction soft-delete/restore enabled with `_requireCorrectionRestorable` (original exists + live + required ordinary direction; archived-tolerant account/category eligibility; opening-date rule; cumulative-headroom re-check) and the headroom liveness fix (`_requireCorrectionHeadroom` counts only live rows — trashed corrections free headroom, unreachable via the 3A public API so no reachable pre-3C behavior changes); a trashed correction still blocks deletion of its original (protective). `FinanceReportRepository`: refunds/reversals net into income/expense/category subtotals via `reduceExpense` with the closing identity preserved and no longer counted as `unsupportedEntries`; adjustments unchanged. `FinanceBudgetRepository`: spending nets refunds per category/month; negative nets clamp to zero for progress (exact nets stay visible in history/reports/balances). `FinanceAnalyticsRepository`: clamps budget progress identically, keeps exact netted totals. New `correction_aware_calculation_test.dart` (19 SQLite-backed cases): partial/multiple/full refunds and reversals at exact paise (100000 - 10000 + 4000 = 94000; multiple partials to exactly 100000 then one-paise rejection; reversal 108000 - 3000 = 105000 with income netting 8000 - 3000 = 5000); cross-account isolation and transfer separation (transfer and refund amounts never enter income/expense totals); adjustments fail-closed in balances/summary/reports plus cross-window netting surfacing null beyond the display range; summary netting with exact-paise examples incl. negative correction-only months and filtered summaries; history visibility/type filters/deleted-correction lifecycle; cross-month refund (Feb report unchanged at 10000/90000 closing; Mar -4000/94000), cross-year reversal (Dec 8000/108000; Jan -3000/105000); category subtotals incl. negative nets (food 3000; transport -1000); budget netting (8000 - 3000 = 5000 overall and category) and zero clamp for cross-month over-refunds; analytics netting + clamp (March expense -1000, savings +1000, overall clamp 0, food exact 5000); headroom lifecycle (trash frees headroom, replacement commits, restore past the cap rejected `correctionLimitExceeded`, restore after trashing the replacement succeeds to exactly the cap); restore fail-closed against a soft-deleted original (`deleted`) and wrong-direction original (`ineligibleOriginal`); archived account/category tolerance; one-paise precision end to end (100000 - 125 + 1 = 99876; expense net 124). SHA-256 suite extended to 12 cases: multi-block padding-boundary vectors (a x 119/128/1000/10000), Unicode known answers (CJK/rupee; precomposed e-acute built from code points), byte-exact no-normalization contract test (precomposed vs decomposed hash differently — the fail-safe direction, documented for sub-step 6); every new digest independently cross-verified against host `Get-FileHash` (2026-12-21); one test-side code-point typo found and fixed during verification (implementation correct). Benchmark extended: correction fixtures in the 1k/10k/100k seed (partial refunds against live expenses, partial reversals against live income, corrections dated after all ordinary rows; 100k seed: 623 refunds + 208 reversals), history/budget plan SQL updated to the correction-aware shapes, SELECT counts unchanged. Existing assertions updated only where the owner's 3C direction supersedes 3A correction-exclusion behavior: repository loop test (refund -> cash -122, reversal -> cash -128, adjustment stays unavailable, corrections in default history), correction semantics test (renamed "corrections net into summaries, history, balances and reports"), correction immutability test (edit still `unsupportedType`; delete now a soft lifecycle; original stays referenced-protected while the trashed correction exists), budget monthly-progress test (930 -> 855 / 800 -> 725 / nearLimit -> withinLimit / 929 -> 854; summary comparison switched to the default netting summary), insert-composition six-types test (summary 40000/15000 -> 32000/10000; adjustment exclusion unchanged). Host gates: Finance module 654/654 green mid-way, full Level 3 regression 959/959 (937 + 19 + 3), analyzer clean (whole project), whole-tree format 274 files 0 changed, whitespace clean, Finance benchmark 3/3 (100k medians: balances 486.1ms, budget 16.5ms, report 541.1ms, analytics 509.7ms; query-plan shapes unchanged: idx_finance_tx_date / idx_finance_tx_account_date / idx_finance_tx_destination_date). No schema changes (v12 stands); installed application remains v11 (host test databases only); no APK or push. NG-132 blocked; 9.24.04 open; sources unqualified.

AT-06 sub-step 4: feature-gated production wiring, 2026-12-22 (D10 Level 3 per owner instruction — financial integration path, session lifecycle and shared session initialization; owner accepted checkpoint `8741001` as the completed host-verified 3C baseline, accepted D13 correction-aware semantics, and authorized sub-step 4 ONLY per proposal section 16 item 4; D12/D13 binding). Session-scoped integration of `ReviewInboxRepository` implemented without global state, duplicate instances or automatic recording: `reviewInboxFeatureEnabledProvider` (Provider<bool>, default false — while disabled the controller is inert, performs no database access and the review-only transient pilot stays the production behavior), `reviewInboxClockProvider` (injectable clock mirroring the Finance convention) and `reviewInboxRepositoryProvider` (one `ReviewInboxRepository` per session container from `databaseProvider` + `financeTransactionRepositoryProvider` + clock + lifecycle `isClosing`, mirroring `finance_transaction_repository_provider.dart`). `ReviewInboxController` (Notifier, session-scoped) enforces the gate chain at controller level — feature gate, explicit operator consent (session-memory only, never persisted; schema frozen), notification access (admission only; revocation fails admission closed while recording already-admitted rows stays available), and session validity (`ref.mounted` + `!lifecycle.isClosing` before and after every async gap) — and exposes bounded newest-first loading (keeps loaded entries on refresh failure), account mapping/removal, duplicate and correction candidates (never auto-merged), ignore/return-to-review, explicit re-review, user-confirmed recording with a controller-wide in-flight guard (concurrent actions refused; alreadyRecorded reloads the inbox and rethrows exactly once), and purge (normal keeps dedup guards; complete privacy deletion also removes tombstones; consent intentionally does not gate privacy deletion; the ledger is never touched). Recording refreshes Finance providers ONLY after a successful commit via `refreshFinanceAfterRecordedTransaction` — the Ref twin of the WidgetRef `refreshAfterTransactionRecovery` (identical invalidation set: ledger revision, history, deleted history, non-transfer summary, both affected account balances; the original is untouched) — and `FinanceLedgerRevision.recordChange` was extended so `expenseRefund` bumps the expenses revision (budget consumers watching `revision.expenses` refresh for refunds per D13; behavior-preserving for existing callers which only pass ordinary/transfer types). A totals-consumer audit (subagent, full Finance presentation layer) found no negative-total misbehavior and no unavailable-as-zero masking; the two adjacent notes were recorded (this revision gap — fixed; report closing-balance overflow policy inconsistency — documented limitation, out of scope). Retention scheduling: `UserSession.initialize` kicks `startSession()` unawaited (mirroring the category-initialization pattern); while the gate is disabled it performs no work; when enabled it runs a bounded catch-up (at most 10 sequential repository sweeps while progress is made; each sweep capped at 200 rows per class), behind a session-scoped at-most-once-daily guard on the injectable clock (no persistence exists — schema frozen; each app start may run one bounded catch-up sequence; documented limitation), with a single in-flight sweep (concurrent calls join the same future) and failure isolation (failures caught, logged via AppLogger, surfaced through `lastRetention`/`retentionFailed`, never thrown into unrelated Finance; committed sweeps stay durable). Verified with 46 new tests: `review_inbox_controller_test.dart` 40 SQLite-backed controller cases and `review_inbox_session_integration_test.dart` 6 real-`UserSession` cases (feature-gate-off inertness and startup-hook no-op; sign-out draining an accepted admission/recording with new work rejected and durable commit verified through a fresh database handle; user-switch isolation plus persistence across sign-out/sign-in; provider disposal during an in-flight recording committing durably and publishing nothing; Finance provider refresh — balances for cash/bank, netted summary, revision counters for expense/refund/transfer — in the live session database; the session's own repositories observing the recorded rows). Host gates: full Level 3 regression 1005/1005 (959 baseline + 46), analyzer clean, whole-tree `dart format` 278 files unchanged, `git diff --check` clean, Finance benchmark 3/3 (100k medians: balances 465.0ms, budget 15.0ms, report 511.5ms, analytics 515.4ms — no regression vs 3C), Python backend 2/2; Firestore emulator N/A (rules/sync contracts untouched). No schema changes (v12 stands); no ingestion activation; pins remain empty; real sources remain unqualified/disabled; the UUIDv3-to-SHA-256 delivery-contract incompatibility stays fail-closed until sub-step 6 (native `ReviewNotificationListener` untouched); no SMS, no unattended posting, no raw notification persistence/logging; no APK or push. Installed application remains v11. Next: sub-step 5 (recording UI) only after owner review of this checkpoint.
