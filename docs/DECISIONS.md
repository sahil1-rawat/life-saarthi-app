# Life Saarthi decision register

The owner accepts the NG-132 signer blocker and defers physical Android QA until the compatible signing identity is available. Step 9.24.04 stays open. AT-02 through AT-05 and applicable AT-07 through AT-09 may proceed now as a local, review-only pilot. PhonePe, Google Pay India and YONO SBI remain unqualified until consented physical trials. Preserve the installation, schema v11 and manual Finance ledger. SMS, automatic posting and durable inbox storage require separate approval.

Dates indicate evidence or recording dates. Original approval dates are unspecified. Proposed requires owner approval. Approved applies only to its recorded scope. Implemented describes existing code and leaves verification to [current state](CURRENT_STATE.md). Superseded entries remain for history. When replacing a decision, link its successor and record the change date.

| ID | Date | Status | Context | Selected approach and reason | Constraints and references |
|---|---|---|---|---|---|
| D01 | 2026-12-13 | Implemented | Multiple authenticated users share a device | Scope the container, SQLite and sync to each session to isolate data | Drain accepted operations and guard publication after disposal; the Tasks mutation paths now use post-commit `ref.mounted` guards (QA-C01, 2026-12-14). See [session](../life_saarthi_app/lib/core/session/user_session.dart), [shutdown defect](PRE_REDESIGN_QA_AUDIT.md) and [fix record](DEVELOPMENT_LOG.md#qa-c01--tasknotifier-shutdown-safety-2026-12-14). |
| D02 | 2026-12-13 | Implemented | Offline edits and conflicting remote changes | Keep SQLite authoritative with transactional Tasks outbox, revisions, delta sync and retry to recover interrupted writes | Disable Firestore client persistence, enforce ownership in [rules](../life_saarthi_app/firestore.rules), preserve [sync](../life_saarthi_app/lib/features/tasks/data/services/task_sync_session.dart). Finance cloud sync awaits approval. |
| D03 | 2026-12-13 | Implemented | Rounding and double counting corrupt totals | Use bounded integer paise and exact aggregates. Separate opening balances, transfers and virtual savings from income and expense | Validate limits and date boundaries. See [money utilities](../life_saarthi_app/lib/features/finance/utils/money_utils.dart) and [ledger contract](AI_HANDOFF.md#ledger-invariants). |
| D04 | 2026-12-13 | Implemented | Upgrades and account edits can orphan history | Preserve v9 migrations, foreign keys, atomic writes and archive/restore to keep references valid | Lock opening amount and date after history. See [schema](../life_saarthi_app/lib/features/finance/data/database/finance_schema.dart) and [policy](../AGENTS.md). |
| D05 | 2026-12-13 | Implemented | Startup can lack connectivity | Use API, Google NTP and device fallback without blocking startup to keep the app available | Preserve UTC instants and local calendar dates. See [time service](../life_saarthi_app/lib/core/services/time_service.dart) and [policy](../AGENTS.md). |
| D06 | 2026-12-13 | Implemented | Refresh moved cards and tab changes lost state | Retain visited tabs and same-scope data, publish complete aggregates and limit rebuilds to reduce flicker | Pause hidden timers, isolate sessions and profile memory. See [shell](../life_saarthi_app/lib/app/app_shell.dart), [rendering](RENDERING_STABILITY_AUDIT.md) and [performance protocol](FINANCE_PERFORMANCE_9_24.md). |
| D07 | 2026-12-14 | Approved | Small screens and keyboards can hide actions | Reuse themed controls, scrollable forms and inset-aware boundaries to keep actions reachable | Verify both themes, 2× text, touch targets and orientation. See [policy](../AGENTS.md) and [coverage](TEST_COVERAGE_MATRIX.md). |
| D08 | 2026-12-14 | Approved | Repeated device runs and concurrent heavy tests burden QA | Verify each sub-step serially and consolidate physical checks for 9.17–9.24 to preserve comparable evidence | Separate local checkpoints. Stable closure awaits [device results](QA_ANDROID_9_24.md) under the [roadmap](ROADMAP.md). |
| D10 | 2026-12-15 | Approved | Fixed per-sub-step test scope imposed full-regression cost on low-risk work | Owner-approved risk-based testing policy: Level 1 focused tests for isolated UI, text, styling, formatting and minor changes; Level 2 affected- and dependent-module regression for ordinary feature changes; Level 3 mandatory full application regression for authentication and session lifecycle, database migrations and financial integrity, security and synchronization, shared infrastructure, uncertain cross-module impact, major milestone completion and release candidate verification | Classify and document every task before implementation; escalate as risks increase; preserve all existing meaningful tests, the consolidated physical QA policy (D08) and unrelated working-tree changes. See the [testing policy](../AGENTS.md#10-testing-standards). |
| D11 | 2026-12-15 | Implemented | Completed-transaction date filters accept future ranges that can never contain data, while creation paths clamp to today | Owner decision for PF-07 Option A: restrict completed transaction history, transaction reports and historical analytics date filters to today or earlier; validate both calendar selection and manual input; preserve legitimate future dates for tasks, budgets, savings goals and other planning features | Level 2 UI-level clamp when implemented; no repository/schema change; "All dates" behavior unchanged. Owner authorized PF-07 on 2026-12-17. Calendar and typed custom ranges capped, whole-period queries preserved. See [PHYSICAL_FEEDBACK_INVESTIGATION](PHYSICAL_FEEDBACK_INVESTIGATION.md) PF-07 and the owner's binding rendering-correction acceptance requirements in the same document. |
| D12 | 2026-12-21 | Approved (controlled host-side implementation) | The review-only pilot is host-verified; durable recording needs an owner-approved contract before any migration | Final owner decisions 2026-12-21: backup Option A approved (review tables stay in the per-user DB; minimize parsed fields, never raw payloads, document backup inclusion, verify backup/restore before production, preserve Finance backup behavior; encryption registered as a separate future security task); 120-day tombstone retention approved (guards survive normal purge; retention starts at the recording timestamp; replay limitations documented; ledger never touched by cleanup); 7-day refund suggestion window approved as default with manual search for older entries; claim-first single-transaction recording approved; behavior-preserving insertInTransaction extraction approved in its sub-step; recording stays explicitly user-confirmed, unattended posting not authorized | Sub-step 1 (additive schema v11-to-v12 migration + verification) implemented and host-verified in the checkpoint series after `4e21a90`: 11 new SQLite-backed migration tests, full Level 3 regression 839/839, Finance benchmark 3/3, analysis/format/whitespace clean. Later sub-steps gated on prior verification + checkpoint. Physical installation remains v11; no ingestion activation; pins remain empty. Sub-step 2 checkpoint `9d3370b` owner-accepted. Proposal section 17 item 5 resolved by owner decision 2026-12-21: dedicated type-specific refund/reversal creation paths (no expanded createTransaction; balance adjustments remain explicit manual corrections; transfer-related refunds stay review-only) — implemented and host-verified in sub-step 3 Phase 3A (18 new SQLite-backed tests; full Level 3 regression 868/868). See the [approved proposal](AT06_RECORDING_PROPOSAL.md). |

## Design and delivery status

| Stage | Required evidence |
|---|---|
| Proposed design | Preferences or a draft awaiting owner review |
| Owner-approved design | Recorded owner acceptance of a specific design and scope |
| Authorized implementation | Explicit permission to implement identified changes. Design acceptance alone is insufficient. |
| Implemented functionality | Source changes traceable to a revision |
| Verified functionality | Recorded checks against that revision, separated by host, emulator and physical device with remaining gaps |

Record approvals and implementation scope independently. D09 remains proposed. The [corrective queue](ROADMAP.md#corrective-tasks) likewise grants no implementation permission.

## D09

**2026-12-14 · Proposed · Premium Finance dashboard**

The owner wants a balanced dashboard with quick account access and a compact monthly summary. The proposed default for new users is a manually moved account carousel without automatic rotation. Preserve existing List and Grid preferences. Use an icon-only layout selector with an accessible label and show layout names visually only inside the menu.

Keep the selected account ID and scroll position stable. Use compact cards, an account details bottom sheet and direct Income, Expense, Transfer and History actions. Include monthly cash flow, budget overview and the latest three transactions. Preserve flicker-free rendering, responsive accessible controls and consistent light and dark themes.

This direction awaits owner design review and explicit implementation approval. See the [existing accounts screen](../life_saarthi_app/lib/features/finance/presentation/screens/finance_accounts_screen.dart), [rendering constraints](RENDERING_STABILITY_AUDIT.md) and [work order](CURRENT_STATE.md).

## Owner decisions 2026-12-17

- PF-08.2 approved, keep Riverpod default retry including the observed extra local read. Manual retries retain the in-flight guard.
- PF-09–12 approved for Finance-only hierarchy, accessible account carousel and icon selectors, compact stable cards, inset-safe forms and sheets with existing theme colors.
- PF-13–14 approved for separate Level 3 gates. Add local integer-paise denomination records in v10 and independent dated cash counts with ledger snapshots in v11. No ledger writes from counts, cloud sync or destructive migration. These schema versions supersede the earlier v9 baseline as each gate lands.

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
