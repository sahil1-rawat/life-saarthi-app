# Physical-device feedback investigation (2026-12-15)

Investigation-only record. No application source, test or schema was modified for this task. The owner forwarded six physical-device feedback items plus six proposed improvements and requested a numbered implementation plan before proceeding with the remaining roadmap. QA-C03 was accepted complete; QA-C04 through QA-C07 are preserved unchanged. Nothing here is authorized for implementation without explicit owner approval.

## 1. Installed APK identity

No physical device was connected at investigation time (`adb devices` returned an empty list), so the definitive on-device check is pending; it is recorded as plan item PF-01 with exact commands.

### 1.1 Host-side verification (completed 2026-12-15, PF-01)

Host artifacts verified with checksums, package identity and build-type evidence. **Timestamps alone are not treated as definitive identity proof** — the SHA-256 checksums below are the identity anchors for these artifacts, and an installed APK on a device is only proven by pulling it from the device and hashing it (section 1.3).

| Artifact | SHA-256 | Size | Built | Nearest commit before build |
|---|---|---:|---|---|
| `app-release.apk` | `E4BE076FD396B58BAAAB5A424B3A4B0B74E72F624A585EAD7D44E8CD5E6407AF` | 61,450,141 B | 2026-12-13 21:48 | `d8a2062` 21:26 "fix(app): stabilize refresh rendering and tab state" |
| `app-debug.apk` | `BE4C36CBA014F70B8E40314FBCF4A38ED39062085711D5997185A4ADD56D755A` | 114,009,978 B | 2026-12-13 14:13 | `0ef0528` 13:39 "test(finance): verify premium finance release and combined Android QA" |

Package identity (aapt2 36.1.0 `dump badging`, release APK): `com.lifesaarthi.app`, versionCode `1`, versionName `1.0.0`, minSdk 24, targetSdk 36, compileSdk 36, label "Life Saarthi".

Build-type evidence (zip inspection): the release APK contains AOT `libapp.so` for arm64-v8a / armeabi-v7a / x86_64 and no kernel blob — a genuine Flutter **release** build. The debug APK contains `kernel_blob.bin` + `isolate_snapshot_data` and no `libapp.so` — a genuine Flutter **debug** build. `android/local.properties` records `flutter.buildMode=release`, `flutter.versionName=1.0.0`, `flutter.versionCode=1`, consistent with the release artifact.

**Caveats recorded per owner requirement:**

- The commit mapping is timeline inference, not cryptographic proof: a rebuild from the same commit would produce different checksums, and both artifacts share `1.0.0+1`, so on-device `versionName`/`versionCode` cannot distinguish them.
- The definitive installed-APK identity check requires the device (section 1.3) and remains **pending**.

### 1.2 What the artifacts could and could not have contained

- The release APK **includes** the `d8a2062` rendering-stability corrections, so the reported Categories flickering was observed **with those corrections in place** — the corrections did not remove the reported symptom.
- The release APK **excludes** QA-C02 (Insights failed-read handling). Any Insights behavior observed on the device (including retry interaction) reflects the **pre-QA-C02** surface: errors rendered as the empty state with no Retry button. Current source already differs; re-testing on a fresh build is required before judging that surface.
- The Categories screen source is unchanged since `82a1c04` (local category search) — well before the APK build — so the device observations map exactly to the current source analyzed below.

### 1.3 Pending on-device verification (PF-01, device not connected)

When a device is connected, in this order (no uninstall, no data clear — existing user data must be preserved):

1. `adb devices` — confirm exactly one authorized device.
2. `adb shell dumpsys package com.lifesaarthi.app | Select-String "versionName|versionCode|lastUpdateTime|firstInstallTime"` — record the installed package identity and timestamps.
3. `adb shell pm path com.lifesaarthi.app` — obtain the installed APK path(s).
4. `adb pull <installed apk path> <temp>` then `Get-FileHash -Algorithm SHA256` — compare against the section 1.1 checksums. A match proves the installed APK is one of these artifacts; a mismatch identifies it as a different build.
5. Rebuild a current-release APK from the authorized checkpoint (`flutter build apk --release`), record its SHA-256, and install with `adb install -r` (replace, **preserving user data**; never `adb uninstall` or `pm clear`).
6. Re-capture the six feedback observations on the fresh build and attach results here.

This is targeted baseline verification, not final physical QA; the consolidated physical-device QA policy (D08) and the 9.24 gate are unchanged.

## 2. Investigation findings

All findings are source-verified against current `main` (`9dd9f42`). Line numbers refer to current files.

### 2.1 Categories screen flickering during refresh — root cause confirmed

Mechanism (layout displacement, not data loss):

- `finance_categories_screen.dart` inserts conditional `_CategoryNotice` cards into the header Column **above** the card collection: "Loading categories…" (lines 389–394), "Refreshing categories…" (lines 395–400), action-error (lines 401–407), load-failure (lines 408–426). Every refresh inserts a full-height block between the controls and the grid (cards shift down), then removes it when the refresh finishes (cards snap back) — two vertical jumps per refresh.
- `FinanceCategoryNotifier._load` (`finance_category_notifier.dart` lines 155–187) preserves the category list during refresh (flags-only `_copyWith`; failure keeps the old list), so the data path is sound. The instability is purely the notice stack.
- `_mutate` re-runs `_load` after every create/edit/archive/restore (line 225), re-triggering the notice churn after each mutation.
- Compounding factor on low-end devices: every grid row performs two full intrinsic-height passes (`IntrinsicHeight` at lines 828–841) and re-runs whenever the sliver relayouts — i.e., on every notice insert/remove.
- The grid itself is stable: cards are keyed `ValueKey(category.id)` (line 795) and `showEmpty` (lines 311–316) correctly excludes `isRefreshing`.

### 2.2 Content displacement during loading and refreshing — mechanism inventory

Same insertion/replacement mechanism, screen by screen (scan-verified):

| Screen | Mechanism | Location |
|---|---|---|
| Categories | Notice stack above grid (2.1) | `finance_categories_screen.dart` 389–426 |
| Accounts | Progress row + refresh/mutation error notices inserted above the list; opening-balance summary appears after first load | `finance_accounts_screen.dart` 331–340, 364–393 |
| Transactions | Save/delete message as first ListView child (579–580); active-filter chip Wrap inserted/removed (293–316); figures card height changes with state (2.3) | `finance_transactions_screen.dart` |
| Transactions (list replacement) | Family-keyed history/summary providers: every debounced keystroke, chip, date or page change creates a new provider instance with no previous value, so `when(loading:)` replaces the whole populated list with a thin progress bar | `finance_transactions_screen.dart` 595–600; providers `finance_transaction_history_provider.dart` 37–54, `finance_transaction_figures_provider.dart` 17–30 |
| Figures | Totals/balance replaced by loaders on every family-key change; Transfer type with no account selected removes the whole figures surface | `finance_transaction_figures.dart` 35, 44–49, 88–111 |
| Recently Deleted | Feedback message inserted above entries | `finance_trashed_transactions_screen.dart` 114–115 |
| Savings goal details | History loader inserted **above** the still-visible event list during reload and append | `finance_savings_goals_screen.dart` 342–345; feedback at 267–268 |
| Transfer form | Loader→picker replacement (460–463); conditional balances block inserted after async check (507–513); footer growth | `finance_transfer_form_screen.dart` |
| Transaction form | noteOnly block inserted after async check (623–627); checking indicator; footer texts | `finance_transaction_form_screen.dart` |
| Bulk task sheet | Busy progress inserted above the list | `task_bulk_actions.dart` 488–493 |
| Budgets | Month-step family-argument change replaces loaded cards (inherent, 242–245 guarded for refresh); **`hasError` hides loaded cards even when `hasValue` is true** (246–251 + 151) | `finance_budgets_screen.dart` |
| Reports/Analytics | Period/account change switches family key → whole report replaced (skipLoadingOnReload does not help family-key changes) | `finance_reports_screen.dart` 126–132; `finance_analytics_screen.dart` 107–113 |
| Transfer balances | `isLoading` checked without `hasValue` → loaded balances flash back to a spinner on reload | `finance_transfer_balances.dart` 27–31 |
| Tasks | Skeleton only on true first load; refresh-safe (`skipLoadingOnRefresh` default + `refreshTasks()` never emits loading); FAB pop-in is floating/minor | `task_screen.dart` 196–197, 349–361 |

Missing stable keys (minor): savings allocation-history items (`finance_savings_goals_screen.dart` 348–366), Dashboard `_TodayFocusCard` (`dashboard_screen.dart` 477–484), analytics trend bars, transactions date headers. All major lists (transactions, categories, accounts, budgets, goals, tasks) are correctly keyed.

No destructive `setState`-clears-data-before-read patterns were found: all seven Finance providers and `TaskNotifier` retain loaded data during refresh/invalidate.

### 2.3 Similar rendering instability on other screens

Covered by the 2.2 inventory. Highest-impact after Categories: the Transactions screen (family-key list replacement + figures churn), Accounts (notice insertion), Transfer balances (spinner flash), Budgets (error hides loaded cards). The Tasks screen and Insights are refresh-stable by design.

### 2.4 Future-date availability in Transaction History filters — confirmed

- The history filter bottom sheet allows fully future ranges: `showDateRangePicker(firstDate: DateTime(1), lastDate: DateTime(9999, 12, 31))` at `finance_transactions_screen.dart` lines 165–171; the selected range flows into the query unvalidated (`_filters` lines 67–79; no clock comparison anywhere).
- Reports/Analytics custom periods are equally future-permissive: `finance_period_controls.dart` lines 66–71.
- **Contrast — creation paths clamp to today:** transaction and transfer forms use `finance_completed_date_picker.dart` (`lastDate: today`, lines 25–29) plus save-time rejection `FinanceTransactionIssue.futureDate`; the account opening-balance date also caps at today.
- Impact: a future-only filter range can never match data, so the UI shows an empty list/reports with no explanation — inconsistent with what users can create, and a likely source of "missing data" reports.

### 2.5 Dashboard loading-before-error masking — confirmed

- `dashboard_screen.dart` `_buildTaskContent` checks `taskState.isLoading && !taskState.hasValue` (line 176 → skeletons) **before** `taskState.hasError && !taskState.hasValue` (line 190 → error + Retry). The Dashboard watches the same `taskNotifierProvider` (line 104) as Insights.
- riverpod 3.4.3 emits a failed build as a composite state (`isLoading` true alongside `hasError`, QA-C02 probe-verified), so the skeleton branch wins for the entire automatic-retry window — up to 10 attempts with exponential backoff, roughly 38.6 seconds — before the error branch can appear. After retries are exhausted the state settles to pure `AsyncError` and the error UI appears.
- Net user-visible defect: on a failed task read, Home shows skeletons for ~38.6 s instead of an immediate error with Retry.

### 2.6 Riverpod automatic retry × manual retry in Insights — interaction modeled

- `TaskNotifier.refreshTasks()` (`task_notifier.dart` lines 95–119) issues its own guarded read (`_stateRevision`/`_refreshRequestId`) but does **not** cancel riverpod's pending element retry timer and does **not** reset `_retryCount`.
- Interaction consequences after a failed initial build:
  1. A manual Retry while a scheduled build retry is pending produces **two concurrent reads** (manual + scheduled).
  2. A scheduled retry that fires after a successful manual retry re-reads the database and re-publishes — an extra, unnecessary operation (content stays stable because `hasValue` guards the screens, but the read count is inflated).
  3. `_retryCount` resets only on dependency change, so a long failure session keeps re-arming the backoff window.
  4. The manual Retry cannot observe or stop the automatic schedule — users see "Retry" while background retries run silently.
- The installed APK predates QA-C02, so device-side Insights observations reflect the old error-as-empty behavior. The interaction above exists in current source and needs a targeted characterization test before any policy change (plan item PF-08).

## 3. Why the reported flickering may persist despite prior corrections

- `d8a2062` (and baseline `d28cbfd`) fixed **data-loss** mechanisms: figures replaced by loaders during invalidation, tab churn, clock-driven rebuilds. The scan confirms those guards work — providers retain loaded data and `skipLoadingOnRefresh` defaults hold.
- The reported flickering/displacement is a **different mechanism the corrections never addressed**: conditional notice/banner insertion above scrollable content, and family-keyed provider replacement of whole lists. Those remain in current source (2.1, 2.2).
- Prior verification was host + emulator only. [RENDERING_STABILITY_AUDIT](RENDERING_STABILITY_AUDIT.md) records all 19 physical cases pending and physical-hardware scroll jank explicitly unverified. Host/emulator tests pin data retention and rebuild counts; they do not pin **layout position stability** under notice insertion on real devices.
- Physical-device amplifiers never measured: per-row `IntrinsicHeight` in the Categories grid (two intrinsic passes per row per relayout), `SliverLayoutBuilder` rebuilds, and full-list relayout when banners insert — all more visible on low-end GPUs.
- The installed APK also predates QA-C02/C03, so at least the Insights observations do not reflect current code.
- **Do not treat previously passing tests as proof of physical rendering stability** — confirmed: no existing test asserts that a screen's content bounds stay fixed across a refresh cycle on any screen except the Dashboard account-figure case from the audit.

## 4. Proposed improvements recorded (owner-proposed, 2026-12-15)

Recorded for separate approval; none authorized yet. All require owner design/spec approval before implementation.

1. **Premium Finance dashboard** — visual refinement of the Finance accounts dashboard. Aligns with the existing proposed decision **D09** (owner direction of 2026-12-14: balanced dashboard, quick account access, compact monthly summary), which remains proposed and awaits design review.
2. **Account carousel with icon-only layout selector** — carousel presentation for accounts; list/grid selector reduced to icon-only controls (the existing `FinanceAccountLayout` enum and the Categories screen's icon `_CategoryChoice` pattern provide the foundation). Also covered by D09's proposed direction (manually moved carousel, no automatic rotation, accessible icon-only selector).
3. **Improved Categories and Transaction screens** — should build on the PF-03/PF-04/PF-05 stability corrections, not compete with them.
4. **Premium forms and filter bottom sheets** — unified form/bottom-sheet styling across Finance forms and filters.
5. **Cash Denomination Tracker for notes and coins** — new capability; no denomination concept exists in the codebase today. Implies new tables (additive schema migration v9 → v10).
6. **Physical cash counts separate from ledger balances** — count sessions and reconciliation variance, strictly separate from ledger balances. New tables; depends on 5.

## 5. Numbered implementation plan (recommended order)

IDs use a `PF-` prefix (Physical Feedback) to keep the existing QA-C04 through QA-C07 identifiers untouched. Each item states: root cause or hypothesis, affected files, proposed correction, acceptance criteria, D10 risk classification, required verification. **No item may start without explicit owner approval.**

### Binding acceptance requirements for subsequent rendering corrections (owner, 2026-12-15)

Every rendering-correction item below (PF-03, PF-04, PF-05, PF-06 and any improvement built on them, e.g. PF-11/PF-12) must satisfy ALL of the following, verified with widget tests that assert bounds/positions, not just widget presence:

1. **Zero unintended content displacement during refresh.**
2. **Stable scroll position** across refresh cycles and tab switches.
3. **Preservation of valid loaded data** during refresh, invalidation and failure.
4. **No loading, empty or error-state flashing** over already-valid content.
5. **No stale filter results presented as current results** (a pending filter/page change must be distinguishable from loaded data for the active filter).
6. **No cross-session data leakage** (real-session isolation coverage where the surface is session-scoped).

### PF-01 — Verify installed APK identity and capture a feedback baseline

- **Status:** host-side verification **completed 2026-12-15** (checksums, package identity and build-type evidence recorded in section 1.1; Git checkpoint at the time: `8cdf193`). On-device verification **pending** — no device connected; exact data-preserving procedure recorded in section 1.3.
- **Root cause / hypothesis:** prerequisite — device feedback may come from an older build (confirmed: release APK predates QA-C02/C03); every later fix must be re-tested on a current build before conclusions.
- **Affected files:** none (device + artifact verification; record results in this document).
- **Proposed correction:** connect the device; run the section 1.3 procedure (dumpsys package identity, `pm path`, pull + SHA-256 compare against section 1.1); rebuild a current-release APK from the authorized checkpoint and record its SHA-256; install with `adb install -r` only — **never uninstall or clear application data; existing user data must be preserved**; re-capture the six feedback observations on the fresh build.
- **Acceptance criteria:** device package identity recorded (version, lastUpdateTime, firstInstallTime, artifact hash match/mismatch); a clear statement of which build produced each feedback item; fresh-build re-observations attached. Timestamps alone are never treated as definitive identity proof.
- **D10 classification:** verification-only (no application code); no application test runs applicable.
- **Required verification:** adb output recorded in this document; rebuilt APK checksum/timestamp recorded. Targeted baseline verification only — the consolidated physical QA policy (D08) and the 9.24 gate are unchanged.

### PF-02 — Fix Dashboard loading-before-error masking

- **Status:** implemented host-side 2026-12-15 (owner-authorized; D10 Level 2). The error branch is checked before the loading branch; the Retry button gained the InsightsErrorState-style in-flight guard (read-only); the shared Riverpod retry policy is unchanged. The regression test reproduces the composite-state defect under the production default retry policy (`triggerRetry` in element.dart verified at source: retry scheduled → composite `AsyncLoading` carrying the error; retry null → plain `AsyncError`). Focused 9/9; Level 2 dependent regression 228/228; analyzer and source-tree format clean. Physical re-check remains pending at the 9.24 gate. See the [development log](DEVELOPMENT_LOG.md#pf-02--dashboard-loading-before-error-masking-correction-2026-12-15).
- **Root cause:** confirmed — `_buildTaskContent` checks loading before error; riverpod composite failed-build state keeps `isLoading` true, so skeletons mask the error for the whole ~38.6 s auto-retry window (`dashboard_screen.dart` lines 176/190).
- **Affected files:** `lib/features/dashboard/presentation/dashboard_screen.dart`; new dashboard widget tests.
- **Proposed correction:** check `hasError && !hasValue` **before** `isLoading && !hasValue` (the QA-C02 Insights pattern); skeletons remain for true first loads only.
- **Acceptance criteria:** widget test proves a failed task read with no data shows the error + Retry immediately (no skeleton); first-load skeleton behavior unchanged; existing dashboard tests pass.
- **D10 classification:** Level 2 — screen-level change; affected/dependent-module regression (dashboard tests, task notifier tests).
- **Required verification:** focused dashboard tests + dependent regression; analyzer; format; `git diff --check`; physical re-check at the 9.24 gate.

### PF-03 — Fix Categories refresh displacement (primary reported symptom)

- **Status:** implemented host-side 2026-12-15 (owner-authorized; D10 Level 2). The seven conditional inline notices moved into a single top-anchored overlay status banner inside a `Stack` over the scroll view (zero layout impact on scroll content; the banner exists only while a notice is active; the originally planned bottom anchor was rejected by existing archive/restore tests); per-row `IntrinsicHeight` replaced with a measured `_TwinRow` (one loose pass per card, stretch only shorter cards — no intrinsic traversals, no fixed heights). Nine bounds-capturing stability tests cover all eight owner scenarios plus dual-session isolation and 2× text. Focused 43/43; Level 2 dependent regression 510/510; analyzer and source-tree format clean. Physical re-check remains pending at the 9.24 gate. See the [development log](DEVELOPMENT_LOG.md#pf-03--categories-refresh-displacement-and-flickering-correction-2026-12-15).
- **Root cause:** confirmed — `_CategoryNotice` stack inserted above the keyed grid on every refresh/post-mutation reload (lines 389–426); `IntrinsicHeight` per grid row amplifies relayout cost (lines 828–841).
- **Affected files:** `lib/features/finance/presentation/screens/finance_categories_screen.dart`; existing `test/features/finance/presentation/screens/finance_categories_screen_test.dart`.
- **Proposed correction:** render transient refresh/loading feedback **without shifting the grid** — preferred: an overlay (Stack-positioned banner) or a reserved fixed-height notice slot; keep failure notices reachable (overlay or reserved slot with stable height); replace `IntrinsicHeight` rows with a measured/fixed row height or `SliverGrid`-style equal tiles. Keep all a11y semantics (`liveRegion`, announcements).
- **Acceptance criteria:** widget test pins grid card positions stable across a full refresh cycle (insert + removal) — the position-stability pattern the audit introduced for the Dashboard; refresh feedback still perceivable; failure notice still reachable; existing Categories tests pass; no `IntrinsicHeight` remains in the grid builder.
- **D10 classification:** Level 2 — screen layout change with widget-test coverage.
- **Required verification:** focused Categories tests + new position-stability test; dependent Finance screen regression; physical re-check at 9.24.

### PF-04 — Stabilize Transactions list and figures against family-key replacement

- **Root cause:** confirmed — family-keyed history/summary providers create a new instance per filter/search/page change with no previous value, so `when(loading:)` replaces the whole populated list and figures card with thin progress bars (`finance_transactions_screen.dart` 595–600; `finance_transaction_figures.dart` 88–111).
- **Affected files:** `finance_transactions_screen.dart`, `finance_transaction_figures.dart`, possibly `finance_transaction_history_provider.dart` / `finance_transaction_figures_provider.dart`; related tests.
- **Proposed correction:** keep the last loaded page visible while a new filter/page loads (overlay progress or retain-previous-result presentation); figures keep their last values with a stable-height pending hint instead of collapsing to a loader; preserve pagination semantics and the existing invalidate-after-save behavior.
- **Acceptance criteria:** no whole-list collapse on debounced search, chip, date or page change; figures card height stable; existing transactions tests pass; new retention/position tests added.
- **D10 classification:** Level 2 — screen + provider-presentation change; affected-module regression.
- **Required verification:** focused transactions/figures tests + dependent regression; physical re-check at 9.24.

### PF-05 — Stabilize notice/banner displacement on the remaining screens

- **Root cause:** confirmed — same insertion mechanism on Accounts (364–393), Transactions save message (579–580), Recently Deleted (114–115), Savings details loader-above-events (342–345), Bulk sheet (488–493); plus two guard defects: Budgets `hasError` hides loaded cards despite `hasValue` (246–251 + 151) and `FinanceTransferBalances` checks `isLoading` without `hasValue` (27–31).
- **Affected files:** `finance_accounts_screen.dart`, `finance_transactions_screen.dart`, `finance_trashed_transactions_screen.dart`, `finance_savings_goals_screen.dart`, `task_bulk_actions.dart`, `finance_budgets_screen.dart`, `finance_transfer_balances.dart`; related tests.
- **Proposed correction:** per screen, move transient notices to overlay/reserved-slot presentation; add `!hasValue` guards where data exists (Budgets error branch, Transfer balances). Split into one sub-step per screen if the diff grows.
- **Acceptance criteria:** per-screen widget tests pin content stability across refresh/mutation cycles; Budgets keeps loaded cards on reload error; Transfer balances never flash a spinner when a value exists; all existing tests pass.
- **D10 classification:** Level 2 — broad but mechanical; dependent-module regression across Finance + Tasks presentation.
- **Required verification:** affected-module regression (Finance screens, task bulk sheet); physical re-check at 9.24.

### PF-06 — Stabilize form conditional blocks (lower priority)

- **Root cause:** confirmed — Transaction/Transfer forms insert async-check-dependent blocks mid-form (noteOnly, checking indicator, balances, footer texts), shifting fields while checks run (`finance_transaction_form_screen.dart` 602–650; `finance_transfer_form_screen.dart` 460–559).
- **Affected files:** `finance_transaction_form_screen.dart`, `finance_transfer_form_screen.dart`; related form tests.
- **Proposed correction:** reserve space or defer non-critical blocks until checks settle; keep primary actions reachable throughout (AGENTS.md §16).
- **Acceptance criteria:** form field positions stable while dependency checks are in flight; existing form tests pass; new stability tests added.
- **D10 classification:** Level 2.
- **Required verification:** focused form tests; dependent regression; physical keyboard/inset check at 9.24.

### PF-07 — Make date-filter future availability consistent (owner decision recorded)

- **Owner decision (2026-12-15, decision D11):** **Option A.** Restrict completed transaction history, transaction reports and historical analytics date filters to **today or earlier**. Validate **both calendar selection and manual input** (the picker's typed date fields as well as the calendar grid). Preserve legitimate future dates for tasks, budgets, savings goals and other planning features (savings target dates, budgets and any planning horizon stay future-capable).
- **Root cause:** confirmed — history filter and Reports/Analytics custom ranges allow year 9999 while creation clamps to today (`finance_transactions_screen.dart` 165–171; `finance_period_controls.dart` 66–71; `finance_completed_date_picker.dart` 25–29).
- **Affected files:** `finance_transactions_screen.dart`, `finance_period_controls.dart`, `finance_reports_screen.dart`, `finance_analytics_screen.dart`; related filter tests.
- **Proposed correction:** clamp the affected pickers' `lastDate` to today via the existing clock source; add input validation for manually typed dates (reject or clamp future selections with the existing error-text pattern); leave planning-feature pickers untouched.
- **Acceptance criteria:** the three completed/historical surfaces cannot accept future end dates through calendar or manual input; planning-feature date pickers still accept future dates; "All dates" behavior unchanged; repository queries untouched; tests pin the behavior on both input paths.
- **D10 classification:** Level 2 — UI-level clamp; no repository/schema change.
- **Required verification:** focused filter tests (calendar + manual input paths); dependent regression; implementation requires explicit authorization (not yet granted — PF-01 is the only authorized item).

### PF-08 — Targeted verification of Insights auto-retry × manual retry, then policy decision

- **Root cause:** modeled (2.6) — `refreshTasks()` does not cancel riverpod's pending element retry timer or reset `_retryCount`; manual Retry can race scheduled build retries (duplicate reads, extra post-success reads, silent background schedule).
- **Affected files:** characterization tests only in the verification sub-step; any policy change would touch shared provider configuration (`ProviderContainer`/provider `retry`) — shared infrastructure.
- **Proposed correction:** sub-step 1 — write characterization tests pinning the actual interaction (manual retry during pending auto-retry; scheduled retry after manual success; read counts); no production change. Sub-step 2 — owner decision between: (a) keep the default policy and accept the extra reads (documented), (b) override `retry` for the task provider(s) to disable auto-retry, or (c) app-wide retry policy change.
- **Acceptance criteria:** sub-step 1 — tests pass and document real behavior; sub-step 2 — chosen policy implemented with regression coverage and no duplicate-read regression in the Insights/Tasks refresh paths.
- **D10 classification:** sub-step 1 Level 2 (tests only); sub-step 2 **Level 3** if it changes shared provider/retry infrastructure (full regression mandatory) — requires explicit approval.
- **Required verification:** focused provider tests at Level 2; full application regression for any Level 3 sub-step.

### PF-09 — Premium Finance dashboard (improvement; owner spec required)

- **Root cause / hypothesis:** owner-proposed improvement; builds on PF-02/PF-03 stability so the premium layout does not reintroduce displacement.
- **Affected files:** `finance_accounts_screen.dart`, `finance_dashboard_colors.dart`, `finance_ui.dart`, `finance_account_card.dart`, `finance_opening_balance_summary.dart`; new widget tests.
- **Proposed correction:** owner-approved visual specification (hierarchy, cards, spacing, light/dark) implemented presentation-only.
- **Acceptance criteria:** spec met; existing tests pass; new layout tests incl. 320px viewport, 2× text scale, light/dark; no displacement regressions (position-stability tests still pass).
- **D10 classification:** Level 2 — presentation-only; escalate to Level 3 if shared theme/core-widget infrastructure changes.
- **Required verification:** widget tests + dependent regression; physical visual check at 9.24.

### PF-10 — Account carousel with icon-only layout selector (improvement)

- **Root cause / hypothesis:** owner-proposed improvement; existing `FinanceAccountLayout` enum and the Categories icon `_CategoryChoice` pattern provide the foundation.
- **Affected files:** `finance_accounts_screen.dart`, `finance_account_card.dart`, new carousel widget; tests.
- **Proposed correction:** carousel presentation with page indicator; icon-only list/grid selector with accessible labels/tooltips; scroll position and layout preference retained across tab switches (existing session-scoped preference pattern).
- **Acceptance criteria:** carousel interactions tested; selector accessible (semantics labels, 48px targets); no displacement regressions; existing account tests pass.
- **D10 classification:** Level 2.
- **Required verification:** widget tests (carousel, 320px, text scaling); physical check at 9.24.

### PF-11 — Improved Categories and Transaction screens (improvement; after PF-03/PF-04/PF-05)

- **Root cause / hypothesis:** owner-proposed improvement; must build on the stability corrections so the improved screens inherit position-stable presentation.
- **Affected files:** `finance_categories_screen.dart`, `finance_transactions_screen.dart` and their widgets; tests.
- **Proposed correction:** owner-approved specification applied on top of the corrected stable base.
- **Acceptance criteria:** spec met; all PF-03/PF-04/PF-05 stability tests still pass; new layout tests.
- **D10 classification:** Level 2.
- **Required verification:** widget tests + dependent regression; physical check at 9.24.

### PF-12 — Premium forms and filter bottom sheets (improvement)

- **Root cause / hypothesis:** owner-proposed improvement; unified styling across Finance forms/filters; must preserve AGENTS.md §16 inset/keyboard behavior.
- **Affected files:** `finance_transaction_form_screen.dart`, `finance_transfer_form_screen.dart`, `finance_account_form_screen.dart`, `finance_category_form_screen.dart`, the transactions filter bottom sheet, `finance_completed_date_picker.dart`; tests.
- **Proposed correction:** owner-approved design tokens applied consistently; keyboard/inset handling preserved.
- **Acceptance criteria:** spec met; inset/keyboard tests pass; existing form tests pass.
- **D10 classification:** Level 2; escalate if `core/widgets` shared infrastructure changes.
- **Required verification:** widget tests with simulated insets/keyboard; physical check at 9.24.

### PF-13 — Cash Denomination Tracker for notes and coins (new feature; milestone approval required)

- **Root cause / hypothesis:** owner-proposed new capability; no denomination concept exists in the codebase. Implies new tables and an **additive** schema migration (v9 → v10) — non-destructive, data-preserving.
- **Affected files:** new feature area (`lib/features/finance/data/models|repositories`, `presentation`), `DatabaseService` migration, schema documentation, tests.
- **Proposed correction:** denomination model (notes/coins, integer paise values), repository under `runOperation()`, CRUD + persistence UI; monetary arithmetic in integer paise only (AGENTS.md §9).
- **Acceptance criteria:** owner-approved milestone spec; additive migration test proving v9 data survives v10; CRUD/persistence/session-isolation tests; no floating-point money.
- **D10 classification:** **Level 3** — schema migration + financial integrity; full application regression mandatory; major-milestone completion gate applies.
- **Required verification:** migration tests, focused feature tests, full regression, Firestore/sync contracts untouched (verify), physical check at 9.24.

### PF-14 — Physical cash counts separate from ledger balances (new feature; after PF-13)

- **Root cause / hypothesis:** owner-proposed new capability; count sessions and reconciliation variance must stay strictly separate from ledger balances (an invariant to encode in the repository, not only the UI).
- **Affected files:** new feature area extending PF-13, migration, tests.
- **Proposed correction:** count sessions (per account/date), denomination entry reusing PF-13, variance vs ledger balance computed but never written back to ledger balances; count history.
- **Acceptance criteria:** separation invariant tested (counts never mutate ledger balances); variance math exact in paise; session isolation; additive migration preserved.
- **D10 classification:** **Level 3** — schema + financial integrity; full regression mandatory.
- **Required verification:** as PF-13.

**Recommended implementation order:** PF-01 → PF-02 → PF-03 → PF-08 (sub-step 1) → PF-04 → PF-05 → PF-06 → PF-07 → PF-09 → PF-10 → PF-11 → PF-12 → PF-13 → PF-14. Rationale: identity verification first (trust the feedback), then the two smallest confirmed fixes, then the retry characterization (informs a Level 3 decision), then the broader displacement corrections in descending user impact, then the behavior decision, then improvements in dependency order, and finally the two schema-level features last with their own milestone approvals.

## 6. Pending verifications carried forward

- On-device APK identity check (PF-01 commands above) — device not connected at investigation time.
- All 19 combined Finance Android QA cases remain pending at the 9.24 gate; physical scroll jank and rendering stability remain unverified on hardware (RENDERING_STABILITY_AUDIT).
- QA-C04 through QA-C07 remain authorized-pending as recorded; this investigation does not start or supersede them.

## Host evidence 2026-12-17

PF-04–07 implemented, see development log. PF-08.1 default policy confirmed in Insights widget tests. A failed build, manual Retry, and scheduled retry yield three repository reads whether manual success precedes the timer or the manual read remains gated. No further read after 45 seconds of fake time. PF-08.2 policy and PF-09–14 remain separate owner decisions.

## PF-14 · 2026-12-18

The subsequent owner decisions in DECISIONS.md authorized PF-09–14 and accepted the default retry behavior measured in PF-08. All approved host implementations passed verification. The [combined physical checklist](QA_ANDROID_9_24.md) remains pending.

- 9.24.04 A · L2 filter layout. Five Finance chip groups keep stable widths. Income/All frame assertions at 490 and 320 px (2×) went red then green. Host qa-a 60 passed, analysis clean, changed Dart formatted. Device pending. Next B account preview and errors.

- 9.24.04 B · L2 account form. Local preview listeners, no amount fade, revalidate corrected fields and retain normalized duplicate errors. Three red cases now green, qa-b2 add/edit/navigation 62 passed, analysis clean and changed Dart formatted. Device pending. Next C dashboard feedback and balances.

- 9.24.04 C · L2 dashboard. A rejected duplicate could be retried before rebuild and the notifier failure followed Back. Guard unchanged rejected names and keep feedback on its route. Bound notices below scrolling content. Pin even implicit carousel choices by ID. Preserve same-scope totals during missing-value reloads, signal pending balances. Host qa-c2 132 passed, analysis clean, changed Dart formatted. Exact physical flash and reset still need device confirmation. Next D related form/notice audit.

- 9.24.04 D · L2 related presentation audit. Confirmed stale profile/task validation and blocked Categories Refresh. Use field-local revalidation on existing errors and a bounded category status area. No changes to credentials, session lifecycle, repositories or v11. Host qa-d 275 passed, qa-d2 43 passed after brace cleanup and repeat dismissal coverage. Changed Dart formatted, analysis clean. Physical pending. Next Level 3 release verification.

- 9.24.04 · 2026-12-18 · D10 Level 3 release candidate c3ab6e9bb176761280d61d8f31df18be1424fd21. Full Flutter 811 passed including SQLite integration. Targeted reconciliation 1, benchmark 3, Firestore emulator 28 and Python 2 passed. Analysis clean, lib/test format verification 259 files unchanged, Git whitespace clean. Local QA only. Owner Android retesting pending using QA_ANDROID_9_24.md. PF-13/14 physical checks deferred.
