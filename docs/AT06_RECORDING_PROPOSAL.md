# AT-06 durable inbox and automatic recording — architecture proposal (refined)

**Status: APPROVED for controlled, host-side implementation (decision register D12 — final owner decisions 2026-12-21). Sub-step 1 (additive schema v11→v12 migration and verification) and sub-step 2 (behavior-preserving `insertInTransaction` extraction + composition tests) are implemented and host-verified in the checkpoint series after `4e21a90`. The installed application remains v11 — no physical-install migration, no ingestion activation, no APK. Real notification sources remain disabled; certificate pins remain empty (fail closed).**

### 0.1 Final D12 owner decisions (2026-12-21)

1. **Backup Option A approved**: review tables remain inside the existing per-user SQLite database, preserving single-transaction atomicity. Conditions: persist only necessary parsed fields; never persist raw notification payloads; document potential platform backup inclusion; verify actual backup and restore behavior before production release; preserve existing Finance backup behavior. Database encryption and broader local financial data protection are registered as a **separate future security task** — not implemented now.
2. **120-day tombstone retention approved** as the initial policy: minimal deduplication guards are retained during normal inbox purge; normal inbox purge is clearly distinguished from complete privacy-data deletion; retention starts at the recording timestamp (`recorded_at_ms`) and expiry removes tombstones after 120 days; replay limitations after tombstone expiry are documented (§11.3); existing-ledger reconciliation after expiry is preserved; ledger transactions are never deleted during inbox or tombstone cleanup.
3. **7-day refund candidate suggestion window approved** as a default suggestion, not a hard restriction: manual search and linking of older eligible transactions remains available; refund/reversal integrity constraints (required `reference_transaction_id`) are preserved.
4. **Claim-first single SQLite transaction recording architecture approved** (§8).
5. **Behavior-preserving `insertInTransaction` extraction approved** in its designated implementation sub-step (plan item 2, §16).
6. **Recording remains explicitly user-confirmed.** Unattended automatic posting is not authorized.

Date: 2026-12-21 (refined and finalized per owner review) · Prerequisite baseline: accepted review-only pilot `29c38e2` + Phase A checkpoint `54d2b6c` + refinement checkpoint `4e21a90`.

## 0. D12 owner decisions approved in principle (2026-12-21)

1. Unresolved inbox retention: **30 days**.
2. Recorded notification evidence retention: **90 days**.
3. Backup exclusion: approved in principle, **subject to technical feasibility** and preservation of existing Finance backup behavior — feasibility finding in §12.3: table-level exclusion inside the shared per-user database is **not technically feasible**; the resolution options and recommendation are there for the owner's final choice.
4. Database downgrade refusal: **approved** — never delete or recreate the database on downgrade; `onDowngrade` keeps throwing.
5. SHA-256 delivery-key refinement: **approved, subject to stable identity and replay verification** — derivation and verification protocol in §6.1.
6. Recording must remain **explicitly user-confirmed**; unattended automatic posting remains out of scope permanently unless a separate decision says otherwise.

The owner also required this refinement to address data integrity (A), idempotency and retention (B), backup and privacy (C), and migration and acceptance (D). Each is answered below with source-verified evidence, and two assumptions from the first proposal draft were **corrected** after verification (§2.2).

## 1. Scope and non-goals

AT-06 extends the approved review-only pilot (AT-02–05/07–09) with a **durable, per-user local inbox** and **user-confirmed recording** into the existing Finance ledger.

Explicitly out of scope (each would need its own owner decision):

- Automatic posting without an explicit user confirmation action (decision 6 above).
- Any cloud synchronization, Firestore persistence, SMS ingestion, network transmission or new permissions.
- Unverified publisher certificate pins; the fail-closed pin contract is unchanged.
- Changes to opening balances, transfer semantics or ledger invariants (D03/D04 stand).
- Database encryption (SQLCipher or similar): §12.4 records the verified current state; adding encryption is a separate future decision with a new native dependency.

## 2. Verified baseline facts (evidence, not assumptions)

### 2.1 Pilot host evidence (from `54d2b6c`)

Native intake with session-bound generations; granted/connected/trusted re-checked at begin, post and drain; owner-user and `opPkg` filtering; group-summary/ongoing skip; 64-item bounded queue with overflow flag; hashed delivery UUID (raw notification key never exported); stop on disconnect/destroy. Fail-closed pins. Parser with narrow grammars, allowlisted titles/packages, exclusion vocabulary, exact paise via `MoneyUtils`. Host gates: parser fixtures 98/98, pilot focused 16/16, full Level 3 regression 828/828, analyzer clean, format 262 files unchanged, Android compile successful with `AT_CERT_* = ""`.

### 2.2 Platform facts verified during this refinement (2026-12-21, against source)

These correct or extend the first proposal draft:

1. **Ledger deletion is a soft delete only.** `FinanceTransactionRepository.deleteTransaction` → `_setDeleted` sets `deleted_at_ms` (repository L386–453); `restoreTransaction` reverses it; no hard `DELETE FROM finance_transactions` exists anywhere in `lib/` (verified by code search). **Correction:** the first draft's `ON DELETE SET NULL` FK reconciliation can never fire. Reconciliation is redesigned around soft delete + derived read-time state (§5.3), which also makes delete/restore round-trips lossless.
2. **`createTransaction` cannot participate in an outer transaction as-is.** It owns its own `db.transaction` (repository L265–290). sqflite_common 2.5.13 serializes every database-level operation through a **non-reentrant** lock (`database_mixin.dart` L494–495: "Non-reentrant lock"; `txnSynchronized` L544–593 warns that reacquiring from inside a held operation "could likely be a deadlock"). Calling `createTransaction` inside another `db.transaction` callback would deadlock. Operations performed **on an existing `Transaction` object** bypass the lock (`txnSynchronized` executes immediately when `txn != null`). **Solution:** a behavior-preserving extraction — move the transaction body into a public method that accepts the caller's `Transaction`, keep `createTransaction` as a thin wrapper. This follows the codebase's own established precedent: `readLedgerBalance(Transaction txn, ...)` ("Read inside the caller's transaction so a cash count and ledger snapshot agree") and `_hasHistoricalDependents(DatabaseExecutor db, ...)`. Full design in §8.1.
3. **Refunds and reversals must reference an original entry.** Schema CHECK: `expenseRefund`/`incomeReversal` require `reference_transaction_id IS NOT NULL AND reference_transaction_id != id`; all other types require it NULL (finance_schema.dart L442–454). The FK is self-referential with `ON DELETE RESTRICT`. Recording a refund therefore always requires selecting the original transaction — the recording UI must offer candidates (§10).
4. **Self-transfers are physically impossible in the ledger.** Schema CHECK: a `transfer` requires `destination_account_id IS NOT NULL AND destination_account_id != account_id` (finance_schema.dart L410–422). Own-account movements cannot be recorded as transfers; the parser's `transferred` action plus this CHECK close the door on misclassification (§10.4).
5. **`runOperation` lifecycle contract.** `DatabaseService.runOperation` throws `StateError` after close, counts in-flight operations, and `close()` drains accepted operations before closing (database_service.dart L29–119). The repository adds a session-closing guard on top (`_isSessionClosing`, repository L748–753). AT-06 repositories reuse both guards.
6. **Upgrade machinery and rollback proven.** `_databaseVersion = 11`; staged guards `oldVersion < N && newVersion >= N`; `onDowngrade` throws; `PRAGMA foreign_keys = ON` in `onConfigure`; per-user file `life_saarthi_<userId>.db` with strict id validation. sqflite runs `onUpgrade` inside the open transaction (`openTransaction`, database_mixin.dart L486–492), and the existing suite **already proves** mid-migration failure rolls back completely: "failed migration rolls back partial schema changes" (finance_schema_test.dart L788–862) injects a schema collision, asserts version stays 5, no partial tables, original rows intact, and retry succeeds after the collision is removed.
7. **No database encryption.** `pubspec.yaml` depends on plain `sqflite` (2.4.4 / sqflite_common 2.5.13); `openDatabase` is called without any encryption key or plugin. On-device protection is Android file-based encryption + app sandbox + per-user file scoping — **not** application-level encryption. See §12.4.
8. **Backup configuration today.** `AndroidManifest.xml` sets no `android:allowBackup`, no `android:fullBackupContent`, no `android:dataExtractionRules`, and no backup rules XML exists in `android/`. Current behavior is therefore the platform default: auto-backup of the app's files **including the whole per-user database file**. "Preserve existing Finance backup behavior" means preserving exactly this default (§12.3).
9. **Pin semantics (what "trusted origin" actually means).** `ReviewIntake.trusted` reads the publisher package's **APK signing certificate** via `PackageManager.getPackageInfo(pkg, GET_SIGNING_CERTIFICATES)`, SHA-256-hashes the signer bytes, and compares for exact lowercase-hex equality with the owner-supplied `BuildConfig.AT_CERT_*`; fail closed on missing package, missing signer, **multiple signers**, empty configured pin, or mismatch (ReviewNotificationListener.kt L43–57; ReviewAlertParser.pinTrusted). Combined with system attribution (`packageName == source`, `opPkg == source` on API 29+, own user handle), a trusted alert is one posted on this device by an app signed with the owner-verified certificate.
10. **Delivery identity today.** `alert["delivery"] = UUID.nameUUIDFromBytes(item.key.toByteArray())` (ReviewNotificationListener.kt L106) — a deterministic MD5-based name UUID of the raw notification key: already **stable across process death and restarts** for a given key, with the raw key and tag never exported. The approved refinement replaces the derivation with SHA-256 (§6.1).

## 3. Durable local inbox — data design (schema v12, additive)

Two content tables plus one guard table, created only via additive migration; **no existing table or column is altered**:

### 3.1 `review_inbox`

| Column | Type / constraint | Purpose |
|---|---|---|
| `id` | TEXT PK, non-empty | Inbox row id (UUID) |
| `source` | TEXT, CHECK in the three qualified packages | Publisher identity |
| `action` | TEXT, CHECK in the eight parser actions | Direction/classification |
| `amount_paise` | INTEGER, CHECK `typeof = integer` and `1..MoneyUtils.maxAbsPaise` | Exact paise, ledger-identical bounds |
| `delivery_key` | TEXT NOT NULL | SHA-256 hex delivery identity (§6.1); raw key never stored |
| `content_fingerprint` | TEXT NOT NULL | SHA-256 hex of the parsed event identity (action, amount, reference, party, posted day) — key-reuse detection (§6.3) |
| `key_reused` | INTEGER NOT NULL DEFAULT 0, CHECK IN (0,1) | Set when a reused notification key forced an extended delivery key (§6.3) |
| `reference` | TEXT | UPI ref / UTR when present |
| `suffix` | TEXT, CHECK 4 digits or NULL | Masked account hint |
| `party` | TEXT | Parsed counterparty only |
| `posted_ms` / `event_time_ms` | INTEGER / INTEGER | Notification time; transaction time when strictly parsed |
| `status` | TEXT, CHECK in `detected`, `review_required`, `duplicate`, `ignored`, `recorded` | Mirrors the pilot states exactly |
| `account_id` | TEXT REFERENCES `finance_accounts(id)` | Operator mapping (accounts are archived, not deleted) |
| `ledger_id` | TEXT REFERENCES `finance_transactions(id)` | Recorded link; the ledger row is never hard-deleted, so the link survives into trash (§5.3) |
| `matched_id` | TEXT | Duplicate link target (NULL when the match was a tombstone, §11.3) |
| `recorded_at_ms` | INTEGER | When recording committed; baseline for "edited after recording" derivation |
| `created_at_ms` / `updated_at_ms` | INTEGER NOT NULL | Audit timestamps (UTC ms) |

Indexes:

- `UNIQUE (source, delivery_key)` — admission idempotency (§6).
- Partial unique `ON review_inbox (ledger_id) WHERE ledger_id IS NOT NULL` — recording idempotency and one-ledger-entry-per-alert (§8).
- `(status, updated_at_ms)` — UI filtering and bounded retention sweeps.

**Synthetic preview rows are never written to this table.** Only real, pinned, qualified alerts are durable; the transient preview path stays memory-only.

**No owner/epoch column:** the database file is per-user (`life_saarthi_<userId>.db`), so a row can never be read by another user's session. A redundant scope column would invite leakage bugs without adding safety.

### 3.2 `review_account_map`

| Column | Type / constraint | Purpose |
|---|---|---|
| `source` + `suffix` | TEXT PK | One remembered mapping per publisher + masked suffix |
| `account_id` | TEXT REFERENCES `finance_accounts(id)` ON DELETE RESTRICT | Consistent with `finance_cash_counts` |
| `created_at_ms` / `updated_at_ms` | INTEGER NOT NULL | Audit |

Mappings are written only by an explicit operator action that passed the unique-last-four guard (exactly one **non-archived** account matches the suffix) and are revalidated at every admission: if the mapped account was archived or removed since, the alert stays unmapped (`review_required`). Removing a mapping deletes the row; future admissions for that suffix are unmapped.

### 3.3 `review_dedup_tombstones`

| Column | Type / constraint | Purpose |
|---|---|---|
| `source` + `delivery_key` | TEXT PK | Guard identity; SHA-256 hex only |
| `recorded_ledger_id` | TEXT | The ledger entry that was recorded (local UUID; not personal content) |
| `recorded_at_ms` | INTEGER NOT NULL | When recording committed; TTL baseline (§11.3) |

A tombstone holds **no** amount, party, reference, suffix or account — only the delivery hash and the local ledger UUID. Its sole purpose is to prevent duplicate recording after evidence expires or is purged (§11.3).

## 4. Migration (v11 → v12) and downgrade safety

- `FinanceSchema.addReviewInbox(db, {upgrading})` creates the three tables and indexes with `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX IF NOT EXISTS`; appended to `_onCreate` and to `_onUpgrade` as `if (oldVersion < 12 && newVersion >= 12)` — the exact staged pattern used since v7.
- **Additive only**: no ALTER, no backfill, no data movement, no destructive statement. Existing v11 data and behavior are unaffected. sqflite runs `onUpgrade` inside the open transaction, so a mid-migration failure rolls back completely — the mechanism the existing "failed migration rolls back partial schema changes" test already proves (§2.2 fact 6).
- The durable writer stays **feature-gated off by default** (transient pilot behavior remains the default) until final D12 authorization and the physical qualification gate are cleared. A v12 database with the flag off behaves exactly like the pilot today.
- **Downgrade (owner decision 4, approved):** `onDowngrade` keeps throwing; an older binary refuses a v12 database. **The database is never deleted or recreated on downgrade.** If an explicit downgrade path is ever wanted, dropping review evidence would be a separate owner-approved decision.
- Uninstall or clear-data removes everything (no cloud state exists). No orphaned artifacts.

## 5. Lifecycle and state machine

### 5.1 Stored states (mirror the pilot exactly — no new user-visible states)

```
            ┌────────────► duplicate ◄────────────┐
            │                 │                   │
admit ──► detected ──map──► review_required ──ignore──► ignored
            │                 │  ▲                        │
            └─────record──────┘  └──── return_to_review ──┘
                                ▼
                             recorded
```

- **admit**: insert via the unique `(source, delivery_key)` index (§6.2 algorithm); unmapped or non-ordinary actions land in `review_required`.
- **map**: sets `account_id`; writes the mapping row only with the unique-last-four guard.
- **record**: requires `account_id`; performs the atomic ledger commit (§8); sets `recorded_at_ms`.
- **ignore / return_to_review**: operator corrections; always allowed (no stored state is terminal).
- **expire / purge**: retention and explicit purge (§11).

### 5.2 Guards enforced at repository level, not only UI

`recorded` requires an account and a committed ledger link; unmapped alerts cannot be recorded; `refunded`/`reversed`/`transferred` never auto-classify as ordinary income/expense; transfers are never income or expense (D03); amounts use the same paise bounds and CHECK constraints as the ledger.

### 5.3 Derived display states for edited/deleted linked entries (correction of draft v1)

Because ledger deletion is a **soft delete** with restore (§2.2 fact 1), the linked entry's lifecycle is **derived at read time** instead of mutating inbox state:

- Linked entry in trash (`deleted_at_ms IS NOT NULL`) → UI shows "recorded entry is in trash" with a **Re-review** action.
- Linked entry edited after recording (`finance_transactions.updated_at_ms > review_inbox.recorded_at_ms`) → UI shows "entry changed after recording" with a **Re-review** action.
- **Re-review** is an explicit, atomic operator action: `ledger_id = NULL`, `status = 'review_required'`, `updated_at_ms = now` — releasing the partial unique index so the alert can be recorded again.
- Delete/restore round-trips need **no inbox write at all**: the link survives, and after restore the row reads as normally recorded. No hook into `deleteTransaction`/`restoreTransaction` is required, so the existing Level 3 delete path is untouched.
- Cosmetic vs financial edits need no special casing: any edit bumps `updated_at_ms` (the repository's own CAS semantics, L353), and the hint is informational only — the operator decides whether to re-review.
- **Implementation note (sub-step 3B, flagged for owner review):** the soft-delete lifecycle necessarily bumps `updated_at_ms` on both trash and restore, and this sub-step must not touch the Level 3 delete path or the frozen v12 schema. A delete→restore round-trip therefore derives the informational "changed after recording" hint after restore (a conservative over-warning — the safe direction; under-warning real edits would be dangerous, and content comparison would miss category-only edits). The no-inbox-write property of this section holds: trash/restore perform no inbox write, the link survives, and the row stays `recorded`.

## 6. Idempotency and delivery identity

### 6.1 Stable delivery identity (owner decision 5, approved subject to verification)

Current derivation is already restart-stable (deterministic function of the notification key) but MD5-based. Approved refinement:

```
delivery_key = hex( SHA-256( "life-saarthi-review-v1" U+0000 source U+0000 notification_key ) )
```

- **Deterministic**: a pure function of the source package and the raw key — identical across process death, restarts, and JVM instances. No in-memory state participates.
- **Source-scoped**: the same key string used by two publishers yields different identities.
- **Version-tagged**: the `v1` prefix allows a future rotation without colliding with stored keys.
- **Replay verification (acceptance requirement)**: fixture runner computes the digest for fixed inputs in two separate JVM invocations and asserts byte-identical output; asserts different keys/sources yield different digests; asserts the raw key never appears in the exported alert map. Native fixtures extend the existing 98-check runner.
- The raw notification key and tag remain never exported (unchanged from the pilot).

### 6.2 Admission algorithm (process-death and restart safe)

On each drain batch, per alert, in one batched transaction:

1. Compute `delivery_key` (§6.1) and `content_fingerprint`.
2. Tombstone hit (§11.3) → insert row with `status = 'duplicate'`, `matched_id = NULL`; never recordable without explicit operator re-review.
3. Row exists for `(source, delivery_key)`:
   - Same `content_fingerprint` → **update** only (times, parsed-field corrections); never overwrite operator state (`ignored`, `recorded`, mappings).
   - Different fingerprint → notification key reuse (§6.3).
4. No row → insert with the computed status (mapped ordinary → `detected`; everything else → `review_required`).

`INSERT OR IGNORE` on the unique index makes replayed drain batches — including a drain replayed after the app was killed mid-batch — no-ops. Admission always reads current durable state and never assumes in-memory history, so process death loses nothing that was committed and duplicates nothing that was not.

### 6.3 Notification updates and reused notification keys

- **Updates** (same key, same content): idempotent update path above. A notification whose text changes substantively (new fingerprint) is treated as a different event, not an edit — recorded/ignored rows are never silently rewritten.
- **Key reuse** (same key, different content fingerprint — some publishers recycle keys): insert a **second row** with an extended identity `delivery_key = hex(SHA-256(source U+0000 key U+0000 content_fingerprint))`, `key_reused = 1`, `status = 'review_required'`, and a "notification key reused" note in the UI. The two events are never merged; both stay visible and independently reviewable.
- **Implementation note (sub-step 3B, flagged for owner review):** the formula above hashes the raw notification key, but the raw key never crosses the native boundary by design (it is hashed into the delivery identity before export). The repository therefore derives the extended identity from data that does cross the boundary: `hex(SHA-256(delivery_key U+0000 content_fingerprint))` — deterministic, source-scoped, restart-stable and collision-resistant on the same terms. When sub-step 6 refines the native delivery-key derivation, the extended identity needs no change.
- An update that parses as failed/declined for an existing admitted row sets `status = 'ignored'` (with the reason in the audit note) — an update can never promote a row to `recorded`.

### 6.4 Restart semantics

On session start the inbox loads from the durable store; no background writers exist. The native queue is transient by design (bounded 64): alerts posted but not drained before process death are **lost** — Android does not re-deliver posted notifications. Documented limitation, mitigated by edge-triggered drains (on `available`, on resume) and the overflow flag's user-visible notice. Drain failures: bounded retry (3 attempts, exponential backoff), then stop intake and surface an `intake degraded` status — never silent (AGENTS §5).

## 7. Bank and UPI cross-source deduplication — never silent merges

- Same `(source, delivery_key)` → the same event; never a second row (§6).
- Same `reference` with compatible amount/direction/suffix → `duplicate` linked to the matched row; conflicting amounts on one reference → `review_required`.
- **Cross-source** (PhonePe/GPay UPI ref vs YONO UTR): rows are joined **only** when reference, amount, direction and local day all match exactly; otherwise both rows stay independent review items. **A cross-source merge is never automatic** — even an exact match is presented to the operator as a suggested duplicate, and only an explicit action links or ignores. Ambiguous events (missing reference, amount mismatch, different day) are never merged under any circumstance.
- **Own-account transfer pattern**: a debit on one source and a matching credit on another (same reference/amount/day) is flagged as a possible internal transfer — both rows go to `review_required` and neither can be recorded as ordinary income/expense until the operator resolves them.

## 8. Atomic ledger recording

### 8.1 Single-transaction design with a behavior-preserving extraction

`createTransaction` owns its own transaction and sqflite's lock is non-reentrant (§2.2 fact 2), so the recording path needs one small, behavior-preserving refactor of `FinanceTransactionRepository`:

```dart
// Public API unchanged. All existing tests pass unchanged.
Future<FinanceTransaction> createTransaction(FinanceTransaction draft) {
  _requireOrdinary(draft.type);
  _requireLive(draft);
  return _runOperation(
    (db) => db.transaction((txn) => insertInTransaction(txn, draft)),
  );
}

/// Insert inside the caller's transaction so a recording can commit atomically
/// with linked inbox state. Every existing validation runs here, unchanged:
/// duplicate-id guard, account eligibility, opening-date rule, future-date
/// validation, paise bounds and schema CHECK constraints.
Future<FinanceTransaction> insertInTransaction(
  Transaction txn,
  FinanceTransaction draft,
) async { /* former createTransaction transaction body, verbatim */ }
```

This mirrors the established `readLedgerBalance(Transaction txn, ...)` precedent ("Read inside the caller's transaction so a cash count and ledger snapshot agree"). No signature, behavior or invariant of the existing path changes; the extraction is covered by the untouched existing test suite plus new composition tests.

### 8.2 Recording transaction (claim-first ordering)

One `runOperation` → one `db.transaction`, with the session-closing guard reused from the repository pattern:

1. **Claim**: `UPDATE review_inbox SET status = 'recorded', recorded_at_ms = ? WHERE id = ? AND status IN ('detected', 'review_required', 'duplicate')`. If affected rows != 1 → abort (throw) before any ledger write. The guard predicate makes every retry and every concurrent racer after the first a no-op.
2. **Ledger insert**: `insertInTransaction(txn, draft)` — the existing validated path. Direction mapping: ordinary credit → `income`, ordinary debit → `expense`. Refunds/reversals use the existing types with the required `reference_transaction_id` (§10). Transfers are recorded only as `transfer` between distinct accounts, never as income/expense.
3. **Link**: `UPDATE review_inbox SET ledger_id = ? ...` — the partial unique index guarantees no two alerts share a ledger entry.
4. Commit. Any failure in steps 2–3 rolls back the claim too: **a torn state (ledger row without status, or status without ledger row) is impossible** because there is exactly one commit.

### 8.3 Concurrency and double-tap protection

- **Double-tap (single user)**: the record action is disabled while its request is in flight (per-alert in-flight set in the notifier, the established duplicate-submission pattern), and the action disappears once status flips to `recorded`.
- **Concurrent confirmations (racing transactions)**: SQLite serializes writers (`BEGIN IMMEDIATE`; sqflite surfaces lock contention as an error that the UI retries safely). Racer A claims and commits; racer B's claim predicate then matches 0 rows → B aborts with "already recorded" and refreshes. Because the claim precedes the ledger insert, B never even attempts a ledger write.
- **Retry safety**: a retry after any failure hits the same guard predicate; a committed recording is never duplicated, and `createTransaction`'s own duplicate-id guard plus `ConflictAlgorithm.abort` remain as a second line of defense.

## 9. Account mapping and user confirmation

- Mapping is per `(source, suffix)`, created only through the explicit dropdown action with the unique-last-four guard, persisted in `review_account_map`, and revalidated (non-archived) at every admission.
- **Recording always requires an explicit user action**: select the alert's account, open the read-only comparison (the pilot dialog carries over unchanged; bounded at 100 same-day entries for the mapped account and direction), choose the recognized ledger entry or a correction type, confirm.
- Any future "automatic posting" mode is a separate owner decision with its own safety review; decision 6 keeps it out of scope.

## 10. Refunds, reversals, pending and failed payments

### 10.1 Pending, failed, declined

Excluded at the parser and never admitted (fixture-verified, 98 host checks). If an update to an already-admitted delivery key parses as failed/declined, the row becomes `ignored` (§6.3) — never `recorded`.

### 10.2 Refunds (`expenseRefund`)

The schema **requires** a `reference_transaction_id` pointing at the original entry (§2.2 fact 3). Recording flow: the operator selects the refund alert → the UI proposes original-entry candidates (existing `getHistory`, same mapped account, sensible day window, expense/transfer types) → the operator picks one or cancels. Without a reference the schema rejects the insert, so an unlinked refund cannot be recorded at all — the constraint enforces the policy.

### 10.3 Reversals (`incomeReversal`)

Same mechanism with income candidates. `balanceAdjustment` remains a manual-ledger-only correction type; AT-06 never suggests it automatically.

### 10.4 Own-account transfers

A `transferred` alert is admitted as a non-ordinary row in `review_required` and can never be recorded as income or expense. If it genuinely moves money between two of the user's accounts, the operator records it as a `transfer` (distinct accounts required by the schema CHECK — self-transfers are physically impossible). If it is a same-account movement (e.g., a sweep), there is no correct ledger entry: the operator ignores it. Cross-source internal-transfer patterns (§7) force review of both sides.

## 11. Crash recovery, retention, tombstones and purge

### 11.1 Crash recovery

- No intermediate state exists to recover: claim + ledger insert + link commit as one transaction (§8.2). A crash before commit leaves nothing; after commit leaves the consistent pair.
- `SQLITE_BUSY`/locked retries use existing `runOperation` behavior; guard predicates make every retry idempotent.
- Startup performs at most one bounded retention sweep and reloads the inbox; nothing runs in the background.
- Channel-level failures follow §6.4 (bounded retry → stop → visible status).

### 11.2 Retention (owner-approved constants)

- Unresolved rows (`detected`, `review_required`, `duplicate`, `ignored`) expire after **30 days** (decision 1).
- `recorded` rows are kept **90 days** as reconciliation evidence, then expire (decision 2). Expiring a `recorded` row **writes its tombstone in the same sweep transaction** (§11.3).
- Sweeps are bounded (`DELETE ... LIMIT 200` on the `(status, updated_at_ms)` index), run at most once per day plus one at startup while the feature is enabled.

### 11.3 Duplicate-recording guard after expiry or purge (tombstones)

- **On expiry of a `recorded` row**: the sweep deletes the row and inserts `review_dedup_tombstones (source, delivery_key, recorded_ledger_id, recorded_at_ms)` atomically.
- **TTL**: tombstones expire **120 days** after recording (90-day evidence + 30-day margin) — a proposed constant for owner confirmation, since it was not among the approved 30/90 pair.
- **On admission**, a tombstone hit yields a `duplicate` row (`matched_id = NULL`; UI note "previously recorded — evidence expired") that cannot be auto-recorded. This closes the re-admission-after-expiry duplicate-recording hole without retaining any content.
- **Purge semantics (proposal, owner to confirm)**: "Purge review history" deletes inbox rows and mappings; **tombstones are kept by default** because they contain no personal content (hashes and a local ledger UUID only) and protect ledger integrity. An explicit secondary option "also remove dedup guards" performs a total purge; the residual risk (a re-admitted, re-recordable alert) is then bounded by the fact that Android does not re-deliver old notifications — only a manual re-post of old content could trigger it. Purge **never** touches ledger entries; ledger totals are unchanged by any purge variant.

### 11.4 Privacy and data minimization

Only parsed fields are stored: amount, action, masked suffix, reference, party, times, hashed keys. No raw notification text, no raw delivery key, no publisher payload, no content logging (preserved from the pilot).

## 12. Backup, encryption and origin trust

### 12.1 Trusted notification origin vs verified payment settlement (owner requirement)

These are different claims and the product must never conflate them:

- **Trusted origin** (what the pin chain proves): the notification was posted on this device by an app whose **APK signing certificate** SHA-256 equals an owner-supplied verified digest, attributed by the system to the qualified package, with `opPkg` agreement on API 29+ (§2.2 fact 9). With empty pins, nothing is trusted (fail closed).
- **Verified settlement** (what the pin chain does **not** prove): that money actually moved and stayed moved. A genuine publisher notification can describe a pending, reversed, or failed payment; publisher templates change; a pinned origin vouches for the messenger, not the clearing. Settlement truth lives in the issuer's statement/ledger.
- **Product consequences**: inbox wording says "Detected — not verified as settled"; the operator's confirmation is a bookkeeping act, not a verification act; parser exclusions reduce noise but are never presented as settlement proof.

### 12.2 Verified local protection state

No application-level encryption exists (plain `sqflite`, no key, no plugin — §2.2 fact 7). Protection today: Android file-based encryption, app sandbox isolation, per-user database files. This is documented, **not** improved by AT-06. Adding SQLCipher-class encryption is a separate owner decision (new native dependency; would also change backup/restore behavior).

### 12.3 Backup exclusion feasibility (owner decision 3 — the technical finding)

**Finding: Android backup rules are file/path-based only (`fullBackupContent` / `dataExtractionRules` exclude whole files or domains). Excluding individual tables inside the shared per-user SQLite file is not technically feasible.** The app currently sets no backup attributes at all (§2.2 fact 8), so the whole database file participates in default auto-backup today — that is the "existing Finance backup behavior" to preserve.

Two technically feasible resolutions:

| | Option A — accept inclusion (recommended) | Option B — separate review database file |
|---|---|---|
| Design | Review tables stay in `life_saarthi_<userId>.db` | New `review_<userId>.db`; exclude that path via new `dataExtractionRules`/`fullBackupContent` XML |
| Backup behavior | Preserved exactly (platform default, unchanged) | Finance backup unchanged; review file excluded — but requires adding manifest backup rules that do not exist today, a change surface with its own regression risk |
| Atomic recording (§8) | Single transaction, as designed | **Breaks**: two database files = two connections; atomic cross-file recording would require ATTACH inside one connection, bypassing `DatabaseService` lifecycle/guards — a major architectural complication |
| Privacy exposure | Review rows are minimized parsed fields + hashes, per-user, already protected by FBE; the backup carries exactly what the device holds | Review data never leaves the device via backup |
| Complexity | None | High (custom lifecycle path, new failure modes, migration of the boundary) |

**Recommendation: Option A**, given decision 3's own conditions (feasibility + preserving Finance backup behavior) and the data-minimization already in force. Option B remains available if the owner makes on-device-only review data a hard requirement; it would require re-approving the recording architecture (§8) around ATTACH. **This choice is the primary remaining input for final D12 authorization.**

### 12.4 Device backup exclusion rules (if Option B is ever chosen)

Would require: `android:dataExtractionRules` + `android:fullBackupContent` pointing at new XML resources excluding `databases/review_*.db`, plus verification on API 24 (min SDK, auto-backup) and API 31+ (device-transfer rules) — all device-verifiable only, adding to the physical gate.

## 13. Session isolation and financial data security

- Structural isolation via per-user database files; the provider is cleared on `UserSession.close()` (existing); durable rows die with the user's file on uninstall.
- All reads/writes go through the session container and `runOperation`; closed-session rejection and in-flight drain-before-close are unchanged (§2.2 fact 5). AGENTS §4–5 satisfied.
- Publisher trust (fail-closed pins) is untouched by durability: a source with empty or non-matching pins can never admit rows.
- No new permissions, no SMS, no network egress, no content logging.

## 14. Performance and battery impact

- The listener remains system edge-triggered: no polling, no timers while intake is inactive. Battery impact equals the current pilot.
- Admission cost: one batched transaction per drain (≤ 64 rows) with unique-index inserts; UI reads use the status/updated index.
- Recording cost: one transaction per confirmed alert (claim + insert + link) — comparable to today's single `createTransaction`.
- Retention sweeps are bounded and rare (§11.2). No periodic work exists while the feature is disabled.
- Physical verification (battery, low-RAM listener behavior, background delivery) stays in the pending device gate — no host claim is made.

## 15. Level 3 acceptance criteria (refined; all mandatory at final implementation)

**Migration and schema**

1. Populated v11 fixture (built with the existing `OpenDatabaseOptions(version: 11, onCreate: ...)` pattern, seeded with accounts, income/expense/transfer/`expenseRefund` rows with `reference_transaction_id`, budgets, savings goals, cash counts, tasks and outbox state) migrates to v12: version 12, **every pre-existing row byte-identical** (full-table query comparison, as the v5 migration test does), `PRAGMA foreign_key_check` empty, account balances recomputed identically before/after (`getAccountBalancePaise`), review tables present and empty, indexes present.
2. Idempotent re-open: a second service open runs no migration steps (guarded) and changes nothing.
3. Migration failure: injected collision (pre-created conflicting `review_inbox`) → open throws, version stays 11, no partial tables, original data intact; after removing the collision, retry succeeds at v12 — mirroring the existing rollback test mechanism (§2.2 fact 6).
4. Downgrade: opening a v12 file with an older version still throws; no deletion or recreation occurs (owner decision 4).

**Recording integrity**

5. Atomicity: failure injected between claim and ledger insert leaves neither (single transaction); injected failure after ledger insert rolls back the claim too; no torn states across 100 randomized failure injections.
6. Concurrency: two concurrent recording attempts for the same alert → exactly one ledger entry, one `recorded` row, the other a no-op "already recorded"; double-tap UI guard verified by widget test.
7. Process death: recording committed → survives container close/open; recording interrupted (forced failure mid-transaction) → next open sees neither row; replayed drain batch creates no duplicates.
8. Idempotency: replayed drains, restart replays, and retry-after-error all converge to one row per delivery identity (SQLite-backed tests).

**Deduplication and classification**

9. Delivery-key updates dedupe; reused-key fixtures produce two independently reviewable rows with `key_reused = 1`; cross-source fixtures for exact match, conflict, and independent-review outcomes; own-account transfer pattern forces both sides to review.
10. Tombstones: expiry sweep writes tombstone atomically with row deletion; post-tombstone admission yields `duplicate` (never recordable without re-review); tombstone TTL sweep bounded and correct.
11. Refunds: recording without a selectable original is impossible (schema CHECK exercised); refund recorded with `reference_transaction_id` updates the original's dependent guards consistently (`_hasHistoricalDependents`).
12. Transfers: `transferred` alerts never recordable as income/expense; self-transfer attempt rejected by the schema CHECK.

**Retention, purge, privacy**

13. Retention: 30/90-day expiry boundaries exact; sweeps bounded (`LIMIT 200`); purge deletes review data only; **ledger totals unchanged by purge** (asserted numerically).
14. Minimization audit: no test or fixture may observe raw notification keys, tags, or full notification text in durable stores or logs.

**Gates**

15. Full application regression (Level 3), analyzer, whole-tree format, `git diff --check`, Android compile; host evidence recorded separately from physical evidence.
16. Physical (pending device gate): real delivery formats per source in order PhonePe → Google Pay India → YONO SBI; background/process-loss lifecycle; battery; TalkBack/dark/cutout on hardware — recorded in the combined Android checklist. Sources remain UNQUALIFIED until then and until owner-supplied verified certificate digests are configured.

## 16. Implementation sub-step plan (at final D12 authorization)

1. **Schema v12**: `FinanceSchema.addReviewInbox` + `_onCreate`/`_onUpgrade` wiring + migration fixtures (criteria 1–4) — **Level 3** (migration). ✅ Complete, host-verified 2026-12-21 (checkpoint after `4e21a90`).
2. **Repository extraction**: behavior-preserving `insertInTransaction` refactor of `createTransaction` + composition tests (criterion 5 groundwork) — **Level 3** (financial integrity path; full regression required). ✅ Complete, host-verified 2026-12-21 (checkpoint series; 11 composition tests; full regression 850/850).
3. **Durable repository**: admission, dedup, key reuse, mapping, claim-first recording transaction, re-review, derived trashed/edited states, tombstones, retention, purge (criteria 5–14) — **Level 3**. ✅ Complete, host-verified: Phases 3A (correction foundation, checkpoint `48ecda3`) and 3B (durable review inbox, checkpoint `1e2be5f`) owner-accepted; the owner-directed Phase 3C (correction-aware financial integrity, section 18) completed 2026-12-21 (checkpoint `8741001`) as the sub-step 3 prerequisite before sub-step 4 wiring.
4. **Notifier migration behind the feature flag** (transient default preserved) + unit/widget regression — owner-directed **Level 3** (financial integration path + session lifecycle + shared session initialization; supersedes the original Level 2 classification). ✅ Complete, host-verified 2026-12-22: session-scoped `ReviewInboxController` + providers (`reviewInboxFeatureEnabledProvider` default false, `reviewInboxClockProvider`, `reviewInboxRepositoryProvider`), gate chain (feature → explicit session-memory consent → notification access for admission → session validity), bounded load, mapping, duplicate/correction candidates, ignore/return-to-review/explicit re-review, user-confirmed recording with controller-wide in-flight guard and post-commit `refreshFinanceAfterRecordedTransaction` (Ref twin of `refreshAfterTransactionRecovery`), `FinanceLedgerRevision.recordChange` extended for `expenseRefund` (budget refresh per D13), startup/at-most-once-daily bounded retention scheduling (`startSession` hook in `UserSession.initialize`, capped catch-up, in-flight join, failure isolation), purge. 46 new tests (40 controller + 6 session-integration); full Level 3 regression 1005/1005 (959 + 46). Feature gate disabled by default in production; the transient pilot is untouched; no native changes; the UUIDv3-to-SHA-256 delivery-contract incompatibility stays fail-closed until sub-step 6.
5. **Recording UI**: confirmation flow, refund candidate selection, re-review actions, trashed/edited hints, purge/retention controls — owner-directed **Level 3** (this UI exposes financial recording, correction, retention and privacy operations; supersedes the original Level 2 classification; both themes, 2× text, semantics, insets per AGENTS §16). ✅ Complete, host-verified 2026-12-22: session-scoped UI surface only (no new provider state beyond the sub-step 4 controller). New `presentation/widgets/review_action_presentation.dart` (action classes, labels, tones, signed amounts and shared operator-facing issue mappers for the eight parser actions, fail-safe null outside the allowlist), `presentation/screens/review_recording_sheet.dart` (modal confirmation sheet — five recording flows: ordinary income/expense with account unique-suffix suggestion, eligible-category dropdown and D11 completed-date picker with the account opening floor; transfer with a distinct destination; refund/reversal with correction original selection — 7-day default window + manual older search, original amount / existing corrections / remaining headroom display, fully-corrected and partial-headroom blocks, pinned original account and category per the repository rules — plus a financial-impact preview that never shows unavailable values as genuine zero, two-typed error mapping, terminal-state handling and an in-flight guard; recording ONLY via the explicit Confirm & record action, never on open/review/dismiss) and `presentation/screens/review_inbox_screen.dart` (feature-gated inert disabled surface with NO activation path; enabled bounded newest-first list sorted by event time with admission tie-break, event-day headers, status/source/account filters, entry cards with masked account, §12.1 'Detected — not verified as settled' wording, explicit duplicate-link and trashed/edited annotations; per-status actions — review & record, ignore, possible duplicates never auto-merged with explicit `linkMatched`, map account, return to review, explicit re-review with a dialog explaining the linked ledger transaction is NOT deleted — in-flight banner, loading/empty/error/retry states; settings/consent/privacy sheet: feature status, session-memory consent toggle, read-only notification-access status, account-mapping removal behind confirmation, retention info 30/90/120 days + force run + last outcome, and the two distinct purge confirmations — ledger untouched by both). Finance-hub tools-menu navigation entry. Additive enablers with no semantic changes: `ReviewInboxRepository.getAccountMappings()`/`removeAccountMappingFor()`, `FinanceTransactionRepository.getCorrectionAppliedPaise()` (shared `_sumCorrectionPaise` helper — behavior-preserving), controller `linkMatched`/`removeMapping` (consent-gated) + `accountMappings()` (feature-gated read, no consent). 'Expense refund' (+) / 'Income reversal' (−) correction labels on the transactions and Recently Deleted screens (never presented as ordinary income/expense); analytics all-negative (refund-net) distribution bar denominator switched to the largest magnitude (abs-fold; purely visual — exact nets still displayed, negatives error-colored; regression-pinned). Deliberate limitation: type FILTER chips not extended (PF-03 chip-geometry stability tests pin that group; corrections remain visible in the default list). Two library bugs caught and fixed by the new tests: the consent SwitchListTile ink-visibility assertion (transparent Material wrap) and `_lockedOriginalFields` reading the category notifier with `ref.read` instead of `ref.watch`. UI-side consent pre-checks give actionable refusal messages; controller gates remain authoritative. 44 new tests (5 enablers + 39 widget: inbox screen 32, analytics 3, trashed 3, transactions +1); full Level 3 regression 1049/1049 (1005 + 44); benchmark 3/3 without regression; Python 2/2; Firestore N/A (rules/sync untouched). No schema changes (v12 stands); durable recording stays disabled by default with no production activation path; the transient pilot is untouched; no native changes (sub-step 6); no ingestion activation. Report closing-balance overflow policy inconsistency documented with an approval request — resolved 2026-12-22: the owner approved the correction as a separate financial integrity task (decision D14) and it was implemented as sub-step 6 Phase 6A (bounded derived openings/closings + cause-accurate report note; see item 6).
6. **Native delivery-key refinement**: SHA-256 derivation + replay fixtures (criterion 9) — owner-directed **Level 3** for sub-step 6 as a whole (D14; supersedes the original Level 2 classification). ✅ Complete, host-verified 2026-12-22, both phases. **Phase 6A (owner-approved separate financial integrity task, checkpoint `fb82d9e`)**: `FinanceReportRepository` derived openings/closings now follow the same supported-range policy as `getSummary`/`readLedgerBalance` — exact BigInt arithmetic first, then `abs() <= maxAbsPaise`; overflow fails closed to null (the existing Unavailable path), never a genuine zero, never clamped, truncated or wrapped; the running accumulator stays exact, so a period whose balance passes beyond the range mid-stream and returns keeps valid derived values; the report reconciliation note is now cause-accurate (legacy entries vs amount range). One disjoint-period test that pinned the old unbounded behaviour was updated to the approved fail-closed semantics with its exact flow-total assertions preserved. Residual finding recorded for owner review (NOT implemented — needs a model nullability decision): report FLOW totals (`incomePaise`/`expensePaise`/transfer totals/`openingCapitalPaise`/category subtotals) are non-null exact BigInts and unbounded; bounding them would ripple into analytics accumulation and comparison arithmetic. **RESOLVED by owner decision D15 (2026-12-22, AT-06 final acceptance closure): the exact unbounded BigInt flow totals and category subtotals are PRESERVED as-is; no nullable aggregate models and no additional financial range restrictions; the broader aggregate precision and formatting review is registered as the separate future task QA-C08.** **Phase 6B**: new pure-Java `ReviewDeliveryKeys` implements the §6.1 contract — `hex(SHA-256("life-saarthi-review-v1" U+0000 source U+0000 notification_key))`, byte-exact UTF-8, no Unicode normalization, exactly 64 lowercase hex, source-scoped, version-tagged, deterministic pure function (no in-memory state), fail-closed on null inputs; `ReviewNotificationListener` replaces the UUIDv3/MD5 derivation (the raw key/tag still never cross the boundary; the preview keeps the non-hex `synthetic-N` marker — synthetic exclusion stays defense-in-depth). Native fixture runner extended 98 → 129 checks (six shared vectors incl. Unicode and empty-key, 64-lowercase-hex shape, in-JVM determinism, raw-key absence, pairwise distinctness, explicit source/key scoping, null rejection, parser map purity, extended-identity constant) and executed in two separate JVM invocations with byte-identical stdout — the §6.1 replay requirement at host level; physical process-death verification remains pending and is never claimed from host fixtures. Dart interop suite (8 tests) asserts the same platform-computed constants against the pure-Dart `Sha256Utils` — genuine cross-implementation interop, not circular — plus UTF-8 byte-exactness without normalization, NUL-separator determinism for odd keys, and the §6.3 extended-identity formula pin (fingerprint-sensitive). Documented limitation: Android notification-key stability is a platform property — keys are stable for a posted notification's lifetime, but the platform gives no guarantee across publisher app updates/reinstalls or notification reposts; the extended identity (content fingerprint) covers key reuse, and the drain-time source/trust/generation filters bound residual risk. Verification: targeted 176/176; full Level 3 regression 1067/1067 (1059 + 8 interop); analyzer clean; whole-tree format 286 files 0 changed; `git diff --check` clean; Android `:app:processDebugManifest :app:compileDebugKotlin :app:compileDebugJavaWithJavac` BUILD SUCCESSFUL with the compile tasks executing on the changed files; generated BuildConfig pins re-verified empty (fail closed); Finance benchmark 3/3 (100k medians 477.1/15.1/556.2/528.1 ms, SELECT counts unchanged 2/1/4/2/2/3); Python 2/2; Firestore N/A (rules/sync untouched). Certificate pins remain empty and PhonePe/Google Pay India/YONO SBI remain UNQUALIFIED until owner-supplied verified digests; no production or real-source activation; durable recording stays disabled by default; no schema changes (v12 stands).
7. **Consolidated host gate + physical checklist additions** (criteria 15–16) — **Level 3**. ✅ Complete, host-verified 2026-12-22: the full Level 3 gate chain executed serially with zero application-code changes (native fixture two-JVM replay 129/129 byte-identical; full regression 1067/1067; analyzer clean; whole-tree format 286 files 0 changed; `git diff --check` clean — the check itself caught and drove the fix of one blank-line-at-EOF finding in the extended checklist; Android compile BUILD SUCCESSFUL with pins re-verified empty; Finance benchmark 3/3 with SELECT counts unchanged; Python 2/2; Firestore N/A with fresh evidence). All 16 Level 3 acceptance criteria audited against host evidence in section 19; the criterion-16 physical gate recorded as PENDING cases AT-D1–AT-D7 with seven mandatory preconditions in the combined Android checklist. Criterion 15 satisfied; criterion 16 remains fully pending (sources UNQUALIFIED; durable recording disabled by default; no APK, no physical testing, no production activation in this sub-step).

No sub-step starts without explicit final D12 authorization. Sub-steps 1–3 are the integrity core; 4–6 are presentation/native; 7 is the gate.

## 17. Remaining architectural blockers / open inputs (updated after final D12 approval)

1. ~~Backup resolution~~ **RESOLVED**: owner approved Option A (accept inclusion) with the conditions recorded in §0.1 item 1 — including verifying actual backup/restore behavior before production release (a production-gate item) and registering encryption as a separate future security task.
2. ~~Tombstone purge mode and TTL~~ **RESOLVED**: 120-day retention approved; guards survive normal inbox purge; complete privacy-data deletion remains a distinct, explicit action; retention starts at `recorded_at_ms`.
3. ~~`insertInTransaction` extraction (§8.1)~~ **RESOLVED (sub-step 2 complete)**: the behavior-preserving extraction is implemented — `createTransaction` is a thin wrapper (same guards, same `_runOperation` + `db.transaction` structure) over the public `insertInTransaction(Transaction txn, FinanceTransaction draft)` containing the former transaction body verbatim; no nested transaction; exceptions propagate to the caller's transaction. Verified by 11 composition tests plus the untouched existing suite; full Level 3 regression 850/850.
4. ~~Refund candidate scope~~ **RESOLVED**: 7-day window approved as a default suggestion with manual search for older entries.
5. ~~Correction creation path (found during sub-step 2, source-verified)~~ **RESOLVED (owner decision 2026-12-21; implemented in sub-step 3 Phase 3A)**: dedicated type-specific creation paths — `createRefund`/`createReversal` over a public `insertCorrectionInTransaction(Transaction, draft)` — instead of expanding `createTransaction`. Ordinary creation and transfer behavior unchanged; shared transaction-aware validation helpers reused. Rules: the original must exist, be live, and be the required ordinary direction (transfers, adjustments and other corrections are ineligible — refunding a transfer stays review-only; correction chains and circular references are impossible by construction); corrections keep the original's account and category; cumulative corrections are capped at the original amount inside the caller's transaction (concurrency-safe). Balance adjustments remain explicit manual financial corrections — no new public adjustment creation feature without separate approval. Verified by 18 SQLite-backed tests; full Level 3 regression 868/868.
6. ~~Durable review inbox repository (sub-step 3 Phase 3B)~~ **IMPLEMENTED (2026-12-21, host-verified)**: `ReviewInboxRepository` implements §6 admission (fail-closed contract — synthetic and non-contract inputs rejected before any write; tombstone-first duplicate protection; times-only re-post updates; key-reuse extended identity; mapping revalidation; same-source reference matching), §7 cross-source rules (never auto-merge; explicit `linkMatched` re-verifies the exact join condition; internal-transfer patterns force review and block ordinary recording until resolved), §8.2 claim-first recording (status dispatch; action-pinned type dispatch — paid/sent/debited expense, received/credited income, refunded/reversed corrections with the required original, transferred a distinct-account transfer; guarded claim UPDATE; ledger insertion through the validated transaction-aware paths in the SAME transaction; link UPDATE; single commit with claim rollback on any failure), §5.3 derived link states, §9 mapping guards, §10 correction candidates (7-day default window plus manual range, delegated to `getHistory`), §11 retention (30/90/120-day bounds, 200-row cap per class, atomic tombstone+delete) and both purge variants (ledger never touched). Two documented interpretations (section 5.3 restore-round-trip over-warning; section 6.3 extended identity derived from the stored delivery identity) were accepted by the owner on 2026-12-21 (decision D13). Verified by 69 new tests (9 SHA-256 vectors, 13 transfer-composition, 47 review-repository); full Level 3 regression 937/937. No production wiring (sub-step 4); no native changes.
7. **Standing owner-level items**: NG-132 signer blocker; step 9.24.04 physical gate; consented physical trials AT-P1–P7; owner-supplied verified publisher certificate digests; production-release backup/restore verification (Option A condition). Sources remain UNQUALIFIED until then.

## 18. Correction-aware financial integrity (sub-step 3C)

Owner-directed prerequisite completed 2026-12-21 before sub-step 4 wiring (D10 Level 3; decision D13). Sub-step 3A registered the consequence that corrections were fail-closed in every read path; 3C makes expense refunds and income reversals first-class across all Finance calculation paths while keeping balance adjustments fail-closed.

### 18.1 Reporting-period semantics (event-period / as-recorded)

- A correction is attributed to the period containing the correction's own `transaction_date_ms`, never retroactively to the original's period.
- Rationale: historical reports never change retroactively (integrity requirement); consistent with claim-first recording (corrections carry their own date) and the 7-day suggestion window anchored on the event date; `reference_transaction_id` preserves traceability for future UI.
- Cross-month example (tested): a February expense of 10000 paise stays 10000 after a 4000-paise refund recorded in March; the March report shows expense -4000 with a consistent closing balance. Cross-year cases behave identically.

### 18.2 Signs and totals

- Refund = money returning to the account: balance += amount; reduces eligible expense totals and category subtotals; never becomes ordinary income.
- Reversal = income taken back: balance -= amount; reduces eligible income totals; never becomes ordinary expense.
- Neither touches transfer totals.
- Netted summaries may legitimately go negative (a correction-only month); the figures are documented as exact nets. Summary overflow is checked with `abs() <= maxAbsPaise` — behavior-preserving for non-negative ordinary totals, correct for netted totals.

### 18.3 Where corrections are netted

- `readLedgerBalance` (per account), `getSummary` (default scope and explicit type filters), `getHistory`/`getDeletedHistory` (corrections visible; adjustments still rejected), `FinanceReportRepository` (income/expense/category subtotals/closing identity; refunds and reversals no longer count as `unsupportedEntries`), budget progress (per-category and overall spending nets refunds in the budget month; a negative net clamps to zero for progress semantics while the exact net stays visible in history, reports and balances), analytics (exact netted totals; budget progress clamps identically).
- Balance adjustments are unchanged everywhere: `balanceUnavailable` in balances, `unsupportedType` in type filters, `unsupportedEntries` in reports (null derived openings/closings); still not deletable, editable or creatable. Fail-closed behavior is preserved for genuinely unsupported states.

### 18.4 Correction lifecycle (delete / restore)

- Corrections are soft-deletable (nothing can reference a correction). A trashed correction still blocks deletion of its original (protective; keeps the correction restorable and prevents orphaning).
- Restore re-validates fail-closed (`_requireCorrectionRestorable`): original exists, is live and carries the required ordinary direction; account/category eligibility (archived-tolerant, matching ordinary restores); the opening-date rule; and a cumulative-headroom re-check.
- Headroom liveness fix (required by delete/restore): `_requireCorrectionHeadroom` counts only live corrections (`deleted_at_ms IS NULL`) — trashing a correction frees its headroom, otherwise a fully-used refund could never be replaced. Restore re-checks headroom with trashed rows excluded, so "live corrections <= original amount" holds across trash/restore/concurrent sequences. The fix was unreachable through the 3A public API (corrections were not deletable before 3C), so no reachable pre-3C behavior changes.
- Corrections remain immutable through `updateTransaction`/`getTransactionById` (ordinary-only paths; documented).

### 18.5 SHA-256 security review outcome

- Vectors: FIPS 180-4 single-block answers plus multi-block padding-boundary transitions (119/128/1000/10000 bytes), Unicode known answers (CJK/rupee, precomposed e-acute built from code points) and long inputs; every new digest independently cross-verified against the host .NET SHA-256 provider (`Get-FileHash`) on 2026-12-21 and recorded in `sha256_utils_test.dart`.
- Native interop: standard conformance guarantees byte-for-byte agreement with a platform `MessageDigest("SHA-256")` over the same bytes; the UTF-8 encoding contract is normative for the sub-step 6 native delivery-key derivation.
- Unicode normalization: hashing is byte-exact with NO normalization — visually identical strings with different Unicode encodings hash differently. This is the deliberate fail-safe direction (under-merging is recoverable; silent merging is not).
- A maintained library (`crypto` package) is preferable long-term but requires approval; recommendation recorded, no dependency added.

### 18.6 Verification

- New `correction_aware_calculation_test.dart` (19 SQLite-backed cases) covering the owner integrity matrix: partial/multiple/full refunds and reversals at exact paise; cross-account isolation and transfer separation; cross-month and cross-year period semantics; category subtotals including negative nets; budget/analytics netting and clamping; the headroom lifecycle including the cap re-check on restore; fail-closed restore against broken originals (deleted original, wrong direction); archived tolerance; one-paise precision; summary overflow near `maxAbsPaise`; adjustments fail-closed everywhere.
- Existing assertions updated only where the owner's 3C direction supersedes 3A behavior (correction exclusion): the repository loop test, the correction semantics test (now "corrections net into summaries, history, balances and reports"), the correction immutability test (delete is now a soft lifecycle), the budget monthly-progress test, and the insert-composition six-types test.
- Full Level 3 regression 959/959 (937 + 19 + 3 new SHA-256 vectors); Finance benchmark 3/3 with correction fixtures (100k seed: 623 refunds + 208 reversals), SELECT counts and query plans unchanged.

## 19. Level 3 criterion coverage audit (sub-step 7, 2026-12-22)

Consolidated audit mapping each of the 16 Level 3 acceptance criteria in section 15 to its host-verified evidence. Physical residuals are recorded in the combined Android checklist (QA_ANDROID_9_24.md, cases AT-D1–AT-D7) and remain PENDING; host evidence is never a substitute for physical evidence, and no physical pass is claimed anywhere in this audit.

| # | Criterion | Host coverage (verified) | Physical residual |
|---|---|---|---|
| 1 | Populated v11→v12 migration | `review_inbox_schema_test.dart` (11 cases, sub-step 1): version 12; all 14 legacy tables byte-identical (accounts incl. opening balances, all six transaction types incl. refund/reversal references and a soft-deleted row, budgets, savings, denominations, cash counts, tasks, sync state; ordinary-type summaries unchanged — balance-recomputation inputs proven unchanged by byte identity, and the untouched balance suites pass in the same regression runs); `PRAGMA foreign_key_check` empty; review structures present and empty; indexes present. | Migration of the installed v11 database on a device (release gate). |
| 2 | Idempotent re-open | Second open runs no migration step and changes nothing (same suite). | — |
| 3 | Migration failure rollback + retry | Injected conflicting `review_inbox`: open throws, version stays 11, no partial objects, data intact; retry after removing the collision succeeds at v12 (same suite). | — |
| 4 | Downgrade refusal | Opening a v12 file with an older version throws; no deletion or recreation (same suite; D12 decision 4). | — |
| 5 | Atomicity / no torn states | **ORIGINAL requirement implemented in full at the AT-06 final acceptance closure (2026-12-22) — no waiver, no reinterpretation.** Two layers: (a) the deterministic boundary-targeted injections of sub-steps 3B/4 — claim-first single-transaction recording (`ReviewInboxRepository.recordConfirmed`): ordinary recording commits claim + ledger + link atomically; a TEMP-trigger failure at the link step rolls back claim and ledger together; correction-integrity failures roll the claim back entirely; after the failure clears the same confirmation commits cleanly (sub-step 3B repository suite; sub-step 4 controller failure tests); and (b) `review_inbox_failure_injection_test.dart` — **120 reproducible seeded randomized failure-injection trials** (seeds `Random(20261222 + i)`, i = 0..119; owner minimum 100 satisfied), each an isolated test database, each injecting a TEST-ONLY TEMP-trigger RAISE(ABORT) at the seeded boundary (claim UPDATE / ledger INSERT / link UPDATE) across all five supported recording types, and each verifying at exact integer paise: complete atomic rollback; no orphaned ledger transactions; no inconsistent inbox status; no duplicate financial recording; unchanged balances after the failed recording; successful retry after the recoverable failure; idempotency after database reopen (`alreadyRecorded` + admission replay); exact refund/reversal headroom preservation. Executed distribution pinned in the summary test: by type expense 18 / income 33 / refund 26 / reversal 22 / transfer 21; by boundary claim 42 / ledger 47 / link 31; all 15 type × boundary combinations covered (minimum 5 each); 120/120 executed + summary = 121/121 passed. No production fault-injection behavior exists. | Real process death mid-recording (AT-D3). |
| 6 | Concurrency | Two concurrent recording attempts → exactly one ledger entry + one recorded row, the other an alreadyRecorded no-op (repository suite); controller-wide in-flight guard refuses concurrent confirmations (sub-step 4); double-tap UI guard widget test (sub-step 5). | — |
| 7 | Process death | Host simulation: committed recordings survive container close/open; replayed drain batches create no duplicates (restart-replay idempotency, repository suite); an interrupted (trigger-failed) recording leaves neither row and the next confirmation commits cleanly. | Real process death / listener reconnection (AT-D2/AT-D3) PENDING. |
| 8 | Idempotency | Replayed drains, restart replays and retry-after-error all converge to one row per delivery identity (repository restart-replay suite; controller alreadyRecorded exactly once). | — |
| 9 | Dedup + classification | Delivery-key dedup (times-only re-post updates); reused keys → two independently reviewable rows with `key_reused = 1` (recorded originals never overwritten); cross-source exact-match/conflict/independent-review fixtures; own-account transfer pattern forces both sides to review (repository suite); source-scoped + key-scoped delivery identity pinned natively (129-check runner) and in Dart interop (8 tests) — sub-step 6. | Real delivery formats per qualified source (AT-D1). |
| 10 | Tombstones | 90-day recorded expiry writes tombstone atomically with row deletion; post-tombstone admission yields a duplicate row (never recordable without re-review); 120-day TTL sweep bounded and correct (repository suite). | Optional device-timeline confirmation (AT-D7). |
| 11 | Refund original | Recording without a selectable original is impossible (schema CHECK exercised in the constraint suite; repository original/category requirements; correction-integrity failures roll back the claim); a recorded refund updates the original's dependent guards consistently — headroom lifecycle, cap re-check on restore and fail-closed restore against broken originals covered by `correction_aware_calculation_test.dart` (Phase 3C). | — |
| 12 | Transfers | `transferred` alerts never recordable as income/expense (action-pinned dispatch; self-transfer rejected by the schema CHECK — constraint suite). | — |
| 13 | Retention + purge | 30/90-day expiry boundaries exact (inclusive ages); sweeps bounded at 200 rows per class; purge deletes review data only; ledger totals unchanged by both purge variants (numerically asserted, repository suite). | — |
| 14 | Minimization audit | Raw notification keys/tags/full text never observed in durable stores or logs: the parser exports exactly the 7 minimized fields (native fixture map-purity check); the listener exports only the derived identity (raw-key-absence fixture checks); admission rejects non-contract inputs with zero persistence (synthetic/UUID-style keys); raw keys exist only as transient in-memory derivation inputs inside host fixtures — never seeded into SQLite, never logged. | Real-device evidence handling uses sanitized captures only (AT-D1 protocol). |
| 15 | Consolidated host gate | Executed in sub-step 7 and RE-EXECUTED at the AT-06 final acceptance closure (2026-12-22) against the final committable source: full Level 3 regression (1067/1067 at sub-step 7; **1188/1188** at closure — 1067 baseline + 121 closure tests), analyzer, whole-tree format, `git diff --check`, Android compile, native fixture two-JVM replay (129/129, byte-identical, unchanged contract hash), Finance benchmark (3/3, SELECT counts unchanged), Python suite (2/2), Firestore disposition (N/A with fresh evidence) — results recorded in CURRENT_STATE, the DEVELOPMENT_LOG and the agent reports. Host evidence recorded separately from physical evidence throughout. | — |
| 16 | Physical gate | PENDING — recorded as AT-D1–AT-D7 in the combined Android checklist with explicit preconditions (NG-132-compatible registered QA build; owner-supplied verified publisher certificate digests; explicit owner enablement of durable recording for the trial session; session-memory consent; sanitized evidence only). Sources remain UNQUALIFIED until then. | All of criterion 16. |

## 20. Related documents

- [Automatic transaction detection milestone](AUTOMATIC_TRANSACTION_DETECTION.md) — AT-01–09 scope and pilot status.
- [Decision register](DECISIONS.md) — D12 (approved for controlled host-side implementation), D14 (sub-step 6).
- [Combined Android checklist](QA_ANDROID_9_24.md) — AT-P1–P7 (pilot) and AT-D1–D7 (durable recording) pending physical cases.
- [Test coverage matrix](TEST_COVERAGE_MATRIX.md) — current host coverage and gaps.