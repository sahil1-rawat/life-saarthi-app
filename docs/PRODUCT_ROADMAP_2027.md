# Life Saarthi 2027 • product and interface roadmap

**Approved roadmap and design direction · 2026-12-18 · limited implementation scope.** [Roadmap index](ROADMAP.md) · [Decisions](DECISIONS.md) · [Device checklist](QA_ANDROID_9_24.md)

[Future module roadmap](FUTURE_MODULES_ROADMAP.md) expands the register without renumbering it. The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started.

**Owner priority · 2026-12-21.** Complete the approved Home, Finance and Tasks slice and combined physical gate, including outstanding 9.24.04 cases. [Automatic financial transaction detection, AT-01–09](AUTOMATIC_TRANSACTION_DETECTION.md) takes first priority after that gate, followed by 9.30-B UPI feasibility and the other future modules. The owner approved AT-01 and the review-only Android pilot (AT-02 through AT-05 and applicable AT-07 through AT-09) after the approved batch and combined physical QA gate. Qualify PhonePe first, Google Pay India second and YONO SBI third through consented physical Android trials using sanitized evidence. Use synthetic fixtures and transient local review. No raw sensitive payload storage, automatic posting, SMS ingestion or migration. After pilot verification, present one consolidated AT-06 durable inbox and recording proposal.

## Evidence and scope at original planning

Git main at 6acdee5 is 16 commits ahead of the local origin/main tracking ref. Its changes since c3ab6e9 are documentation only. No staged work at inspection. Three pre-existing desktop registrants appear modified without a content diff. Leave them alone. DatabaseService declares v11. The v9 text in AGENTS describes the earlier baseline. Keep the additive v10/v11 data and defer cash denomination and counting UI and device cases.

The [last recorded gate](DEVELOPMENT_LOG.md) agrees with saved qa-final and qa-firestore logs in build/agent_reports. Flutter 811 including SQLite integration, reconciliation separately 1, benchmarks 3, security 28 and backend 2 passed. These are prior host results. The local QA APK uses an Android Debug certificate. There is no physical sign-off or production signing approval. Keep [9.24.04](QA_ANDROID_9_24.md) open until owner evidence or explicit deferral. Deferral does not confer a pass. Triage any blocking defect before visual changes.

The 100k SQLite two-balance median was 2,143.504 ms, maximum 2,334.951 ms with four selects, inside the [3,000 ms review ceiling](FINANCE_PERFORMANCE_9_24.md). Avoid putting that work on Home startup. Compare like fixtures before optimizing. Prior emulator measurements cannot close TC-17–19. See [rendering evidence](RENDERING_STABILITY_AUDIT.md), [coverage](TEST_COVERAGE_MATRIX.md) and [physical findings](PHYSICAL_FEEDBACK_INVESTIGATION.md).

## Inventory and dependency key

Paths start under life_saarthi_app/lib. Codes in the register identify existing ownership and required tests. Each row adds its own acceptance test.

| Key | What exists and what is missing | Verification for affected work |
|---|---|---|
| UI | app/theme, app_shell.dart and finance/presentation/widgets under features provide Material themes, retained destinations, finance controls and inset fixes. ThemeMode.system is active. Token use varies. | Light/dark, 320 dp and 600/840 dp widths, short landscape, 2× text, semantics, insets, keyboard and intermediate frame bounds. |
| H | features/dashboard/presentation/dashboard_screen.dart greets by name, dates the day, shows counts, pending due today and task creation. Expense opens Finance. Note and Ask Saarthi have empty handlers. | Midnight and resume, empty, pending, retry, tab return, double taps and rebuild/read counts. |
| T | features/tasks has title, description, priority, status, due date, creation and completion timestamps. TaskFilterUtils, TaskSortUtils, details, swipe, bulk and sync exist. No durable completion event list. | Local dates, search/filter intersections, stable ties, completed/reopened, cancellation and persistence. Keep M-04, M-05 and M-06 as original work owners. |
| F | features/finance has accounts, archive/restore, categories, transfers, paged history, recovery, budgets, goals, reports, spending analytics and ledger revisions. Most exist on their own screens. Accounts currently starts in List, selection is session-local. D09 remains proposed beyond the approved PF subset. | Exact paise including negatives and overflow, opening rules, transfers, edits, deleted/restored entries, archived references, future-date rejection, stale reads and per-query counts. Run relevant SQLite fixtures. |
| I | features/insights offers task completion, consistency, priority and trends over 7 days, 30 days and all time. Calendar periods and combined Finance presentation need explicit scope. | Fixed clock, local period boundaries, known counts, no data, zero, missing baselines, reopen and accessible details. |
| P | MoreScreen, profile editor, verification, local storage explanation and sign-out confirmation exist. No general preference contract was identified. | Distinct users, offline restart, reset, sign-out cancellation, permission refusal where approved and privacy review. |
| S | core/session, DatabaseService.runOperation, task outbox, revision/conflict handling, Firestore rules and Python backend. No Finance cloud sync. | Cross-user access, shutdown races, SQLite migration and rollback fixtures where applicable, offline replay, security emulator and backend contracts. |
| Q | [Performance protocol](FINANCE_PERFORMANCE_9_24.md), host logs and physical test matrix already exist. | Record build, device, dataset, mode, method, median, worst and limitations. Use synthetic data. Record skipped and unavailable evidence. |

### Inventory at a glance

33 completed capabilities, 63 improvements, 16 new proposals, 20 blocked decisions or measurements and 13 deferred discovery items. These count requests, including repeated uses across tabs, rather than independently shippable modules. Existing functionality is protected by tests. Blocked items lack an approved complete contract or physical evidence. Deferred modules have no verified end-to-end implementation in the inspected app. Reuse existing building blocks where noted.

## Approved coordinated design direction

Extend AppTheme, AppColors, existing text styles and Finance widgets. Use Material 3 hierarchy. One page title per route, one primary action per section and plain surfaces. Preserve five destinations in their current order. Keep text labels on navigation. Use the existing selectors with visible selection and accessible names. No auto-rotating cards, decorative gradients, nested outlines or shadows except modal elevation.

| Role | Light | Dark | Minimum contrast on page or surface, light / dark |
|---|---|---|---|
| Page | #F7F8FC | #0D1328 | — |
| Surface | #FFFFFF | #151D38 | — |
| Primary text | #182033 | #F4F6FA | 15.30 / 15.35 |
| Secondary | #596174 | #B7BED0 | 5.84 / 8.93 |
| Action | #263A7A | #B4C6FF | 10.05 / 9.85 |
| Income | #006746 | #66E3B2 | 6.53 / 10.43 |
| Expense | #9B341F | #FFAB93 | 6.81 / 9.09 |
| Success | #21662E | #97DF91 | 6.59 / 10.50 |
| Warning | #805200 | #FFD080 | 6.33 / 11.53 |
| Error | #AB1830 | #FFACBA | 6.81 / 9.38 |
| Disabled | #596174 | #B7BED0 | 5.84 / 8.93 |

Ratios are calculated for opaque sRGB pairs only, using relative luminance. Require 4.5:1 for normal text and 3:1 for controls and large text. Verify actual rendered states, including pressed and focused. Use white on light-theme filled action and #0D1328 on dark-theme filled action. Indicate disabled with suppressed fill, no interaction and disabled semantics. Pair amount color with sign and label. Use neutral transfers and opening balances.

- **Geometry** — Space in 4, 8, 12, 16, 24 and 32 dp. Page inset 16 compact, 24 medium, 32 wide. Cards 16 radius with 16 padding, fields and buttons 12 radius, sheets 24 top radius. Minimum tap area 48 × 48. Text grows without a fixed card height.
- **Typography** — Use existing font. Page 24/32 semibold, balance 28/36 bold tabular, section 18/24 semibold, body 16/24, metadata 14/20. Sizes in scalable sp with corresponding line heights. Align numeric columns to the trailing edge. Wrap values intact where possible. Stack labels over amounts before clipping.
- **Layout** — Below 600 dp use one column. At 600–839 center content up to 720 dp. At 840+ allow two independent sections within 1120 dp when text fits. Return to one column at large scale. Keep focus order logical. Consume safe insets once and make constrained dialogs, forms and sheets scroll with keyboard and primary action reachable.
- **State and motion** — Skeleton only without a valid first snapshot. Keep same-scope content and position during refresh with labeled pending status. Distinguish stale from current. Never reuse a value across users or incompatible scopes. First failure gets inline retry. Later errors use dismissible bounded feedback below the viewport. Preserve drafts and validation until corrected. Stable chip footprints, no amount crossfade, 120–180 ms for optional emphasis only, zero for reduced motion. Empty lists offer creation, filtered lists offer reset.
- **Home** — Greeting and date → one next action → due list and overdue link → Task, Income, Expense → optional compact month summary. Limit the initial list to three with See all. Hide unfinished shortcuts. Keep finance optional and private pending review.
- **Tasks** — Search and view shortcuts → task rows with title, due date and priority → details with edit and completion. Use existing dialogs for destructive actions. No gesture-only operations.
- **Finance** — Total current balance → active and archived controls → selected layout → quick entries → monthly flow → latest three → linked budgets and goals. Keep List default pending a D09 choice. Manual carousel only. Add a separate details affordance without replacing the existing history shortcut. Keep archived accounts read-only where required.
- **Insights and More** — Period and scope precede metrics. Use one labeled chart and its equivalent table before secondary comparisons. Keep settings grouped by account, display and data. Show only working destinations.

## Suggested execution order

Dates below assume release of the gate and explicit authorization by 2026-12-20. Slide dates together if later. One developer, estimates include focused verification. Nothing is scheduled automatically. First use existing tokens locally so a shared infrastructure change does not delay small improvements.

| Order and suggested due date | High-priority work and exit criteria | Estimate |
|---|---|---|
| 0 · 2026-12-20 | Owner explicitly deferred the remaining c3ab6e9 cases to the next gate and authorized steps 1–4 only. | Decision recorded, device QA open |
| 1 · 2026-12-21 | NG-017 and NG-023a, Home cleanup only. Remove redundant tagline and hide inert Note and Ask actions. Keep greeting, date and task creation. Label the current Finance route accurately. | 0.5–1 day, L1 |
| 2 · 2026-12-23 | NG-081 and NG-086, Finance copy and hierarchy only. Distinguish empty filters and archived rows. Preserve all amounts and callbacks. | 1–2 days, L1 |
| 3 · 2026-12-25 | NG-033 and NG-051, task card and details presentation using existing fields. Verify long titles, completion, edit and screen reader order. | 1.5–2 days, L1 |
| 4 · 2026-12-29 | NG-131 and NG-132 for this slice. Run one candidate gate, build once if green and prepare consolidated device QA. Carry deferred cases forward by ID. | 1–2 days, L3 |

Allow 4–7 working days including the gate. The dates assume shared styling work and no blocking findings. NG-023a is the display-only portion of NG-023. Direct entry routing is later. Milestone estimates are ranges, with shared components accounted for once. Subsequent waves require separate scope authorization now or later.

1. **Foundation and navigation** — remaining B1 shared tokens and components, then B2 routing and task shortcuts, B3 existing-data improvements. Allow 2–4 weeks. Apply M-06 in slices. No preference writes.
2. **Finance and Insights** — B4 sheet, history, presets and dashboard composition before cross-tab B2 and B5 summaries. Allow 3–5 weeks after metric sign-off. Reuse report, analytics and history providers by session, period and ledger revision. Load optional sections on demand, measure extra reads, never persist duplicate derived totals.
3. **Personalization** — B6 non-sensitive organization and guidance first, 3–6 days. Schedule persistence only after a reviewed contract. Treat recurrence, task sync, security and future modules as independent discovery work.
4. **Quality throughout** — capture B7 baseline before affected changes, compare after each wave and reserve 1–2 weeks for profiling and release hardening. Use a separate local checkpoint per approved sub-step. Escalate to L3 for shared infrastructure, financial semantics, auth, schema, sync, security, uncertain impact or major completion. No repeated full suites for L1/L2 alone.

## Permanent feature register

NG numbers mirror the owner list and remain stable if priority changes. This companion index does not renumber 9.24, M-04–07 or 9.30. Status concerns the named capability, not overall release readiness. Completed means present at the inspected checkpoint and its estimate covers verification only. Improve means partial or available elsewhere. New means missing for this scope, including the next candidate gate. Blocked requires a decision or evidence. Deferred means evaluation only. Only the recorded first slice is authorized.

Priority H/M/L means high/medium/low within eligible work. Risk numbers are D10. L1 runs focused tests, L2 affected and dependent modules, L3 full application plus applicable integration gates. For each code change include analysis, changed-file formatting, whitespace and the checks keyed above. Preserve assertions. At release include SQLite integration and performance, Firestore rules, Python, full Flutter, whole lib/test formatting, Git checks and one verified QA APK. Schedule one combined physical run after the approved batch. For reviews only, risk estimates refer to eventual implementation, with no executable checks implied by writing a plan.

Effort in developer days — S 0.25–0.5, M 1–2, L 3–5, X 6–10, XL 11–20, R 1–3 for feasibility only. Blocked estimates exclude review time. Scope larger implementations again after discovery. Each title states the purpose. The last column defines the minimum acceptance or review output.


### B1 · Global design system

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-001 | Consistent premium Material design system | Improve | H | L3 | L | UI | Extend Material theme roles across five tabs without changing route or focus order. |
| NG-002 | Unified spacing, typography and corner radius | Improve | H | L3 | M | UI | Replace divergent constants with the scale below. Compare headers and cards side by side. |
| NG-003 | Semantic colors for income, expense, success, warning, error and disabled states | Improve | H | L3 | M | UI | Map existing colors to six roles. Verify contrast and redundant signs, labels or icons. |
| NG-004 | Consistent app bars and bottom navigation | Improve | M | L2 | M | UI | Align titles and actions with retained shell. Back and selected tab remain correct. |
| NG-005 | Reusable cards, chips, buttons, dialogs and sheets | Improve | M | L3 | L | UI | Consolidate proven variants only after two consumers agree. Preserve disabled and busy states. |
| NG-006 | Consistent loading, refreshing and error states | Improve | H | L2 | M | UI | Apply the state matrix to remaining exceptions. One recovery action per failure. |
| NG-007 | Skeletons only when no valid data exists | Completed | H | L1 | S | UI | Protect Home first-load skeleton and existing retained Finance data. Audit each new surface for blank refresh frames. |
| NG-008 | Meaningful empty states with relevant actions | Improve | H | L1 | S | UI | Distinguish clean slate from no matches. Offer create or clear filters as appropriate. |
| NG-009 | Stable layouts during asynchronous operations | Completed | H | L2 | S | UI | Protect PF bounds during pending reads, reverse completion order and retry. |
| NG-010 | Smooth, purposeful animations without flickering | Improve | M | L1 | M | UI | Eliminate amount fades and chip motion on new surfaces. Reduced motion skips transitions. |
| NG-011 | Consistent light and dark themes | Completed | H | L1 | S | UI | Retain both existing themes. Verify every changed screen in both. |
| NG-012 | High contrast and readable financial values | Improve | H | L1 | M | UI+F | Check longest signed rupee strings, contrast and alignment at 2× without loss. |
| NG-013 | Responsive layouts for phones and tablets | Improve | M | L2 | L | UI | Extend narrow layouts to tablet panes with stable reading order and no duplicate state. |
| NG-014 | Large-text and TalkBack compatibility | Improve | H | L2 | M | UI | Audit touch labels, selection, focus traversal and 2× actions on each tab. |
| NG-015 | Edge-to-edge and keyboard-safe layouts | Completed | H | L1 | S | UI | Protect M-07 and inset corrections with keyboard, cutout and both navigation modes. |
| NG-016 | Consistent validation and confirmation messages | Improve | H | L1 | M | UI | Keep field-local validation. Standardize destructive action wording, cancel path and retry copy. |
| NG-017 | Remove redundant headings, decorative labels, unnecessary borders and excessive whitespace | Improve | H | L1 | S | UI | Remove duplicate captions and ornamental boundaries on Home first. Preserve accessible headings. |

### B2 · Home dashboard

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-018 | Personalized greeting with useful date information | Completed | M | L1 | S | H | Keep name fallback, local date and day-part greeting correct after resume. |
| NG-019 | Today's productivity overview | Improve | H | L2 | M | H+T | Separate current due workload from lifetime counts. Match the Tasks filtered results. |
| NG-020 | Today's tasks and upcoming deadlines | Improve | H | L2 | M | H+T | Keep today’s pending list. Add the next dated items once, with a working details route. |
| NG-021 | Overdue task summary | New | H | L2 | S | H+T | Expose pending overdue count linked to the identical filter. Exclude undated tasks. |
| NG-022 | Daily completion progress | Blocked | M | L3 | M | H+I | Approve denominator and reopen policy before showing a daily rate. Empty denominator shows no percentage. |
| NG-023 | Quick actions for Add Task, Income and Expense | Improve | H | L2 | M | H+F | Keep task menu. Route Income and Expense to the correct existing forms once, with cancel and Back. |
| NG-024 | Compact financial overview | New | M | L2 | M | H+F | Show a compact scoped preview only after privacy and freshness rules are applied. No startup dependency. |
| NG-025 | Monthly income and expense summary | New | M | L3 | M | H+F | Reuse the current-month query from NG-063. Totals match Reports after edits and transfers. |
| NG-026 | Upcoming planned commitments when supported | Blocked | L | L3 | X | H+P | No scheduled commitment source. Require a dated plan contract separate from recorded transactions. |
| NG-027 | Recent activity using existing local data | New | M | L2 | M | H+T | Use a bounded list of actual dated completions. Label the source, hide missing events and disclose limited history. |
| NG-028 | Contextual Continue Work or next-action section | New | H | L2 | S | H+T | Offer a single real pending task with a deterministic tie-break. Hide when none. |
| NG-029 | Meaningful dashboard personalization | Improve | M | L2 | M | H | Use profile fallback and actual workload. No inactive shortcuts or invented advice. |
| NG-030 | Optional rearrangement of dashboard sections, subject to an approved persistence design | Blocked | L | L3 | L | H+P | Approve ordering storage, default, reset and user isolation. Reorder by controls as well as drag. |
| NG-031 | Preserve scroll position during refresh | Completed | H | L2 | S | H | Keep the retained scroll offset across refresh, tab switching and a failed read. |
| NG-032 | Remove unnecessary clock-driven rebuilds | Completed | H | L1 | S | H | Preserve localized clock updates. Count rebuilds and reads on a tick, midnight and resume. |

### B3 · Task management

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-033 | Improved task cards and visual hierarchy | Improve | H | L1 | M | T | Prioritize title, due status and priority. Keep completion and menu reachable at 2×. |
| NG-034 | Quick task creation | Completed | H | L2 | S | T | Retain single and bulk creation paths. Double taps produce one accepted submit. |
| NG-035 | Today, Upcoming, Overdue and Completed views | Improve | H | L2 | M | T | Compose existing due and status filters as shortcuts. Preserve search and active selection. |
| NG-036 | Calendar-based task view | New | M | L2 | L | T | Group by local due day without new rows. Handle month boundaries, undated and accessible list fallback. |
| NG-037 | Better task searching, sorting and filtering | Improve | H | L2 | L | T | Build on title/description search and smart sorting via M-06. Stable ties, clear and bulk-selection tests. |
| NG-038 | Clear priority indicators | Completed | M | L1 | S | T | Retain priority options and labels. Confirm non-color distinction in list and details. |
| NG-039 | Task progress indicators | Improve | M | L2 | M | T | Use binary status or real completed counts. No fractional progress without NG-040. |
| NG-040 | Subtasks and checklists | Blocked | M | L3 | X | T+S | Approve child IDs, ordering, parent completion, migration, deletion and conflict semantics before checklists. |
| NG-041 | Task description and progress notes | Improve | M | L2 | M | T | Keep existing description editable and readable after reopen. Multiple timestamped notes require NG-042. |
| NG-042 | Task completion history and activity timeline | Blocked | M | L3 | X | T+S | One completedAt cannot reconstruct cycles. Approve append-only events, retention and cross-device deduplication. |
| NG-043 | Quick completion and reopening | Completed | H | L2 | S | T | Protect toggle and reopen, including completedAt clearing, persistence and repeated taps. |
| NG-044 | Swipe actions with accessible alternatives | Improve | M | L2 | M | T | Retain swipe confirmation. Expose matching labeled menu actions and verify cancellation. |
| NG-045 | Undo for eligible actions | Blocked | M | L3 | L | T+S | Define reversible operations and revision checks. Never undo over a remote edit or replay a delete. |
| NG-046 | Recurring tasks, subject to recurrence rules | Blocked | L | L3 | XL | T+S | Approve recurrence, exceptions, time zones, missed runs and idempotent occurrence IDs separately. |
| NG-047 | Task reminders and notification preferences | Blocked | L | L3 | X | T+P | Approve notification permission, scheduling, cancellation and logout behavior. Test denied permission and reboot. |
| NG-048 | Improved task categorization and tags | Blocked | L | L3 | X | T+S | Approve tag identity, rename, uniqueness, links and conflict resolution before adding fields. |
| NG-049 | Bulk task operations | Completed | H | L3 | M | T+S | Keep existing atomic bulk paths and outbox guarantees. M-04 protection and M-05 import remain separate. |
| NG-050 | Daily and weekly productivity summaries | Improve | M | L2 | M | T+I | Reuse weekly calculations and expose daily counts with explicit period labels and reopen tests. |
| NG-051 | Improved task details screen | Improve | H | L1 | M | T | Improve existing detail hierarchy. Keep description, due, status and edit reachable in landscape. |
| NG-052 | Preserve drafts during editing and navigation | Improve | H | L2 | M | T | Retain in-route edits on validation and failed save. Confirm discard. Clear on logout. Disk drafts require P. |

### B4 · Premium Finance

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-053 | Balanced premium Finance dashboard | Improve | H | L2 | L | F+UI | Use D09 composition below. Keep accounts primary, extra sections bounded and history reachable. |
| NG-054 | Improved account carousel presentation | Improve | M | L1 | M | F | Keep manual carousel. Show position and arrows without automatic movement or clipped values. |
| NG-055 | Preserve List and Grid alternatives | Completed | H | L1 | S | F | Protect List and Grid at narrow widths and long names. Do not silently change defaults. |
| NG-056 | Icon-only layout selector with accessible labels | Completed | H | L1 | S | F | Retain icon selectors with names, selected semantics and 48 dp targets. |
| NG-057 | Stable account selection by account ID | Completed | H | L2 | S | F | Retain ID across reorder, cancel, failure and layout change. Fallback only when absent. |
| NG-058 | Compact account cards | Completed | H | L1 | S | F | Keep existing compact cards. Check masked details, signed amounts and long names. |
| NG-059 | Account details bottom sheet | New | H | L2 | M | F | Add read-only sheet for selected ID using current data. Handle archived, missing, keyboard and Back safely. |
| NG-060 | Contextual account actions | Completed | H | L2 | S | F | Reuse existing menus and archive guards. Actions must target the visible ID. |
| NG-061 | Clear current balance and opening balance hierarchy | Completed | H | L1 | S | F | Current stays dominant and opening stays dated and secondary throughout refresh. |
| NG-062 | Optional balance visibility/privacy control | Blocked | M | L2 | M | F+P | Decide mask scope including semantics and previews. Toggle must not recalculate or expose hidden digits. |
| NG-063 | Monthly income, expense and net cash flow | Improve | H | L3 | L | F | Surface report income, expenses and net on Finance. One period source. Exclude openings and transfers. |
| NG-064 | Monthly spending comparison | Improve | M | L3 | M | F | Reuse report comparison. Label periods precisely. Unequal partial periods require approved matching rules. |
| NG-065 | Top spending categories | Improve | M | L2 | M | F | Link ranked spending to existing analytics. Reuse deterministic category totals and ties. |
| NG-066 | Interactive expense breakdown | Completed | M | L2 | S | F | Protect spend analytics to filtered history including archived references. No artificial savings drill-down. |
| NG-067 | Latest three transactions on the Finance dashboard | New | H | L2 | M | F | Load at most three visible ledger entries through existing history paging. Preserve stable ordering and transfer identity. |
| NG-068 | Direct transaction editing and history navigation | Completed | H | L2 | S | F | Retain guarded edit and history routes, stale update handling and archived restrictions. |
| NG-069 | Quick Income, Expense and Transfer actions | Completed | H | L2 | S | F | Protect existing Income, Expense and Transfer entry paths. No double navigation or duplicate write. |
| NG-070 | Improved amount-entry experience | Improve | H | L2 | M | F | Improve focus, keyboard and inline hints. Preserve MoneyUtils parsing, sign and precision rules. |
| NG-071 | Stable transaction filter controls | Completed | H | L2 | S | F | Protect chip, total and first-row bounds through overlapping reads at regular and 2× scale. |
| NG-072 | Useful date-range presets: Today, This Week, This Month and Last Month | New | H | L2 | M | F | Add History presets on existing ranges. Local today, existing Monday start through today, month to date, last calendar month. Test year rollover. |
| NG-073 | Improved transaction search | Improve | M | L2 | M | F | Retain literal paged search. Clear restores scope. Ignore stale completions and measure reads. |
| NG-074 | Clear active filter indicators | Completed | H | L1 | S | F | Keep active chips removable and announced. Clearing one preserves the rest. |
| NG-075 | Better transaction history grouping | New | M | L2 | M | F | Group current page by local date. No duplicate entries or implied full-day subtotals on partial pages. |
| NG-076 | Improved transaction details presentation | Improve | M | L2 | M | F | Expose recorded date, category, account and transfer endpoints once. Respect historical names and removed entries. |
| NG-077 | Budget overview with progress and remaining amount | Improve | M | L2 | M | F | Reuse Budget progress, spent and remaining in a compact link. Do not sum conflicting scopes. |
| NG-078 | Budget limit and overspending indicators | Completed | H | L2 | S | F | Keep exact-limit and over-by wording, colors plus text and negative remaining tests. |
| NG-079 | Savings goal progress cards | Completed | M | L2 | S | F | Retain funded, remaining and archived goal states. Allocations stay independent of cash flow. |
| NG-080 | Improved financial report presentation | Improve | M | L1 | M | F | Group current and comparison rows by scope with aligned amounts and readable labels. |
| NG-081 | More useful empty states in reports and analytics | Improve | H | L1 | S | F | Separate empty activity, zero net, unavailable and filtered-empty. Offer valid next actions. |
| NG-082 | Drill-down from supported reports to matching transaction history | Improve | M | L3 | L | F | Reuse analytics links for compatible report rows. Assert every destination reconciles to the selected period, type and category. |
| NG-083 | Consistent money formatting and alignment | Completed | H | L1 | S | F | Guard shared formatting, exact paise, tabular figures and wrapping of extreme signed values. |
| NG-084 | Account-type-specific fields | Blocked | M | L3 | L | F | Approve allowed optional metadata per type and legacy edit policy. Never drop historical bank fields implicitly. |
| NG-085 | Hide irrelevant bank fields for cash accounts | Blocked | H | L2 | S | F | After NG-084 hide irrelevant inputs on new Cash forms. Persisted values survive switching type or cancel. |
| NG-086 | Better archived account and category presentation | Improve | M | L1 | M | F | Keep archived labels explicit, show restore conflicts and preserve transaction history. |

### B5 · Insights and reports

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-087 | Unified Insights dashboard | Improve | M | L2 | L | I+F | Keep productivity first. Add opt-in Finance links with explicit scope and independent errors. |
| NG-088 | Daily, weekly and monthly productivity trends | Improve | M | L3 | L | I | Keep 7-day, 30-day and all-time filters. Define calendar aggregation and label partial periods. No inferred past states. |
| NG-089 | Task completion percentage | Completed | H | L2 | S | I | Preserve current completion rate and population labels. Check zero denominator and reopen. |
| NG-090 | Priority and category breakdown | Improve | M | L2 | M | I+T | Keep priority breakdown. Category dimension waits for NG-048. Counts must reconcile with selected tasks. |
| NG-091 | Completion consistency indicators | Completed | M | L2 | S | I | Protect existing consistency calculation against missing dates and short histories. |
| NG-092 | Weekly and monthly financial summaries | Improve | M | L3 | L | F+I | Reuse report ranges for week and month. Reconcile current and previous totals without parallel derived records. |
| NG-093 | Income versus expense visualization | New | M | L2 | M | F+I | Render exact existing income and expense figures with equivalent text, clear baseline and readable scale. |
| NG-094 | Spending category breakdown | Completed | M | L2 | S | F | Reuse Finance spending breakdown and history links. Avoid a second category engine. |
| NG-095 | Historical spending trends | Completed | M | L2 | S | F | Reuse existing spending and savings trend rows and previous-period comparisons. Check period order and sign. |
| NG-096 | Budget utilization overview | Improve | M | L2 | M | F | Link existing budget utilization by month. Distinguish no limit from exhausted. |
| NG-097 | Savings progress overview | Improve | M | L2 | M | F | Reuse saved and remaining goal figures. Exclude archived goals unless selected. |
| NG-098 | Meaningful comparisons with previous periods | Improve | M | L3 | L | I+F | Compare like spans only. Explain unavailable baselines and never divide by zero. |
| NG-099 | Accessible and interactive chart details | Improve | H | L2 | M | UI+I | Offer keyboard and TalkBack selection, values table and equivalent actions without color or gesture dependence. |
| NG-100 | Clear zero-data and insufficient-data states | Improve | H | L1 | M | I+F | Distinguish no rows, zero totals, incomplete sample and read failure with actionable copy. |

### B6 · Profile and personalization

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-101 | Premium More/Profile screen | Improve | M | L1 | M | P | Polish existing identity, verification and edit entry. Preserve fallback when offline. |
| NG-102 | Organized settings sections | Improve | M | L1 | S | P | Group current controls into account, display and data sections only when usable. |
| NG-103 | System, Light and Dark theme preferences | Blocked | M | L3 | L | UI+P | System is current. Decide pre-login scope and reset before persisting Light or Dark. Test restart and user switch. |
| NG-104 | Notification preferences | Blocked | L | L3 | L | P | Depends on NG-047. Reflect OS denial and withdrawal. No unsolicited permission prompts. |
| NG-105 | Dashboard display preferences | Blocked | L | L3 | M | P+H | Use the NG-030 contract for visibility and reset. Avoid duplicate preference stores. |
| NG-106 | Finance balance visibility preference | Blocked | M | L3 | M | P+F | Persist NG-062 only after defining default, lock, sign-out and per-user reset behavior. |
| NG-107 | Privacy controls | Blocked | M | L3 | L | P | Approve threat model for recents, clipboard and sensitive screens. Verify protected surfaces and fallback. |
| NG-108 | Improved account and session information | Improve | M | L2 | M | P | Clarify verified identity, offline availability and session state without tokens or raw identifiers. |
| NG-109 | Application version and build information | New | M | L2 | S | P | Show installed version and build from verified metadata. Review dependency if required. No hardcoding. |
| NG-110 | Help and application guidance | New | M | L1 | M | P | Add offline guidance for sync limits, recovery and Finance semantics. Links open valid routes only. |
| NG-111 | Improved sign-out confirmation | Improve | M | L2 | S | P | Keep current confirmation and local-retention wording. Verify cancel, busy and failure paths with one sign-out. |
| NG-112 | Data export and backup planning | Blocked | L | L3 | R | P+S | Document export scope, encryption, ownership, deletion, restore conflict handling and recovery tests. No file generation. |
| NG-113 | Optional biometric app lock feasibility review | Blocked | L | L3 | R | P | Assess device support, fallback, lockout, key lifecycle and shared devices. No new permissions or credential storage. |

### B7 · Performance and production quality

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-114 | Complete pending performance investigations | Blocked | H | L2 | M | Q | Complete outstanding physical TC-17–19 on identified build. Unknown measurements stay pending. |
| NG-115 | Cold and warm startup measurements | Improve | H | L2 | M | Q | Compare five online and offline cold and warm launches each. Record median, slowest and time to usable workspace. |
| NG-116 | Memory profiling across retained tabs | Improve | H | L2 | M | Q | Repeat 15 settled navigation cycles per protocol including retained tabs. Record PSS, heap and retained owners. |
| NG-117 | Rendering and frame timing measurements | Improve | H | L2 | M | Q | Profile filter, keyboard and refresh transitions. Capture UI/raster percentiles and missed frames against device refresh interval. |
| NG-118 | Profile-mode scrolling performance | New | H | L2 | M | Q | Trace profile-mode long lists and carousel on representative hardware with the same fixture and gestures before and after. |
| NG-119 | Minimize unnecessary provider subscriptions | Improve | M | L2 | M | Q | Count offscreen watches. Narrow only proven redundant subscriptions while keeping visited tabs fresh. |
| NG-120 | Scope rebuilds to affected widgets | Improve | H | L2 | M | Q | Measure typing, tick and refresh rebuild counts. No unrelated subtree rebuilds or new reads. |
| NG-121 | Preserve scroll and navigation state | Completed | H | L2 | S | Q | Preserve retained tab positions and per-session navigation. Replacement session starts fresh. |
| NG-122 | Prevent outdated asynchronous responses | Completed | H | L2 | S | Q | Guard current request and lifecycle across reverse-order reads, retry and disposal. |
| NG-123 | Prevent unnecessary local and remote operations | Improve | H | L3 | L | Q+F | Profile 100k balance latency and query counts against baseline before proposing repository changes. Keep PF-08 retry policy. |
| NG-124 | Validate controller and listener disposal | Improve | H | L2 | M | Q | Audit disposal after repeated route and session changes. No retained timers, focus nodes or orphan listeners. |
| NG-125 | Test authenticated-session teardown | Completed | H | L3 | M | S+Q | Retain teardown tests. Finish accepted operations, reject late writes and isolate the next user. |
| NG-126 | Verify offline data persistence | Completed | H | L3 | M | S+Q | Verify offline restart and migrations, task outbox replay and local-only Finance with no cross-user rows. |
| NG-127 | Review privacy-sensitive logging | Improve | H | L3 | M | Q+S | Inspect AppLogger and release output using synthetic data. No tokens, full bank numbers or private payloads. |
| NG-128 | Improve crash and error diagnostics | Improve | M | L3 | L | Q+S | Classify failures and sanitize local diagnostics. No new telemetry or remote service without approval. |
| NG-129 | Verify accessibility across all modules | Improve | H | L2 | L | UI+Q | Audit every module with semantics, contrast and screen-reader navigation. Track unresolved findings by device. |
| NG-130 | Verify gestures, three-button navigation, keyboard interactions and landscape layouts | Improve | H | L2 | M | UI+Q | Repeat short landscape, edge insets, keyboard, gestures and buttons on hardware with evidence per case. |
| NG-131 | Complete consolidated application regression | New | H | L3 | M | Q | Run one full gate for the approved candidate. Record exact counts, failures, skips, versions and logs. |
| NG-132 | Build one final verified release APK | New | H | L3 | S | Q | After NG-131 build one APK. Verify package, certificate, hash, alignment and copy. Bind one physical checklist to it. |

### Future modules • evaluation only

NG-145 follows automatic financial transaction detection. See [9.30-B](UPI_MILESTONE_9_30_B.md) before using the original register order.

| ID | Purpose | Status | Priority | D10 | Effort | Dependencies | Acceptance |
|---|---|---|---|---|---|---|---|
| NG-133 | Habit Tracker | Deferred | M | L3 | R | T+S | Compare habit logs with NG-046. Specify streak boundaries, skips and offline conflict examples. |
| NG-134 | Personal diary and notes | Deferred | M | L3 | R | P | Separate private journals from task descriptions. Define encryption, search exposure, retention and deletion. |
| NG-135 | Goal and milestone planning | Deferred | M | L2 | R | T | Separate non-financial milestones from savings goals. Define task links, progress rules and cycle prevention. |
| NG-136 | Health and walking activity tracking | Deferred | L | L3 | R | P | Compare manual entry with optional sensors. Document consent, permission denial, deduplication and retention. |
| NG-137 | Trip Planner | Deferred | M | L2 | R | T+F | Sketch offline itinerary, dates and a read-only budget link. No implicit ledger writes. |
| NG-138 | Investment and subscription tracking | Deferred | L | L3 | R | F | Separate holdings, valuations and subscriptions. Define source provenance and handling of missing prices. |
| NG-139 | Bill and payment reminders | Deferred | M | L3 | R | F+P | Model due reminders separately from payments. Define duplicates, snooze, timezone and notification consent. |
| NG-140 | AI-assisted personal planning | Deferred | L | L3 | R | P+S | Compare local rules with optional AI. Specify redaction, opt-in, cost, errors and human review. |
| NG-141 | Natural-language task and expense creation | Deferred | L | L3 | R | T+F | Draft only. Require explicit amount, date and account confirmation, ambiguity handling and duplicate protection. |
| NG-142 | AI-assisted itinerary generation | Deferred | L | L3 | R | P | Depend on NG-137 and NG-140. Require source checks, offline fallback and explicit itinerary acceptance. |
| NG-143 | Personal knowledge and document management | Deferred | L | L3 | R | P | Assess scoped document access, encrypted indexing, deletion and recovery. No broad file permission. |
| NG-144 | Cross-device experience and backup recovery | Deferred | L | L3 | R | S+P | Inventory task sync separately from local Finance. Plan identity, restore rehearsal, version checks, conflict policy and rollback. |
| NG-145 | UPI transaction integration feasibility | Deferred | L | L3 | R | F+S | Cross-reference 9.30-B. Compare intent handoff and provider verification. Never assume callback equals settlement. No payment execution. |

## Original consolidated owner review (answered above)

Historical review options are preserved below. The recorded owner decision above governs the current slice.

1. **Current gate** — supply the 9.24.04 device results for the recorded candidate, explicitly defer the open cases, or keep work on hold. Defects requiring correction take precedence.
2. **Design and roadmap** — approve or amend this numbered plan and paired palette. Recommended defaults are the current List start, manual carousel, accessible inline layout selectors, no automatic rotation, no new persisted preferences, and no Finance values on Home before privacy review. D09 remains proposed for its other changes.
3. **Implementation authority** — authorize only steps 1–4 in the dated table once the gate allows work, name another subset, or approve planning alone. Routine work inside an authorized slice proceeds sequentially without further requests.

**Reserved decisions** — accepting the roadmap leaves the following unapproved. Each requires a specific contract before its dependent implementation. Group related choices for review without treating general design acceptance as consent.

- NG-022, 088, 098 require population, reopen and period definitions. NG-063–065, 072, 082 and 092–098 require draft examples for local week start, partial periods, archived references, transfer exclusions and report-to-history reconciliation. Reuse FinanceReportPeriod’s Monday boundary through today and like-for-like elapsed periods. Do not change existing figures silently.
- NG-026, 040–042, 045–048 and persistent NG-052 require separate entity, schema, migration and sync review where applicable. Recurrence, notification delivery and synchronization each need explicit approval. Preserve outbox, tombstone, revision and conflict guarantees.
- NG-030, 062, 103–107 require scope, default, storage lifetime, user separation, logout reset and mask coverage including semantics. NG-084–085 require a non-destructive field policy. No cash denomination UI expansion.
- NG-112–113, 127–128 and all future integrations require applicable privacy, security and architecture review before any data movement, permission, payment, credential, telemetry or external AI work. Keep Finance local. No new services, migrations, payment execution or app publication are authorized.
