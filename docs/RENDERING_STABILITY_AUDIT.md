# App-wide rendering stability audit after 9.24.03

Baseline `d28cbfdba0a48080577774eb0055fa314f23ab4a`. The single corrective sub-step covers session tab retention, refresh rendering, and narrowly scoped widget updates. This review keeps the current Finance UI and session database model.

## Findings from source and host checks

| Screen or route | Finding and correction |
|---|---|
| Startup, sign-in, registration, password recovery and email verification | Sign-in and registration own their form controllers. Email verification cancels its resend timer on exit. The authenticated gate now watches authentication-operation loading only in the signed-in branch where it can affect routing. Authentication streams and verification refresh triggers retain their existing ownership. |
| Home | The shared clock could rebuild the whole dashboard on a tick with identical displayed values. The visible Home now listens for date and greeting changes, drops its listener while its tab is hidden, and recomputes on return. |
| App shell and More, profile flows | Switching tabs disposed the outgoing view. The session shell now mounts each tab on first visit, keeps its scroll controller and view state, and excludes hidden tabs from focus and ticker updates. A replacement authenticated session still tears down the whole shell. Profile edits and sign-out keep their existing route and operation guards. |
| Tasks list, filters, add/edit sheets and details | Mutation state is observed at the affected row. Confirmation callbacks check whether the screen is still mounted. Saved list position and local filters survive tab switches. Form controls, async completion and draft handling were reviewed through the existing widget and session checks. |
| Task conflicts and sync retry | Conflict detail reads remain request-scoped and the existing disposal test covers late replies. The visible retry countdown follows the tab's ticker mode, while the sync engine retains its existing retry schedule. |
| Insights | The screen treated an unresolved initial tasks read as an empty task set. It now waits for the first result before displaying the empty state. Insights and Tasks continue to share the same task notifier. |
| Finance accounts, archived view, add/edit and archive confirmations | Explicit refresh invalidated balance reads, which replaced populated card figures with loaders. Loaded account refresh feedback stays in the existing refresh control so it does not insert a row above the cards. Figures retain previous same-account values while refreshing, and the dashboard retains the last complete same-scope aggregate while component reads finish. Scope changes, first loads, errors and monetary bounds have distinct handling. Account forms and confirmation flows retain their existing preview and mutation contracts. |
| Finance categories, Add/Edit, icon picker and archive/restore | Category search is local, and uses the same category state in List and Grid. Controllers and picker routes are scoped to the authenticated view. Existing widget and SQLite integration coverage exercises route ownership, search and write reconciliation. |
| Income and Expense forms, transfers and history | Draft controls, date/account constraints, duplicate save guards and stale edits retain their existing scope. Same-request History and figures keep their loaded data during invalidation. Edit/delete actions are gated while a displayed History page is being refreshed. New filters and cursors have their own provider keys. |
| Recently Deleted | A loaded cursor page remains visible while it refreshes. Restore and page changes are gated during that check. Archive status and optimistic versions are still enforced by the repository. |
| Budgets, reports and spending analytics | A ledger revision no longer replaces the loaded same-scope presentation with a loader. Future-provider keys still distinguish dates, budget months and report scopes. Budget edits remain gated during a reload. Chart trend changes stay local, and Finance history drill-down retains its existing filters. |
| Savings Goals, goal details, goal/event forms and event history | The list and detail totals avoid a loader if the requested result already has data. Event history retains its explicit page state and request sequencing. Form and detail routes keep existing session checks and exact virtual-allocation rules. |

## Integrity and resource ownership

The production patch is presentation-only. The existing SQLite, Firebase, API and synchronization contracts continue to govern these screens. Invalidation remains attached to the original mutation and retry paths. Source review traces those paths and the retained tab lifetime. Runtime query-count conclusions are limited to the fixtures below. Retaining visited tabs intentionally keeps their mounted state and provider subscriptions until authenticated session shutdown. Tickers, focus, the Home clock listener, and the Tasks countdown are suppressed while their tabs are hidden. The net effect on process memory remains a separate measurement.

## Automated verification

The final serial Flutter run passed 725 tests with zero failures and skips, preserving all 721 baseline cases. It included 14 SQLite Finance integrations and one AuthGate integration. The final focused navigation, accounts and reports run passed 47 cases. The session tab and task countdown focused run passed 26 cases. Focused counts overlap the full suite.

Four new cases cover the same-scope balance refresh, same-scope report refresh, Home clock rebuild, and the first Insights load. The existing tab round-trip case now also retains the same Finance widget and scroll position and observes one account-list and one balance read across both visits. The delayed dashboard test keeps both card and headline positions stable, holds the complete 400 paise aggregate while one balance is still pending, and displays 650 paise when both reads finish. Each refresh adds exactly one account-list read and one balance read per account. One ledger revision adds one report read while the closing-balance heading stays in place.

An isolated host widget sample ran once against the baseline source and once against the corrective source. One ordinary clock signal rebuilt the Home scroll widget once on the baseline and zero times after the correction. The existing Analytics trend measurement passed with one screen rebuild and zero extra repository reads.

Analysis found zero issues. Formatting verified 19 changed Dart files. Git whitespace checks passed. The isolated demo Firestore rules suite passed 28 cases and the Python backend suite passed two, with zero failures and skips.

The three explicit host SQLite performance tests passed at 1,000, 10,000 and 100,000 rows. At 100,000 rows, the slowest of five samples for each operation stayed within the existing [review ceilings](FINANCE_PERFORMANCE_9_24.md#host-sqlite-and-repository-measurements).

| SQLite operation at 100,000 rows | SELECTs per operation | Slowest sample, ms |
|---|---:|---:|
| Two History pages | 2 | 2.206 |
| One literal search page | 1 | 1.962 |
| Exact balances for two endpoints | 4 | 703.216 |
| Current budget progress | 2 | 15.646 |
| Current report | 2 | 812.261 |
| Current analytics | 3 | 855.964 |

## Runtime evidence

The Finance dashboard comparisons use a separate package on the disposable SDK 36 AVD with synthetic account, task and ledger records. The timed builds use the same fixture and repeat the same Refresh accounts action. The fixture adds 850 ms after the SQLite account list read and 1.2 seconds after each SQLite balance read to expose both pending states consistently. These delays are part of the test harness only.

In the baseline recording, the account refresh status moved the first card down 37 physical pixels, from y=526 to y=563 on the same 320?640 viewport. During the following balance read, the aggregate switched to ?Calculating balances?? and the card figure was replaced by a progress bar. With the correction the card remained at y=526 in the settled, account-read and balance-read captures. The exact ?1,45,402.20 total and the visible account figure remained on screen.

| Dashboard route open, refresh and return | Baseline | Corrected |
|---|---:|---:|
| Flutter frames sampled | 155 | 172 |
| UI/build p90 | 37.906 ms | 16.316 ms |
| Raster p90 | 33.184 ms | 17.869 ms |
| Total span p90 | 109.875 ms | 37.012 ms |
| Account-list repository calls | 2 | 2 |
| Balance repository calls across two accounts | 4 | 4 |

The two samples use Flutter frame callbacks in debug APKs on a software-rendered emulator and include the route transitions. Treat them as observations of this workload. The SQL benchmark counts SELECTs separately from the repository calls in the emulator table. The emulator widget-counter fields are excluded because the callback filtered on a flag populated only when rebuild logging is enabled.

The recordings and pending-state stills are in `life_saarthi_app/build/qa-finance-roadmap/rendering-audit/`. `before-timed.mp4` and `after.mp4` both came from Android screen recording. The isolated package was removed after each sample. Display size, density, font scale, system navigation, network settings and installed package checks matched before and after. The disposable AVD was then shut down.

## Physical verification

All 19 cases in [combined Finance Android QA](QA_ANDROID_9_24.md) remain pending. The emulator evidence covers the reproduced dashboard refresh. Production startup timing, full-route UI/raster profiling, scroll jank on physical hardware, and retained-tab memory measurements remain unverified. The previous physical QA history and deferred timing and memory cases remain recorded.
