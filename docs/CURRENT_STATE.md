# Life Saarthi working state · 2026-12-18

**PF-04 through PF-14 host gate passed.** Candidate d2652d8 received owner feedback. The 9.24.04 corrections passed the host gate at c3ab6e9. Use the new APK in the combined checklist. PF-13/14 physical QA deferred. Schema v11. Step 9.24.04 remains open. See the latest recovery entry at the end and [combined device checklist](QA_ANDROID_9_24.md).

**Owner priority · 2026-12-21.** Complete the approved Home, Finance and Tasks slice and combined physical gate, including outstanding 9.24.04 cases. [Automatic financial transaction detection, AT-01–09](AUTOMATIC_TRANSACTION_DETECTION.md) takes first priority after that gate, followed by 9.30-B UPI feasibility and the other future modules. AT-01 desk research is complete. Implementation, notification access, migration beyond v11 and automatic ledger posting await approval.

**Current owner direction** — The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started. See the [Future module roadmap](FUTURE_MODULES_ROADMAP.md) for proposals only.

## Historical state · 2026-12-15

**Step 9.24.04 remains open.** [Roadmap](ROADMAP.md) implementation through 9.24.03 passed the host gate. Post-gate rendering fixes are host-verified. No stable closure or redesign approval. Only continuity documentation was authorized.

**Next action** — **PF-03 (Categories refresh displacement and flickering correction) is COMPLETE host-side** — owner-authorized 2026-12-15, D10 Level 2, checkpoint committed with this note. The seven conditional `_CategoryNotice` states moved out of the header column into a single top-anchored overlay status banner (AppToast position; header buttons and pull-to-refresh stay reachable; the banner covers the header row only, so filters, cards and action menus remain tappable — the bottom anchor was rejected by existing archive/restore tests); the per-row `IntrinsicHeight` grid equalizer was replaced with a measured `_TwinRow` (one loose layout pass per card, stretch only shorter cards — no intrinsic traversals, no fixed heights); nine bounds-capturing stability tests cover all eight owner scenarios plus dual-session isolation and 2× text. Focused 43/43, Level 2 dependent regression 510/510, analyzer and source-tree format clean, `git diff --check` passed. PF-02 is COMPLETE host-side (checkpoint `8f26306`). PF-01 and PF-03 on-device verification remain PENDING (no device; 9.24 gate). PF-04 and later items NOT authorized. No schema change, no push, no publish.

## Recovery note — PF-03 Categories refresh displacement (complete, host-side)

- **Active task:** PF-03 — Categories refresh displacement and flickering correction. Owner-authorized 2026-12-15. D10 classification: **Level 2** (screen layout change with widget-test coverage; no shared infrastructure changes were required — no escalation). **Complete — host-side checkpoint committed with this note.**
- **Requirements (owner):** (1) eliminate vertical displacement from conditional loading/refreshing/error notices; (2) non-displacing feedback or stable reserved area, no unnecessary permanent whitespace; (3) replace expensive `IntrinsicHeight` where appropriate, preserving responsive behaviour; (4) preserve cards, scroll position, filters, selection and valid loaded data; (5) verify stability during manual refresh, automatic refresh, category creation, category editing, archive, restore, failed refresh, repeated refresh attempts, navigation away and back; (6) preserve accessibility, light/dark themes, narrow screens and 2.0 text scaling; (7) regression tests capture actual widget bounds before/during/after refresh — zero unintended displacement, not presence-only; (8) preserve session isolation, business logic and database behaviour; (9) no artificial delays, unnecessary animations or fixed card heights that cause overflow. Run focused + affected-module regression, analyzer, whole-tree formatting, `git diff --check`; keep physical verification pending at the consolidated gate. Do not start PF-04; no premium redesign; no schema change; no push/publish.
- **Binding acceptance requirements (investigation doc, owner 2026-12-15):** zero unintended displacement during refresh; stable scroll position; preserved valid data; no loading/empty/error flashing over valid content; no stale filter results as current; no cross-session leakage — all verified with bounds/position assertions.
- **Starting point:** `8f26306` (PF-02 checkpoint). Working tree at start: only the three known generated plugin files.
- **Source verification completed:** displacement root cause confirmed — all seven `_CategoryNotice` states (preparing, readyWithConflicts, init-failed, initial-loading, refreshing, action error, load failure) are inserted in the header column between the summary and the search/controls/collection (lines 355–475), so every insert/remove shifts the search field, controls and grid; `_mutate` re-runs `_load` after every create/edit/archive/restore commit, toggling the refreshing banner during mutations too; `IntrinsicHeight` equalizes each two-card grid row (lines 828–841). Notifier verified: data preserved across refresh/failure (`_load` keeps `categories` on null result); `isRefreshing` only when a snapshot exists; `mutationFailed` is never rendered (the screen uses widget-local `_categoryActionError`). Existing test constraints pinned: equal card tops+heights per grid row for long+short pairs at several sizes/scales (lines 1144–1149); 'Refreshing categories…' / 'Unable to refresh categories.' presence (lines 360, 575, 693, 1299, 1315); 'Retry defaults' / 'Retry loading categories' tap flows (1297–1313, 387); pull-to-refresh drag (1326); `_card` = `find.byKey(ValueKey(id))`; empty states ('No matching categories', per-view empty) are content-area states and stay inline.
- **Design decision (as built):** single-slot overlay banner (priority: action error → load failure → refreshing → preparing → initial loading → init failed → conflicts) in a `Stack` over the scroll view, positioned at the **top** (AppToast position, inside SafeArea). The originally planned bottom anchor above `viewInsets` was **rejected by existing tests**: in list layout the archived-card action menus fall in the bottom band of the 800×600 test viewport and `_tap`'s hitTestable requirement failed (2 tests); the top anchor overlays the header row only, keeping summary, search, filters, cards, menus and pull-to-refresh reachable while a persistent notice shows. Zero layout impact on scroll content (nothing can be displaced), no permanent reserved whitespace (banner exists only while a notice is active), no animations. Equal-height pairs preserved without intrinsics via `_TwinRow` (MultiChildRenderObjectWidget + RenderBox: one loose layout pass per card at half width; only cards shorter than the measured row height get a second tight pass — strictly cheaper than `IntrinsicHeight`, no fixed heights, no overflow risk; `computeMin/MaxIntrinsicHeight` delegated so any parent intrinsic query still resolves). Render-object plumbing needed a direct `import 'package:flutter/rendering.dart'` — `material.dart` does not re-export `ContainerRenderObjectMixin`/`ContainerBoxParentData`/`RenderBoxContainerDefaultsMixin`.
- **Changes:** `finance_categories_screen.dart` (banner via `_buildStatusNotice` + `_TwinRow` replacing `IntrinsicHeight`); nine PF-03 bounds-stability tests appended to `finance_categories_screen_test.dart` (`_pinnedBounds` captures real rects of every card + summary + both filter tracks + both view toggles; `_scrollOffset` captures the scroll position — bounds, never presence-only). No provider, notifier, repository, schema, retry-policy or dependency changes.
- **Verification results (host, Windows workstation):** focused Categories suite **43/43 passed** (34 existing unchanged + 9 new PF-03 tests); Level 2 dependent regression **510/510 passed** (`flutter test test/features/finance test/app/finance_navigation_test.dart test/core/session/finance_session_lifecycle_test.dart` — the full finance folder plus the two suites that import the Categories screen or notifier); `flutter analyze --no-pub` — no issues; `dart format` on the two changed Dart files then source-tree check `dart format --output=none --set-exit-if-changed lib test` — **251 files, 0 changed**; `git diff --check` — passed. Root-level `dart format .` still fails on broken paths inside `build/` emulator-harness artifacts (recorded environmental limitation, separate from source formatting). Test-iteration lessons: `WidgetTester.pop()` does not exist — use `tester.state<NavigatorState>(find.byType(Navigator)).pop()`; a bottom-anchored overlay banner breaks hit-testable taps on content near the viewport bottom (see design decision); a direct `container.read(notifier).createCategory(...)` call run in the background across guarded `pumpAndSettle` trips `TestAsyncUtils.guardSync` (the repository fixture's `expect` runs in the test-body zone — "Guarded function conflict"), so create/edit use a plain awaited mutation + `pumpAndSettle` for net stability (the transient refreshing-notice stability is covered by the UI-triggered refresh/archive tests); at 2× text the 640×1200 content exceeds the viewport and the `_tap` helper's `ensureVisible` scrolls 20–24px — a harness artifact, not displacement (tall 640×1650 viewport removes the scroll extent; the banner is a pure overlay). Physical re-check of the displacement correction remains pending at the 9.24 gate.
- **Blockers:** none.
- **Next action:** this commit is the PF-03 host-side checkpoint. PF-01 on-device steps and the PF-03 physical displacement re-check remain pending (device; 9.24 gate). PF-04 and later items await explicit owner authorization. No schema change, no push, no publish.

## Recovery note — PF-02 Dashboard error masking correction (complete, host-side)

- **Active task:** PF-02 — Dashboard loading-before-error masking correction. Owner-authorized 2026-12-15. D10 classification: **Level 2** (ordinary screen change; affected + dependent-module regression: new dashboard tests, insights tests, finance navigation, tasks module, finance account integration). **Complete — host-side checkpoint committed with this note.**
- **Requirements (owner):** correct branch ordering; handle the Riverpod composite loading/error state; error state + Retry when no valid data; preserve loaded data; prevent loading/empty/error flashing; preserve layout stability and session isolation; Retry read-only; do NOT modify the shared Riverpod retry policy; keep the auto/manual retry interaction documented for PF-08. All satisfied; the retry policy is untouched and the interaction remains documented in PHYSICAL_FEEDBACK_INVESTIGATION section 2.6 for PF-08.
- **Starting point:** `0727138` (PF-01 checkpoint). Working tree at start: only the three known generated plugin files.
- **Source verification:** defect at `dashboard_screen.dart` `_buildTaskContent` (loading branch before error branch); Retry button had NO in-flight guard; riverpod `element.dart:766-798` `triggerRetry` confirmed — retry scheduled → composite `AsyncLoading` with error (`isLoading=true`, `hasError=true`, `hasValue=false`); retry returns null → plain `AsyncError`; `element.dart:772` confirms a plain root container uses `ProviderContainer.defaultRetry` (10 attempts, 200 ms→6.4 s) — the regression test reproduces the real composite window with the production policy; `AppToast.dismiss()` is null-safe; `profileAccountProvider.overrideWith((ref) => Stream.value(null))` is the established harness override (finance_navigation_test.dart:126); `_TodayFocusCard` renders `task.title` (session-isolation marker); `_getGreetingName` is dead code (no Firebase requirement in fake-repo harness).
- **Changes:** `dashboard_screen.dart` (error-before-loading ordering + `_retryInFlight` guard with busy label/spinner, `_handleRetry` read-only); new `test/features/dashboard/presentation/dashboard_screen_test.dart` (9 cases — composite-state defect reproduction, skeletons, read-only retry, duplicate-tap guard, successful/failed retry, data preservation, real dual-session isolation).
- **Verification results (host):** focused 9/9; Level 2 dependent regression 228/228 (finance navigation, QA-C02 insights, full Tasks folder, session shutdown, sign-out, Finance integration); `flutter analyze --no-pub` no issues; `dart format` changed files clean, source-tree check 251 files 0 changed; `git diff --check` passed. Two test-iteration lessons recorded: the Retry button starts below the 800×600 test viewport (ensureVisible before tap), and the AppToast timer must be dismissed inside the test body (the pending-timer invariant runs before tearDown).
- **Preserved:** QA-C04–C07 roadmap rows untouched; the three generated plugin files untouched; existing tests and assertions intact; shared Riverpod retry policy unchanged.
- **Blockers:** none.
- **Next action:** this commit is the PF-02 host-side checkpoint. PF-01 on-device steps and the PF-02 physical error-state re-check remain pending (device; 9.24 gate). PF-03 and later items await explicit owner authorization. No schema change, no push, no publish.

## Recovery note — PF-02 (superseded by the complete note above)

**Next action (PF-02, in-progress record)** — **PF-02 (Dashboard error masking correction) was IN PROGRESS**

- **Active task:** PF-02 — Dashboard loading-before-error masking correction. Owner-authorized 2026-12-15. D10 classification: **Level 2** (ordinary screen change; affected + dependent-module regression: new dashboard tests, insights tests, finance navigation, tasks module, finance account integration).
- **Requirements (owner):** correct branch ordering; handle the Riverpod composite loading/error state; error state + Retry when no valid data; preserve loaded data; prevent loading/empty/error flashing; preserve layout stability and session isolation; Retry read-only; do NOT modify the shared Riverpod retry policy; keep the auto/manual retry interaction documented for PF-08.
- **Starting point:** `0727138` (PF-01 checkpoint). Working tree at start: only the three known generated plugin files.
- **Source verification completed:** defect at `dashboard_screen.dart` `_buildTaskContent` (loading branch 176-187 before error branch 190-201); Retry button (390-408) had NO in-flight guard; riverpod `element.dart:766-798` `triggerRetry` confirmed — retry scheduled → composite `AsyncLoading` with error (isLoading=true, hasError=true, hasValue=false); retry returns null → plain `AsyncError`; `element.dart:772` confirms a plain root container uses `ProviderContainer.defaultRetry` (10 attempts, 200 ms→6.4 s) — the regression test reproduces the real composite window with the production policy; `AppToast.dismiss()` is null-safe; `profileAccountProvider.overrideWith((ref) => Stream.value(null))` is the established harness override (finance_navigation_test.dart:126); `_TodayFocusCard` renders `task.title` (session-isolation marker); `_getGreetingName` is dead code (no Firebase requirement in fake-repo harness).
- **Planned changes:** `dashboard_screen.dart` (branch swap + in-flight guard mirroring InsightsErrorState); new `test/features/dashboard/presentation/dashboard_screen_test.dart` (composite-state regression, skeletons, read-only retry, duplicate-tap guard, data preservation, session isolation).
- **Blockers:** none.
- **Next action:** implement the fix, write and run the focused tests, then Level 2 regression + analyzer/format/whitespace checks, docs, checkpoint, report. Do not start PF-03.

## Recovery note — PF-01 (complete, host-side)

**Next action (PF-01, superseded by PF-02 above)** — **PF-01 (APK identity verification and baseline preparation) is COMPLETE host-side; on-device verification PENDING (no device connected)** — owner-authorized 2026-12-15. Owner also decided PF-07 (Option A, decision **D11**) and set binding acceptance requirements for all subsequent rendering corrections. Host-side APK identity recorded with SHA-256 checksums, package identity (`com.lifesaarthi.app` 1.0.0+1) and build-type evidence; timestamps are not treated as definitive proof; the data-preserving on-device procedure is recorded pending a connected device. PF-02 and later items are NOT authorized. No schema change, no push, no publish.

## Recovery note — PF-01 APK identity verification and baseline preparation (complete, host-side)

- **Active task:** PF-01 only — APK identity verification and physical-feedback baseline preparation. Owner-authorized 2026-12-15. Requirements: verify repository and APK identity; inspect the installed APK if a device is connected; record checksum, build identity and Git checkpoint; timestamps alone are not definitive; preserve user data in any installation (no uninstall/clear); if no device, complete host-side verification and record physical verification pending.
- **D10 classification:** verification-only (no application code) — no application test runs applicable; documentation reconciliation and `git diff --check` are the applicable checks. No schema change (explicit owner constraint).
- **Starting point:** `8cdf193` (investigation checkpoint). Working tree at start: only the three known generated plugin files.
- **Device state:** no device connected (`adb devices` empty at task start and during execution) — host-side verification completed; on-device steps recorded as pending in PHYSICAL_FEEDBACK_INVESTIGATION section 1.3 with `adb install -r` (data-preserving) and an explicit never-uninstall/never-clear constraint.
- **Host-side identity recorded (PHYSICAL_FEEDBACK_INVESTIGATION section 1.1):** release APK SHA-256 `E4BE076F...07AF` (61,450,141 B, built 2026-12-13 21:48, maps to `d8a2062` timeline), debug APK SHA-256 `BE4C36CB...D755A` (114,009,978 B, built 14:13, maps to `0ef0528`); package `com.lifesaarthi.app` versionCode 1 versionName 1.0.0 minSdk 24 targetSdk 36 (aapt2 36.1.0); build-type evidence: release = AOT `libapp.so` ×3 ABIs, debug = `kernel_blob.bin` + isolate snapshot. Caveats recorded: commit mapping is timeline inference, not cryptographic proof; both artifacts share `1.0.0+1`.
- **Owner decisions recorded:** PF-07 Option A (completed transaction history / transaction reports / historical analytics filters restricted to today or earlier; validate calendar selection AND manual input; planning features keep future dates) → DECISIONS.md **D11** and the investigation document PF-07 item. Binding rendering-correction acceptance requirements (zero unintended displacement; stable scroll position; preserve valid loaded data; no state flashing; no stale filter results as current; no cross-session leakage) added to the plan section for PF-03/04/05/06 and downstream items. Improvement items 1–2 cross-referenced to the existing proposed decision D09.
- **Policy preserved:** consolidated physical-device QA policy (D08) unchanged — PF-01 is targeted baseline verification, not final physical QA; the 9.24 gate is unchanged. QA-C04–C07 untouched.
- **Blockers:** device absence (expected; recorded as pending).
- **Next action:** this commit is the PF-01 host-side checkpoint. On-device PF-01 steps pending a connected device (section 1.3 procedure). PF-02 and later items await explicit owner authorization. No schema change, no push, no publish.

## Recovery note — Physical-device feedback investigation (complete)

- **Active task:** Investigation of six physical-device feedback items plus recording of six proposed improvements; produce a numbered implementation plan and update project memory. Investigation-only: no application source, test or schema changes. **Complete — deliverable written; accepted for planning purposes by the owner on 2026-12-15.**
- **D10 classification:** investigation/documentation deliverable — no application code touched, so no application test runs were applicable; documentation reconciliation and Git checks were the applicable verifications. Each later PF fix sub-step carries its own classification in the plan (PF-02/03/04/05/06/07 Level 2; PF-08 sub-step 2 and PF-13/PF-14 Level 3).
- **Starting point:** `9dd9f42` (QA-C03 checkpoint, accepted). Working tree at start: only the three known generated plugin files.
- **Deliverable:** `docs/PHYSICAL_FEEDBACK_INVESTIGATION.md` — APK identity table; confirmed root causes for Categories flickering (notice-stack insertion above the keyed grid + per-row `IntrinsicHeight`), displacement inventory across 13 surfaces (Transactions family-key list replacement is the largest), future-date filter inconsistency (year-9999 pickers vs today-clamped creation), Dashboard masking (loading branch wins the composite state for the ~38.6 s auto-retry window), and the Insights auto-retry × manual-retry interaction (no timer cancellation, extra reads); review of why `d8a2062` did not remove the symptom (it fixed data-loss mechanisms; the reported symptom is layout insertion + family-key replacement, verified host/emulator only, physical cases pending); the six owner-proposed improvements; and the PF-01–PF-14 plan with recommended order PF-01 → PF-02 → PF-03 → PF-08(.1) → PF-04 → PF-05 → PF-06 → PF-07 → PF-09 → PF-10 → PF-11 → PF-12 → PF-13 → PF-14.
- **Cross-screen scan:** completed via explore subagent; every mechanism source-verified with file/line evidence and folded into the document (sections 2.1–2.6). No destructive clear-before-read patterns found in any Finance provider or `TaskNotifier`.
- **Preserved:** QA-C04–QA-C07 roadmap rows untouched; the three generated plugin files untouched; all existing tests and assertions intact (no code changed).
- **Blockers:** none. Device absence limits only the definitive on-device APK check (PF-01, commands recorded).
- **Next action:** superseded by the PF-01 note above — the owner accepted the plan, decided PF-07 (Option A → D11), set the binding rendering-correction acceptance requirements, and authorized PF-01 only.

## Recovery note — QA-C03 Whole-tree Dart formatting correction (complete)

- **Active task:** QA-C03 — whole-tree Dart formatting correction. Owner-authorized 2026-12-15. Scope: correct formatting ONLY in `test/features/tasks/presentation/screens/task_conflicts_screen_test.dart` and `test/features/tasks/presentation/widgets/task_sync_retry_button_test.dart`; verify the whole tree (`lib` + `test`) formats clean afterwards. Preserve all test logic and assertions; do not modify application functionality; preserve the unrelated generated plugin modifications. **All requirements met.**
- **Risk classification (D10):** Level 1 — formatting-only. Justification: `dart format` output is purely syntactic; the files are test-only. No escalation occurred.
- **Starting point:** `2e88996` (QA-C02 checkpoint). Working tree at start: only the three known generated plugin files (preserved untouched, never committed or reverted).
- **Changed:** `dart format` on the two files (117 and 226 diff lines — argument rewrapping, single-line block expansion, `testWidgets` signature reflow). Semantic equivalence verified mechanically before accepting the diff: `expect(` counts 22→22 and 34→34, test-block counts 6→6 and 9→9, and every string literal identical to HEAD. `task_conflicts_screen_test.dart` was LF in the working tree (dart format preserved it); converted to the repo CRLF convention — both files now `w/crlf` and format-clean.
- **Findings kept documented (not this task):** Dashboard `_buildTaskContent` loading-before-error masking hazard and riverpod 3.4.3 default auto-retry — recorded in AI_HANDOFF Open risks and the QA-C02 DEVELOPMENT_LOG entry, awaiting separate targeted verification authorization.
- **Checks (all executed 2026-12-15, host):** both affected test files **15/15 passed** (6 conflicts-screen + 9 retry-button; log: `life_saarthi_app/build/qa_c03_formatting_tests.log`); whole-tree `dart format --output=none --set-exit-if-changed lib test` → **250 files, 0 changed, exit 0** (first fully clean whole-tree run); `flutter analyze --no-pub` → No issues found; `git diff --check` → passed.
- **Blockers:** none.
- **Next action:** this commit is the QA-C03 local checkpoint. QA-C04, D09 and any separate targeted verification of the Dashboard masking / auto-retry findings await explicit owner authorization. Physical Android and actual-Firebase sign-out remain pending at the 9.24 gate. No push or publish.

## Recovery note — QA-C02 Insights failed-read handling (complete)

- **Active task:** QA-C02 — Insights failed-read handling and read-only retry. Owner-authorized 2026-12-15 with seven acceptance criteria (distinct states; read-only retry; data preservation on refresh failure; no duplicate operations from repeated taps; no stale cross-session data; flicker-free rendering; no unnecessary operations). **All seven verified; host checks green.**
- **Risk classification (D10):** Level 2 — affected-module regression scope. Justification: the defect was confined to `InsightsScreen` mapping read errors to an empty list (`error: (_, _) => <Task>[]` renders `InsightsEmptyState`); the fix adds a distinct no-value error branch plus a guarded retry widget. `TaskNotifier.refreshTasks()` already preserves data on refresh failure (sets `AsyncError` only when `!hasValue`; provider-level test in `task_notifier_test.dart`). No shared infrastructure, session lifecycle, sync or schema changes were needed; no Level 3 escalation.
- **Starting point:** `d85f156` (docs checkpoint). Working tree at start: only the three known generated plugin files.
- **Implemented:**
  - New `lib/features/insights/presentation/widgets/insights_error_state.dart` — `InsightsErrorState` StatefulWidget mirroring `InsightsEmptyState` structure (`CenteredScrollableContent`, cloud-off icon, distinct copy); `FilledButton.icon` 'Retry' with an in-flight `_retrying` guard (repeated taps ignored; button disabled + spinner during retry; re-enabled after failure; `mounted`-guarded `setState`). Retry failure is caught silently — the persistent error state is the feedback.
  - `insights_screen.dart` — body gains one branch `hasError && !hasValue` → `InsightsErrorState(onRetry: refreshTasks())`, checked BEFORE the loading branch (see discovery below); all other branches and the `hasValue` flicker-free pattern untouched.
  - `test/features/tasks/fakes/fake_task_repository.dart` — additive per-method call counters (`getTasksCalls`, `insertTaskCalls`, `updateTaskCalls`, `deleteTaskCalls`) to assert read-only retry and single-operation behavior.
  - New `test/features/insights/presentation/insights_screen_test.dart` — 10 tests: four distinct states; read-only single-operation retry (write counters zero); repeated taps under a held gate → exactly one `getTasks`; failed retry re-enables button and a later tap retries again; screen-level refresh-failure data preservation; period dropdown sanity covered by existing insights suite; real dual-session isolation test (stubbed auth + real SQLite, session A data absent from empty session B).
- **Key discoveries (recorded for future work):**
  - riverpod 3.4.3 emits a failed provider build as a **composite state** (`AsyncLoading` with `isLoading=true` AND `hasError=true`, `hasValue=false`) — the error branch must be checked before loading or the spinner masks it forever. The Dashboard's `_buildTaskContent` uses the opposite order (loading first) — a potential identical masking defect; recorded as a finding, out of QA-C02 scope.
  - riverpod 3.4.3 has a **default auto-retry** for failed builds: up to 10 attempts with exponential backoff (200 ms → 6.4 s, `ProviderContainer.defaultRetry`), scheduled with `Timer`. Plain `Exception`s retry; `Error` subtypes (e.g. the session-closed `StateError`) skip retries. Manual `state = AsyncError` does not schedule retries. Production behavior is acceptable (transient failures self-heal; the error branch shows immediately thanks to branch ordering). Changing the default would be shared-infrastructure work (Level 3 + approval) — out of scope. The fake-repository tests build their container with `retry: _noAutoRetry` for deterministic counts; production keeps the default policy.
  - A bare `container.read(taskNotifierProvider.future)` await on a failed build never completes (stays "loading"); use state listeners or bounded waits in diagnostics.
- **Checks (all executed 2026-12-15, host):** focused `insights_screen_test.dart` 10/10 passed; Level 2 regression (`test/features/insights/**`, `task_notifier_test.dart`, `finance_navigation_test.dart`, `responsive_layout_test.dart`) 72/72 passed; `flutter analyze --no-pub` — No issues found; `dart format` on changed files (scoped pass) and whole-tree check flags only the two known QA-C03 debt files (`task_conflicts_screen_test.dart`, `task_sync_retry_button_test.dart`) — preserved, out of scope; `git diff --check` passed. Logs: `build/qa_c02_insights_focused.log`, `build/qa_c02_level2_regression.log` (gitignored).
- **Blockers:** none.
- **Next action:** this commit is the QA-C02 local checkpoint. QA-C03 and D09 await explicit owner authorization. Physical Android and actual-Firebase sign-out remain pending at the 9.24 gate. No push or publish.

## Recovery note — Risk-based testing policy (2026-12-15)

- **Active task:** Risk-based testing policy — owner-approved 2026-12-15 as a documentation-only change. Scope: update AGENTS.md with the leveled testing policy, replace the conflicting testing instructions, reconcile project memory documents, and create a documentation-only local checkpoint. Do not modify application functionality. Do not start QA-C02. Do not push or publish.
- **Risk classification:** Level 1 (low risk) — documentation only; no application code, tests or schema touched. Application test runs not applicable; `git diff --check` and scope review are the applicable checks.
- **Starting point:** `9a9111b7940cb7f7f06a438d4542bcddb86f639a`. Local main matched origin/main — the developer pushed the six QA-C01/QA-C01.02 commits between sessions; the agent did not push. Working tree: only the three known generated plugin registrant files (preserved untouched).
- **Changed:** AGENTS.md (checkpoint paragraph, new §10 "Risk-based testing policy" subsection, sub-step rule 2 rewritten, major-gate Level 3 cross-reference); docs/DECISIONS.md (D10 Approved); docs/ROADMAP.md (workflow paragraph); docs/AI_HANDOFF.md (verification note); docs/DEVELOPMENT_LOG.md (policy entry); docs/CURRENT_STATE.md (this note). TEST_COVERAGE_MATRIX.md reviewed — no conflicting instruction; unchanged.
- **Checks:** `git diff --check` passed; the commit contains only the intended documentation files. No application tests run — not applicable for a documentation-only change. Every existing test and assertion preserved; nothing weakened or removed.
- **Blockers:** none.
- **Next action:** the documentation-only checkpoint is this commit. QA-C02 not started per owner instruction; QA-C02, QA-C03 and D09 await explicit owner authorization. Physical Android and actual-Firebase sign-out remain pending at the 9.24 gate. No push or publish.

## Recovery note — QA-C01.02 TaskRepository draining (complete)

- **Active task:** QA-C01.02 — bring `TaskRepository` under the `DatabaseService.runOperation()` lifecycle contract. Approved 2026-12-14 with twelve mandatory conditions (focused + full regression after each sub-step; admission boundary verified; post-commit callback safety; atomicity/rollback; complete sign-out path with simulated-auth disclaimer; five sibling findings recorded, not modified; SQLite/Firestore/Python checks with honest blocked/N-A dispositions; QA-C03 debt, generated plugin files, Finance contracts and schema v9 preserved; separate local checkpoints; final gitignored report).
- **Starting point:** verification checkpoint `90e689adb8a734648448be5ab388146968a41358`.
- **Sub-step 1 (QA-C01.02.1) — implemented, checkpointed `e066292` (4 files, +137/−105):**
  - `task_repository.dart`: added optional `isSessionClosing` callback and a private `_runOperation` gate mirroring the Finance pattern (rejects with `StateError('Database session is closed.')` after shutdown begins; otherwise admits through `DatabaseService.runOperation`). All four public methods (`insertTask`, `getTasks`, `updateTask`, `deleteTask`) now route through it; transaction boundaries, payloads, `ConflictAlgorithm.abort`, outbox enqueue logic, error types/messages and post-commit notification timing are unchanged.
  - `task_repository_provider.dart`: wires `isSessionClosing: () => lifecycle.isClosing` from `userSessionLifecycleProvider` (same lifecycle instance `UserSession.close()` marks via `beginClose()` synchronously before any await — the correct admission boundary).
  - `task_session_shutdown_test.dart`: header comment and test 1 flipped from abort (`database_closed`, row unchanged) to drain semantics — the accepted update during full sign-out now commits cleanly, outbox holds exactly the two legitimate pending upserts (insert + drained update, no duplicates), closed session still rejects new operations, owner reopen shows the committed title, other-user isolation intact.
- **Sub-step 2 (QA-C01.02.2) — test authoring, ALL 12 NEW TESTS PASSING:**
  - New `test/features/tasks/data/repositories/task_repository_lifecycle_test.dart` — 10 tests (gate rejection after `beginClose()`, boundary toggle, drain timing, genuine-failure-during-shutdown, concurrency/no-deadlock, rollback, duplicate-insert abort, task/outbox consistency + storage isolation, notification counts, retired-notifier safety) — ALL PASSING.
  - `task_session_shutdown_test.dart` +1 admission-boundary test — PASSING.
  - New `test/features/auth/auth_gate_signout_session_test.dart` — complete AuthGate sign-out flow (real AuthGate → AuthController → AuthRepository → UserSessionScope → UserSession → TaskNotifier → TaskRepository against real SQLite; simulated Firebase auth platform boundary) — PASSING (focused run 00:07; drain verified: `update=true error=null held=true`; committed write + 2 pending outbox upserts + other-user isolation asserted from storage).
- **Harness diagnosis for the widget test (probe evidence; probes removed; three root causes, all fixed):**
  1. Test-binding lifecycle: `paused`/`hidden`/`detached` disable frame scheduling — no widget tree mounts. Switched to `AppLifecycleState.inactive` (frames enabled; `TaskAutoSyncLifecycle` treats it as background, so auto-sync stays paused and no Firestore is requested; `AppLifecycleService` ignores `inactive`).
  2. Container retrieval: riverpod 3.4.3 `ProviderScope.build` returns an internal `UncontrolledProviderScope`, so `find.byType(UncontrolledProviderScope)` grabs the ROOT container (no session overrides). The test now targets the session scope as a **descendant** of `UserSessionScope`; the post-sign-out assertion checks `UserSessionScope findsNothing` for the same reason.
  3. **Two fake-async hazards, both confirmed by staged probes (log: `life_saarthi_app/build/qa_c01_02_widget_test.log`):**
     - `UserSession.initialize` never completed because `DatabaseService._initDatabase` → sqflite `openDatabase` → sqflite_common_ffi `openPlatform` awaits **real `dart:io` file I/O** (`file.exists()`, `file.parent.create()`), which cannot complete in the fake-async zone. Probes: direct `openDatabase` HANGS under fake pumps while `getDatabasesPath` completes (same lock path); SQL operations on an already-opened database complete (synchronous FFI, microtask-only); Finance integration tests only ever open their database in `setUp` (real-async zone). Fix: session-readiness waits interleave `tester.runAsync` (real event-loop turns) with frames (`_pumpUntil(..., realIo: true)`); post-open waits need only fake pumps.
     - A bare `await Future<void>.delayed(Duration.zero)` **never completes** under fake-async (timer-based; needs elapsed-time pumps) — this caused a 10-minute test timeout after `heldEntered`. Fix: every wait is now a bounded fake-time pump loop or a bounded `runAsync`+pump loop; the unbounded `pumpAndSettle` was replaced with a bounded `_pumpUntil(confirmButton)`; the held-transaction wait is a bounded loop + assertion.
  - Teardown safety: `addTearDown` + `finally` release any held transaction and drain the session close with bounded pumps, so no database handle outlives a failed run. One stale hung test process had to be stopped (it held `build/native_assets/windows/sqlite3.dll`); no production code was touched for any of this.
- **Completed checks (sub-step 1):** focused run **43/43 passed**; full serial `flutter test --no-pub --concurrency=1`: **734/734 passed, zero failures**; log: `life_saarthi_app/build/qa_c01_02_substep1_full_regression.log`. `flutter analyze --no-pub`: clean. Explicit `dart format --output=none --set-exit-if-changed lib test`: 246 files; only the two known QA-C03 files remain changed. `git diff --check`: passed.
- **Completed checks (sub-step 2):** focused run **37/37 passed** (10 repository lifecycle + 3 session shutdown incl. boundary + 1 complete-AuthGate-sign-out + task notifier + auth gate integration; log: `life_saarthi_app/build/qa_c01_02_substep2_focused.log`). Full serial `flutter test --no-pub --concurrency=1`: **746/746 passed, zero failures** (734 + 12 new, exactly as predicted; 9m20s; log: `life_saarthi_app/build/qa_c01_02_substep2_full_regression.log`). `flutter analyze --no-pub`: clean. `dart format` on the three QA-C01.02.2 files: 0 changed; new test files converted to the repo CRLF convention. Explicit source-tree formatting: 248 files; only the two known QA-C03 files changed (scoped pass; whole-tree debt preserved). `git diff --check`: passed. Docs reconciled: CURRENT_STATE, DEVELOPMENT_LOG (QA-C01.02.1 and QA-C01.02.2 entries), TEST_COVERAGE_MATRIX (session, Tasks, More/profile rows), ROADMAP (QA-C01 row), AI_HANDOFF (finding status).
- **Running:** none. QA-C01.02.3 checks all completed: Finance performance benchmark (`flutter test --no-pub --reporter expanded test/benchmarks/finance_performance.dart`) → **3/3 passed** (1k/10k/100k ledgers, 01:22; all six operations within recorded ceilings, identical SELECT counts 2/1/4/2/2/3 and index plans; log: `life_saarthi_app/build/qa_c01_02_substep3_finance_benchmark.log`; rerun note appended to FINANCE_PERFORMANCE_9_24.md). Python backend suite: `.venv\Scripts\python.exe -m unittest test_main -v` → **2/2 OK** (0.158 s). Stray untracked `test_main.cpython-314.pyc` deleted; tracked `main.cpython-314.pyc` untouched; backend tree clean. Firestore disposition recorded as not-applicable with evidence (rules untouched since `b1dbb28`; zero sync-component changes across the sub-step range; emulator toolchain absent — install needs separate authorization).
- **Blockers:** none.
- **Next action:** none for QA-C01.02 — its final checkpoint is this commit. QA-C02, QA-C03 and D09 await explicit owner authorization. Physical Android and actual-Firebase sign-out remain pending at the 9.24 gate. No push or publish.

## Recovery note — QA-C01 acceptance verification (completed 2026-12-14)

- **Active task:** QA-C01 follow-up — verify the checkpoint against all original acceptance criteria: complete authenticated session shutdown, replacement-session isolation, genuine repository failure during shutdown, accepted-operation draining with committed-write preservation, and applicable SQLite/Firestore/Python verification.
- **Starting point:** QA-C01 checkpoint `9811dfc8fa216f064b65b046d92126dad30fc8d4`; reporting-policy checkpoint `62766ea3333a96657ae4e46a0d253449dacb84f6`.
- **Gap found:** the audit requires exercising the **complete sign-out path**; the four original regressions disposed a bare `ProviderContainer` with a fake repository only.
- **Added this round (tests only; no application source changed):**
  - `fake_task_repository.dart`: `shouldFailUpdate` (pre-gate failure, mirrors insert) and `failGatedWrites` (post-gate failure simulating a commit-time database error).
  - `task_notifier_test.dart` QA-C01 group +3: genuine repository failure during disposal reaches the caller without StateError; failed toggle while mounted resets the mutation flag and preserves state; a disposed session write cannot leak into a replacement session.
  - New `test/core/session/task_session_shutdown_test.dart` +2: real `UserSession.close()` (stubbed Firebase auth boundary, real SQLite) with a held writer — an accepted-but-uncommitted update fails with the genuine `database_closed` error (never a StateError), close completes, the closed session rejects new operations, the row is unchanged, and another user sees only their own storage; a committed update survives sign-out, reopens for its owner with its pending outbox upsert, and stays isolated from another user.
- **Probe evidence (deleted after use):** a temporary probe ran the shutdown scenario 5 times with identical outcomes — `update=ERROR SqfliteDatabaseException(database_closed)`, `close=CLOSED`, row unchanged — establishing deterministic host behavior before writing final assertions.
- **Finding (pre-existing, out of QA-C01 scope):** `TaskRepository` accesses `_databaseService.database` directly instead of using `DatabaseService.runOperation` (AGENTS.md §5 convention; Finance repositories comply). Consequence: task writes are not counted for operation draining at close; an in-flight uncommitted task write is aborted by database close with a genuine error rather than drained. No StateError reaches the caller. Recommend a separately approved follow-up.
- **Completed checks this round:** focused run **24/24 passed** (22 notifier + 2 session integration); `dart format` clean on all four touched test files; `flutter analyze --no-pub` clean (one unused import found and removed); Python backend suite rerun on the local venv — **2/2 OK** (0.215 s).
- **Firestore emulator:** not applicable and not run — rules and sync contracts unchanged; the environment lacks `firebase-tools` and the harness `node_modules`, and installing the toolchain is a network operation requiring separate authorization. The new session tests deliberately keep automatic sync paused, so they issue no Firestore calls.
- **Running:** none. The full serial `flutter test --no-pub --concurrency=1` completed with **734/734 passed, zero failures** (729 + 5 new); log: `life_saarthi_app/build/qa_c01_verification_full_regression.log`.
- **Blockers:** none.
- **Completed (cont.):** explicit `lib` + `test` format check: 246 files, only the two known QA-C03 files changed. Python backend suite rerun: 2/2 OK (local venv); stray `__pycache__` artifact removed. Firestore emulator: not applicable and blocked (rules/sync unchanged; `firebase-tools` and harness `node_modules` absent; toolchain install needs separate authorization).
- **Next action:** none for the verification round — its checkpoint is this commit. Proceed with approved QA-C01.02 below. No push or publish.
- **Approved follow-up (IN PROGRESS):** **QA-C01.02** — bring `TaskRepository` under the `DatabaseService.runOperation()` lifecycle contract, mirroring the Finance `isSessionClosing` + `_runOperation` pattern; provider wiring via `userSessionLifecycleProvider`; drain-assertion flip in `task_session_shutdown_test.dart`; new boundary/drain/atomicity/callback/complete-sign-out tests. Approved 2026-12-14 with twelve mandatory conditions (focused + full regression after each sub-step; separate local checkpoints; final gitignored report). The five sibling Tasks components sharing the bypass remain investigation-only findings — no modification without further authorization.

## Completion note — QA-C01 (completed 2026-12-14)

- **Active task:** QA-C01 — TaskNotifier shutdown safety (post-commit `StateError` on sign-out). Owner-authorized 2026-12-14. **Complete.**
- **Starting commit:** `a3f2da345df3b9124205dc2d76e373ed2410fba5`; application source `d8a2062299c59e4d925fab7dfe93751d998ccc91`.
- **Approach:** Regression-first. Write gates added to `FakeTaskRepository`; paused-write / dispose / release regressions added to `task_notifier_test.dart`; the pre-fix run reproduced the defect; `ref.mounted` guards added around post-commit publication and mutation bookkeeping in `TaskNotifier` add/update/toggle/delete.
- **Changed paths:** `life_saarthi_app/lib/features/tasks/presentation/providers/task_notifier.dart` (fix); `life_saarthi_app/test/features/tasks/fakes/fake_task_repository.dart` (write gates); `life_saarthi_app/test/features/tasks/presentation/providers/task_notifier_test.dart` (4 regressions); documentation updates.
- **Completed checks:** pre-fix focused run reproduced the defect (toggle/update/delete `StateController ... after dispose`; add `Cannot use the Ref ... after disposed`); post-fix focused **19/19 passed**; full serial `flutter test --no-pub --concurrency=1` **729/729 passed, zero failures** (725 baseline plus four); `flutter analyze --no-pub` clean; `dart format` on the three changed files zero changes; `git diff --check` and `git diff --cached --check` passed.
- **Formatting scope:** the source tree (`lib` + `test`, 245 files) shows only the two pre-existing QA-C03 files changed; the three QA-C01 files are clean. A root-level `dart format .` additionally fails on broken paths inside `build/` emulator-harness artifacts — recorded as an environmental limitation separate from the QA-C03 source debt.
- **Interruption record:** the first full regression attempt was interrupted by a session restart near test 395 (395 passed, zero failed). Its processes were terminated (IDE tooling untouched) and the suite rerun to completion with a persistent log at `life_saarthi_app/build/qa_c01_full_regression.log`.
- **Review:** security (removes a crash vector), performance (one boolean check per mutation; no new queries, API calls or Firestore operations), data integrity (the repository commits before the guard; committed rows persist), session isolation (`ref.mounted` scoped to the session container), disposal (disposed providers are never touched).
- **Not run:** Firestore emulator and Python suites — rules and sync contracts unchanged. Physical Android unaffected; all 19 cases remain pending at 9.24.
- **Blockers:** none.
- **Next action:** none for QA-C01. QA-C02, QA-C03 and D09 await explicit owner authorization. No push or publish without approval.

## Evidence and checkpoints

- QA-C01 acceptance-verification checkpoint (2026-12-14) — complete sign-out path covered; host 734/734; TaskRepository draining gap recorded and QA-C01.02 approved. Resolve its commit with `git log -1 --format=%H -- docs/CURRENT_STATE.md`.
- QA-C01 checkpoint (2026-12-14) — TaskNotifier shutdown-safety fix with four regressions; host 729/729, analyzer clean, focused formatting clean. Resolve its commit with `git log -1 --format=%H -- docs/CURRENT_STATE.md`.
- Implementation `d8a2062299c59e4d925fab7dfe93751d998ccc91`. SQLite v9. Continuity changes started at `8217dc5532a26a5f09e9d83cbf0c2d5916d175fe`. Earlier checkpoint `13e7fb0d99b5259a0340d4a3078107769d0153d6` added only the [pre-redesign audit](PRE_REDESIGN_QA_AUDIT.md). Resolve the latest continuity checkpoint with `git log -1 --format=%H -- docs/CURRENT_STATE.md`.
- Recorded 2026-12-13 host results — 725 Flutter passes (audit reports 15 included integrations, versus 16 earlier focused cases, [QA-C07 reconciliation pending](TEST_COVERAGE_MATRIX.md#qa-c07-reconciliation-pending)), 3 SQLite benchmarks and 2 Python tests passed, zero analyzer issues. Whole-tree formatting failed on two Tasks tests after an earlier changed-file pass. Two separate probes confirmed defects.
- Emulator evidence — 28 demo Firestore security tests passed. Android Finance refresh displacement fell from 37 px to 0 px in the [captured scenario](RENDERING_STABILITY_AUDIT.md).
- Physical Android — all 19 [combined cases](QA_ANDROID_9_24.md) pending. Record actual device outcomes against the [final candidate](QA_ANDROID_9_24.md#physical-qa-candidate), currently unselected before stable closure.

## Ordered work queue

Follow the [audit](PRE_REDESIGN_QA_AUDIT.md) for reproduction and measurement limits. Priorities require scope approval.

Use the [corrective task register](ROADMAP.md#corrective-tasks) for scope. QA-C01 was authorized and completed on 2026-12-14. The remaining six await explicit authorization.

- QA-C01 — **completed 2026-12-14** — fixed the post-commit `StateError` in [TaskNotifier](../life_saarthi_app/lib/features/tasks/presentation/providers/task_notifier.dart); see the [development log](DEVELOPMENT_LOG.md#qa-c01--tasknotifier-shutdown-safety-2026-12-14).
- QA-C02 separates [Insights](../life_saarthi_app/lib/features/insights/presentation/insights_screen.dart) failed reads from empty results and adds read-only retry.
- QA-C03 addresses `task_conflicts_screen_test.dart` and `task_sync_retry_button_test.dart` and verifies whole-tree formatting.
- QA-C04 investigates retained tabs across teardown. A leak is unproven.
- QA-C05 investigates startup. QA-C06 investigates rendering.
- QA-C07 runs comprehensive regression and reconciles integration counts.

Then finalize [D09](DECISIONS.md#d09) with the owner, obtain separate implementation authorization, implement approved changes, repeat verification, select the verified APK and complete 9.24.04.

## Resume safely

Continuity Steps 1 through 8 cover `README.md`, `AGENTS.md` and the state, handoff, decisions, roadmap, coverage, development log and 9.24 checklist in `docs/`. The documentation audit passed (see DEVELOPMENT_LOG.md). No application edits, interrupted tests, fresh product runs or new APK. Preserve unrelated changes. Check [workstation settings](AI_HANDOFF.md#workstation-preflight) before development.

After interruption inspect HEAD, status and both diffs before editing. Match unfinished paths to the approved task, check for running jobs and rerun any unconfirmed checks serially. Never reset unfamiliar edits or infer success from a partial run.

## PF batch recovery 2026-12-17 (supersedes earlier next actions)
From c061834, remote matched. Owner approved PF-04 through 08 sequentially, one final gate. D10 Level 2 for screen-only rendering (04–06), D11 UI validation (07), provider characterization only (08). No schema, financial logic or shared retry changes. PF-09–14 lack signed-off designs/milestones. Physical pending. Next PF-04 history and figures + screen tests. Logs build/agent_reports.

PF-04 screen-local previous page and totals plus gated bounds test written. Running scoped format and Finance regression including navigation/session.

04.log initial compile failure (non-const Semantics). Corrected overlay and caption braces. Recheck pending.

PF-04 (D10 L2, host) retain transaction rows and totals during query changes. 511 passed in 04b.log including gated row geometry and session tests. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-05.

PF-05 from d28c8b6. L2 Finance and Tasks presentation. Updating seven surfaces, then focused regression.

PF-05 seven surfaces changed, bounds checks in transactions, savings, budgets, task bulk plus existing account position checks. Running Finance/Tasks presentation and navigation/session checks.

PF-05 corrected missing Stack parenthesis found by formatter. Retrying scoped checks.

05.log savings paging fixture required explicit event list type. Corrected. Rerun failures after module run.

05.log 297 passed, 2 failures in new tests. Typed event fixture and pumped through pending 3s timer. Constrained account overlay for short viewports and exclude failed transfer reads from projections. Rerun four suites.

05b.log 59 pass, one ambiguous scrollable after introducing scrollable account overlay. Target the account list in scrollUntilVisible; rerun accounts.

PF-05 (D10 L2, host) stabilize notices, budget cards, balances and bulk actions. Finance and Tasks presentation + navigation/session 297 passed, 2 fixture failures corrected. Four-file retry 59 passed, 1 scroll finder corrected. Accounts retry 25/25. All affected cases passed across runs. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-06.

PF-06 L2 form-only. Preserve note/date fields while references load; regression transactions, navigation, responsive.

PF-06 (D10 L2, host) keep transaction and transfer fields stable during reference checks. 70/70 transactions, SQLite account integration, navigation and responsive tests including gated note bounds. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-07.

PF-07 L2 D11 completed ranges. Limit custom pickers and future navigation, preserving existing whole-period drill-down contracts.

PF-07 two picker callers share completed-range helper. Added typed future end and picker limit tests on all three surfaces. Running related UI tests.

07.log new Next period assertion matched RawTooltip. Targeted IconButton instead. Rerun reports and analytics.

PF-07 (D10 L2, host) limit completed date selection to today. 59 passed with two new tooltip finder failures, fixed. Transactions and reports rerun 36/36 including calendar tap and manual rejection on all three surfaces. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-08.1.

PF-08.1 L2 default Riverpod retry characterization with controlled manual read and virtual time. No production policy changes. Running Insights + Tasks notifier + Dashboard.

08.log 54/54. Default retry produced 3 reads (failed build, manual retry, timer) with pending or completed manual read. Braces lint fixed. Rechecking Insights and analysis. Await consolidated policy/design/schema reply, no new approvals assumed.

PF-08 (D10 L2, host) characterize scheduled reads during and after manual retry. 54/54 Insights, notifier and Dashboard plus 12/12 Insights after lint fix. PF-08.1 only, three reads in both cases, policy pending. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next consolidated verification.

PF final gate from 26680a4, D10 full verification. Running full Flutter including SQLite integration, benchmark, Python, analysis, format and whitespace serially. See build/agent_reports/gate.txt as jobs finish. Then Firestore emulator, one APK and consolidated checklist. Physical pending. No further approvals assumed.

Consolidated PF-01–08 cases added alongside all 19 Android cases in QA_ANDROID_9_24.md. Await full host outcomes and APK identity.

Full flutter test --no-pub --reporter expanded passed 782/782 (full.log, 06:02), including SQLite integration. Benchmark running, then backend and static checks. Firestore and release pending.

Owner expanded scope after interim baseline from 26680a4 (782 passed, benchmark 3/3 all six thresholds met, Python 2/2, analysis/format/whitespace passed). PF-08.2 default retry accepted, PF-09–12 L2 presentation approved, PF-13 and 14 separate L3 additive migrations approved. No physical checks until end. PF-09 summary and account styling, test both themes and responsive viewport.

PF09 first run 48 passed, 4 failures. Preserved borderless card contract and original header footprint for navigation. Recheck same suites.

PF-09 (D10 L2, host) emphasize current totals above opening balances. 52/52 account, archive and navigation tests after preserving borderless cards and header height. Includes light/dark hierarchy checks. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-10.

PF-10 L2 account carousel. Session screen holds separate active/archived IDs, natural card height, gestures and labelled navigation. Running account and navigation checks.

10.log 52 passed, new carousel switch test scrolled in wrong direction after successful swipe. Scroll back to selector before changing modes.

PF-10 (D10 L2, host) add accessible swipeable account carousel. 52 passed with one new test scroll failure then accounts 26/26. Narrow 2x gestures, 48px targets, per-tab state via mounted shell and per-filter selection. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-11.

PF-11 L2 compact category and transaction rows. Tone-coded category identity, date grouping and monetary emphasis. Run categories, transactions and navigation.

PF-11 (D10 L2, host) compact category cards and emphasize transaction date and amount. 89/89 categories, transactions and navigation with stable geometry and accessible actions. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-12.

PF-12 L2 Finance-only forms, filter and date dialogs. Verify insets and keyboard across existing responsive tests.

PF12 first run showed a 10px Material range dialog overflow on typed errors. Reduce input decoration padding without changing text scaling. Rerun date suites.

PF-12 (D10 L2, host) unify Finance form fields and inset-aware filters. 193 passed then corrected two typed range error overflows. 36/36 transaction and report rerun, keyboard and responsive coverage retained. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-13 L3.

PF-13 L3 from PF-12. Additive v10 denomination catalog with per-session CRUD. Check migration, duplicates, stale updates, persistence, isolation, widget and full suite.

PF-13 implemented DatabaseService/FinanceSchema, cash model, repository, providers, screen and menu. Updated current-version expectations, added isolated v9 preservation, CRUD, session and narrow input tests. Running scoped format, schema, cash and navigation.

PF-13 focused 36 passed, 1 narrow widget failed looking for offscreen form. Scroll until built. Rechecking.
PF-13 focused 36 passed then widget rerun 1/1 passed. Analysis clean. Starting mandatory complete PF-13 regression including SQLite. See 13-full.log. No emulator or physical claims.

PF-13 full run in progress. Four failures expected v9 from getVersion through lifecycle operations. Changed only five literal version assertions in test/core/services/database_operation_lifecycle_test.dart and test/core/session/finance_session_lifecycle_test.dart to 10. Rerun affected tests and verify complete gate.

PF-13 (D10 L3, host) persist note and coin denominations in schema v10. Focused 36 passed plus corrected widget 1/1. Full Flutter 781 passed and 4 stale version assertions failed. Only version expectations changed, both lifecycle files 23/23 on rerun. All cases passed across runs. Source format 256 clean. No ledger writes or sync. Scoped dart format, analysis and Git whitespace clean. Physical pending 9.24. Next PF-14 L3 and full consolidated verification.

PF-14 Level 3 additive v11 cash session history. Record one ledger snapshot and denomination lines in a single transaction, immutable UI history, exact BigInt math. Focused then complete consolidated gate.

PF-14 focused 50 passed, one count widget could not find offscreen field. Scroll before entry. Added duplicate-submit protection after successful reset and a test-only trigger verifying failure rolls back inserted count header.

## Recovery note � PF-14 takeover closure (in progress, 2026-12-17)

- **Active task:** PF-14 closure � takeover from Codex (usage limit) 2026-12-17. Owner approved the read-only takeover audit and continuation plan with mandatory requirements: preserve the existing PF-14 working tree (no reset/stash/discard); independent PF-13 Level 3 verification in an isolated temporary worktree at `8f1f5c5` as a separate gate (no silent combining); PF-14 widget coverage hardening before the L3 gate (archived history-only mode, empty/loading states, history pagination, history and denomination-line error/retry, duplicate submission, light/dark themes, 2x text, narrow/short/landscape viewports, keyboard and safe-area insets, widget-level session isolation, exact currency and variance presentation); financial integrity verification (non-destructive v9->v10->v11, exact integer paise, overflow and invalid quantity protection, atomic rollback, immutable snapshots, concurrent submission safety, user/session isolation, unchanged ledger after counts); full Level 3 gate with benchmark, Python suite and Firestore disposition; documentation and checkpoint only after host verification passes; one final release APK after all host gates with SHA-256 identity record; consolidated PF-01-PF-14 physical checklist; physical verification stays pending; no push or publish.
- **D10 classification:** Level 3 (schema migration + financial integrity) � full application regression mandatory.
- **Starting point:** HEAD `8f1f5c5` (PF-13 checkpoint, matches owner-reported). Working tree: PF-14 uncommitted implementation (16 modified files + 1 untracked `finance_cash_counts_screen.dart`) plus the three generated plugin files with empty diffs (line-ending noise, kept outside implementation commits). Audit confirmed code-complete PF-14, focused evidence `14.log` 50 passed/1 failed -> fixes -> `14b.log` 22/22 with clean analysis; L3 full regression NOT run; PF-13 gate evidence composite (781 + 4 stale assertions fixed in-commit, targeted reruns only); docs lack PF-14 rows.
- **Plan:** (1) widget coverage hardening for FinanceCashCountsScreen + repository same-day independence test; (2) focused rerun (schema, transaction repository, cash screen, new counts suite); (3) PF-13 isolated worktree verification at `8f1f5c5` (full suite, analyze, format, diff check); (4) PF-14 L3 full regression + analyzer + format + whitespace; (5) Finance benchmark + Python suite + Firestore disposition; (6) documentation reconciliation; (7) PF-14 checkpoint commit (PF-14 files only); (8) single final release APK + identity record; (9) consolidated physical checklist PF-01-PF-14; (10) final report + `build/agent_reports/LATEST_REPORT.md`.
- **Blockers:** none known.
- **Next action:** write the FinanceCashCountsScreen widget coverage tests.
PF-14 continuation 2026-12-18 from 8f1f5c5. Preserved pending v11 and new 15-test counts suite. Focused four-file run started (14-focused.log). Next separate PF-13 worktree gate and final PF-14 verification. No physical evidence.
PF-14 four suites 67/67 passed. Starting independent PF-13 Level 3 verification in build/pf13-check at 8f1f5c5. Logs isolated13-*.

PF-14 new concurrent-count test (finance_schema_test.dart) covers both transfer directions, date cutoff, explicit zero and isolated line items. QA_ANDROID_9_24.md includes PF-01–14 and TC-01–19. PF-13 independent gate running, then format and test new case before PF-14 full gate.
Independent PF-13 full, analyze, source format and whitespace checks all exited 0. Verifying the extra PF-14 concurrency test and consolidated PF-14 Level 3 suite. See pf14-*.

Independent worktree PF-13 8f1f5c5 fully green: 785/785 Flutter, analyzer clean, 256 files clean, git diff --check working and commit clean. PF-14 schema 22/22, including parallel counts, transfer cutoff, zero, immutable snapshots and rollback. Complete suite in progress.
Full PF-14 804/804. Formatting 258 clean, whitespace clean. Analysis reported an invalid override on unused test fake getter. Removed only that getter. Recheck counts + explicit SQLite integration, analyzer, formatting, benchmark and backend.
PF-14 full regression, analysis, lib/test formatting and git diff --check HEAD returned 0. Now running separate benchmark and Python checks. Firestore emulator and APK remain.
PF-14 recheck 30/30 counts + explicit SQLite integration, analyzer, format, whitespace passed. Benchmark and Python exited 0. Running current rules tests on the local Firestore emulator.

## PF-14 · 2026-12-18

PF-14 host gate, 2026-12-18, D10 Level 3 for schema and financial integrity. Independent PF-13 worktree at 8f1f5c5 passed 785/785, analysis, 256-file format check and Git whitespace. Removed temporary worktree after verifying it was clean. PF-14 focused 67/67 and schema 22/22 after adding concurrency. Full flutter test --no-pub --reporter expanded --concurrency=2 passed 804/804. Removed an unused invalid override from the test fake after analysis. Only test code changed. Counts and explicit SQLite integration rerun 30/30. Flutter analysis clean. Dart format verification on lib and test, 258 files unchanged. Git whitespace clean.

Windows host benchmark 3/3. At 100k rows, maxima in milliseconds and SELECT counts were history 7.327/2, search 7.198/1, balances 1137.746/4, budget 20.378/2, report 905.609/2, analytics 1257.583/3. All within review limits. Backend unittest 2/2. Firestore emulator 28/28 using JDK 17, checked-in test source and matching rules and lockfile in the cached demo harness. No production Firebase traffic. Logs in build/agent_reports (isolated13-*, 14-focused, 14-schema, pf14-*, firestore). No Android hardware evidence. PF-01–14 and 19 TC cases remain pending together at 9.24.04.

From 8f1f5c5. PF-14 files include v11 schema, cash and transaction repositories, count UI, providers, models and tests. No outstanding host regression. Next create the PF-14 local checkpoint, build one APK, verify identity and update the QA table. No push or stable closure.
PF-14 local implementation checkpoint d2652d86bc3f1362f144f225ae8af4090297a7a6. Starting single release build, manifest, signature, zipalign and copy digest checks. Logs release.log, signer.log, badging.log, apk.txt.

## Final host verification · 2026-12-18

2026-12-18 · PF-14 host candidate from d2652d86bc3f1362f144f225ae8af4090297a7a6. One flutter build apk --release --no-pub, 61,696,097 bytes. life_saarthi_app/build/qa-pf-d2652d8/app-release.apk matches the build output, SHA-256 728BBF73CEFA3C8E7D842B10137A9E038886897FB14835E1136C3B3A294FCAD2. Manifest com.lifesaarthi.app 1.0.0+1, min SDK 24, target 36. apksigner v2 verified Android Debug QA certificate SHA-256 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a. zipalign -c 4 passed. Flutter warns of future Gradle 8.14 and AGP 8.11.1 support changes. No install, push or publish.

Next 9.24.04: verify installed identity and run PF-01–14 plus TC-01–19 in [QA_ANDROID_9_24.md](QA_ANDROID_9_24.md) on compatible hardware. Record results against this exact digest before stable closure.

## 9.24.04 physical corrections · from d2652d8
Owner observations at 00:02.90–03.15, 00:36–39, 01:23–27. Only timestamp descriptions supplied. L2 Finance presentation substeps A filter bounds, B form preview/validation, C balances/notices/carousel, L3 consolidated host gate. Preserve prior APK evidence and v11. PF-13/14 device cases deferred. Starting A frame tests. Logs build/agent_reports/qa-*.

A red tests both widths: animated selected-chip geometry changes during overlapping income/all reads. Removed checkmark width transitions from five related Finance Wrap groups. Category picker uses a permanent avatar. Cash untouched. Running transactions, budgets, reports/analytics, navigation.

9.24.04 A · L2 filter layout. Five Finance chip groups keep stable widths. Income/All frame assertions at 490 and 320 px (2×) went red then green. Host qa-a 60 passed, analysis clean, changed Dart formatted. Device pending. Next B account preview and errors.

B from d9716cd. Added frame, validation and normalized duplicate regressions for add account. Running focused reproduction.

B reproduced all three failures. Scoped controller listeners for preview text, immediate amount replacement, revalidate failed fields and compare duplicate identity. Running add/edit/navigation.

9.24.04 B · L2 account form. Local preview listeners, no amount fade, revalidate corrected fields and retain normalized duplicate errors. Three red cases now green, qa-b2 add/edit/navigation 62 passed, analysis clean and changed Dart formatted. Device pending. Next C dashboard feedback and balances.

C from f2e96b9. L2 dashboard. Reproduce failed save/back, reorder, refresh notice obstruction. Existing same-scope aggregate can still mark retained data loading when a dependency has no value.

C red: second fast tap issued a second rejected write before rebuild, notice intercepted Add, first ID lost on reorder. Guard rejected identity, bound dock below scroll area and scope errors to initiating route. Retain prior total only for same ID set. Running account and navigation regressions.

C first pass: duplicate flow green, two test viewport errors (refresh control scrolled out, total outside shortened viewport). Scroll to header and compare geometry including clipped slivers. Use fixed sync icon with accessible tooltip also for transaction balance. Rerunning.

9.24.04 C · L2 dashboard. A rejected duplicate could be retried before rebuild and the notifier failure followed Back. Guard unchanged rejected names and keep feedback on its route. Bound notices below scrolling content. Pin even implicit carousel choices by ID. Preserve same-scope totals during missing-value reloads, signal pending balances. Host qa-c2 132 passed, analysis clean, changed Dart formatted. Exact physical flash and reset still need device confirmation. Next D related form/notice audit.

9.24.04 D from 3ee0717 · high priority due 2026-12-22. L2 field and overlay fixes only. Confirm stale profile and task titles clear without writes and category controls remain reachable. No auth/session logic changes. Full Level 3 consolidated gate follows.

D three red tests confirmed blocked category refresh and stale task/profile errors. Dock category status outside scroll content. Revalidate only existing validator errors on user interaction in related Finance, task and auth fields. Running affected presentations and navigation.

D qa-d 275 passed. Two braces lint findings corrected, added repeat failure dismissal test. Running Categories and analysis before checkpoint.

9.24.04 D · L2 related presentation audit. Confirmed stale profile/task validation and blocked Categories Refresh. Use field-local revalidation on existing errors and a bounded category status area. No changes to credentials, session lifecycle, repositories or v11. Host qa-d 275 passed, qa-d2 43 passed after brace cleanup and repeat dismissal coverage. Changed Dart formatted, analysis clean. Physical pending. Next Level 3 release verification.

9.24.04 Level 3 release gate at c3ab6e9 after d9716cd, f2e96b9 and 3ee0717. Starting full Flutter including SQLite integration, analysis, whole lib/test format check, Git whitespace, benchmark and Python serially. Check qa-final-gate.txt then run Firestore emulator and one release APK. All final outcomes unverified until recorded.

Level 3 c3ab6e9 · qa-final-full 811 passed in 4:09 including SQLite integration. flutter analyze --no-pub clean. dart --disable-analytics format --output=none --set-exit-if-changed lib test 259 files unchanged. git diff --check HEAD and d2652d8..HEAD clean. Benchmark at 100k, Python queued. Next isolate reconciliation for explicit log, Firestore, APK.

qa-final benchmark 3 passed, Python unittest test_main 2 OK. At 100k median ms for two exact balances 2143.504, report 815.991, analytics 775.029. Host measurements only. Starting explicit SQLite reconciliation and local Firestore rules tests.

Explicit SQLite lifecycle reconciliation 1 passed. Local Firestore emulator 28 passed, 0 skipped. All automated gates passed. Starting one flutter build apk --release --no-pub from c3ab6e9, then verify package, signature, alignment and exact copied bytes. No Android install.

9.24.04 · 2026-12-18 · D10 Level 3 release candidate c3ab6e9bb176761280d61d8f31df18be1424fd21. Full Flutter 811 passed including SQLite integration. Targeted reconciliation 1, benchmark 3, Firestore emulator 28 and Python 2 passed. Analysis clean, lib/test format verification 259 files unchanged, Git whitespace clean. Local QA only. Owner Android retesting pending using QA_ANDROID_9_24.md. PF-13/14 physical checks deferred.

life_saarthi_app/build/qa-pf-c3ab6e9/app-release.apk (61712481 bytes), SHA-256 3F331F1353F8E1F4038AB4140484F96ADAC17767BB5FB77A21C56E252973D618. Manifest com.lifesaarthi.app 1.0.0+1, SDK 24–36 (min/target). Android Debug QA signer SHA-256 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a. v2 signature, zipalign and byte hash of copy verified. Flutter warned of upcoming Gradle 8.14.0 and AGP 8.11.1 support changes.

No source edits after c3ab6e9. No installation or device QA performed. Next record physical results against this exact digest. Preserve unrelated generated desktop files. Logs under build/agent_reports/qa-*.

2026-12-18 · Planning only from 6acdee5, source c3ab6e9. 9.24.04 open. Drafting docs/PRODUCT_ROADMAP_2027.md and index for owner review. No implementation authorized. Prior logs and schema match. Next validate 145 IDs and review decisions.

2026-12-18 · [Planning register](PRODUCT_ROADMAP_2027.md) ready for review. Updated ROADMAP, DECISIONS, AI_HANDOFF and DEVELOPMENT_LOG. Validated 145 sequential entries, classifications, dependencies, risk, effort and links. No app changes, application tests or build in this planning task. Prior host evidence remains tied to c3ab6e9. Next obtain one consolidated owner response on gate, design and initial scope. No implementation before both authorization and gate resolution or explicit deferral.

2026-12-18 · FM planning from 6acdee5, documentation only. The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started. Reviewing platform feasibility and writing FUTURE_MODULES_ROADMAP.md. Next validate links, original NG rows, scope and whitespace before docs checkpoint.

FM-01–15 drafted. Updated the roadmap index and planning status without replacing any NG row. Candidate c3ab6e9 remains the historical QA build. Next verify all links, FM identifiers, identical NG rows and docs-only staged paths.

FM planning ready for documentation checkpoint. Original 145 NG table rows identical, FM-01–15 sequential, MVP/advanced or A/B/C markers, estimates, D10 and verification markers checked. Local links resolved. See build/agent_reports/fm-roadmap-validation.json. No code, migrations, platform permissions or application tests. Next executable scope is the already approved first slice, starting Home. Future FM work remains proposed.

2026-12-18 · UPI roadmap revision from dede436. Planning only. Owner prioritizes 9.30-B feasibility after the approved slice and its physical gate. Checking authoritative NPCI, RBI, bank, platform and provider sources. Next document twenty work items, review original registers, verify and checkpoint docs only.

9.30-B revision drafted in docs/UPI_MILESTONE_9_30_B.md with coordinated roadmap, FM/NG and project memory updates. Verifying the 20 IDs, original registers, local links, sources and documentation scope before checkpoint.

9.30-B planning verified against dede436. All 20 work IDs present, 11 local targets and 7 backlinks resolved, 19 references traced to research sources. All 145 NG rows, 15 FM headings and 13 original UPI checklist items preserved. Evidence under build/agent_reports/upi-*. Documentation only, no application or live payment tests. Next execute the already approved first slice starting Home, then its combined physical gate, then formal UPI feasibility.
2026-12-21 · AT-01 planning from clean 8082a55. Documentation-only D10 exception. Inspected Finance repository, platform manifest and session close. No runtime changes or device evidence. Next verify platform constraints and draft AT-01–09 with owner gates.

AT-01 dossier and memory drafted. Three package identities researched, zero verified formats. Proposed review-only pilot, durable migration and ledger contract pending. Next validate documentation links, registers, diff and local checkpoint. No emulator or physical run.
AT-01 planning complete. Verified nine milestone IDs and four local dossier targets; Git whitespace check passed. New work is documentation only. No application, emulator or physical tests executed. Next executable task remains NG-017/023a Home under the approved slice. AT pilot decision pending after combined QA.
