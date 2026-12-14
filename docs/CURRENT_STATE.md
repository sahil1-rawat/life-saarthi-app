# Life Saarthi working state · 2026-12-14

**Step 9.24.04 remains open.** [Roadmap](ROADMAP.md) implementation through 9.24.03 passed the host gate. Post-gate rendering fixes are host-verified. No stable closure or redesign approval. Only continuity documentation was authorized.

**Next action** — QA-C01 acceptance verification is **complete and locally checkpointed on 2026-12-14** (734/734 host regression; complete sign-out path covered). Owner-approved corrective sub-step **QA-C01.02** (TaskRepository `runOperation()` draining) is **in progress**; see the notes below. QA-C02, QA-C03 and D09 remain unauthorized. No push or publish without separate approval.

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
