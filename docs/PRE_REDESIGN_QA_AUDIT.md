# Life Saarthi pre-redesign QA audit

Revision `d8a2062299c59e4d925fab7dfe93751d998ccc91`. Audit date 2026-12-13. The release build and profile fixture use the configured D-drive Gradle and Pub caches. The profile package uses disposable SQLite data and an offline guest. This audit leaves product source, financial rules, and existing test assertions intact.

## Host results

| Check | Passed | Failed | Skipped |
|---|---:|---:|---:|
| Full serial Flutter regression | 725 | 0 | 0 |
| AuthGate and SQLite Finance integrations, included above | 15 | 0 | 0 |
| Explicit SQLite benchmarks | 3 | 0 | 0 |
| Loopback Firestore security rules, demo project | 28 | 0 | 0 |
| Python ASGI backend | 2 | 0 | 0 |

Two separate defect reproduction probes completed and confirmed the current behaviors below. They are outside the 725-test regression baseline. Flutter analysis found zero issues. Git whitespace checks passed. The whole-tree Dart format check examined 245 files and exited 1 on two existing files, `task_conflicts_screen_test.dart` and `task_sync_retry_button_test.dart`. The check used `--output=none`. Format the two files in a separate housekeeping change.

| 100,000-row SQLite operation | SELECTs | Slowest of five samples |
|---|---:|---:|
| Two History pages | 2 | 1.928 ms |
| Literal search page | 1 | 1.839 ms |
| Two endpoint balances | 4 | 678.013 ms |
| Budget progress | 2 | 17.014 ms |
| Report | 2 | 925.367 ms |
| Analytics | 3 | 747.824 ms |

All measurements stayed within the [existing performance ceilings](FINANCE_PERFORMANCE_9_24.md#host-sqlite-and-repository-measurements). These figures describe host SQLite operation latency.

## Module coverage

The automated column describes scenarios exercised by the current host suites. Emulator observations and unverified scenarios are listed separately. One test can cover several modules, so the module rows do not represent separate test totals.

| Module | Automated scenarios exercised | Gaps and unverified scenarios |
|---|---|---|
| Startup and Time | UTC parsing, HTTP success/error/timeout and device-independent time behavior. | End-to-end API → NTP → device fallback under changing connectivity and background/resume transitions. |
| Authentication and profile | Form validation, verification gating, auth-stream retry, duplicate profile saves, fake Firebase failures and route disposal. | Live authentication, password delivery and verified account replacement during a pending profile write in an isolated Firebase project. |
| Session and local database | SQLite v9 fresh creation and supported upgrades, migration rollback/retry, foreign keys, user isolation, accepted-operation draining and session replacement during async work. | Real Android process death mid-upgrade and shutdown during a pending ordinary Task update through the actual AuthGate. |
| Home | Shared offline task state, due-today list, clock rebuild suppression, quick actions and changing shell destinations. | Calendar and greeting boundaries during suspension and TalkBack reading order. |
| Tasks and sync | CRUD and persistence, rapid actions, filters, bulk operations, revision/outbox durability, sync retry, conflicts, delta pulls, late async responses and responsive forms. | Two app clients replaying an offline conflict against isolated Firebase, subscription counts on reconnect and end-to-end pending edits through sign-out. |
| Insights | Statistics and period calculators, shared task refresh, first-load presentation, narrow and large-text labels. | Explicit failed-read recovery and date-dependent statistics after midnight or app resume. See the finding below. |
| More, navigation and shared layout | Profile and sign-out routes, session isolation, duplicate action checks, Back and focus, scroll preservation, simulated gesture and three-button insets, short keyboard viewports, 2× text and light/dark layouts. | Physical IME, TalkBack, focus order through menus and process-death restoration. |
| Finance accounts and categories | List/Grid and filters, exact balances and opening-field protections, create/edit/archive/restore, normalized names, stable refresh position, same-scope balance and read counts, stale versions and committed-read recovery. | Large legacy category catalogs, physical focus behavior and release-device mutations during account replacement. |
| Transactions and transfers | Exact integer paise, source/destination accounting, transfers excluded from ordinary totals, bounded history and search, stable IDs, dates, rollback, stale edits, offline reopen, and duplicate submission controls. | Broader locale/timezone boundaries and physical keyboard and picker behavior during interrupted drafts. |
| Recently Deleted | Tombstone identity, atomic restore, archived references, current-reference eligibility, stale protections and pagination. | Large trash history under physical process recreation. |
| Budgets | Exact monthly limits and thresholds, historical read-only views, archived scopes, restore conflicts and reconciliation following ledger changes. | Locale and long-history combinations on hardware. |
| Reports and analytics | Closing balance and previous periods, archived account scope, exact transfer offset and expense groups, bounded trends, filter drill-down and refresh without clearing loaded figures. | Larger catalogs and sustained production-profile drill-down and scrolling. |
| Savings goals | Immutable event history, exact progress, rollback, stale versions, persisted reopen, archived read-only state and no ledger balance effect. | Long histories through the visible pagination UI and physical semantics. |
| Firestore and Python backend | Firestore rule isolation, authentication, stale versions and invalid writes with demo data. Backend UTC endpoint and ASGI response. | Deployed backend reachability and two-client end-to-end sync are outside the isolated execution evidence. |

The real SQLite reconciliation exercises ordinary transaction creation and reassignment, both transfer endpoints, delete and restore, active/archived scope, exact balances and ordinary totals, Budget, Reports, Analytics and virtual savings. It verifies the same values after reopening and checks isolation from a second user database. The benchmark measures SELECT counts and operation latency on controlled 1,000, 10,000 and 100,000 row ledgers.

## Source review and findings

- **Insights failed-read presentation.** `InsightsScreen` converts a database read error to an empty list and renders the ordinary empty state. A widget probe confirmed that an errored task provider produced `InsightsEmptyState`. Add a distinct error state and read-only retry, with a test that distinguishes an empty result from an unavailable result.
- **Task mutation shutdown.** The update and toggle continuations access notifier and mutation state after awaiting an accepted write. A host probe paused an accepted toggle, disposed the provider container, and released the write. The synthetic repository committed the completed task, while the caller received a `StateError`. This isolates the publication race. It does not exercise Firebase sign-out. Add mounted guards around post-commit state publication and mutation bookkeeping, then exercise the complete sign-out path.
- **Resource ownership.** The retained shell intentionally keeps visited tabs and their providers alive for one session. Shell scroll controllers are disposed at teardown. Hidden clock and retry listeners pause with tab visibility. Stream cancellation and SQLite draining are separately covered by session tests. Source ownership and sampled process PSS cannot prove absence of leaks.
- **Work counts.** The navigation widget fixture observes one account-list and one balance lookup across a Finance round trip. The refresh fixture expects one list read and one balance read per included account. Category typing remains local. The ledger benchmarks count actual SELECTs. The time-refresh service coalesces concurrent calls, but a connectivity event during a sync schedules a one-second follow-up. Measure cold startup and reconnect request counts before changing that policy. Its process-wide UI ticker can still fire when all visual listeners have detached. Complete release-mode API and Firestore request traces through live authentication and reconnect are unverified.

## Release APK

The current release was built from the audited source at `life_saarthi_app/build/app/outputs/flutter-apk/app-release.apk`. SHA-256 `E4BE076FD396B58BAAAB5A424B3A4B0B74E72F624A585EAD7D44E8CD5E6407AF`.

The APK is 61,450,141 bytes. Android tooling reports `com.lifesaarthi.app`, version `1.0.0+1`, minimum SDK 24, target and compile SDK 36, and `arm64-v8a`, `armeabi-v7a` and `x86_64` libraries. The manifest lacks the debuggable flag. APK Signature Scheme v2 verifies with the existing Android Debug QA certificate, SHA-256 `8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a`. Material icons tree-shook from 1,645,184 to 17,652 bytes. Gradle and Android Gradle Plugin support warnings remain build maintenance items.

## Emulator runtime and memory

The signed production release package cold-launched to sign-in three times on a disposable offline SDK 36 guest. Android activity launch times were 5,166, 5,766 and 3,259 ms (median 5,166 ms). The sign-in UI was checked after each launch. These are activity timings for a fresh, signed-out installation. Authenticated and online startup remain unverified.

A separately packaged profile-mode fixture exercised the existing AppShell and five destinations with a synthetic SQLite ledger. The run included the first visit to all tabs and 12 further five-tab circuits within the same process. Across 1,180 Flutter frames, p90 UI build time was 2.477 ms, raster time was 17.956 ms, and total span was 23.701 ms on the software-rendered guest. This is one workload sample, with no physical hardware or production cloud traffic in the measurement.

| Profile process phase | Settled median PSS |
|---|---:|
| Home only | 129.30 MiB |
| All five tabs visited | 137.12 MiB |
| After 12 additional five-tab circuits | 142.63 MiB |
| After detaching the shell | 142.64 MiB |

Each median uses three samples after a ten-second settle. First visits added about 7.82 MiB and the repeated circuits added 5.51 MiB. PSS did not fall materially on shell detachment while the process and its fixture database stayed alive. PSS includes allocator, raster, and process caches. This sample cannot distinguish retained allocations from a leak. Repeat longer runs with matched datasets and heap snapshots around a full session teardown before setting a memory budget.

Both QA packages were removed and the disposable emulator shut down. Airplane mode and mobile-data flags returned to their starting values. Wi-Fi was re-enabled, with the guest's raw setting reading 2 at teardown versus 1 at startup. No physical or production-data installation was used.

Host and emulator verification ran serially. At the start C and D had 24.36 GB and 286.76 GB free respectively, with about 751 MiB of physical memory free. Observed available memory was about 1 GiB during the running emulator sample. Logs and release metadata are in `life_saarthi_app/build/pre-redesign-qa/`.

## Physical Android

All 19 combined Android scenarios remain pending. No physical execution was performed in this audit. Prior reported QA results and deferred startup and memory measurements remain in their original records. The emulator measurements characterize the disposable SDK 36 guest.
