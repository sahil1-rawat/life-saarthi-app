# AT-06 durable inbox and automatic recording — architecture proposal

**Status: PROPOSED — awaiting owner review and explicit approval. No implementation, no migration and no schema change has been performed. Schema v11 and the existing installation remain untouched.**

Date: 2026-12-21 · Decision register: **D12 (Proposed)** · Prerequisite: owner acceptance of the review-only pilot baseline (`29c38e2` and the Phase A gap-closing checkpoint).

## 1. Scope and non-goals

AT-06 extends the approved review-only pilot (AT-02–05/07–09) with a **durable, per-user local inbox** and **user-confirmed recording** into the existing Finance ledger. It covers every area the owner listed for the proposal.

Explicitly **out of scope** for D12 (each would need its own owner decision):

- Automatic posting to the ledger **without** an explicit user confirmation action. Recording always stays user-initiated.
- Any cloud synchronization, Firestore persistence, SMS ingestion, network transmission or new permissions.
- Unverified publisher certificate pins. The fail-closed pin contract is unchanged.
- Changes to opening balances, transfers semantics or existing ledger invariants (D03/D04 stand).

Binding constraints from the owner: no automatic ledger writes today, no SMS access, no durable inbox implementation yet, no unverified certificate pins, no physical Android testing, no APK, no remote push, schema v11 preserved until a separately approved migration gate.

## 2. Verified baseline (host evidence, 2026-12-21)

The design builds on the accepted pilot, all host-verified:

- Native intake: session-bound generations, granted/connected/trusted re-checked at begin, post and drain; owner-user and opPkg filtering; group-summary/ongoing skip; 64-item bounded queue with overflow flag; hashed delivery UUID (raw notification key never exported); stop on disconnect/destroy.
- Fail-closed publisher pins: `ReviewAlertParser.pinTrusted` + `BuildConfig.AT_CERT_*` (empty by default → every source disabled). Host fixtures: **98/98 checks**.
- Parser: narrow grammars, allowlisted titles/packages, exclusion vocabulary, exact paise via `MoneyUtils`.
- Pilot inbox: transient, bounded at 100 with clipping notice; five states; delivery/reference dedup; conflict → review; mapping with unique-last-four guard; recorded guards; stale-callback guards; sign-out cleanup.
- Host gates: focused suite **16/16**, full Level 3 regression **828/828**, analyzer clean, whole-tree format 262 files unchanged, Android manifest/Kotlin/Java compile successful with empty pins confirmed.

Platform facts the proposal relies on (verified against source, not assumed):

- SQLite database files are **per user**: `life_saarthi_<userId>.db` (`DatabaseService.forUser`). Cross-user isolation is structural, not row-scoped.
- Migrations are staged and additive (`_onUpgrade` with `oldVersion < N` guards); `_databaseVersion = 11`; `onDowngrade` **throws** (an older binary refuses a newer database).
- `runOperation` rejects operations after session closure and lets accepted in-flight operations finish before close.
- `finance_transactions` already enforces integer paise bounds (`1..MoneyUtils.maxAbsPaise`), type CHECKs (`income`, `expense`, `transfer`, `expenseRefund`, `incomeReversal`, `balanceAdjustment`), transfer destination rules and category requirements; `finance_accounts.last_four_digits` is constrained to four digits and archive/restore replaces deletion (D04).
- A durable local queue precedent exists in the Tasks module (`task_sync_outbox`: unique mutation ids, status, retry count, last error).

## 3. Durable local inbox — data design (schema v12, additive)

Two new tables, created only via additive migration; **no existing table or column is altered**:

### 3.1 `review_inbox`

| Column | Type / constraint | Purpose |
|---|---|---|
| `id` | TEXT PK, non-empty | Inbox row id (UUID) |
| `source` | TEXT, CHECK in the three qualified packages | Publisher identity |
| `action` | TEXT, CHECK in the eight parser actions | Direction/classification (ordinary vs refunded/reversed/transferred) |
| `amount_paise` | INTEGER, CHECK `typeof = integer` and `1..MoneyUtils.maxAbsPaise` | Exact paise, same bounds as the ledger |
| `delivery_key` | TEXT NOT NULL | Hashed delivery UUID; raw notification key is never stored |
| `reference` | TEXT | UPI ref / UTR when present |
| `suffix` | TEXT, CHECK 4 digits or NULL | Masked account hint |
| `party` | TEXT | Parsed counterparty only |
| `posted_ms` / `event_time_ms` | INTEGER / INTEGER | Notification time; transaction time when strictly parsed |
| `status` | TEXT, CHECK in `detected`, `review_required`, `duplicate`, `ignored`, `recorded` | Mirrors the pilot states exactly |
| `account_id` | TEXT REFERENCES `finance_accounts(id)` ON DELETE SET NULL | Operator mapping (accounts are archived, not deleted) |
| `ledger_id` | TEXT REFERENCES `finance_transactions(id)` ON DELETE SET NULL | Recorded link; set NULL automatically when the linked entry is deleted |
| `matched_id` | TEXT | Duplicate link target |
| `created_at_ms` / `updated_at_ms` | INTEGER NOT NULL | Audit timestamps (UTC ms) |

Indexes:

- `UNIQUE (source, delivery_key)` — admission idempotency (see §5).
- Partial unique `ON review_inbox (ledger_id) WHERE ledger_id IS NOT NULL` — recording idempotency (see §8).
- `(status, updated_at_ms)` — UI filtering and bounded retention sweeps.

**Synthetic preview rows are never written to this table.** The durable store contains only real, pinned, qualified alerts; the transient preview path stays memory-only.

**No owner/epoch column is needed**: the database file itself is per-user (§2), so a row can never be read by another user's session. This is a deliberate structural choice; adding a redundant scope column would invite leakage bugs without adding safety.

### 3.2 `review_account_map`

| Column | Type / constraint | Purpose |
|---|---|---|
| `source` + `suffix` | TEXT PK | One remembered mapping per publisher + masked suffix |
| `account_id` | TEXT REFERENCES `finance_accounts(id)` ON DELETE RESTRICT | Consistent with `finance_cash_counts` |
| `created_at_ms` / `updated_at_ms` | INTEGER NOT NULL | Audit |

Mappings are written only by an explicit operator action that passed the unique-last-four guard (exactly one **non-archived** account matches the suffix), and are revalidated at every admission: if the mapped account was archived or removed since, the alert stays unmapped (`review_required`). Removing a mapping (pilot `reuse: false` semantics) deletes the row; future admissions for that suffix are unmapped.

## 4. Migration (v11 → v12) and rollback safety

- `FinanceSchema.addReviewInbox(db, {upgrading})` creates both tables and indexes with `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX IF NOT EXISTS`; it is appended to `_onCreate` and to `_onUpgrade` as `if (oldVersion < 12 && newVersion >= 12)`.
- **Additive only**: no ALTER, no backfill, no data movement, no destructive statement anywhere in the migration. Existing v11 data and behavior are bit-for-bit unaffected.
- The durable writer stays **feature-gated off by default** (pilot transient behavior remains the default) until the owner approves D12 and the physical qualification gate is cleared. A build with v12 schema but the flag off behaves exactly like the pilot today.
- **Downgrade policy (recommended: keep as-is)**: `onDowngrade` already throws, so an older binary cannot open a v12 database — this is the existing, intentional safety behavior. The two new tables are invisible to v11 code paths; if an explicit downgrade path is ever wanted, it must be a separate owner-approved decision because dropping the tables destroys review evidence.
- Uninstall or clear-data removes everything (no cloud state exists). No orphaned artifacts.

## 5. Lifecycle and state machine

States mirror the pilot exactly (no new user-visible states):

```
            ┌────────────► duplicate ◄────────────┐
            │                 │                   │
admit ──► detected ──map──► review_required ──ignore──► ignored
            │                 │  ▲   │                  │
            └─────record──────┘  │   └──return_to_review┘
                                 ▼
                              recorded ──ledger deleted──► review_required
```

- **admit**: insert via `INSERT OR IGNORE (source, delivery_key)`; compute duplicate/conflict links in the same transaction; unmapped or non-ordinary actions land in `review_required`.
- **map**: sets `account_id`; recomputes the duplicate link against same-reference compatible rows; mapping row written only with the unique-last-four guard.
- **record**: requires `account_id` and an operator-selected `ledger_id`; performed atomically with the ledger insert (§8).
- **ignore / return_to_review**: operator corrections; both always allowed (no state is terminal).
- **reconcile**: when the linked ledger entry is deleted, the row reverts to `review_required` with `ledger_id` NULL (FK `ON DELETE SET NULL` plus an application-level status reset inside the delete transaction).
- **expire / purge**: retention and explicit purge delete rows (§11).
- Guards (identical to the pilot, enforced at repository level, not only UI): `recorded` requires account + ledger reference; unmapped alerts cannot be recorded; `refunded`/`reversed`/`transferred` never auto-classify as ordinary income/expense; transfers are never income or expense (D03).

## 6. Idempotency across process death and restarts

- **Admission**: the unique `(source, delivery_key)` index makes replayed drains — including a drain replayed after the app was killed mid-batch — no-ops. Admission reads current state and never assumes in-memory history.
- **Recording**: one SQLite transaction (§8) plus the partial unique `ledger_id` index; a crash before commit leaves neither the ledger row nor the status change; a crash after commit leaves both. Re-running a recording attempt hits the guard predicate and is a no-op.
- **Restart**: on session start the inbox is loaded from the durable store; no background writers exist, so there is nothing to re-attach. The native queue is transient by design (bounded 64): alerts posted but not drained before process death are **lost** — Android does not re-deliver posted notifications. This is a documented limitation, mitigated by edge-triggered drains on `available`, on resume, and by the overflow flag surfacing a user-visible notice.
- **Drain failures**: bounded retry (3 attempts, exponential backoff), then stop intake and surface an `intake degraded` status. Never silent (AGENTS §5).

## 7. Bank and UPI cross-source deduplication

- Same `(source, delivery_key)` → the same event (notification update); never a second row.
- Same `reference` with compatible amount/direction/suffix → `duplicate` linked to the matched row; conflicting amounts on one reference → `review_required`.
- Cross-source (PhonePe/GPay UPI ref vs YONO UTR): rows are joined **only** when the reference, amount, direction and day all match exactly; otherwise both rows stay independent review items. **Cross-source merging is never automatic** — an operator confirms any reconciliation. The parser's exclusion vocabulary keeps pending/failed/OTP/promotional content out of the dedup corpus entirely.

## 8. Atomic ledger recording

One `runOperation` transaction per recording:

1. Build the draft through the **existing** `createTransaction` path (all ledger invariants, paise bounds and CHECK constraints apply unchanged — no new write path into `finance_transactions`).
2. `UPDATE review_inbox SET status = 'recorded', ledger_id = ?, updated_at_ms = ? WHERE id = ? AND status IN ('detected', 'review_required', 'duplicate')` — the guard predicate makes a retry a no-op.
3. Verify exactly one row was affected; otherwise roll back the whole transaction.

Direction mapping: ordinary credit → `income`, ordinary debit → `expense`. `refunded`/`reversed` may only be recorded by the operator against an existing entry or as a correction using the ledger's existing `expenseRefund`/`incomeReversal` types; `transferred` is never recorded as income or expense.

## 9. Account mapping and user confirmation

- Mapping is per `(source, suffix)`, created only through the explicit dropdown action with the unique-last-four guard, persisted in `review_account_map`, and revalidated (non-archived) at every admission.
- **Recording always requires an explicit user action** (select the alert's account, open the read-only comparison, choose the recognized ledger entry, confirm). The pilot's comparison dialog carries over unchanged; it reads at most 100 same-day entries for the mapped account and direction (bounded, read-only).
- Any future "automatic posting" mode is a separate owner decision with its own safety review; D12 does not include it.

## 10. Refunds, reversals, failed and pending payments

- Pending, failed, declined, OTP, promotional and balance content is excluded at the parser and never reaches the inbox (fixture-verified, 98 host checks).
- `refunded`, `reversed`, `transferred` alerts are admitted only as classified non-ordinary rows in `review_required`; they cannot be auto-recorded and never suggest ordinary income/expense.
- The ledger already models corrections (`expenseRefund`, `incomeReversal`, `balanceAdjustment`); AT-06 uses the existing types only.

## 11. Crash recovery and retry behavior

- No intermediate `recording` state exists to recover from: the ledger insert and status flip commit atomically (§8), so there is no torn state to repair.
- `SQLITE_BUSY`/locked retries use the existing `runOperation` behavior; guard predicates make every retry idempotent.
- Startup performs at most one bounded retention sweep (§12) and reloads the inbox; nothing runs in the background.
- Channel-level failures follow §6 (bounded retry → stop → visible status).

## 12. Privacy, retention and purge controls

- **Data minimization**: only parsed fields are stored (amount, action, masked suffix, reference, party, times). No raw notification text, no raw delivery key (hashed UUID only), no publisher payload. Proposed refinement for v12: derive the delivery key with SHA-256 hex instead of the pilot's name-UUID (MD5-based) derivation — cheap, deterministic, and removes any theoretical false-dedup collision; the transient pilot keys need no change.
- **Retention (proposed constants, owner may change)**: unresolved rows (`detected`, `review_required`, `duplicate`, `ignored`) expire after **30 days**; `recorded` rows are kept **90 days** as reconciliation evidence, then expire. Sweeps are bounded (`DELETE ... LIMIT 200` on the `(status, updated_at_ms)` index), run at most once per day plus one at startup while the feature is enabled.
- **Purge**: an explicit, confirmed "Purge review history" control deletes inbox and mapping rows (global or per source) and **never** touches ledger entries. Recorded rows are not anonymized-survived; purge is total for review data.
- **No external transmission**: no cloud, no Firestore, no analytics, no logging of notification content (preserved from the pilot).
- **Device backup**: the per-user database file participates in standard Android backup unless excluded. Proposed decision point for the owner: add `review_inbox`/`review_account_map` to backup/data-extraction exclusion rules if review evidence should not leave the device via backup. (Requires a manifest/backup-rules change at implementation time; not done now.)

## 13. Session isolation and financial data security

- Structural isolation via per-user database files (§2); the provider is cleared on `UserSession.close()` (existing); durable rows die with the user's file on uninstall.
- All reads/writes go through the session container and `runOperation`; closed-session rejection and in-flight drain-before-close are unchanged (AGENTS §4–5).
- Publisher trust (fail-closed pins) is untouched by durability: a source with empty or non-matching pins can never admit rows.
- No SQLCipher or new dependencies; the threat model remains device-level encryption plus per-user file scoping (documented, not improved).

## 14. Performance and battery impact

- The listener remains system edge-triggered: no polling, no timers while intake is inactive. Battery impact equals the current pilot (system-driven callbacks only).
- Admission cost: one batched transaction per drain (≤ 64 rows) with unique-index inserts; UI reads use the status/updated index.
- Retention sweeps are bounded and rare (§12). No periodic work exists while the feature is disabled.
- Physical verification (battery, low-RAM listener behavior, background delivery) stays in the pending device gate — no host claim is made.

## 15. Level 3 acceptance criteria (all mandatory if D12 is approved)

1. **Migration**: v11→v12 fixture proves additive creation, idempotent re-run, existing data untouched, and the full application suite green; v11→v12 upgrade from a realistic populated v11 database (accounts, transactions, tasks, sync state).
2. **Admission idempotency**: replayed drain batches and post-restart replays create no duplicates (SQLite-backed tests).
3. **Process restart**: inbox content survives container close/open within the same user; cross-user isolation A→B→A with durable rows present.
4. **Atomic recording**: injected failure between ledger insert and status update leaves neither; `ledger_id` uniqueness enforced; retry no-ops.
5. **Reconciliation**: deleting a linked ledger entry reverts the row to `review_required` with `ledger_id` NULL inside the delete transaction.
6. **Cross-source dedup**: UPI/bank reference fixtures for match, conflict and independent-review outcomes.
7. **Mapping**: unique-last-four guard, archived-account invalidation, removal semantics, future-admission behavior.
8. **Classification**: refunded/reversed/transferred never auto-record; pending/failed/OTP fixtures rejected.
9. **Retention/purge**: expiry sweeps bounded and correct; purge deletes review data only; ledger totals unchanged by purge.
10. **Security review**: no new permissions, no SMS, no network, pins fail-closed, no content logging; fail-closed UI path exercised.
11. **Full gates**: complete Flutter regression (Level 3), analyzer, whole-tree format, `git diff --check`, Android compile; host evidence recorded separately from physical evidence.
12. **Physical (pending device gate)**: real delivery formats per source in order PhonePe → Google Pay India → YONO SBI, background/process-loss lifecycle, battery check — recorded in the combined Android checklist.

## 16. Delivery plan if approved (numbered, each with D10 classification)

1. Schema v12 additive migration + `FinanceSchema.addReviewInbox` + migration fixtures — **Level 3** (migration).
2. Durable repository (admission, dedup, mapping, record transaction, reconcile, retention, purge) + SQLite-backed tests — **Level 3** (financial integrity).
3. Pilot notifier migration behind the feature flag (transient default preserved) + unit/widget regression — **Level 2**.
4. Purge/retention UI + confirmation flows + widget tests (both themes, 2×, semantics) — **Level 2**.
5. Consolidated host gate + physical checklist additions — **Level 3**.

No sub-step starts without explicit owner approval of D12 and the applicable checkpoint sequence.

## 17. Open decisions for the owner

1. Approve or amend the retention constants (30/90 days proposed).
2. Decide backup exclusion for the review tables (§12).
3. Confirm the downgrade policy (keep `onDowngrade` refusal — recommended).
4. Confirm the SHA-256 delivery-key refinement (§12).
5. Confirm that automatic posting without user confirmation remains permanently out of scope unless a separate decision says otherwise.

## 18. Related documents

- [Automatic transaction detection milestone](AUTOMATIC_TRANSACTION_DETECTION.md) — AT-01–09 scope and pilot status.
- [Decision register](DECISIONS.md) — D12 (Proposed).
- [Combined Android checklist](QA_ANDROID_9_24.md) — AT-P1–P7 pending physical cases.
- [Test coverage matrix](TEST_COVERAGE_MATRIX.md) — current host coverage and gaps.