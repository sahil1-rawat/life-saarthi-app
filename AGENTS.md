# Life Saarthi — Development Instructions

## Mandatory session start

Assume no conversational memory, regardless of assistant, account or workstation.

1. Read this file in full.
2. Read [current state](docs/CURRENT_STATE.md).
3. Read [project handoff](docs/AI_HANDOFF.md).
4. Read applicable [decisions](docs/DECISIONS.md), including their status.
5. Inspect `git status -sb`, staged and unstaged diffs and recent commits.
6. Read the relevant [roadmap](docs/ROADMAP.md), [development log](docs/DEVELOPMENT_LOG.md), QA reports and [coverage matrix](docs/TEST_COVERAGE_MATRIX.md).
7. Identify the current task, approved boundaries and blockers.
8. Check discrepancies against source, tests and history. Record uncertainty and resolve scope conflicts before editing.
9. Resume only authorized work. A priority or proposal alone grants no approval.

## Mandatory checkpoints and session end

Plan complex changes first. Divide implementation into numbered sub-steps within approved roadmap numbering. For each, follow sections 10–15, preserve meaningful assertions and run the test scope required by the task's classified risk level under the risk-based testing policy (section 10), together with applicable SQLite, Firestore and Python checks. Run heavy jobs serially. Avoid redundant network calls and database work.

After each completed sub-step or material change, update CURRENT_STATE.md with scope, files, actual evidence by environment (host, emulator, physical), blockers, approvals and exact next action. Update DECISIONS.md for decision changes and AI_HANDOFF.md for architecture or understanding changes. Reconcile roadmap, development log and coverage matrix where applicable. Review scope and create separate appropriate local checkpoints under sections 10–11. Never claim a check without evidence. Use Git history to resolve a document's own commit ID.

During long tasks, update a recovery note in CURRENT_STATE.md when starting, after each meaningful implementation change or test batch, before long runs and whenever blocked or switching scope. Record the active task ID, starting commit, progress, changed paths, completed checks and results, running or interrupted checks, blockers and exact next action. Mark unknown outcomes unverified and update the note as runs finish. Do not wait until session end. Before stopping, record unfinished changes and paths, interrupted tests, unresolved errors and safe recovery steps, even when blocked. Preserve unrelated work and historical evidence. Never perform destructive migrations, push or publish without explicit authorization.

## 1. Project overview

Life Saarthi is a personal life-management application intended to evolve into a comprehensive LifeOS.

Repository structure:
- life_saarthi_app/: Flutter mobile application.
- life_saarthi_backend/: Python backend.
- docs/: Persistent development documentation.

Primary technologies:
- Flutter and Dart
- Riverpod
- SQLite and sqflite
- Firebase Authentication
- Cloud Firestore
- Python backend

Prefer reliable, maintainable, offline-first functionality over unnecessary complexity.

## 2. Development workflow

- Inspect existing implementation before making changes.
- Reuse existing architecture, services, utilities, and widgets.
- Follow the established project structure and naming conventions.
- Work on the currently approved milestone only.
- Do not silently change architectural decisions.
- Avoid unnecessary refactoring and additional dependencies.
- Preserve unrelated user changes.
- Explain important architectural decisions and trade-offs.
- Prioritize MVP functionality while protecting data integrity.
- Do not introduce paid API dependencies without explicit approval.

## 3. Flutter and Dart standards

- Follow Dart and Flutter conventions.
- Maintain null safety.
- Prefer immutable data models.
- Separate presentation, state management, business logic, and persistence.
- Keep widgets focused and reusable.
- Avoid business logic inside UI widgets.
- Support light and dark themes using the existing application theme.
- Handle loading, empty, error, and success states.
- Prevent duplicate form submissions.
- Check widget and provider lifecycle validity after asynchronous operations.

## 4. Riverpod and authenticated sessions

- Use the existing authenticated UserSession architecture.
- Keep user-specific providers inside the session-specific ProviderContainer.
- Obtain DatabaseService through the existing databaseProvider.
- Never create an unrelated global user database instance.
- Prevent state leakage between authenticated users.
- Ensure disposed providers do not publish stale asynchronous results.
- Respect existing session shutdown and resource disposal mechanisms.

## 5. Database and data integrity

- SQLite is the local source of truth.
- Source database schema version: 12 (AT-06 sub-step 1 checkpoint). Existing physical installation: v11. Device migration: pending an approved release.
- Preserve existing user data during upgrades.
- Never use destructive migrations without explicit approval.
- Use DatabaseService.runOperation() for repository database operations.
- Use atomic SQLite transactions for related writes.
- Respect foreign keys and database constraints.
- Reject unsafe operations after session closure.
- Ensure accepted in-flight database operations finish safely before database closure.
- Never silently swallow database errors.

## 6. Firebase and synchronization

- Preserve the existing offline-first architecture.
- Keep Firestore client persistence disabled unless an explicitly approved architectural change requires otherwise.
- Preserve task outbox, revision tracking, conflict resolution, delta synchronization, and retry mechanisms.
- Maintain strict user isolation.
- Do not weaken Firestore security rules.
- Do not introduce Finance cloud synchronization until its milestone is approved.

## 7. Centralized logging

Use AppLogger.log() for all new application logging.

Import:
package:life_saarthi_app/core/utils/app_logger_utils.dart

- Do not introduce print(), debugPrint(), or debugPrintStack().
- Use appropriate existing LogLevel values.
- Include error and stackTrace when catching exceptions that require diagnostic logging.
- Use important: true only for significant events.
- Never log passwords, tokens, complete bank account numbers, or sensitive personal financial data.
- Preserve debug-only logging behavior.

## 8. Time management

- Reuse the existing TimeService when application time is required.
- Preserve the primary API, Google NTP, and device-clock fallback hierarchy.
- Never block application startup on a network time request.
- Prefer injectable clocks for testable business logic.
- Store timestamps using the established UTC conventions.
- Preserve local calendar-date semantics where required.

## 9. Finance module standards

- Store monetary amounts as integer paise.
- Never use floating-point arithmetic for monetary calculations.
- Reuse MoneyUtils and FinanceDateUtils.
- Validate monetary limits and aggregate overflow.
- Opening balance is not income.
- Opening balance is not current account balance.
- Transfers are not income or expenses.
- Preserve historical transaction references.
- Use archive and restore rather than destructive account deletion.
- Prevent modification of opening balance and opening balance date after transaction history exists.
- Maintain financial data integrity at repository level, not only UI level.
- Avoid storing unnecessary sensitive banking information.

## 10. Testing standards

Maintain the [app-wide test coverage matrix](docs/TEST_COVERAGE_MATRIX.md). Review every implemented module and record tested scenarios, missing coverage, host environment requirements, and physical-device limitations. Prioritize gaps by user impact and risk.

Use unit, widget, integration, provider, and SQLite-backed tests where appropriate. Cover authentication and session management, CRUD and persistence, migrations, offline behavior, navigation and duplicate actions, validation and recovery, security and cross-account isolation, responsive layouts and accessibility, light and dark themes, resource disposal and unnecessary rebuilds, concurrency and stale operations, and existing APIs and Firebase contracts where applicable. Use isolated fixtures and host-supported mocks or emulators.

### Risk-based and dependency-aware testing policy

Owner-approved 2026-12-15 (decision D10); revised by owner direction 2026-12-23 (decision D16) to be dependency-aware. This policy supersedes the blanket requirement to run full regression after every minor sub-step; all other testing rules in this section still apply.

Classify every task before implementation. Perform dependency analysis before selecting tests: identify the functionality actually touched and its real dependencies (providers, repositories, shared services, session wiring, sync contracts and native boundaries). Test scope follows that analysis, not file count or habit. Document in the recovery note and the completion report: the verification level, the affected modules, the selected tests, and the reasons for excluding unrelated gates.

- **Level 1 — Low risk:** small isolated UI, styling, text, formatting and documentation changes. Run targeted tests for the changed functionality only. Do not trigger unnecessary full-project regression.
- **Level 2 — Medium risk:** module-specific changes. Run the affected module's suite plus the relevant integration tests, and targeted tests for the changed functionality and its actual dependencies.
- **Level 3 — High risk:** full application regression is reserved for:
  - Critical database or migration changes.
  - Authentication and session lifecycle changes.
  - Financial integrity changes.
  - High-risk shared architecture changes.
  - Critical security changes (owner clarification 2026-12-23).
  - Shared synchronization architecture changes (owner clarification 2026-12-23).
  - Major milestone completion.
  - Release readiness verification.

  Changes outside this list that dependency analysis shows carry broader cross-module risk — including security and synchronization changes with uncertain impact — are escalated to Level 3.

**Conditional gates.** Run Android compilation, native fixture tests, Firestore tests, Python backend tests and Finance benchmarks only when the change affects their respective contracts, or when an applicable milestone requires them. Record each gate's applicable/omitted disposition with its reason in the task record. Static analysis, formatting and Git whitespace checks remain mandatory for any task that touches code.

**Escalation.** Escalate the verification level when dependency analysis reveals broader risks than anticipated, or when targeted tests fail unexpectedly. Record the escalation with its reason like any other classification.

**Security, synchronization and uncertain-impact clarification (owner 2026-12-23; resolves the D16 review flag).**

- Security and synchronization changes use this risk-based and dependency-aware verification. Isolated security or synchronization changes require targeted security or synchronization tests plus targeted tests for affected dependencies.
- Critical security changes, shared synchronization architecture changes, authentication changes and session lifecycle changes require full regression. These extend the Level 3 triggers above.
- For uncertain cross-module impact, perform dependency analysis first. If the uncertainty cannot be resolved confidently, escalate to full regression.
- Full Flutter regression does not automatically require every external verification gate. Native fixtures, Android compilation, Firestore tests, Python tests and Finance benchmarks remain conditional on affected contracts and milestone requirements.
- Do not repeatedly execute unchanged verification gates without a relevant reason.

Documentation-only changes carry no application test run; applicable analysis, formatting and Git whitespace checks still apply wherever code is touched.

Mandatory rules:

- Classify every task before implementation and declare the verification level, affected modules, selected tests and exclusion reasons.
- Run targeted tests for changed functionality and its actual dependencies.
- Reserve full regression for the Level 3 list; escalate on broader dependency risk or unexpected targeted-test failures.
- Run conditional gates only for affected contracts or applicable milestone requirements.
- Do not repeatedly execute unchanged verification gates without a relevant reason; record the reason when a gate is re-run.
- Preserve all existing tests and acceptance criteria; never weaken tests to obtain a passing result.
- Never report unexecuted tests as passed.
- Continue applicable analysis, formatting and Git whitespace checks.
- Create local checkpoints after completed sub-steps.
- Keep consolidated physical Android QA and APK generation at major milestone boundaries, subject to existing blockers and owner approval.
- Maintain project memory.
- Preserve unrelated working-tree changes.

### Individual roadmap sub-steps

1. Implement the approved scope and add meaningful automated coverage for its applicable acceptance criteria.
2. From `life_saarthi_app/`, run tests at the task's classified level per the risk-based and dependency-aware testing policy above: targeted tests for changed functionality and its actual dependencies at Level 1, the affected module suite plus relevant integration and dependency tests at Level 2, and the complete `flutter test --no-pub` regression suite at Level 3. Run the conditional gates (Android compilation, native fixtures, Firestore tests, Python tests, Finance benchmarks) only when the change affects their contracts or an applicable milestone requires them, and record each applicable/omitted disposition with its reason.
3. Run `dart format` on changed Dart files, `flutter analyze --no-pub`, and `git diff --check`.
   Record formatting scope separately for changed files and the whole tree. Include command, paths, outcome and outstanding failures. A scoped pass cannot clear a whole-tree failure.
4. Review security, performance, data integrity, session isolation, and disposal of resources.
5. After host checks pass, create a local implementation checkpoint and record the actual results.
6. Keep physical verification pending at the parent roadmap step. Continue through the next approved sub-step without requesting physical Android testing.

Pause for a blocking regression, an unsafe architectural change, or a decision that requires approval.

### Major roadmap completion gate

For the approved core Finance roadmap, defer physical Android QA for Steps 9.17 through 9.23 to the combined Step 9.24 gate. Host and emulator verification still apply at the approved checkpoints. Keep all deferred physical cases pending until device evidence is recorded. Completion of a major roadmap step is Level 3 under the risk-based and dependency-aware testing policy: full application regression is mandatory; the consolidated physical QA approach is unchanged; physical Android QA and APK generation stay at this gate, subject to existing blockers and owner approval.

After the approved implementation sub-steps of a major roadmap step such as 9.15, 9.16, or 9.17 are complete:

1. Run the complete app regression suite and all available integration suites. Record any blocked or skipped checks with reasons.
2. Review security, performance, data integrity, and unnecessary API calls, Firestore operations, or database queries. Run Flutter analysis, Dart formatting verification, and Git whitespace checks.
3. Build and verify one final Android release APK. Prepare one consolidated physical Android checklist covering the major step and relevant app-wide regressions.
4. Request physical Android verification only at this gate. Record actual device results before creating the final local stable checkpoint.

Preserve existing test assertions and prior physical QA history. Add scenarios with clear acceptance or regression value. Report only checks actually executed successfully as passed. Record host and physical Android evidence separately.

## 11. Git safety

- Inspect git status before starting implementation.
- Preserve existing uncommitted user changes.
- Do not use destructive Git commands without explicit approval.
- Review changed files and diffs before proposing a commit.
- Create the local implementation and final stable checkpoints required by the approved QA workflow. Other commits, pushing, and publishing require explicit authorization.
- Use descriptive Conventional Commit messages.
- Do not commit secrets, temporary files, or accidental generated artifacts.

## 12. Development documentation

Read docs/DEVELOPMENT_LOG.md when available before starting a new milestone.

Maintain it with:
- Completed milestones
- Current milestone
- Architectural decisions
- Important changed files
- Actual test results
- Known limitations
- Pending tasks
- Relevant commit references

Treat repository documentation and verified source code as the durable project context rather than relying exclusively on conversation history.

## 13. Completion report

After completing an approved implementation, report:
- What was implemented
- Files created or modified
- Important decisions
- Tests added
- Actual verification results
- Known limitations or unresolved issues
- Recommended next step

Do not mark an incomplete milestone as complete.

### 13.1 Permanent copy-friendly report policy

After completing every task or sub-step, generate a complete, copy-friendly report containing all of the following, numbered in this order:

1. Task ID and completion status.
2. Implementation summary.
3. Files created and modified.
4. Bugs fixed.
5. Tests executed and their exact results.
6. Security and performance verification.
7. Documentation updates.
8. Remaining issues and limitations.
9. Git commit ID and push status.
10. Exact next pending task.

Rules:
- Present the entire final report inside a single plain-text code block so the developer can copy it into another AI assistant for independent review.
- Save the latest report to the repository-root `build/agent_reports/LATEST_REPORT.md`. This location is gitignored; never commit reports.
- Never include credentials, tokens, keys, account numbers, or other sensitive information in a report.
- Never push automatically. Record the actual commit ID and push status in the report; pushing and publishing still require explicit authorization.

## 14. Developer collaboration and task planning

- Before starting any new development milestone or implementation task, provide a task entry containing:
  - Title, including milestone or step number.
  - Detailed description and acceptance criteria.
  - Priority: Low, Medium, or High.
  - Suggested due date in YYYY-MM-DD format.
- The developer uses these entries in Life Saarthi's own Task Management module.
- For milestones containing multiple tasks, provide the complete list of individual tasks with their respective descriptions, priorities and due dates.
- Preserve established milestone numbering.
- Suggest realistic deadlines based on task complexity and dependencies.
- Explain important concepts before implementing major new technologies.
- Maintain a learning-oriented development workflow rather than blindly generating code.
- When the developer requests "full code in one file", prepare a downloadable ZIP package following the previously established milestone delivery convention.
- Include complete source files, their correct relative paths, a consolidated all-code Markdown file, relevant tests, a README, implementation instructions and verification commands.
- Clearly distinguish new files from modified files.
- Never include secrets, credentials, unrelated changes or unnecessary generated files in delivery packages.
- Never claim unexecuted tests have passed.
- Update persistent development documentation after each verified milestone.

## 15. Existing implementation and conflict prevention

- Read ROADMAP.md and DEVELOPMENT_LOG.md before starting any implementation.
- Inspect actual source code and Git status to confirm the recorded project state.
- Never reimplement an already completed feature without an approved reason.
- Distinguish completed functionality from planned enhancements to that functionality.
- Preserve backward compatibility, user data and existing synchronization guarantees.
- Check schema versions, provider dependencies, navigation, session lifecycle and existing tests before making architectural changes.
- Report discrepancies between documentation and source code.
- Never invent missing historical decisions or milestone numbers.
- Update implementation status and verification evidence after each milestone.
- Keep the developer's Life Saarthi task entries aligned with the development roadmap.
- Never automatically delete existing development records.
- Treat Git history, verified source code and persistent project documentation as the durable development baseline.

## 16. Responsive layout and system insets

- Account for top, bottom and side system insets on every screen, including status bars, three-button or gesture navigation, and display cutouts in both orientations.
- Use Scaffold and route inset handling where it already applies. Apply SafeArea at the relevant content boundary and avoid consuming the same inset twice. Keep Android edge-to-edge support.
- Keep focused fields and primary actions reachable when the keyboard opens. Forms and modal sheets must scroll when vertical space is limited. For fixed actions, give the scrollable viewport its own space and provide a scrolling layout when a short viewport requires it.
- Support narrow and short screens, increased text scaling up to 2×, and the existing light and dark themes. Let text wrap and controls grow. Preserve text scaling and avoid hardcoded system bar dimensions.
- Give interactive controls accessible labels and touch targets. Keep validation, loading, empty, error and success states readable and reachable under the same layout constraints.
- Add relevant widget regression tests for new screens and forms. Simulate the applicable system and keyboard insets, narrow and short viewports, and increased text scaling. Assert action bounds, exercise taps, and check for layout exceptions.
- Record automated results and manual Android verification separately.
