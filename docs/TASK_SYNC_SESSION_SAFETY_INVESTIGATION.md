# Tasks Sync Session Lifecycle and Database Operation Safety — investigation (QA-C09)

**Status:** Investigation only. No production code, tests, schema, native code or dependencies were modified. Findings are confirmed by exhaustive static inspection with file:line evidence plus one deterministic characterization probe (runtime evidence; the probe file was deleted after use per the QA-C01.02 precedent; its output is retained at `life_saarthi_app/build/qa_c09_probe_admission.log`). Implementation requires explicit owner approval (see "Required owner decisions").

**Phase 1 status update (2026-12-23, decision D17):** the owner accepted checkpoints `7b7fd08` and `09ec946` and approved OD-1–OD-5, authorizing **Phase 1 ONLY**. Phase 1 is complete and host-verified: `TaskSyncQueueRepository` and `TaskCloudApplyRepository` route every operation through `DatabaseService.runOperation()` with an `isSessionClosing` admission-boundary gate wired from the session lifecycle (`TaskSyncSession.open`, `UserSession.initialize`; OD-4 also gates the `taskSyncStatusProvider` read path). AC-1/AC-2/AC-3/AC-4/AC-7/AC-8 are met for the two Phase 1 repositories (AC-5/AC-6 remain Phase 2/3). 14 new committed regression tests; targeted 219/219; full Level 3 regression 1202/1202; analyzer/format/whitespace clean. STOPPED after Phase 1 — Phases 2–5 await owner review. See the development log entry "QA-C09 Phase 1". The investigation findings below are the historical investigation record.

**Phase 2 status update (2026-12-23, decision D18):** the owner accepted Phase 1 checkpoint `a7cd558` and authorized **Phase 2 ONLY** — `TaskSyncConflictRepository` and `TaskConflictResolutionRepository` plus the necessary session lifecycle wiring; `TaskDeltaPullService` explicitly NOT modified (Phase 3). Phase 2 is complete and host-verified: `TaskSyncConflictRepository` gained an `isSessionClosing` admission gate and the public `runConflictOperation` method (`getConflicts`, `getConflictCount` and the `getLocalSnapshot` read transaction all route through it); `TaskConflictResolutionRepository.resolve` wraps its single atomic transaction through `_conflicts.runConflictOperation` (the repository holds no `DatabaseService` directly — the handle is threaded through the conflict repository), with all five `ensureActive` checks untouched so OD-2 abort-on-close semantics are preserved exactly; the `taskConflictControllerProvider` wiring watches `userSessionLifecycleProvider` and forwards `() => lifecycle.isClosing`, so production has no admission bypass (owner requirement). F-1/F-2/F-3 are now closed for four of the five siblings; `TaskDeltaPullService` (F-1 checkpoint insert at `task_delta_pull_service.dart:68, :171`) remains the sole outstanding component for Phase 3. AC-5/AC-6 are met for the Phase 2 repositories; AC-9 (full regression) satisfied at Phase 2 acceptance. 9 new committed regression tests (8 real-SQLite lifecycle/behavior in `task_conflict_session_safety_test.dart` + 1 full sign-out end-to-end in `task_session_shutdown_test.dart`); the existing 11-test `task_conflict_resolution_repository_test.dart` suite stays green unchanged (behavior-preservation proof); targeted 228/228; full Level 3 regression 1211/1211 (run once at acceptance per the owner directive); analyzer/format/whitespace clean. STOPPED after Phase 2 — Phases 3–5 await owner review. See the development log entry "QA-C09 Phase 2".

**Owner mandate (2026-12-23):** investigate `TaskSyncQueueRepository`, `TaskCloudApplyRepository`, `TaskConflictResolutionRepository`, `TaskSyncConflictRepository` and `TaskDeltaPullService`; review the QA-C01.02 implementation and its twelve owner-approved conditions; identify direct database access, transaction boundaries, session shutdown risks, synchronization dependencies, nested operation risks and potential cross-user data-integrity issues; return confirmed findings, severity, affected files, proposed implementation phases, acceptance criteria and required owner decisions. Use targeted reproduction tests only (D16); no unrelated full-project verification; no physical testing, APK, schema change, new dependency, production activation or remote push.

## 1. Background and reference contract

QA-C01 (2026-12-14) recorded that `TaskRepository` and five sibling Tasks components bypassed `DatabaseService.runOperation()`, so Tasks writes were not drain-tracked at session close. QA-C01.02 brought `TaskRepository` under the contract using the Finance `isSessionClosing` + `_runOperation` pattern:

- `TaskRepository._runOperation` (`task_repository.dart:29-35`) rejects with `StateError('Database session is closed.')` once the session lifecycle reports closing, otherwise admits through `DatabaseService.runOperation()`.
- `taskRepositoryProvider` wires `isSessionClosing: () => lifecycle.isClosing` from `userSessionLifecycleProvider` (`task_repository_provider.dart:60-66`) — the same lifecycle instance `UserSession.close()` marks via `beginClose()` synchronously before any await (`user_session.dart:167`).
- `DatabaseService.runOperation` (`database_service.dart:29-51`) rejects when `_isClosed`, increments `_activeOperations`, and completes the drain completer at zero; `_closeDatabase` (`database_service.dart:94-119`) sets `_isClosed`, then waits for `_activeOperations` to drain before closing the handle.

The five siblings were explicitly recorded as "investigation-only findings; none may change without further authorization" (`DEVELOPMENT_LOG.md:973`, `AI_HANDOFF.md`). QA-C09 is that authorized investigation.

## 2. Confirmed findings

Severity reflects current runtime risk. No Critical or High finding: the existing session orchestration, the engine's stopped-gate, atomic transactions and the sync recovery protocol together prevent active data loss or corruption today. The findings are contract violations, defense-in-depth gaps and one low-risk untracked read path — i.e. latent fragility that QA-C01.02 eliminated for `TaskRepository` but which remains in the five siblings.

### F-1 — All five siblings bypass `DatabaseService.runOperation()` (Medium)

None of the five files calls `runOperation`; each accesses the database handle directly, so its operations never increment `DatabaseService._activeOperations` (`database_service.dart:34`) and the close drain wait (`database_service.dart:98-102`) does not account for them. This violates the AGENTS.md §5 contract ("Use DatabaseService.runOperation() for repository database operations"; "Ensure accepted in-flight database operations finish safely before database closure").

Direct database access (evidence):

| Component | Direct `database` access | Public write methods |
|---|---|---|
| `TaskSyncQueueRepository` | `task_sync_queue_repository.dart:116, 131, 203, 286, 312, 327, 392, 407` | `recoverInterruptedOperations`, `claimNext`, `acknowledge`, `markFailed`, `markConflict` |
| `TaskCloudApplyRepository` | `task_cloud_apply_repository.dart:45` | `applyRecords` |
| `TaskConflictResolutionRepository` | `task_conflict_resolution_repository.dart:54` (via `_conflicts.database`) | `resolve` |
| `TaskSyncConflictRepository` | `task_sync_conflict_repository.dart:8, 13, 16, 33, 44` | `getLocalSnapshot` (read transaction); reads `getConflicts`, `getConflictCount` |
| `TaskDeltaPullService` | `task_delta_pull_service.dart:68, 171` | checkpoint `insert` (line 171); delegates task writes to `applyRecords` |

**Why Medium, not higher — current mitigations (all confirmed):**

- Session orchestration drains/aborts in-flight sibling work before the database closes. `UserSession._close` (`user_session.dart:171-196`) awaits `conflictController.close()`, `bulkRepository.close()`, `autoSyncLifecycle.close()` and `taskSyncSession.close()` before `container.dispose()` and `databaseService.close()`.
- `TaskSyncSession._close` (`task_sync_session.dart:139-166`) awaits `engine.stop()` and any `_activeManualSync`.
- `TaskSyncEngine.stop()` (`task_sync_engine.dart:391-405`) awaits the active sync cycle ("Let the current operation finish safely"); every engine-driven sibling call (`recoverInterruptedOperations:218`, `claimNext:229`, `markFailed:237/252`, `markConflict:261`, `acknowledge:273`, `pull:287`, `getQueueSummary:136`) lives inside that awaited `_activeSync` cycle.
- `TaskConflictController.close()` (`task_conflict_controller.dart:171-176`) awaits `Future.wait(_operations)` for all tracked conflict work; `_track` (`:95-111`) rejects new work once closed.
- `TaskAutoSyncScheduler.waitForIdle()` (`task_auto_sync_scheduler.dart:291-293`) awaits the shared run future; the engine `_stopped` gate (`task_sync_engine.dart:109, 392`) prevents any new cycle after stop, so a stray scheduler timer cannot reach the database.
- Sync recovery: `recoverInterruptedOperations` resets `in_flight → pending` at the start of each cycle, and mutations are idempotent by `mutationId`, so a killed-and-rolled-back mutation is safely re-driven on the next session.
- Every sibling write method uses a proper transaction (see F-5), so a killed operation rolls back atomically — no partial writes.

**Residual risk:** safety depends entirely on the correctness and ordering of the orchestration layer, not on the database layer's own drain tracking. Any new caller that uses these repositories outside the engine/scheduler/controller lifecycle, or any reordering of `UserSession._close`, would orphan in-flight writes. This is precisely the fragility QA-C01.02 removed for `TaskRepository`.

### F-2 — No lifecycle admission-boundary gate in the siblings (Medium)

None of the five constructors accepts an `isSessionClosing` callback (contrast `task_repository.dart:11, 29-35`). They rely only on the `DatabaseService.database` getter's late `_isClosed` check (`database_service.dart:54-56`), which is set inside `_closeDatabase()` — after the orchestration has already awaited everything — not at `beginClose()`. Sibling operations admitted between `beginClose()` and `_isClosed = true` are therefore neither rejected at the boundary nor drain-tracked.

**Runtime evidence (probe, `build/qa_c09_probe_admission.log`, passed):** simulating the shutdown boundary while the database is still open, the gated `TaskRepository` rejects `getTasks`/`insertTask` with `StateError('Database session is closed.')`, while the ungated `TaskSyncQueueRepository` executes a write (`recoverInterruptedOperations`) and a read (`getQueueSummary`) successfully against the still-open database.

In the current wiring this window is protected because orchestration awaits in-flight work before closing, so there is no active data loss; but the contract (gate at `beginClose` + drain) is not met, and the status-provider read path (F-3) falls inside this window.

### F-3 — Untracked, un-awaited status read path (Low)

`taskSyncStatusProvider` (`task_sync_status_provider.dart:18-22`) constructs a `TaskSyncQueueRepository` and calls `getQueueSummary()` (a read). This is the only sibling call path not routed through the engine/scheduler/controller. The provider is `autoDispose`; `container.dispose()` does not await its in-flight future. If it is in flight when `databaseService.close()` runs, the read can hit a closed database (a `StateError` from the `database` getter or `database_closed` from `rawQuery`), surfacing as a provider error in the UI sync-status badge. Read-only — no data-integrity impact. Low severity.

### F-4 — `recoverInterruptedOperations` is a non-transactional write (Low)

`task_sync_queue_repository.dart:115-124` runs a single `db.update` (`in_flight → pending`) without an explicit transaction. A single statement is atomic in SQLite, so there is no partial-write risk; the operation is idempotent and is the recovery safety net that makes the missing drain tracking on `claimNext`/`acknowledge` tolerable. It is called inside the awaited engine cycle (`task_sync_engine.dart:218`). Noted for completeness; low risk.

### F-5 — Transaction boundaries are sound (Informational)

Each sibling write path uses a proper transaction with appropriate guards; the missing drain tracking means an in-flight transaction is killed (rolled back) rather than drained (committed), but orchestration prevents close from racing it. No partial-write or corruption risk identified:

- `TaskSyncQueueRepository.claimNext` (`:133-173`), `acknowledge` (`:205-275`, revision-guarded with `_requireClaimedMutation`), `markFailed` (`:288-304`), `markConflict` (`:314-323`).
- `TaskCloudApplyRepository.applyRecords` (`:47-79`, one transaction per batch; `_applyRecord` defers/stale-checks/resurrection-guards/unsynchronized-guards).
- `TaskConflictResolutionRepository.resolve` (`:56-175`, extensive optimistic concurrency: fresh-cloud match, local-snapshot match, metadata revision check, outbox-count check, and `ensureActive()` at `:37, 55, 57, 92, 168` — "Throwing here rolls back all SQLite writes").
- `TaskSyncConflictRepository.getLocalSnapshot` (`:45-51`, read transaction).

### F-6 — Cross-user data integrity: no leak confirmed (None confirmed)

- Each session owns a `DatabaseService.forUser(userId)` → a separate database file `life_saarthi_<userId>.db` (`database_service.dart:21-27`).
- All five repositories are constructed per session inside the session container against the overridden `databaseProvider` (`task_sync_session.dart:95-118`; `task_conflict_controller.dart:24, 69`; `task_sync_status_provider.dart:16-20`; `user_session.dart:77`). No handle is shared across users.
- `TaskSyncSession._activeSessions` + lease completer prevent overlapping sync sessions for the same UID (`task_sync_session.dart:22, 74-82, 157-163`).
- `TaskSyncConflictRepository.withDatabase` (`:11`) allows injecting an arbitrary database for isolated tests, but production uses the `DatabaseService` constructor; no production path injects a foreign database.
- The cross-session concern is the intra-session shutdown race (F-1/F-2), not cross-user exposure. Different UIDs have separate databases and leases, so user B is neither blocked by nor writes into user A's database. Isolation is maintained by the per-user database files.

### F-7 — Nested operation risk: none today; a key constraint for the fix (Informational)

No sibling calls `runOperation` today, so there is no nested `runOperation`. `TaskDeltaPullService.pull` interleaves network fetches (`_fetchPage`/`_fetchTask`) with several independent `applyRecords` transactions and a separate checkpoint insert (`task_delta_pull_service.dart:113-176`) — multiple independent database operations, not nested transactions. `TaskConflictResolutionRepository.resolve` passes its transaction to `readSnapshotInTransaction` (no nesting).

**Design constraint for remediation:** wrapping the whole `pull` body in a single `runOperation` would hold the drain count across network fetches, so `close()` would wait for the entire multi-page pull (potentially minutes) and block sign-out. The fix must wrap individual database operations (per `applyRecords`, per queue operation, per checkpoint insert), not across network boundaries, while preserving the `isActive`/`ensureActive` cooperative-cancellation design.

## 3. Synchronization dependencies (call map)

- Engine path (all awaited at close): `TaskSyncEngine._runSync` → `recoverInterruptedOperations`, `claimNext`, `markFailed`, `markConflict`, `acknowledge`, `getQueueSummary`, `TaskDeltaPullService.pull` → `TaskCloudApplyRepository.applyRecords`. Driven by manual sync (`TaskSyncSession.syncNow` → `_activeManualSync`) and by `TaskAutoSyncScheduler` (`_runSync` callback → `engine.sync`). Both are awaited by `engine.stop()` / `scheduler.waitForIdle()` inside `TaskSyncSession._close`.
- Conflict path (all awaited at close): `TaskConflictController` (`_track`) → `TaskSyncConflictRepository.getConflicts/getLocalSnapshot`, `TaskConflictResolutionRepository.resolve`. Awaited by `TaskConflictController.close()` → `Future.wait(_operations)`.
- Untracked path (F-3): `taskSyncStatusProvider` → `TaskSyncQueueRepository.getQueueSummary` (read only).
- `TaskSyncOutboxRepository` (`task_sync_outbox_repository.dart`) is a transaction-helper used inside `TaskRepository` and `TaskConflictResolutionRepository`; it takes a `Transaction` and does not open its own database access, so it is not itself a bypass.

## 4. QA-C01.02 twelve-condition review (relevance to this fix)

The twelve owner-approved conditions for QA-C01.02 (as recorded in `CURRENT_STATE.md:128` and `DEVELOPMENT_LOG.md:975`) map onto the eventual sibling fix as follows: admission boundary verified (F-2 → AC-2); post-commit callback safety (the siblings have no repository-level post-commit callback; the controller's `notifyLocalChange`/`refreshLocalTasks` are `_active`/`ref.mounted`-guarded — preserve); atomicity/rollback (F-5 → AC-3/AC-4); five sibling findings recorded not modified (this investigation is the authorized follow-up); honest blocked/N-A dispositions (recorded in the report); separate local checkpoints and a final gitignored report (this task). The fix must preserve every QA-C01.02 guarantee and extend it to the siblings without weakening any existing test.

## 5. Affected files

Production (no changes made; target of a future authorized fix):

- `life_saarthi_app/lib/features/tasks/data/repositories/task_sync_queue_repository.dart`
- `life_saarthi_app/lib/features/tasks/data/repositories/task_cloud_apply_repository.dart`
- `life_saarthi_app/lib/features/tasks/data/repositories/task_conflict_resolution_repository.dart`
- `life_saarthi_app/lib/features/tasks/data/repositories/task_sync_conflict_repository.dart`
- `life_saarthi_app/lib/features/tasks/data/services/task_delta_pull_service.dart`
- Wiring: `task_sync_session.dart`, `task_conflict_controller.dart`, `task_sync_status_provider.dart` (provider construction must pass `isSessionClosing`).
- Reference (unchanged): `task_repository.dart`, `task_repository_provider.dart`, `database_service.dart`, `user_session.dart`, `user_session_lifecycle.dart`.

Tests (future): mirror `test/features/tasks/data/repositories/task_repository_lifecycle_test.dart` per sibling; the existing sync suites (outbox reliability, conflict resolution, delta pull, retry, scheduler) must remain green as the behavior-preservation proof.

## 6. Proposed implementation phases (require owner approval — not started)

- **Phase 1 — core sync writes:** bring `TaskSyncQueueRepository` and `TaskCloudApplyRepository` under `runOperation` + an `isSessionClosing` admission gate (QA-C01.02 pattern); wire `isSessionClosing` from `userSessionLifecycleProvider` at their construction sites. Targeted lifecycle tests per repository.
- **Phase 2 — conflict path:** bring `TaskSyncConflictRepository` and `TaskConflictResolutionRepository` under the contract. Decision required on `ensureActive` semantics (OD-2). `TaskConflictResolutionRepository` does not hold `DatabaseService` directly (it uses `_conflicts.database`), so the lifecycle/database handle must be threaded through.
- **Phase 3 — delta pull:** wrap individual database operations in `TaskDeltaPullService` (state read, each `applyRecords`, checkpoint insert) — never across network fetches (F-7); preserve `isActive` cancellation. Targeted drain/rejection tests.
- **Phase 4 — status read path (F-3):** route `getQueueSummary` through the admission gate or formally accept it as a low-risk read (OD-4).
- **Phase 5 — verification and reconciliation:** full regression at the classified level (OD-3), documentation reconciliation, local checkpoint, final report.

## 7. Acceptance criteria (for the authorized implementation)

- **AC-1:** every public method of all five repositories routes through `DatabaseService.runOperation()`; no direct `_databaseService.database` / `_conflicts.database` access remains outside `runOperation`.
- **AC-2:** each repository accepts an `isSessionClosing` callback wired from `userSessionLifecycleProvider`; after `beginClose()` new operations reject with `StateError('Database session is closed.')` (identical to the `DatabaseService` contract); the rejection boundary is exactly at `beginClose()` (mirror the QA-C01.02 boundary test).
- **AC-3:** accepted in-flight operations drain and commit while the database closes (close cannot finish while accepted work is pending); a genuine failure during shutdown propagates unchanged (never a `StateError`); concurrent accepted operations complete without deadlock.
- **AC-4:** transaction boundaries, payloads, conflict algorithms, outbox enqueue logic, error types/messages and recovery semantics (`recoverInterruptedOperations`, idempotent `mutationId`) are unchanged — lifecycle-only compliance, not a behavior change; the existing sync suites stay green.
- **AC-5:** `TaskDeltaPullService` does not hold the drain count across network fetches; sign-out is not blocked by a multi-page pull; `isActive` cooperative cancellation is preserved.
- **AC-6:** `TaskConflictResolutionRepository` either preserves the `ensureActive` abort-on-close design (recommended) or is consciously converted to drain semantics per OD-2; a resolution is never killed mid-transaction by close.
- **AC-7:** targeted lifecycle tests per repository (gate rejection, boundary, drain, genuine failure, atomicity/rollback, concurrency) plus status-read-path handling; full regression green at the classified level.
- **AC-8:** cross-user isolation preserved (per-user database; replacement-session isolation tests stay green).
- **AC-9:** no schema change, no new dependency, no production activation, no physical testing, no APK, no push (owner constraints).

## 8. Required owner decisions

- **OD-1 — Authorization:** approve implementation (Phases 1–5), or keep this investigation-only? No implementation authority is assumed.
- **OD-2 — Conflict-resolution semantics:** preserve the `ensureActive` abort-on-close design (recommended — intentional, user-retryable, atomic rollback) or convert `TaskConflictResolutionRepository` to drain semantics (commit accepted resolutions)?
- **OD-3 — Verification level:** recommend **Level 3 (full regression)** — the change touches session-lifecycle admission and shared synchronization drain semantics (D16 clarification clause 2 lists both; clause 3 escalates genuine uncertainty). The owner may confirm or, if it is viewed as compliance-only module work, downgrade to Level 2.
- **OD-4 — Status read path (F-3):** route `getQueueSummary` through the admission gate (consistent, small cost) or accept it as a documented low-risk read?
- **OD-5 — Sequencing:** implement all five in one task, or phase them (recommended: Phase 1 core writes first, keeping each checkpoint small and reviewable)?

## 9. Standing constraints (unchanged)

NG-132 remains BLOCKED; step 9.24.04 remains OPEN; criterion 16 remains PENDING. No physical testing, APK generation, schema change, new dependency, production activation or remote push. No production code was modified during this investigation.