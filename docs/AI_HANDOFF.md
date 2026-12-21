# Life Saarthi developer handoff

The owner accepts the NG-132 signer blocker and defers physical Android QA until the compatible signing identity is available. Step 9.24.04 stays open. AT-02 through AT-05 and applicable AT-07 through AT-09 may proceed now as a local, review-only pilot. PhonePe, Google Pay India and YONO SBI remain unqualified until consented physical trials. Preserve the installation, schema v11 and manual Finance ledger. SMS, automatic posting and durable inbox storage require separate approval.

Life Saarthi is an offline-first personal life manager growing toward a LifeOS. The 2027 résumé goal is production-quality engineering demonstrated through recoverable data, accessible workflows, measured performance, reproducible tests and explainable decisions. Production readiness still requires release and device evidence.

Start with [repository policy](../AGENTS.md), [working state](CURRENT_STATE.md) and [decision status](DECISIONS.md). Use [roadmap](ROADMAP.md) for scope, [development log](DEVELOPMENT_LOG.md) and Git for chronology, [coverage matrix](TEST_COVERAGE_MATRIX.md) for gaps and [Android checklist](QA_ANDROID_9_24.md) for physical results. The [app README](../life_saarthi_app/README.md) is introductory. The [root README](../README.md) covers initial setup. Verify the checkout before relying on any snapshot. A new workstation needs the repository including local checkpoints or an authorized transfer of them.

## Source tour

Paths below start in [life_saarthi_app/lib](../life_saarthi_app/lib). See [pubspec](../life_saarthi_app/pubspec.yaml) for SDK and dependencies. Trace screens through Riverpod providers to repositories and tests under [test](../life_saarthi_app/test).

- [main.dart](../life_saarthi_app/lib/main.dart) configures Firebase with Firestore persistence disabled. [AuthGate](../life_saarthi_app/lib/features/auth/presentation/widgets/auth_gate.dart) handles entry. Auth includes registration, login, verification and password reset.
- [UserSession](../life_saarthi_app/lib/core/session/user_session.dart) owns a user-specific Riverpod ProviderContainer, database and Tasks sync resources. Obtain [databaseProvider](../life_saarthi_app/lib/core/providers/database_provider.dart) in that scope. Closing retires work, stops sync, waits for controllers and scheduler, disposes the container and closes [DatabaseService](../life_saarthi_app/lib/core/services/database_service.dart). Use runOperation for sqflite reads and writes. Reject new operations during close, drain accepted ones and guard async publication independently.
- [AppShell](../life_saarthi_app/lib/app/app_shell.dart) uses NavigationBar and IndexedStack. Visited tabs retain state within the session. Home presents the dashboard and clock. More exposes local storage information and sign-out.
- [Tasks](../life_saarthi_app/lib/features/tasks) covers CRUD, completion, bulk work, details, conflicts and retries. SQLite is authoritative. Preserve atomic local changes and outbox entries, revision checks, delta sync, conflict handling and user isolation in [TaskSyncSession](../life_saarthi_app/lib/features/tasks/data/services/task_sync_session.dart) and [rules](../life_saarthi_app/firestore.rules). [Insights](../life_saarthi_app/lib/features/insights) summarizes task statistics by period.
- [Finance](../life_saarthi_app/lib/features/finance) opens on accounts. Follow presentation/screens for account and category forms, transaction history, income, expense, transfers, trash, budgets, reports, analytics and savings goals. [Schema](../life_saarthi_app/lib/features/finance/data/database/finance_schema.dart) is local only. Preserve references through archive and restore. No separate shipped Notes, Expenses or AI assistant feature is established by directory names.
- [Shared widgets](../life_saarthi_app/lib/core/widgets) include scroll and keyboard wrappers, responsive dialogs, skeletons, loading indicators, toast and task badges. Reuse theme colors, respect insets once and test keyboard reachability and 2× text in both themes.
- [TimeService](../life_saarthi_app/lib/core/services/time_service.dart) uses the [Python FastAPI backend](../life_saarthi_backend/main.py) UTC GET `/api/time`, Google NTP then device time. Keep startup independent of network completion. Use AppLogger.log for redacted debug diagnostics.

## Ledger invariants

Use [MoneyUtils](../life_saarthi_app/lib/features/finance/utils/money_utils.dart) for integer paise, absolute single-value limit 9,007,199,254,740,991. Keep wide aggregates exact with BigInt and validate before narrowing. Never use floating point. Opening balance seeds the account. Add effective income and inbound transfers, subtract effective expenses and outbound transfers. Transfers cancel across accounts and stay outside income and expenses. Savings allocations are virtual. Lock opening amount and date once history exists. Enforce constraints in repositories and transact related writes together. Use [FinanceDateUtils](../life_saarthi_app/lib/features/finance/utils/finance_date_utils.dart) for calendar days and UTC for timestamps. Expense refunds and income reversals are correction types with event-period semantics (AT-06 sub-step 3C, proposal section 18): a refund returns money to the account and reduces eligible expenses, a reversal takes income back and reduces eligible income, and neither is ever ordinary income/expense or a transfer; corrections net in the period of their own date, never retroactively to the original's period; budget progress clamps negative nets at zero while exact nets stay visible. Balance adjustments remain fail-closed in every derivation path.

## Workstation preflight

From the repository root, inspect the current machine before setup. These PowerShell checks are for discovery. Skip unavailable commands, report missing tools and avoid automatic installs, configuration changes, downloads or device launches. Some SDK commands initialize caches or start adb. If that is unsuitable, inspect existing records and mark runtime values unknown. Keep device IDs, account details and private paths out of shared results.

```powershell
git status -sb
git log -3 --oneline
git diff --stat
git diff --cached --stat
Get-Command flutter,dart,java,adb,emulator,python,node,npm,firebase -ErrorAction SilentlyContinue
Get-Item Env:JAVA_HOME,Env:ANDROID_HOME,Env:ANDROID_SDK_ROOT,Env:GRADLE_USER_HOME,Env:PUB_CACHE,Env:VIRTUAL_ENV -ErrorAction SilentlyContinue
flutter --version
dart --version
java -version
flutter doctor -v
Select-String distributionUrl life_saarthi_app/android/gradle/wrapper/gradle-wrapper.properties
Select-String 'com.android.application' life_saarthi_app/android/settings.gradle.kts
python --version
python -m pip --version
python -m pip show fastapi
node --version
npm --version
firebase --version
adb devices
emulator -list-avds
Get-PSDrive -PSProvider FileSystem | Select-Object Name,Free
Get-CimInstance Win32_OperatingSystem | Select-Object FreePhysicalMemory,TotalVisibleMemorySize
```

Compare the JDK and Android SDK selected by Flutter with shell paths. Check installed SDK platforms and build tools, Python environment and package location, connected device state and available virtual devices. Disk free space is in bytes and physical memory in KiB. Check both project and cache volumes before heavy work. At the continuity review the wrapper requested Gradle 8.14 and settings declared Android Gradle Plugin 8.11.1. These are repository declarations only. Verify each checkout and record only observed values with date and scope.

## Workstation and verification

Recorded home settings are `GRADLE_USER_HOME=D:\Development\Gradle` and `PUB_CACHE=D:\Development\PubCache`. Verify each machine separately. On 2026-12-14 this shell had Gradle home unset, `PUB_CACHE=D:\PubCache` and neither recorded directory visible. Check SDKs, caches, local Firebase configuration and installed dependencies before running. Keep secrets outside handoffs.

PowerShell from repository root, one command at a time. Prior memory pressure requires serial heavy runs. Stop unrelated emulators for benchmarks and builds. Use disposable data and isolated services. Run release commands only at the approved gate.

```powershell
git status -sb
git log -5 --oneline
git diff
git diff --cached
Get-Item Env:GRADLE_USER_HOME,Env:PUB_CACHE -ErrorAction SilentlyContinue
Set-Location life_saarthi_app
flutter doctor -v
flutter devices
adb devices
flutter test --no-pub test/features/tasks/presentation/providers/task_notifier_test.dart
flutter test --no-pub --concurrency=1
flutter test --no-pub test/benchmarks/finance_performance.dart
firebase emulators:exec --config firebase.emulator.json --project demo-life-saarthi --only firestore "npm --prefix firestore-tests test"
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib test
Set-Location ../life_saarthi_backend
python -m unittest test_main
Set-Location ../life_saarthi_app
flutter build apk --release --no-pub
Get-FileHash build/app/outputs/flutter-apk/app-release.apk -Algorithm SHA256
Set-Location ..
git diff --check
git diff --cached --check
```

Classify each task under the risk-based testing policy (decision D10, owner-approved 2026-12-15) before choosing test scope: Level 1 focused tests for isolated UI, text, styling, formatting and minor changes; Level 2 affected- and dependent-module regression for ordinary feature changes; Level 3 mandatory full application regression for authentication and session lifecycle, migrations and financial integrity, security and synchronization, shared infrastructure, uncertain cross-module impact, major milestone completion and release candidate verification. Adapt the focused test to the change. Format only intended Dart paths with `dart format`. Firestore needs Node dependencies, Firebase CLI and Java, with loopback port 8080 free. Python needs FastAPI. Verify APK signature and manifest separately. QA signing does not establish distribution readiness.

## Open risks

Consult the [audit](PRE_REDESIGN_QA_AUDIT.md) for the Gradle warnings and startup uncertainty; the whole-tree formatting debt was closed on 2026-12-15 by QA-C03 (both Tasks tests formatted with semantic equivalence verified; whole-tree check now fully clean — 250 files, 0 changed) — see the [development log](DEVELOPMENT_LOG.md#qa-c03--whole-tree-dart-formatting-correction-2026-12-15); the Insights failed-read defect was fixed on 2026-12-15 by QA-C02 (distinct error state, read-only duplicate-tap-guarded retry, real dual-session isolation coverage) — see the [development log](DEVELOPMENT_LOG.md#qa-c02--insights-failed-read-handling-and-read-only-retry-2026-12-15); the Tasks shutdown defect (QA-C01) is fixed and regression-covered on 2026-12-14 — see the [development log](DEVELOPMENT_LOG.md#qa-c01--tasknotifier-shutdown-safety-2026-12-14). The 2026-12-15 physical-device feedback investigation recorded confirmed root causes for Categories flickering (notice-stack insertion above the keyed grid + per-row IntrinsicHeight — fixed by PF-03 on 2026-12-15 at D10 Level 2: single-slot overlay status banner plus a measured `_TwinRow` equalizer, nine bounds-capturing stability tests, focused 43/43 and Level 2 dependent regression 510/510, physical re-check pending at the 9.24 gate; see the [development log](DEVELOPMENT_LOG.md#pf-03--categories-refresh-displacement-and-flickering-correction-2026-12-15)), displacement across 13 surfaces (largest: Transactions family-key list replacement), future-permissive date filters vs today-clamped creation, Dashboard loading-before-error masking, and the Insights auto-retry × manual-retry interaction — with the PF-01–PF-14 implementation plan awaiting owner approval; the owner accepted the plan, decided PF-07 Option A (decision D11: completed/history date filters clamp to today, calendar and manual input validated, planning features keep future dates), set binding rendering-correction acceptance requirements, and authorized PF-01 only (host-side APK identity verified by checksum; on-device steps pending) — see [PHYSICAL_FEEDBACK_INVESTIGATION](PHYSICAL_FEEDBACK_INVESTIGATION.md). Recorded finding (2026-12-15, QA-C02 probes): riverpod 3.4.3 emits a failed provider build as a composite state (`isLoading` true alongside `hasError`) and its default policy auto-retries failed builds up to 10 times with exponential backoff — any screen that checks `isLoading` before `hasError` can mask a persistent error behind a spinner, so `Dashboard`'s loading-first branch order was an identical masking defect — fixed by PF-02 on 2026-12-15 at D10 Level 2 (error branch checked before loading; in-flight-guarded read-only Retry; composite-state regression test under the production default retry policy; focused 9/9, Level 2 dependent regression 228/228; shared retry policy unchanged — the auto/manual retry interaction remains pending PF-08 characterization; physical re-check pending at the 9.24 gate; see the [development log](DEVELOPMENT_LOG.md#pf-02--dashboard-loading-before-error-masking-correction-2026-12-15)). Recorded finding (2026-12-14): `TaskRepository` and five sibling Tasks components (`TaskSyncQueueRepository`, `TaskCloudApplyRepository`, `TaskConflictResolutionRepository`, `TaskSyncConflictRepository`, `TaskDeltaPullService`) bypassed `DatabaseService.runOperation()`, so Tasks writes were not drain-tracked at session close. Owner-approved sub-step QA-C01.02 brought `TaskRepository` under the contract — repository wrap plus provider lifecycle wiring, and twelve lifecycle/drain/atomicity/complete sign-out tests (full regression 746/746); the five siblings remain investigation-only findings with no change authorization. See the [development log](DEVELOPMENT_LOG.md#qa-c01-acceptance-verification--full-sign-out-path-2026-12-14). Compare [SQLite measurements](FINANCE_PERFORMANCE_9_24.md) separately from [rendering evidence](RENDERING_STABILITY_AUDIT.md). Retained tabs trade memory for continuity. Measure full teardown before changing their lifetime. Keep device and emulator outcomes separate.

## PF batch 2026-12-17

PF-04–07 supersede earlier pending notes. History holds one prior page within the current container and disables stale row actions. Figures retain the prior caption and totals. Finance notices no longer precede loaded rows, reference checks and projections follow fields, and completed custom ranges use pickCompletedRange with the Finance clock. D11 preserves full preset query periods and planning pickers. PF-08.1 observed three reads with default retry. No retry, schema or sync policy change. Consult latest recovery note and 9.24 QA table.

### PF-08.2 through PF-13 (2026-12-17)
The owner accepted default retry and approved PF-09 through PF-14, superseding earlier design holds for this scope. The mounted Finance tab owns the carousel mode and separate active/archived selections. Forms and filters use Finance-only styling. Finance tools → Cash tracker manages note/coin values, initially empty, without assuming which denominations the user holds. The additive v10 table finance_denominations uses positive integer paise and a unique kind/value pair. IDs are local to each authenticated database. Compare the original fields on edit/removal to reject stale rows. No ledger changes, no remote reads or sync. The v9 references in earlier handoffs are historical.

## PF-14 · 2026-12-18

The owner approved PF-08.2 with Riverpod defaults, the PF-09–12 Finance design, and separate PF-13 and PF-14 gates. This supersedes the earlier design hold for these items. Default retry may still issue one extra local read after manual success.

PF-13 introduced per-user note and coin values in v10. PF-14 adds finance_cash_counts and finance_cash_lines plus the account/date index in v11. Version 9 in the original project instructions was the starting version. The upgrades add objects without replacing account, task, savings, budget or transaction rows. Open Finance tools → Cash tracker → Count cash and view history. Archived cash accounts are history-only. Empty counts require an explicit zero. Each intentional save creates an independent snapshot, even on the same day.

The count repository uses the authenticated database and lifecycle. Within one transaction it validates the active cash account and opening date, confirms current denominations, reads the ledger up to the next local midnight and commits the header and quantities together. Both transfer endpoints use the same exclusive cutoff. The variance equals counted minus ledger paise. All quantities and values use integers with BigInt for products and variance. Denomination values are copied into history. No count updates the ledger or Firestore. History reads one page plus a lookahead and loads breakdowns on expansion.

## 9.24.04 owner correction batch · 2026-12-18

Keep account save validation on its form. The session notifier mutation flag is shared across routes and cannot identify which action failed. Account screen errors describe only its own operations. Account and category status areas sit outside the scrolling content. Selection is local to the session and active/archive view, keyed by ID including the initial selection. Keep previous totals only across identical active account ID sets while refreshing. Form validation after an error uses local validators without writes. The owner deferred physical PF-13/14 checks. Preserve schema v11 and cash history.

## 2027 product roadmap · 2026-12-18 · proposed

[NG-001–145](PRODUCT_ROADMAP_2027.md) records the inventory, proposed light and dark design, D10 estimates, sequencing and reserved decisions. Planning only from 6acdee5. No design or implementation approval inferred. Retain the current 9.24.04 gate and PF-13/14 deferral. Record physical gate disposition, design and implementation authorization separately. No change to D01–D11.

## 2026-12-18 · First slice and future module planning

The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started.

[Future module roadmap](FUTURE_MODULES_ROADMAP.md) expands NG-133–145 and related proposals. FM-M1–M6 are planning only. No authority to implement future modules or approve new storage, permissions, data sharing, subscriptions or external services. The next executable scope remains the first slice. Preserve the prior physical record and v11.

## 9.30-B · UPI priority revision

**Historical priority · superseded 2026-12-21.** [9.30-B UPI feasibility and architecture](UPI_MILESTONE_9_30_B.md) (FM-04 / NG-145) is the highest-priority future module. First finish the authorized Home, Finance and Tasks slice and its combined physical gate, including the deferred 9.24.04 cases. Keep 9.24.04 open pending evidence. Then conduct formal UPI feasibility before any other new major module. Only the planning priority changed. Payment implementation, integrations, permissions, spending and schema changes remain unapproved.

The existing 9.30-B learning checklist maps to the dedicated twenty-item planning register. Keep external initiation, user-approved ledger reconciliation, direct payment processing and automatic bank feeds distinct. No verified status from a launch or client return. No PIN handling, automatic posting or new Finance sync. The existing v11 contract stands. Earlier Focus-first sequencing is historical.

## Automatic transaction detection · 2026-12-21

**Owner priority · 2026-12-21.** Complete the approved Home, Finance and Tasks slice and combined physical gate, including outstanding 9.24.04 cases. [Automatic financial transaction detection, AT-01–09](AUTOMATIC_TRANSACTION_DETECTION.md) takes first priority after that gate, followed by 9.30-B UPI feasibility and the other future modules. The owner approved AT-01 and authorized the review-only pilot independently of the deferred physical gate. Qualify PhonePe first, Google Pay India second and YONO SBI third through consented physical Android trials using sanitized evidence. Use synthetic fixtures and transient local review. No raw sensitive payload storage, automatic posting, SMS ingestion or migration. After pilot verification, present one consolidated AT-06 durable inbox and recording proposal.

**Phase A + AT-06 proposal · 2026-12-21.** The owner accepted `29c38e2` as the host-verified review-only baseline. Phase A closed the remaining host-testable gaps (explicit dark-theme and semantics widget coverage, bounded queue/inbox overflow verification, fail-closed pin host fixtures via the shared `ReviewAlertParser.pinTrusted`, strengthened lifecycle/revocation/duplicate tests): parser fixtures 98/98, focused 16/16, full Level 3 regression 828/828, analyzer/format/whitespace clean, Android compile successful with empty pins. The consolidated [AT-06 durable inbox and recording proposal](AT06_RECORDING_PROPOSAL.md) received final owner approval for controlled host-side implementation (D12) — backup Option A (review tables in the per-user DB, minimized fields, verify backup/restore before production), 120-day tombstone retention, 7-day refund suggestion window with manual search, claim-first recording, and the insertInTransaction extraction; recording stays explicitly user-confirmed. Sub-step 1 (additive schema v11-to-v12 migration + verification) is implemented and host-verified (11 new tests; full regression 839/839; benchmark 3/3); sub-step 2 (behavior-preserving `insertInTransaction` extraction from `createTransaction` per proposal section 8.1) is implemented and host-verified (11 composition tests in `transaction_insert_composition_test.dart`; full regression 850/850; benchmark query plans byte-identical to sub-step 1); the owner-authorized AGENTS.md section 5 correction now distinguishes source schema v12 from the physical installation's v11 (device migration pending an approved release). Proposal section 17 item 5 was resolved by owner decision 2026-12-21 (dedicated type-specific correction paths; balance adjustments remain manual; transfer-related refunds review-only) and sub-step 3 Phase 3A implemented it (checkpoint `48ecda3`: `createRefund`/`createReversal` + public `insertCorrectionInTransaction` + draft factories; cumulative cap at the original amount via index-backed in-transaction SUM; three new issue values; reporting/fail-closed balance semantics preserved; 18 tests; regression 868/868). Sub-step 3 Phase 3B is implemented and host-verified: pure-Dart `Sha256Utils` + NIST vector tests; behavior-preserving `insertTransferInTransaction` extraction (boundary type-pin); review models (`ReviewAdmission` fail-closed contract, `ReviewRecording`, `ReviewInboxEntry` with derived link states, `ReviewInboxError`); and `ReviewInboxRepository` — idempotent admission (delivery identity + content fingerprint, tombstone-first duplicate protection, times-only re-post updates, key-reuse extended identities, mapping revalidation, same-source reference matching), cross-source rules (never auto-merge; explicit `linkMatched` re-verifies the exact join; internal-transfer patterns force review and block ordinary recording), claim-first single-transaction user-confirmed recording (action-pinned type dispatch; guarded claim; ledger insert through the validated transaction-aware paths in the same transaction; any failure rolls back the claim), derived trashed/restored/edited states, mapping guards, correction candidates (7-day default window + manual range via `getHistory`), bounded 30/90/120-day retention sweep with atomic tombstones, and normal vs complete purge (ledger never touched). 69 new tests; targeted 98/98; full Level 3 regression 937/937; benchmark 3/3 with query plans unchanged. Two interpretations are flagged for owner review in the proposal notes (section 5.3 restore-round-trip over-warning; section 6.3 extended identity derived from the stored delivery identity because the raw notification key never crosses the native boundary). No production wiring exists yet (sub-step 4, feature-gated); native delivery keys remain UUIDv3/MD5 until sub-step 6, so durable admission of real alerts is contract-blocked fail-closed. The physical installation remains v11 and no ingestion is activated. Sub-step 3 Phase 3C (correction-aware financial integrity; owner-directed prerequisite before sub-step 4 wiring; decision D13) is implemented and host-verified 2026-12-21: event-period correction netting across balances, summaries, history, reports, budgets and analytics (proposal section 18); correction soft delete/restore with fail-closed re-validation and the headroom liveness fix; balance adjustments remain fail-closed everywhere; SHA-256 security review completed with host-cross-verified multi-block/Unicode vectors and the byte-exact no-normalization contract documented for sub-step 6 (22 new tests; full Level 3 regression 959/959; benchmark 3/3 with correction fixtures, SELECT counts and query plans unchanged). The owner accepted both flagged 3B interpretations (extended delivery identity; conservative trash-to-restore changed-after-recording warning) and deferred ignored-reason persistence (no schema v13). NG-132 remains blocked and step 9.24.04 open.

The proposed listener attaches only to a live authenticated session. Drop unowned callbacks after restart. Future durable reconciliation needs one repository transaction for the candidate claim and ledger mutation. Follow the AT plan for the proposed contract and evidence gates.

NG-131/132 host release gate passed on 5ec4a20 (Flutter 3.47.5, Dart 3.13.4). Full Flutter including SQLite 812/812, Finance benchmark 3/3, Python 2/2, demo Firestore emulator 28/28, static analysis clean, format lib/test 259 unchanged, Git whitespace clean. One release APK built, copied, package, SHA-256, v2 signer and zipalign verified; see [combined device checklist](QA_ANDROID_9_24.md). Digest BA0AF33988D76EDBFEDCACBDEE0FA4BB51C52926B8F434F854F377F91FA3B579. Gradle 8.14.0 and AGP 8.11.1 support warnings. Signer differs from historical c3ab6e9. No device attached. No physical passes or stable closure. Next verify installed identity and execute combined physical QA on a compatible device. After gate clearance, begin authorized transient AT review pilot with PhonePe, Google Pay India and YONO SBI in order. Keep AT-06 pending the post-pilot consolidated proposal.
