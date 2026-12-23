# Life Saarthi — Development Roadmap

The owner accepts the NG-132 signer blocker and defers physical Android QA until the compatible signing identity is available. Step 9.24.04 stays open. AT-02 through AT-05 and applicable AT-07 through AT-09 may proceed now as a local, review-only pilot. PhonePe, Google Pay India and YONO SBI remain unqualified until consented physical trials. Preserve the installation, schema v11 and manual Finance ledger. SMS, automatic posting and durable inbox storage require separate approval. See [pilot plan](AUTOMATIC_TRANSACTION_DETECTION.md).

## 2027 product roadmap • approved direction and bounded first slice

[Inventory, design, sequencing and NG-001 through NG-145](PRODUCT_ROADMAP_2027.md) form the permanent proposal register. Keep existing milestone numbers and decisions. D09 is still proposed beyond the delivered PF subset. Step 9.24.04 remains open on c3ab6e9. Physical QA is explicitly deferred to the next combined gate. The approved first slice covers Home clarity, Finance empty and archive states, task hierarchy, related reusable components and consolidated verification. The [Future module roadmap](FUTURE_MODULES_ROADMAP.md) adds FM-01–15 as proposals only.

## Development and QA workflow

Each approved sub-step closes with host verification and a local implementation checkpoint. Host verification follows the risk-based and dependency-aware testing policy (owner-approved 2026-12-15, decision D10; revised 2026-12-23, decision D16): classify every task before implementation, declare the verification level, affected modules, selected tests and exclusion reasons, and run Level 1 targeted tests, Level 2 affected-module plus relevant integration and dependency tests, or Level 3 full application regression according to risk; conditional gates (Android compilation, native fixtures, Firestore, Python, Finance benchmarks) run only for affected contracts or applicable milestone requirements. Physical Android QA happens once per major roadmap step, after implementation and automated integration checks. See the [QA workflow](../AGENTS.md#10-testing-standards) and [app-wide coverage matrix](TEST_COVERAGE_MATRIX.md).

## Corrective tasks

These independent identifiers organize future work only. Each requires explicit implementation or investigation authorization. Preserve 9.24.04 exclusively for consolidated physical Android QA and closure. See [defect evidence](PRE_REDESIGN_QA_AUDIT.md) and [current state](CURRENT_STATE.md).

| ID | Scope and expected evidence |
|---|---|
| QA-C01 | **Completed 2026-12-14.** Task mutation StateError during session shutdown: post-commit `ref.mounted` guards keep committed writes surviving disposal without stale publication or caller error. Acceptance verification completed the same day: complete sign-out path covered with real-session integration (734/734). Corrective sub-step **QA-C01.02** (bring `TaskRepository` under `DatabaseService.runOperation()` draining) is **approved and completed 2026-12-14**: sub-step .1 (repository wrap and provider wiring; focused 43/43, full 734/734; checkpoint `e066292`), sub-step .2 (twelve lifecycle, drain, atomicity and complete sign-out tests; focused 37/37, full 746/746; checkpoint `b9f3e5a`) and sub-step .3 (Python 2/2 OK; Finance benchmark 3/3 within ceilings; Firestore rules/sync unchanged — emulator rerun not applicable) are complete. See the [development log](DEVELOPMENT_LOG.md#qa-c01--tasknotifier-shutdown-safety-2026-12-14) and [verification record](DEVELOPMENT_LOG.md#qa-c01-acceptance-verification--full-sign-out-path-2026-12-14). |
| QA-C02 | **Completed 2026-12-15 (Level 2 per D10).** Insights failed reads: `InsightsScreen` now distinguishes loading, empty, populated and error states; a failed read with no prior data renders a distinct `InsightsErrorState` with a read-only, duplicate-tap-guarded retry (`refreshTasks()`); refresh failures preserve the populated view. Focused 10/10; affected-module regression 72/72. See the [development log](DEVELOPMENT_LOG.md#qa-c02--insights-failed-read-handling-and-read-only-retry-2026-12-15). |
| QA-C03 | **Completed 2026-12-15 (Level 1 per D10).** Whole-tree Dart formatting correction: `task_conflicts_screen_test.dart` and `task_sync_retry_button_test.dart` formatted with semantic equivalence verified (expect/test counts and string literals identical to HEAD); affected tests 15/15 passed; whole-tree check first fully clean (250 files, 0 changed). See the [development log](DEVELOPMENT_LOG.md#qa-c03--whole-tree-dart-formatting-correction-2026-12-15). |
| QA-C04 | Retained-tab memory investigation. Compare matched heap snapshots across full teardown. |
| QA-C05 | Startup performance investigation. Separate online and offline cold launches. |
| QA-C06 | Rendering performance investigation. Measure frame timing and refresh stability under matched conditions. |
| QA-C07 | **Completed 2026-12-23 (D10 Level 3, owner-authorized; verification-only — no source, test, schema or native changes).** Definitive baseline re-established against HEAD (lib/native byte-identical to the accepted closure `878d14f`). Full Flutter regression **1188/1188** (exit 0; wall 81 s; 79 suites; 0 skipped; 0 failed; delta 0 vs the accepted baseline; per-suite reconciliation recorded in the development log and `build/qa_c07_suite_counts.txt`). Analyzer clean; whole-tree format 287 files 0 changed; `git diff --check` clean; native fixtures 129/129 with two-JVM byte-identical stdout (801 bytes; SHA-256 `399D9BD9...46E` unchanged); Android compile BUILD SUCCESSFUL with the generated BuildConfig pins re-verified empty; Finance benchmark 3/3 (SELECT counts 2/1/4/2/2/3 and query plans unchanged; correction fixtures unchanged; all 100k slowest samples within the review ceilings); Python 2/2; **Firestore emulator rules suite 28/28 — APPLICABLE and green (firebase CLI 15.37.0 + the checked-in `firestore-tests` harness now present; supersedes the older toolchain-absent N/A)**. No product defects found. Formatting scope recorded separately (whole-tree `lib test`). See the [development log](DEVELOPMENT_LOG.md#qa-c07--comprehensive-regression-verification-2026-12-23). |
| QA-C08 | Aggregate precision and formatting review (registered 2026-12-22 per decision D15; investigation/planning only — no implementation authority). The AT-06 sub-step 6 residual finding is resolved by owner decision: report FLOW totals (`incomePaise`/`expensePaise`/transfer totals/`openingCapitalPaise`) and category subtotals PRESERVE their existing exact unbounded BigInt contract; no nullable aggregate models and no additional financial range restrictions. This future task reviews the BROADER aggregate precision and formatting contract: whether display-range policy, formatting of exact (possibly negative) nets, and model-level boundedness should ever be revisited together, with owner approval required before any change. |
| QA-C09 | **Investigation completed 2026-12-23 (owner-authorized; investigation only — no implementation authority).** Tasks Sync Session Lifecycle and Database Operation Safety. Confirmed all five sibling Tasks sync components (`TaskSyncQueueRepository`, `TaskCloudApplyRepository`, `TaskConflictResolutionRepository`, `TaskSyncConflictRepository`, `TaskDeltaPullService`) bypass `DatabaseService.runOperation()` (F-1, Medium — currently mitigated by session orchestration, the engine stopped-gate, atomic transactions and the sync recovery protocol), lack a lifecycle admission-boundary gate (F-2, Medium — probe-confirmed) and carry one untracked status read path (F-3, Low); no cross-user leak (F-6); transaction boundaries sound (F-5); no active data loss or corruption today. The fix must not hold the drain count across network fetches (F-7). Confirmed findings, severity, affected files, proposed implementation phases, acceptance criteria (AC-1–AC-9) and five owner decisions (OD-1–OD-5) are in the [investigation report](TASK_SYNC_SESSION_SAFETY_INVESTIGATION.md). **Owner decisions recorded 2026-12-23 (decision D17; checkpoints `7b7fd08` and `09ec946` accepted):** OD-1 authorizes implementation; OD-2 preserves the conflict-resolution `ensureActive` abort-on-close semantics; OD-3 approves Level 3 verification; OD-4 routes `getQueueSummary` through the admission gate; OD-5 approves phased implementation — **Phase 1 ONLY authorized.** **Phase 1 COMPLETE and host-verified 2026-12-23:** `TaskSyncQueueRepository` and `TaskCloudApplyRepository` route every operation through `DatabaseService.runOperation()` with an `isSessionClosing` admission gate wired from the session lifecycle (`TaskSyncSession.open`, `UserSession.initialize`, status provider); 14 new committed regression tests (13 lifecycle/behavior + 1 full sign-out end-to-end); targeted 219/219; full Level 3 regression 1202/1202; analyzer/format/whitespace clean. STOPPED after Phase 1 — Phases 2–5 await owner review. No schema change, no new dependency, no physical testing, no APK, no push. The investigation probe was deleted after use (evidence in `build/qa_c09_probe_admission.log`). |

The 2026-12-15 physical-device feedback investigation (Categories flickering, content displacement, future-date filters, Dashboard masking, Insights retry interaction, plus six proposed improvements) is recorded with a numbered PF-01 through PF-14 implementation plan in [PHYSICAL_FEEDBACK_INVESTIGATION](PHYSICAL_FEEDBACK_INVESTIGATION.md). The owner accepted the plan for planning purposes, recorded the PF-07 date-filter decision (Option A → decision D11), set binding acceptance requirements for all rendering corrections, and authorized **PF-01 only** (host-side APK identity verification completed 2026-12-15; on-device steps pending a connected device). The owner then accepted PF-01 host-side and authorized **PF-02** (Dashboard loading-before-error masking correction) — completed host-side 2026-12-15 at D10 Level 2: error-first ordering, in-flight-guarded read-only Retry, composite-state regression coverage; the shared Riverpod retry policy is unchanged for PF-08. The owner then accepted PF-02 host-side and authorized **PF-03** (Categories refresh displacement and flickering correction, the primary reported symptom) — completed host-side 2026-12-15 at D10 Level 2: a single-slot overlay status banner replaces the seven inline notices (zero layout displacement of the scroll content), per-row `IntrinsicHeight` replaced by a measured `_TwinRow` equalizer (no intrinsic traversals, no fixed heights), nine bounds-capturing stability tests covering all owner scenarios plus dual-session isolation and 2× text. QA-C04 through QA-C07 above are preserved unchanged; no PF item beyond the authorization starts without explicit owner approval. See the [development log](DEVELOPMENT_LOG.md#physical-device-feedback-investigation-2026-12-15) and the [PF-01 entry](DEVELOPMENT_LOG.md#pf-01--apk-identity-verification-and-baseline-preparation-2026-12-15).

Then finalize the proposed UI with the owner, implement only authorized changes, repeat applicable checks and verify a [final APK](QA_ANDROID_9_24.md#physical-qa-candidate) before physical QA.

## Historical milestone index

Use the [development log](DEVELOPMENT_LOG.md) for original evidence. Commit references identify representative changes.

| Milestone or area | Evidence |
|---|---|
| Flutter, dashboard, Tasks MVP and Insights | `aa59e4d`, `c15103c`, `0c2533c`, `2013590` |
| Authentication, offline task sync, incremental sync and bulk actions | `b1dbb28`, `7f819fd`, `7963304`, `574616c` |
| Finance models, money, SQLite v6 and accounts | `1cdc8c3`, `d66dd32`, `72d0008`, `d6a55ad` |
| 9.14 through 9.16 | Account UI, categories and transaction repository. See [9.15](QA_ANDROID_9_15.md) and [9.16](QA_ANDROID_9_16.md) device history. |
| 9.17 through 9.20 | Transaction UI, transfers, recovery (v7) and budgets (v8) |
| 9.21 through 9.23 | Reports, analytics and virtual savings (v9) |
| 9.24.01 through 9.24.03 | Integration `922260d`, performance `0131eac` and host gate `d28cbfd` |
| Subsequent work | [Rendering fixes](RENDERING_STABILITY_AUDIT.md) `d8a2062` and [audit](PRE_REDESIGN_QA_AUDIT.md) `13e7fb0` |

Physical verification for 9.17 onward remains pending.

## Active development milestone

Physical Android verification for 9.17–9.24 is pending at the combined 9.24 gate by explicit authorization. Each numbered sub-step requires host verification and a separate local checkpoint. Earlier device results and checksum limitations remain recorded.

### 9.19 — Transaction Deletion and Recovery

- [x] 9.19.01 — Trash rules and SQLite v7.
- [x] 9.19.02 — Atomic deletion and restoration.
- [x] 9.19.03 — Recently Deleted and transaction history.
- [x] 9.19.04 — Recovery integration and reconciliation.

### 9.20 — Budget Management

- [x] 9.20.01 — Budget periods and SQLite v8.
- [x] 9.20.02 — Exact spending calculations.
- [x] 9.20.03 — Budget dashboard and forms.
- [x] 9.20.04 — Budget reconciliation.

### 9.21 — Financial Reports

- [x] 9.21.01 — Calendar periods and report scope.
- [x] 9.21.02 — Report and statement queries.
- [x] 9.21.03 — Reports and comparisons.
- [x] 9.21.04 — Report reconciliation.

### 9.22 — Spending Analytics

- [x] 9.22.01 — Verified series and drill-down filters.
- [x] 9.22.02 — Accessible charts and details.
- [x] 9.22.03 — Query and refresh verification.

### 9.23 — Financial Goals and Savings

- [x] 9.23.01 — Virtual allocations and SQLite v9.
- [x] 9.23.02 — Goal and contribution lifecycle.
- [x] 9.23.03 — Goals UI and ledger integrity.

### 9.24 — Finance Integration and Performance Audit

- [x] 9.24.01 — Cross-feature integration and migrations.
- [x] 9.24.02 — Performance, security and lifecycle audit.
- [x] 9.24.03 — Host gate and final QA APK.
- [ ] 9.24.04 — Combined physical Android QA and closure.

The implementation checkpoints through 9.24.03 have passed the host gate. The [combined Android checklist](QA_ANDROID_9_24.md) covers 9.17 through 9.24 and maps the earlier pending cases. The final stable milestone checkpoint awaits the physical results. The [rendering stability audit](RENDERING_STABILITY_AUDIT.md) records the corrective host and emulator evidence ahead of 9.24.04.

### 9.18 — Finance Account Transfers

The [original 9.17–9.18 Android checklist](QA_ANDROID_9_18.md) retains its pending case history. See the [9.24 test mapping](QA_ANDROID_9_24.md#mapping-prior-pending-cases) for the current candidate and the [9.18.07 verification history](DEVELOPMENT_LOG.md#91807--final-finance-visual-polish) for the earlier release and host checksum.

- [x] 9.18.01 — Atomic transfer creation.
- [x] 9.18.02 — Balances, history and summaries.
- [x] 9.18.03 — Transfer entry and navigation.
- [x] 9.18.04 — Safe transfer editing.
- [x] 9.18.05 — Integration and parent QA.
- [x] 9.18.06 — Premium Finance UI/UX redesign and financial date validation. Host verification and Android emulator visual review passed. Physical verification remains pending at the combined gate.
- [x] 9.18.07 — Final Finance visual polish. Host verification, emulator capture, and release APK verification passed. Physical verification remains pending at the combined gate.

### 9.17 — Finance Transaction Management UI

- [x] 9.17.01 — History and Navigation.
- [x] 9.17.02 — Add Income and Expense.
- [x] 9.17.03 — Edit Transaction.
- [x] 9.17.04 — Search, Filtering and Pagination.
- [x] 9.17.05 — Live Balances and Summary.
- [x] 9.17.06 — Integration and Parent QA. The implementation, host verification and release APK checks passed. All ten [Android cases](QA_ANDROID_9_17.md) remain pending and are deferred by explicit authorization to the combined 9.17–9.18 parent gate. Implementation checkpoint `570007a2a272a641c3671e644472001c6073bff4` is preserved.

## Completed development milestones

### 9.16 — Finance Transaction Repository

Implement an offline, session-scoped repository for ordinary Income and Expense transactions using SQLite v6. Transaction UI and special transaction operations require separate approval.

- [x] 9.16.01 — SQLite mapping and validation. Verified existing row formats, exact paise and UTC millisecond timestamps.
- [x] 9.16.02 — Atomic creation and editing. Verified eligibility, immutable fields, historical references, duplicate identity and optimistic concurrency in SQLite transactions.
- [x] 9.16.03 — Lookup, filtered history, and pagination. Verified bounded, parameterized queries, stable ordering and v6 index usage.
- [x] 9.16.04 — Derived account balance. Verified exact signed balances from stored rows, including typed unavailable and overflow results.
- [x] 9.16.05 — Session integration and parent host verification. Verified authenticated scoping, persistence and shutdown. The app-wide host gate and release APK verification passed. See the [parent host verification](DEVELOPMENT_LOG.md#91605--session-integration-and-parent-verification).

Milestone 9.16 is functionally complete. The user reported six Android smoke passes and zero failures. Device APK checksum verification remains pending. See the [Android smoke record](QA_ANDROID_9_16.md) and [closure verification](DEVELOPMENT_LOG.md#916--final-milestone-closure).

### 9.15 — Finance Category Management

- [x] 9.15.01 — Category Model Serialization and Validation. See [verification results](DEVELOPMENT_LOG.md#91501--finance-category-model-serialization-and-validation).
- [x] 9.15.02 — Default Category Definitions. Verified the immutable catalog of 8 income and 14 expense categories. The 466-test regression suite passed. See the [catalog and verification results](DEVELOPMENT_LOG.md#91502--default-finance-category-definitions).
- [x] 9.15.03 — Category Repository and CRUD Operations. Verified scoped SQLite reads and writes, duplicate prevention, stale-edit protection, and archive and restore with transaction history. See the [repository contract and verification results](DEVELOPMENT_LOG.md#91503--finance-category-repository-and-crud-operations).
- [x] 9.15.04 — Idempotent Default Category Initialization. Verified the explicit SQLite seeding operation, conflict reporting, concurrency, rollback, and user isolation. See the [initialization contract and verification](DEVELOPMENT_LOG.md#91504--idempotent-default-finance-category-initialization).
- [x] 9.15.05 — Category Business Rules and Data Protection. Verified ordinary transaction category eligibility, version-checked archive and restore, and historical transaction preservation. See the [policy and verification results](DEVELOPMENT_LOG.md#91505--finance-category-business-rules-and-data-protection).
- [x] 9.15.06 — Riverpod Providers and Reactive State. Verified scoped repository injection, immutable category state, committed-write recovery, and protection against stale results. See the [provider contract and verification](DEVELOPMENT_LOG.md#91506--finance-category-riverpod-providers-and-reactive-state).
- [x] 9.15.07 — Authenticated Session Integration. Verified automatic, non-blocking seeding for verified sessions, observable conflicts and retry, category list refresh, and safe shutdown. See the [session integration and verification](DEVELOPMENT_LOG.md#91507--finance-category-authenticated-session-integration).
- [x] 9.15.08 — Premium Categories Screen. Verified live counts and distribution, responsive Grid and List views, independent filters, recovery actions, and navigation from Finance Accounts. See the [screen verification](DEVELOPMENT_LOG.md#91508--premium-finance-categories-screen).
- [x] 9.15.09 — Add Custom Category and Icon Selection. The original Android run reported 18 passed and 1 skipped. Archived-duplicate case TC-09 later passed physically as TC-14 in the combined Android run. See the [QA history](DEVELOPMENT_LOG.md#91509--add-custom-category-and-icon-selection).
- [x] 9.15.10 — Edit Category. Verified the shared form, version-checked editing, and Android Add and Edit coverage. See the [Edit checkpoint](DEVELOPMENT_LOG.md#91510--edit-category) and [combined Android QA](DEVELOPMENT_LOG.md#combined-physical-android-qa).
- [x] 9.15.11 — Archive and Restore Categories. Verified version-checked actions, transaction reference preservation, and all 24 combined Android cases, including the archived-duplicate follow-up. See the [combined Android QA](DEVELOPMENT_LOG.md#combined-physical-android-qa).
- [x] 9.15.12 — Search, Filtering and Navigation. Local search and session navigation passed focused and full host verification. Physical QA is tracked at the 9.15 parent gate.
- [x] 9.15.13 — Automated Integration Tests. Flutter, Python, and isolated Firestore emulator suites passed. See the [host verification](DEVELOPMENT_LOG.md#91513--automated-integration-tests).
- [x] 9.15.14 — Android Verification for the full 9.15 milestone. The release APK passed host verification and all 11 Android cases were reported functionally passed. See the [host and APK results](DEVELOPMENT_LOG.md#91514--parent-milestone-verification) and the [consolidated Android results](QA_ANDROID_9_15.md#reported-android-results).
- [x] 9.15.15 — Final Milestone Closure. The local closure gate passed with 615 Flutter, 28 isolated Firestore emulator, and 2 Python tests. Push requires separate authorization. See the [closure record](DEVELOPMENT_LOG.md#91515--final-milestone-closure).

Milestone 9.15 closed functionally on **2026-12-12**. Online and offline cold startup timing and repeated-navigation memory profiling carry forward to the [future performance audit](#future-application-performance-audit). The earlier 24/24 Android run remains part of the QA history for Steps 9.15.10 and 9.15.11.

### 9.14 — Finance Account Providers, UI & Navigation

Implement the first visible Finance Module using Riverpod, the existing Finance Account Repository and the user-specific SQLite v6 database.

- [x] 9.14.01 — Implement Finance Account repository provider. See [verification results](DEVELOPMENT_LOG.md#91401--finance-account-repository-provider).
- [x] 9.14.02 — Implement reactive account state management using Riverpod. See [verification results](DEVELOPMENT_LOG.md#91402--reactive-finance-account-state).
- [x] 9.14.03 — Integrate Finance providers with the authenticated user session and ensure safe disposal and in-flight operation handling. See [verification results](DEVELOPMENT_LOG.md#91403--finance-session-integration-and-safe-lifecycle).
- [x] 9.14.09 — Add Finance to the bottom navigation and connect the Dashboard Expense quick action to the Finance tab. See [verification results](DEVELOPMENT_LOG.md#91409--finance-navigation-integration).
- [x] 9.14.04 — Implement Finance Accounts screen. See [verification results](DEVELOPMENT_LOG.md#91404--finance-accounts-screen).
- [x] 9.14.04A — Redesign Finance Accounts with compact filled cards, a single-row header and responsive List/Grid views. See [verification results](DEVELOPMENT_LOG.md#91404a--finance-accounts-visual-refinement).
- [x] 9.14.05 — Implement Add Account form. See [verification results](DEVELOPMENT_LOG.md#91405--add-account-form).
- [x] 9.14.05A — Prevent duplicate account identities and future opening dates. See [verification results](DEVELOPMENT_LOG.md#91405a--finance-account-ui-and-validation-improvements).
- [x] 9.14.05B — Redesign and refine Add Account with a branded live preview, responsive account-type tiles, expandable bank details and a keyboard-aware action. See [visual refinement verification](DEVELOPMENT_LOG.md#91405b--add-account-visual-refinement).
- [x] 9.14.06 — Edit active accounts from List and Grid using the shared Finance form, with opening balance protection, stale update detection, and discard confirmation. See [verification and Android review](DEVELOPMENT_LOG.md#91406--edit-finance-account).
- [x] Support savings, current, cash, wallet and other account types.
- [x] Support opening balance and opening balance date selection.
- [x] Support optional bank name and last four account digits.
- [x] Integrate MoneyUtils for precise amount parsing and formatting.
- [x] Display active and archived accounts in the Finance Accounts screen.
- [x] 9.14.07 — Archive and restore accounts from List and Grid with confirmation, transaction history preservation, and active identity conflict checks. See [verification and Android checklist](DEVELOPMENT_LOG.md#91407--finance-account-archive-and-restore).
- [x] Protect the opening balance and opening balance date when transaction history exists.
- [x] 9.14.08 — Display the active-account opening balance and account counts with overflow protection. See [verification results](DEVELOPMENT_LOG.md#91408--opening-balance-summary).
- [x] Implement loading, empty, error and success states.
- [x] Support light and dark themes.
- [x] Prevent duplicate form submissions.
- [x] Add provider, widget and navigation regression tests for the implemented steps.
- [x] 9.14.10 — Automated Finance Integration Tests. See [verification results](DEVELOPMENT_LOG.md#91410--automated-finance-integration-tests).
- [x] 9.14.11 — Final Android Verification. The developer reported 20 of 20 checks passed. See the [Android results](DEVELOPMENT_LOG.md#91411--final-android-verification).
- [x] 9.14.12 — Final Finance Milestone Closure. See the [closure record](DEVELOPMENT_LOG.md#91412--final-finance-milestone-closure).

Milestone 9.14 closed on **2026-12-10**. Acceptance review verified both Finance entry points, the full account lifecycle, accurate opening balance totals, persistence and user isolation. Final host verification passed **445 regression tests** with zero analyzer issues and clean Dart formatting and Git whitespace checks. Step 9.14.10 passed **243 focused tests** and two consecutive **15-test integration and session runs**.

Approved execution order from 9.14.05 onward: **9.14.05 → 9.14.09 → 9.14.05A → 9.14.05B → 9.14.04A → 9.14.08 → 9.14.06 → 9.14.07 → 9.14.10 → 9.14.11 → 9.14.12**. Step 9.14.08 was advanced alongside the Finance Accounts visual refinement. The Add Account visual refinement followed under the existing Step 9.14.05B identifier.

The 2026-12-09 checkpoint passed **437 regression tests** and **235 focused Finance, navigation and session tests**, with zero analyzer issues. The developer reported eight initial Android checks before 9.14.05A and confirmed that all nine Edit Account checks passed. The developer also reported completing Archive and Restore and M-07 Android verification. Individual results for those two checklists were not separately reported. The [development checkpoint](DEVELOPMENT_LOG.md#2026-12-09--development-checkpoint) records the evidence, known limitations and remaining work.

## Planned Task Management enhancements

### M-04 — Task Protection

- [ ] M-04.01 — Implement Task Protection (isProtected property).
- [ ] M-04.02 — Add Protect/Unprotect option with confirmation.
- [ ] M-04.03 — Prevent individual deletion of protected tasks.
- [ ] M-04.04 — Exclude protected tasks from bulk deletion.
- [ ] M-04.05 — Display lock indicator on protected tasks.
- [ ] M-04.06 — Add protected and unprotected task filters.
- [ ] M-04.07 — Migrate SQLite schema for task protection.
- [ ] M-04.08 — Synchronize task protection across devices.
- [ ] M-04.09 — Update Firestore security rules for protected tasks.
- [ ] M-04.10 — Handle offline deletion and protection conflicts.
- [ ] M-04.11 — Implement bulk Protect/Unprotect functionality.
- [ ] M-04.12 — Add automated tests for task protection.

Protection must be enforced at the repository, synchronization and applicable cloud security layers, not only in the UI.

### M-05 — Advanced Bulk Task Import

- [ ] Enhance Bulk Task Import with individual titles, descriptions, priorities and due dates using structured text or CSV.

Preserve the existing atomic bulk task operations and synchronization guarantees.

### M-06 — Advanced Task Sorting and Filtering

- [ ] M-06.01 — Implement configurable task sorting with ascending and descending order.
- [ ] M-06.02 — Add alphabetical task title sorting.
- [ ] M-06.03 — Add priority-based sorting.
- [ ] M-06.04 — Add due date sorting.
- [ ] M-06.05 — Add creation date sorting.
- [ ] M-06.06 — Add completion date sorting.
- [ ] M-06.07 — Implement last modified timestamp and sorting.
- [ ] M-06.08 — Add task status sorting.
- [ ] M-06.09 — Implement manual drag-and-drop task ordering.
- [ ] M-06.10 — Add protected task sorting.
- [ ] M-06.11 — Implement task pinning and pinned-first sorting.
- [ ] M-06.12 — Add specific date and custom date range filtering.
- [ ] M-06.13 — Add advanced weekly, monthly and yearly date filters.
- [ ] M-06.14 — Add creation, completion and modification date filters.
- [ ] M-06.15 — Implement multi-level sorting with secondary sort criteria.
- [ ] M-06.16 — Save user-specific sorting and filtering preferences.
- [ ] M-06.17 — Add reset sorting and filtering options.
- [ ] M-06.18 — Support combined search, sorting and filtering.
- [ ] M-06.19 — Integrate advanced filters with bulk task selection.
- [ ] M-06.20 — Add automated tests for advanced sorting and filtering.

## Application layout compatibility

### M-07 — Application-wide Responsive Layout and Safe Area Fixes

High priority. Due 2026-12-09.

- [x] Audit screen, dialog, and modal sheet inset handling across authentication, the session shell, Home, Tasks, Finance, Insights, and More.
- [x] Keep task status actions and form actions reachable with system bars, cutouts, large text, and the keyboard. Fix confirmed overflow and clipping in Tasks, dialogs, and Insights.
- [x] Add responsive layout standards to `AGENTS.md` and verify the fixes with widget tests, analyzer, and the full regression suite.
- [x] Record developer-reported completion of Android verification. See [M-07 verification results and checklist](DEVELOPMENT_LOG.md#m-07--application-wide-responsive-layout-and-safe-area-fixes).

## Future application performance audit

The following measurements were deferred from the [9.15 Android QA run](QA_ANDROID_9_15.md#reported-android-results):

- [ ] Measure online cold startup from launch after a force-stop to a usable authenticated workspace.
- [ ] Measure offline cold startup under the same conditions with local QA data.
- [ ] Record settled Android process memory before and after repeatedly opening Accounts → Categories → Search → Back. Capture the iteration count, device and build identifiers, and any sustained growth after the final settle period.

The [9.24 emulator audit](FINANCE_PERFORMANCE_9_24.md) records measurements on a disposable emulator. The physical measurements above are still pending in [TC-17 through TC-19](QA_ANDROID_9_24.md).

## Future payment integration and learning milestones

Payment gateway integration and UPI integration are separate learning objectives.

Both were originally recorded under milestone 9.30. Use provisional section labels 9.30-A and 9.30-B to distinguish them while preserving the original substep identifiers.

Do not begin either milestone until explicitly approved.

### 9.30-A — Payment Gateway Integration (Razorpay)

- [ ] 9.30.01 — Learn payment gateway architecture and payment lifecycle.
- [ ] 9.30.02 — Configure Razorpay sandbox account and test API keys.
- [ ] 9.30.03 — Develop secure Node.js payment backend.
- [ ] 9.30.04 — Integrate Razorpay Flutter SDK.
- [ ] 9.30.05 — Implement server-side order creation.
- [ ] 9.30.06 — Handle successful, failed and cancelled payments.
- [ ] 9.30.07 — Implement payment signature verification.
- [ ] 9.30.08 — Implement secure webhooks.
- [ ] 9.30.09 — Prevent duplicate payment processing using idempotency.
- [ ] 9.30.10 — Implement payment history and refund handling.
- [ ] 9.30.11 — Add automated payment integration and security tests.
- [ ] 9.30.12 — Verify sandbox integration and document production requirements.

### 9.30-B — UPI Payment Integration

The [20-item milestone and Level 3 gates](UPI_MILESTONE_9_30_B.md) govern this track. Historical learning checklist below remains intact. Assess role eligibility and bank access first, including the former final research item 9.30.13. The 9.30-A gateway is independent.

- [ ] 9.30.01 — Learn UPI payment architecture and intent mechanism.
- [ ] 9.30.02 — Implement UPI QR code scanner.
- [ ] 9.30.03 — Parse and validate UPI payment QR codes.
- [ ] 9.30.04 — Implement Send Money using UPI ID.
- [ ] 9.30.05 — Implement payment amount and recipient confirmation.
- [ ] 9.30.06 — Detect and launch compatible UPI applications.
- [ ] 9.30.07 — Handle payment responses and application lifecycle.
- [ ] 9.30.08 — Integrate payment records with Finance Module.
- [ ] 9.30.09 — Prevent duplicate payment attempts and expense entries.
- [ ] 9.30.10 — Implement payment status verification and reconciliation.
- [ ] 9.30.11 — Add automated UPI integration and security tests.
- [ ] 9.30.12 — Perform real-device UPI payment testing.
- [ ] 9.30.13 — Research full native UPI integration and PSP bank partnership.

## Payment safety and architectural considerations

- Begin with learning and sandbox environments.
- Never store UPI PINs, OTPs or payment secrets in the Flutter application.
- Keep payment gateway secrets on the secure backend.
- Do not treat unverified client-side payment responses as authoritative proof of payment.
- Prevent duplicate payments and duplicate financial records.
- Distinguish payment initiation, pending, verified success, failure and cancellation.
- Require explicit approval before introducing paid services or production payment processing.
- Research applicable regulatory, provider and partnership requirements before native UPI integration.
- Preserve the existing Python backend. The proposed Node.js payment backend is a future learning requirement, not an approved replacement for the existing backend.

## Roadmap management

- Finance milestones 9.14, 9.15 and 9.16 are functionally complete. The approved 9.17 Finance Transaction Management UI tracks physical verification at its parent gate.
- M-04 Task Protection and the other planned enhancements retain their recorded scope. Their execution order requires user approval.
- Additional recovered requirements may be appended later.
- Do not invent missing historical milestones.
- Update milestone completion status only after actual verification.
- Record implementation results separately in docs/DEVELOPMENT_LOG.md.

See [DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md) for completed work, implementation status, and verification evidence.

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

PF-04–14 implemented for the approved batch. PF-08 retains the default policy. Independent v10 and v11 host gates passed. Keep Step 9.24.04 open until the [combined Android checklist](QA_ANDROID_9_24.md) has device evidence. No automatic publication.

- 9.24.04 A · L2 filter layout. Five Finance chip groups keep stable widths. Income/All frame assertions at 490 and 320 px (2×) went red then green. Host qa-a 60 passed, analysis clean, changed Dart formatted. Device pending. Next B account preview and errors.

- 9.24.04 B · L2 account form. Local preview listeners, no amount fade, revalidate corrected fields and retain normalized duplicate errors. Three red cases now green, qa-b2 add/edit/navigation 62 passed, analysis clean and changed Dart formatted. Device pending. Next C dashboard feedback and balances.

- 9.24.04 C · L2 dashboard. A rejected duplicate could be retried before rebuild and the notifier failure followed Back. Guard unchanged rejected names and keep feedback on its route. Bound notices below scrolling content. Pin even implicit carousel choices by ID. Preserve same-scope totals during missing-value reloads, signal pending balances. Host qa-c2 132 passed, analysis clean, changed Dart formatted. Exact physical flash and reset still need device confirmation. Next D related form/notice audit.

- 9.24.04 D · L2 related presentation audit. Confirmed stale profile/task validation and blocked Categories Refresh. Use field-local revalidation on existing errors and a bounded category status area. No changes to credentials, session lifecycle, repositories or v11. Host qa-d 275 passed, qa-d2 43 passed after brace cleanup and repeat dismissal coverage. Changed Dart formatted, analysis clean. Physical pending. Next Level 3 release verification.

- 9.24.04 · 2026-12-18 · D10 Level 3 release candidate c3ab6e9bb176761280d61d8f31df18be1424fd21. Full Flutter 811 passed including SQLite integration. Targeted reconciliation 1, benchmark 3, Firestore emulator 28 and Python 2 passed. Analysis clean, lib/test format verification 259 files unchanged, Git whitespace clean. Local QA only. Owner Android retesting pending using QA_ANDROID_9_24.md. PF-13/14 physical checks deferred.

NG-131/132 host release gate passed on 5ec4a20 (Flutter 3.47.5, Dart 3.13.4). Full Flutter including SQLite 812/812, Finance benchmark 3/3, Python 2/2, demo Firestore emulator 28/28, static analysis clean, format lib/test 259 unchanged, Git whitespace clean. One release APK built, copied, package, SHA-256, v2 signer and zipalign verified; see [combined device checklist](QA_ANDROID_9_24.md). Digest BA0AF33988D76EDBFEDCACBDEE0FA4BB51C52926B8F434F854F377F91FA3B579. Gradle 8.14.0 and AGP 8.11.1 support warnings. Signer differs from historical c3ab6e9. No device attached. No physical passes or stable closure. Next verify installed identity and execute combined physical QA on a compatible device. After gate clearance, begin authorized transient AT review pilot with PhonePe, Google Pay India and YONO SBI in order. Keep AT-06 pending the post-pilot consolidated proposal.

AT-02–05/07–09 review-only pilot host gate passed on 2026-12-21 (resumed from 4d8fda9, D10 Level 3). Parser fixtures 90/90, pilot focused 5/5, session/security regression 39/39, full Flutter 817/817 (812 baseline + 5 pilot tests), analyzer clean, format 262 files unchanged, whitespace clean, Android manifest/Kotlin/Java compile successful with fail-closed empty publisher certificate pins. No storage, ledger writes, SMS, content logging or new permissions; no APK at this stage. Implemented: host-verified. Physical: pending — sources PhonePe, Google Pay India and YONO SBI remain unqualified until consented device trials (AT-P1–P7 in the combined checklist) and owner-supplied verified certificate digests. NG-132 signer blocker and the deferred physical gate stand; step 9.24.04 open. AT-06 durable recording remains pending a separate owner-approved proposal. See [pilot status](AUTOMATIC_TRANSACTION_DETECTION.md#pilot-implementation-status--2026-12-21-host-verified).

AT Phase A host-gap closure + AT-06 proposal, 2026-12-21 (D10 Level 3, from checkpoint 29c38e2). Owner accepted the review-only pilot baseline and approved host-side gap closure plus proposal-only AT-06 work. Added explicit dark-theme widget coverage, accessibility-semantics and review-action reachability checks, bounded queue and inbox overflow verification, fail-closed certificate-pin host fixtures (pin comparison extracted to ReviewAlertParser.pinTrusted; behavior unchanged) and strengthened lifecycle, revocation and duplicate-detection coverage. Host gates: parser fixtures 98/98, pilot focused 16/16, full Level 3 Flutter 828/828, analyzer clean, format 262 files unchanged, whitespace clean, Android compile successful with pins verified empty. Review-only behavior unchanged; no storage, ledger writes, SMS or schema change (v11 stands). AT-06 durable inbox and recording architecture prepared as a proposal only (decision D12, Proposed; AT06_RECORDING_PROPOSAL.md) - no implementation or migration authorized. NG-132 remains blocked; step 9.24.04 open; physical qualification pending. See [Phase A status](AUTOMATIC_TRANSACTION_DETECTION.md#phase-a-host-gap-closure--2026-12-21-host-verified).

AT-06 D12 refinement, 2026-12-21 (documentation-only). Owner accepted 54d2b6c as the pilot baseline and approved six D12 decisions in principle (30/90-day retention; downgrade refusal, never delete/recreate; SHA-256 delivery key subject to replay verification; explicitly user-confirmed recording; unattended posting out of scope; backup exclusion subject to feasibility). The AT-06 proposal was refined against source-verified facts: soft-delete-only ledger reconciliation (derived trashed/edited states replace the FK-hook design), behavior-preserving insertInTransaction extraction for atomic recording (sqflite's lock is non-reentrant), tombstone dedup guard (120-day TTL proposed), notification-key-reuse handling, refund reference requirement (schema CHECK), own-account transfer handling, backup feasibility finding (table-level exclusion infeasible; accept-inclusion recommended vs separate review DB), verified no-encryption state, trusted-origin vs verified-settlement distinction, populated-v11 migration tests, refined Level 3 criteria. D12 remains conditionally approved; implementation awaits final authorization plus the backup-option and tombstone-policy decisions. No code, schema, APK or push. See [refined proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 1, 2026-12-21 (D10 Level 3; controlled host-side implementation authorized by the final D12 owner decisions). Additive schema v11-to-v12 migration implemented: FinanceSchema.addReviewInbox creates review_inbox, review_account_map and review_dedup_tombstones with indexes via the established staged-upgrade pattern; _databaseVersion 11 -> 12; downgrade refusal unchanged. Verified with 11 new SQLite-backed migration tests (populated v11 fixtures, byte-identical legacy data, failure rollback + retry, downgrade safety, repeated opens, per-user isolation, constraint suites) plus 20 version-assertion updates in existing tests. Host gates: focused 96/96, full Level 3 839/839, analyzer/format/whitespace clean, Finance benchmark 3/3 on v12. No ingestion code or notification activation; installed application remains v11; no APK or push. Next: sub-step 2 (insertInTransaction extraction) after this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 2, 2026-12-21 (D10 Level 3; owner accepted checkpoint f4e0879 and authorized the extraction). Behavior-preserving insertInTransaction extraction implemented: createTransaction keeps its public API and delegates to the new public insertInTransaction(Transaction, FinanceTransaction) containing the former transaction body verbatim; no nested transaction; exceptions propagate to the caller's transaction; no duplicated validation. Verified with 11 new SQLite-backed composition tests (caller-owned commit, rollback after ledger insertion, validation without partial writes, concurrent serialization, public-API byte parity, all six ledger types, refund/reversal reference integrity, transfer/balance consistency, session-close drain, no-deadlock guard, per-user isolation). Owner-authorized AGENTS.md section 5 schema-version correction applied (source v12 / installation v11 / device migration pending approved release). Host gates: focused 74/74, full Level 3 850/850 (839 + 11), analyzer/format/whitespace clean, Finance benchmark 3/3 with query plans byte-identical to sub-step 1. Finding for sub-step 3 recorded (proposal section 17 item 5): no public creation path exists for refund/reversal/adjustment types. No further schema changes; no ingestion code; installed application remains v11; no APK or push. Next: sub-step 3 (durable repository) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 3 Phase 3A: financial correction foundation, 2026-12-21 (D10 Level 3; owner accepted checkpoint 9d3370b and authorized continuing through sub-step 3; owner decision resolving proposal section 17 item 5: dedicated type-specific creation paths — not an expanded createTransaction; balance adjustments remain explicit manual corrections; transfer-related refunds stay review-only). Implemented createRefund/createReversal + public insertCorrectionInTransaction + newRefundDraft/newReversalDraft in FinanceTransactionRepository: type pinning, idempotent retries, live ordinary original in the required direction (transfer/adjustment/correction originals ineligible — chains impossible), original account/category identity, shared eligibility via a behavior-preserving optional categoryType parameter, opening/future-date rules, cumulative cap at the original amount via index-backed in-transaction SUM with BigInt arithmetic (atomic under SQLite writer serialization), three new issue values (all presentation switches wildcard-safe). Reporting/balance semantics preserved (corrections unsupported in reports; readLedgerBalance fail-closed — balance-unavailable consequence registered for a future approved correction-aware task). Verified with 18 new SQLite-backed tests (happy paths, partials to exact headroom, concurrent over-cap race — exactly one commits, eligibility/direction/account/category/date rules, deleted/restored originals, retry idempotency, immutability, type pinning incl. the adjustment boundary, caller-transaction composition with full rollback, reporting/balance preservation, unchanged public paths). Host gates: focused 18/18, full Level 3 868/868 (850 + 18), analyzer/format/whitespace clean, Finance benchmark 3/3 on a clean re-run (first run a transient truncated host failure; 100k medians consistent with sub-step 2; query plans unchanged). No schema changes; no ingestion code; installed application remains v11; no APK or push. Next: Phase 3B (durable review inbox repository), then the sub-step 3 gates and consolidated report. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 3 Phase 3B: durable review inbox repository, 2026-12-21 (D10 Level 3; financial integrity path; owner authorized continuing through sub-step 3; no production wiring — sub-step 4; no native/ingestion changes). Implemented the pure-Dart SHA-256 utility with NIST vector tests, the behavior-preserving insertTransferInTransaction extraction (createTransfer delegates; boundary type-pin added; 13 composition tests), the review models (fail-closed ReviewAdmission contract, ReviewRecording, ReviewInboxEntry with derived link states, ReviewInboxError) and ReviewInboxRepository: idempotent admission by delivery identity + content fingerprint (tombstone-first duplicate protection, times-only re-post updates, key-reuse extended identities, mapping revalidation, same-source reference matching), cross-source rules (never auto-merge; explicit link re-verifies the exact join; internal-transfer patterns force review and block ordinary recording), claim-first single-transaction user-confirmed recording (action-pinned type dispatch; guarded claim; ledger insert through the validated transaction-aware paths in the same transaction; link; any failure rolls back the claim), derived trashed/restored/edited link states, mapping guards, correction candidates (7-day default window + manual range via getHistory delegation), bounded 30/90/120-day retention sweep with atomic tombstones, and normal vs complete purge variants (ledger never touched). Verified with 69 new SQLite-backed tests (review repository 47, transfer composition 13, SHA-256 vectors 9). Two documented interpretations flagged for owner review in the proposal (restore-round-trip over-warning; extended identity derived from the stored delivery identity). Host gates: targeted 98/98, full Level 3 937/937 (868 + 69), analyzer/format/whitespace clean, Finance benchmark 3/3 with query plans unchanged. No schema changes (v12 stands); no ingestion code; installed application remains v11; no APK or push. Next: sub-step 4 (feature-gated production wiring) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 3 Phase 3C: correction-aware financial integrity, 2026-12-21 (D10 Level 3; financial integrity path; owner accepted checkpoints `48ecda3` (3A) and `1e2be5f` (3B), accepted the two flagged 3B interpretations and directed this prerequisite task before sub-step 4 wiring; decision D13; no schema changes, no new dependencies, no production wiring). Event-period (as-recorded) correction semantics implemented across every Finance calculation path: `readLedgerBalance` nets refunds (+) and reversals (-); summary/history type sets and explicit filters include corrections with an `abs() <= maxAbsPaise`-bounded netting accumulator; reports net income/expense/category subtotals with the closing identity preserved; budget progress nets refunds per category/month with a zero clamp (exact nets stay visible); analytics clamps identically. Corrections became soft-deletable/restorable with fail-closed re-validation (`_requireCorrectionRestorable`: live original in the required direction, archived-tolerant eligibility, opening-date rule, cumulative-headroom re-check) and a headroom liveness fix (`deleted_at_ms IS NULL` — trashed corrections free headroom; unreachable via the 3A public API, so no reachable pre-3C behavior changes). Balance adjustments remain fail-closed everywhere (balanceUnavailable / unsupportedType / unsupportedEntries; not deletable/editable/creatable). SHA-256 security review completed: multi-block padding-boundary vectors (119/128/1000/10000 bytes), Unicode known answers and long inputs, all cross-verified against host `Get-FileHash`; byte-exact no-normalization contract documented for the sub-step 6 native derivation; `crypto` library recommendation recorded without adding a dependency. Verified with 19 new SQLite-backed correction-aware calculation tests plus 3 new SHA-256 vectors; existing assertions updated only where the owner's direction supersedes 3A correction-exclusion behavior (repository loop, correction semantics/immutability, budget monthly progress, insert-composition six types). Host gates: full Level 3 regression 959/959 (937 + 22), analyzer clean, whole-tree format 274 files 0 changed, whitespace clean, Finance benchmark 3/3 with correction fixtures (100k seed: 623 refunds + 208 reversals; 100k medians: balances 486.1ms, budget 16.5ms, report 541.1ms, analytics 509.7ms; SELECT counts and query plans unchanged). Installed application remains v11; no APK or push. Next: sub-step 4 (feature-gated production wiring) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 4: feature-gated production wiring, 2026-12-22 (D10 Level 3 per owner instruction — financial integration path + session lifecycle + shared session initialization; owner accepted checkpoint `8741001` as the 3C baseline and authorized sub-step 4 ONLY; D12/D13 binding; no schema changes, no new dependencies, no native changes, no ingestion activation). Session-scoped integration of the durable review inbox implemented: `reviewInboxFeatureEnabledProvider` (default false — the review-only transient pilot stays the production behavior), `reviewInboxClockProvider` (injectable), session-scoped `reviewInboxRepositoryProvider`, and `ReviewInboxController` (Notifier) with an enforced gate chain (feature → explicit session-memory consent → notification access for admission only → session validity via `ref.mounted` + lifecycle), bounded newest-first load, account mapping/removal, duplicate and correction candidates, ignore/return-to-review/explicit re-review, user-confirmed recording with a controller-wide in-flight guard, alreadyRecorded reload+rethrow, and post-commit Finance refresh ONLY after successful commits (`refreshFinanceAfterRecordedTransaction`, the Ref twin of `refreshAfterTransactionRecovery`; the WidgetRef original untouched), `FinanceLedgerRevision.recordChange` extended so `expenseRefund` bumps the expenses revision (budget consumers refresh for refunds per D13 — independently confirmed by a totals-consumer audit that found no negative-total or unavailable-as-zero masking anywhere in the presentation layer), startup/at-most-once-daily bounded retention scheduling (`UserSession.initialize` unawaited `startSession` hook — no-op while the gate is disabled; capped catch-up of 10 passes × 200 rows/class; single in-flight sweep; failures caught, logged via AppLogger and surfaced in state, never blocking unrelated Finance; cross-restart guard limitation documented), and both purge variants (ledger never touched; privacy purge not consent-gated). Synthetic previews never enter durable storage (fail-closed admission rejects UUIDv3-style keys; pilot and repository share no admission path); the UUIDv3-to-SHA-256 delivery-contract incompatibility stays fail-closed until sub-step 6. Verified with 46 new tests: `review_inbox_controller_test.dart` 40 (feature gate default-off, consent/access gates, fail-closed admission, bounded load, mapping, candidates, transitions, all five recording dispatches, concurrent protection, rollback, retry/alreadyRecorded, retention scheduling incl. daily guard + backlog cap + tombstone lifecycle + failure isolation, purge, session scope/isolation/disposal, pilot compatibility) and `review_inbox_session_integration_test.dart` 6 (real `UserSession`: startup-hook inertness, sign-out drain of admission/recording with rejection, user-switch isolation + persistence, disposal during in-flight recording, Finance provider refresh in the live session database). Host gates: full Level 3 regression 1005/1005 (959 + 46), analyzer clean, whole-tree format 278 files unchanged, `git diff --check` clean, Finance benchmark 3/3 (100k medians: balances 465.0ms, budget 15.0ms, report 511.5ms, analytics 515.4ms — no regression), Python backend 2/2; Firestore emulator N/A (rules/sync contracts untouched). Installed application remains v11; no APK or push. Next: sub-step 5 (recording UI) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 5: recording UI and review experience, 2026-12-22 (D10 Level 3 per owner instruction — this UI exposes financial recording, correction, retention and privacy operations; owner accepted checkpoint `97cf415` as the sub-step 4 baseline and authorized sub-step 5 ONLY per proposal section 16 item 5, superseding the proposal's original Level 2 classification; D12/D13 binding; no schema changes, no new dependencies, no native changes, no ingestion activation). Session-scoped recording UI implemented on the existing design system: `review_action_presentation.dart` (action classes, labels, tones, signed amounts and shared operator-facing issue mappers for the eight parser actions, fail-safe null outside the allowlist); `review_recording_sheet.dart` (modal confirmation sheet — five recording flows: ordinary income/expense with account unique-suffix suggestion, eligible-category dropdown and D11 completed-date picker with the account opening floor; transfer with a distinct destination; refund/reversal with correction original selection — 7-day default window + manual older search, original amount / existing corrections / remaining headroom display, fully-corrected and partial-headroom blocks, pinned original account and category per the repository rules — plus a financial-impact preview that never shows unavailable values as genuine zero, two-typed error mapping, terminal-state handling and an in-flight guard; recording ONLY via the explicit Confirm & record action, never on open/review/dismiss); `review_inbox_screen.dart` (feature-gated inert disabled surface with NO activation path; enabled bounded newest-first list sorted by event time with admission tie-break, event-day headers, status/source/account filters, entry cards with masked account, §12.1 'Detected — not verified as settled' wording, explicit duplicate-link and trashed/edited annotations; per-status actions — review & record, ignore, possible duplicates never auto-merged with explicit `linkMatched`, map account, return to review, explicit re-review with a dialog explaining the linked ledger transaction is NOT deleted — in-flight banner, loading/empty/error/retry states; settings/consent/privacy sheet: feature status, session-memory consent toggle, read-only notification-access status, account-mapping removal behind confirmation, retention info 30/90/120 days + force run + last outcome, and the two distinct purge confirmations — ledger untouched by both). Finance-hub tools-menu navigation entry. Additive enablers with no semantic changes: `ReviewInboxRepository.getAccountMappings()`/`removeAccountMappingFor()`, `FinanceTransactionRepository.getCorrectionAppliedPaise()` (shared `_sumCorrectionPaise` helper — behavior-preserving), controller `linkMatched`/`removeMapping` (consent-gated) + `accountMappings()` (feature-gated read, no consent). 'Expense refund' (+) / 'Income reversal' (−) correction labels on the transactions and Recently Deleted screens (never presented as ordinary income/expense); analytics all-negative (refund-net) distribution bar denominator switched to the largest magnitude (abs-fold; purely visual — exact nets still displayed, negatives error-colored; regression-pinned). Deliberate limitation: type FILTER chips not extended (PF-03 chip-geometry stability tests pin that group; corrections remain visible in the default list). Two library bugs caught and fixed by the new tests: the consent SwitchListTile ink-visibility assertion (transparent Material wrap) and `_lockedOriginalFields` reading the category notifier with `ref.read` instead of `ref.watch`. UI-side consent pre-checks give actionable refusal messages; controller gates remain authoritative. Verified with 44 new tests (5 enablers: headroom read, mapping read/delete ×2, controller consent-gating/link ×2; 39 widget: `review_inbox_screen_test.dart` 32 — gate inertness, load/retry states, grouping, all labels/annotations, filters, all operator actions, all five sheet flows incl. preview/validation/headroom/terminal/double-tap, settings/consent/privacy confirmations, and AGENTS section 16 responsive/accessibility — plus `finance_analytics_screen_test.dart` 3, `finance_trashed_transactions_screen_test.dart` 3 and 1 appended transactions test). Host gates: full Level 3 regression 1049/1049 (1005 + 44), analyzer clean, changed files formatted + whole-tree 284 files 0 changed, post-format re-verification 157/157, `git diff --check` clean, Finance benchmark 3/3 without regression, Python 2/2; Firestore emulator N/A (rules/sync contracts untouched). Durable recording stays disabled by default with no production activation path; the transient pilot is untouched; the UUIDv3-to-SHA-256 delivery-contract incompatibility stays fail-closed until sub-step 6 (native listener untouched). The report closing-balance overflow policy inconsistency is documented with an approval request — NOT implemented (never silently change accounting policy). Installed application remains v11; no APK or push. Next: sub-step 6 (native delivery-key refinement) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 6: native delivery identity refinement + report overflow consistency, 2026-12-22 (D10 Level 3 per D14 — owner accepted checkpoint `4b59a32` as the completed host-verified sub-step 5 baseline, authorized sub-step 6 ONLY, and approved the documented report closing-balance overflow correction as a separate financial integrity task (Phase 6A); continue through both phases without repeated approval while all gates pass and scope holds; one consolidated section 13.1 report; sub-step 7 must not begin until sub-step 6 is reviewed; D12/D13 binding; no schema changes (v12 stands), no new dependencies, no production or real-source activation, certificate pins remain empty, PhonePe/Google Pay India/YONO SBI remain UNQUALIFIED, no SMS, no unattended posting, no raw notification persistence/logging, no APK, no push). Phase 6A (checkpoint `fb82d9e`, 7 files +575/−11): `FinanceReportRepository` derived openings/closings now follow the same supported-range policy as `getSummary`/`readLedgerBalance` — exact BigInt arithmetic first, then `abs() <= maxAbsPaise` on the derived value; overflow fails closed to null (the existing Unavailable path), never a genuine zero, never clamped, truncated or wrapped; the running accumulator stays exact, so a period whose balance passes beyond the range mid-stream and returns keeps valid derived values; the report reconciliation note is now cause-accurate (legacy entries vs amount range); one disjoint-period test that pinned the old unbounded behaviour was updated to the approved semantics with its exact flow-total assertions preserved. Residual finding recorded for owner review (NOT implemented — needs a model nullability decision): report FLOW totals and category subtotals are non-null exact BigInts and unbounded; bounding them would ripple into analytics accumulation and comparison arithmetic. Phase 6B: new pure-Java `ReviewDeliveryKeys` implements the §6.1 versioned contract `hex(SHA-256("life-saarthi-review-v1" U+0000 source U+0000 notification_key))` — byte-exact UTF-8, no Unicode normalization, exactly 64 lowercase hex, source-scoped, version-tagged, deterministic pure function (no in-memory state), fail-closed on null inputs; `ReviewNotificationListener` replaces the UUIDv3/MD5 derivation (the raw key/tag still never cross the boundary; the preview keeps the non-hex `synthetic-N` marker — synthetic exclusion stays defense-in-depth). Native fixture runner extended 98 → 129 checks (six shared vectors incl. Unicode and empty key, 64-lowercase-hex shape, in-JVM determinism, raw-key absence, pairwise distinctness, explicit source/key scoping, null rejection, parser map purity, extended-identity constant) and executed in two separate JVM invocations with byte-identical stdout — the §6.1 replay requirement at host level; physical process-death verification remains pending and is never claimed from host fixtures. Dart interop suite (8 tests) asserts the same platform-computed constants against the pure-Dart `Sha256Utils` — genuine cross-implementation interop, not circular — plus UTF-8 byte-exactness without normalization, NUL-separator determinism for odd keys, and the §6.3 extended-identity formula pin (fingerprint-sensitive). Documented limitation: Android notification-key stability is a platform property — keys are stable for a posted notification's lifetime, but the platform gives no guarantee across publisher app updates/reinstalls or notification reposts; the extended identity (content fingerprint) covers key reuse and the drain-time source/trust/generation filters bound residual risk. Host gates: Phase 6A full Level 3 regression 1059/1059; Phase 6B targeted 176/176, full Level 3 regression 1067/1067 (1059 + 8 interop), analyzer clean, whole-tree format 286 files 0 changed, `git diff --check` clean, Android `:app:processDebugManifest :app:compileDebugKotlin :app:compileDebugJavaWithJavac` BUILD SUCCESSFUL with the compile tasks executing on the changed files and BuildConfig pins re-verified empty (fail closed), Finance benchmark 3/3 for both phases (100k medians 441.7/15.8/481.6/497.7 ms then 477.1/15.1/556.2/528.1 ms — host-noise range; SELECT counts unchanged 2/1/4/2/2/3), Python 2/2; Firestore N/A (rules/sync untouched). Installed application remains v11; NG-132 blocked; step 9.24.04 open. Next: sub-step 7 (consolidated host gate + physical checklist additions) only after owner review of this checkpoint. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 sub-step 7: consolidated host gate + physical checklist additions, 2026-12-22 (D10 Level 3; owner accepted checkpoint `0fc3189` as the completed host-verified sub-step 6 baseline and authorized sub-step 7 ONLY per proposal section 16 item 7; explicit constraints: no repetition of sub-step 6 work, NO physical Android testing, NO APK, NO production activation, NO push; documentation-only sub-step — zero application-code, test, native or schema changes). Criteria coverage audit written as proposal section 19: all 16 Level 3 acceptance criteria mapped to host-verified evidence with physical residuals explicitly PENDING and cross-referenced; criterion 5's randomized-injection wording recorded honestly as deterministic boundary-targeted injections at every state-mutating boundary; criterion 11 cites the Phase 3C dependent-guard coverage. Physical checklist extended: `QA_ANDROID_9_24.md` gains seven mandatory preconditions and PENDING cases AT-D1–AT-D7 (ordered real-delivery trials PhonePe → Google Pay India → YONO SBI with re-post/reused-key scenarios; durable lifecycle and listener reconnection; process death mid-recording; battery/intake overhead; recording-surface layout and accessibility; Option A backup/restore verification on API 24 + API 31+ as the production-gate condition; optional retention/tombstone timeline confirmation). Consolidated host gate — all nine legs passed serially: native fixtures 129/129 with two-JVM byte-identical stdout (SHA-256 `399D9BD9...46E`; constants match the accepted Phase 6B vectors); full Level 3 regression 1067/1067 (exact baseline); analyzer clean; whole-tree format 286 files 0 changed; `git diff --check` clean (the check caught and drove the fix of one blank-line-at-EOF finding in the extended checklist); Android compile BUILD SUCCESSFUL (app Kotlin/Java tasks UP-TO-DATE — expected for a documentation-only sub-step; BuildConfig pins re-verified empty); Finance benchmark 3/3 (100k medians 495.8/16.5/514.1/511.2 ms; SELECT counts unchanged 2/1/4/2/2/3); Python 2/2; Firestore N/A (zero sync/rules changes in the 38-file unpushed range; rules untouched since `b1dbb28`; toolchain absent). Criterion 15 satisfied; criterion 16 fully PENDING — sources UNQUALIFIED; durable recording disabled by default; no production or real-source activation. No new decision entry (no architectural decision). Installed application remains v11; no APK; no push. Next: owner review of this checkpoint; the AT-06 roadmap then awaits the NG-132-compatible QA build, owner-supplied verified certificate digests and the consented physical trials AT-D1–AT-D7 before any production activation. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 final acceptance closure, 2026-12-22 (D10 Level 3 — financial integrity verification path; owner accepted checkpoint `43d14bc` as the completed AT-06 sub-step 7 baseline and authorized this narrowly scoped closure: (1) criterion 5 — complete the ORIGINAL acceptance requirement without waiver or reinterpretation; (2) aggregate financial totals decision D15; (3) documentation hygiene for CURRENT_STATE.md L292–295; (4) final verification against the 1067-test baseline; no physical Android testing, no APK, no production activation, no real-source activation, no unverified pins, no SMS/unattended posting, no new dependencies, no schema changes, no push; preserve the unrelated working-tree change; NG-132 BLOCKED; 9.24.04 OPEN; criterion 16 PENDING; stop after closure). **Criterion 5 implemented in full**: new `review_inbox_failure_injection_test.dart` (121 tests) — 120 reproducible seeded randomized failure-injection trials (seeds `Random(20261222 + i)`, owner minimum 100 satisfied), each an isolated test database, each injecting a TEST-ONLY TEMP-trigger RAISE(ABORT) at the seeded boundary of `recordConfirmed`'s single transaction (claim UPDATE / ledger INSERT / link UPDATE) across all five supported recording types (expense/income/refund/reversal/transfer), each verifying at exact integer paise: complete atomic rollback; no orphaned ledger transactions; no inconsistent inbox status; no duplicate financial recording; unchanged balances after the failed recording; successful retry after the recoverable failure; idempotency after database reopen (`alreadyRecorded` + admission replay); exact refund/reversal headroom preservation. Executed distribution pinned in the summary test and verified: by type expense 18 / income 33 / refund 26 / reversal 22 / transfer 21; by boundary claim 42 / ledger 47 / link 31; all 15 type × boundary combinations covered (minimum 5 each). The existing deterministic boundary-targeted tests are preserved untouched; NO production fault-injection behavior exists. **Decision D15 registered**: report FLOW totals and category subtotals PRESERVE their existing exact unbounded BigInt contract; no nullable aggregate models; no additional financial range restrictions; the broader aggregate precision and formatting review registered as future task QA-C08 (investigation/planning only). **Documentation hygiene**: the CURRENT_STATE.md L292–295 artifacts are U+FFFD replacement characters present since the introducing commit `d2652d8` (the only commit containing the text — verified via `git log --all -S`; no stash, no other refs); the original characters exist nowhere in the repository; the file's conventions (11/11 sibling recovery-note headings, 7/8 sibling D10 lines use em dash) suggest an em dash but inference is not byte-level certainty — per the owner's instruction the lines are LEFT UNCHANGED and the limitation documented (the markers remain as honest historical evidence). Host gates (all passed, serial, against the exact committable source): targeted failure-injection suite 121/121 (run 1; the first exploratory run failed 73 tests on a bug in the new test's own unconditional headroom assertion — a harness bug fixed with a null guard before evidence, recorded honestly); full Level 3 regression 1188/1188 (first run + definitive final-source re-run; 1067 baseline + 121); analyzer clean (after fixing 12 style findings in the new file — lowerCamelCase renames, unnecessary-`!` and brace removals; no pre-existing file touched); whole-tree format 287 files 0 changed; `git diff --check` clean; native fixtures 129/129 two-JVM byte-identical (unchanged contract hash `399D9BD9...46E`); Android compile BUILD SUCCESSFUL (native tasks UP-TO-DATE — zero native changes; BuildConfig pins re-verified empty); Finance benchmark 3/3 (100k medians 446.6/15.3/484.3/492.9 ms; SELECT counts unchanged 2/1/4/2/2/3; query plans identical); Python 2/2; Firestore N/A (zero sync/rules changes in the range; rules untouched since `b1dbb28`; toolchain absent). Criterion 5 host requirement now COMPLETE with actual evidence; criterion 15 re-verified; criterion 16 remains fully PENDING. Installed application remains v11; no APK; no push. Next: owner review of the closure checkpoint; STOP — do not begin another roadmap feature automatically. See [approved proposal](AT06_RECORDING_PROPOSAL.md).

AT-06 final host closure — owner acceptance, 2026-12-23. The owner accepted checkpoint `878d14f` as the final AT-06 host implementation and acceptance closure and accepted the recorded host evidence: 1188/1188 Flutter Level 3 regression; 129/129 native fixture checks (two-JVM byte-identical); 120 reproducible seeded randomized failure-injection trials covering all 15 transaction-type × failure-boundary combinations; criterion 5 completed without waiver; criterion 15 verified; decision D15 accepted (exact BigInt flow totals preserved; no nullable aggregate models; no additional range restrictions); QA-C08 registered as a separate future task; the historical CURRENT_STATE encoding limitation accepted without further changes. AT-06 development is STOPPED here — no further AT-06 or roadmap feature work without explicit owner authorization. Criterion 16 physical verification remains PENDING (AT-D1–AT-D7); NG-132 remains BLOCKED; step 9.24.04 remains OPEN; PhonePe/Google Pay India/YONO SBI remain UNQUALIFIED; durable recording stays disabled by default; certificate pins remain empty; the installed application remains v11 (source schema v12); no APK, no production activation, no source activation, no push. The developer's subsequent commit `ddfdd39` carried the pending CURRENT_STATE reconciliation lines and the preserved unrelated `finance_account_integration_test.dart` change (UTF-8 BOM + import reorder; no behavior change) — re-verified at this acceptance: changed-file format check clean (BOM preserved), `flutter analyze --no-pub` No issues found, and the changed integration suite 14/14 passed. All existing checkpoints preserved; the acceptance session pushed nothing — origin/main already contained every commit through `ddfdd39` before it (push recorded 2026-12-22 18:13:34 +0530), and only the new documentation checkpoint is local. Next: owner selects from the remaining task register — independent of NG-132: corrective tasks QA-C04–QA-C08, D09, M-04/05/06, 9.30-A (explicit approval required), proposed registrations for the five sibling Tasks runOperation bypass components and the database-encryption security task, FM/NG future registers; NG-132/device-gated (not independent): 9.24.04 physical QA, AT-D1–AT-D7, AT-P1–AT-P7, source qualification, durable-recording activation, v11→v12 device migration; 9.30-B is sequenced after the combined physical gate by its own register; no task begins without explicit authorization. See the acceptance recovery note in [current state](CURRENT_STATE.md).
