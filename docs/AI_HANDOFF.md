# Life Saarthi developer handoff

Life Saarthi is an offline-first personal life manager growing toward a LifeOS. The 2027 résumé goal is production-quality engineering demonstrated through recoverable data, accessible workflows, measured performance, reproducible tests and explainable decisions. Production readiness still requires release and device evidence.

Start with [repository policy](../AGENTS.md), [working state](CURRENT_STATE.md) and [decision status](DECISIONS.md). Use [roadmap](ROADMAP.md) for scope, [development log](DEVELOPMENT_LOG.md) and Git for chronology, [coverage matrix](TEST_COVERAGE_MATRIX.md) for gaps and [Android checklist](QA_ANDROID_9_24.md) for physical results. The [app README](../life_saarthi_app/README.md) is introductory. There is no root README at this baseline. Verify the checkout before relying on any snapshot. A new workstation needs the repository including local checkpoints or an authorized transfer of them.

## Source tour

Paths below start in [life_saarthi_app/lib](../life_saarthi_app/lib). See [pubspec](../life_saarthi_app/pubspec.yaml) for SDK and dependencies. Trace screens through Riverpod providers to repositories and tests under [test](../life_saarthi_app/test).

- [main.dart](../life_saarthi_app/lib/main.dart) configures Firebase with Firestore persistence disabled. [AuthGate](../life_saarthi_app/lib/features/auth/presentation/widgets/auth_gate.dart) handles entry. Auth includes registration, login, verification and password reset.
- [UserSession](../life_saarthi_app/lib/core/session/user_session.dart) owns a user-specific Riverpod ProviderContainer, database and Tasks sync resources. Obtain [databaseProvider](../life_saarthi_app/lib/core/providers/database_provider.dart) in that scope. Closing retires work, stops sync, waits for controllers and scheduler, disposes the container and closes [DatabaseService](../life_saarthi_app/lib/core/services/database_service.dart). Use runOperation for sqflite reads and writes. Reject new operations during close, drain accepted ones and guard async publication independently.
- [AppShell](../life_saarthi_app/lib/app/app_shell.dart) uses NavigationBar and IndexedStack. Visited tabs retain state within the session. Home presents the dashboard and clock. More exposes local storage information and sign-out.
- [Tasks](../life_saarthi_app/lib/features/tasks) covers CRUD, completion, bulk work, details, conflicts and retries. SQLite is authoritative. Preserve atomic local changes and outbox entries, revision checks, delta sync, conflict handling and user isolation in [TaskSyncSession](../life_saarthi_app/lib/features/tasks/data/services/task_sync_session.dart) and [rules](../life_saarthi_app/firestore.rules). [Insights](../life_saarthi_app/lib/features/insights) summarizes task statistics by period.
- [Finance](../life_saarthi_app/lib/features/finance) opens on accounts. Follow presentation/screens for account and category forms, transaction history, income, expense, transfers, trash, budgets, reports, analytics and savings goals. [Schema](../life_saarthi_app/lib/features/finance/data/database/finance_schema.dart) is local only. Preserve references through archive and restore. No separate shipped Notes, Expenses or AI assistant feature is established by directory names.
- [Shared widgets](../life_saarthi_app/lib/core/widgets) include scroll and keyboard wrappers, responsive dialogs, skeletons, loading indicators, toast and task badges. Reuse theme colors, respect insets once and test keyboard reachability and 2× text in both themes.
- [TimeService](../life_saarthi_app/lib/core/services/time_service.dart) uses the [Python FastAPI backend](../life_saarthi_backend/main.py) UTC GET `/api/time`, Google NTP then device time. Keep startup independent of network completion. Use AppLogger.log for redacted debug diagnostics.

## Ledger invariants

Use [MoneyUtils](../life_saarthi_app/lib/features/finance/utils/money_utils.dart) for integer paise, absolute single-value limit 9,007,199,254,740,991. Keep wide aggregates exact with BigInt and validate before narrowing. Never use floating point. Opening balance seeds the account. Add effective income and inbound transfers, subtract effective expenses and outbound transfers. Transfers cancel across accounts and stay outside income and expenses. Savings allocations are virtual. Lock opening amount and date once history exists. Enforce constraints in repositories and transact related writes together. Use [FinanceDateUtils](../life_saarthi_app/lib/features/finance/utils/finance_date_utils.dart) for calendar days and UTC for timestamps.

## Workstation and verification

Recorded home settings are `GRADLE_USER_HOME=D:\Development\Gradle` and `PUB_CACHE=D:\Development\PubCache`. Verify each machine separately. On 2026-12-14 this shell had Gradle home unset, `PUB_CACHE=D:\PubCache` and neither recorded directory visible. Check SDKs, caches, local Firebase configuration and installed dependencies before running. Keep secrets outside handoffs.

PowerShell from repository root, one command at a time. Prior memory pressure requires serial heavy runs. Stop unrelated emulators for benchmarks and builds. Use disposable data and isolated services. Run release commands only at the approved gate.

```powershell
git status -sb
git log -5 --oneline
git diff
git diff --cached
Get-Item Env:GRADLE_USER_HOME,Env:PUB_CACHE -ErrorAction SilentlyContinue
Set-Location life_saarthi_app
flutter doctor -v
flutter devices
adb devices
flutter test --no-pub test/features/tasks/presentation/providers/task_notifier_test.dart
flutter test --no-pub --concurrency=1
flutter test --no-pub test/benchmarks/finance_performance.dart
firebase emulators:exec --config firebase.emulator.json --project demo-life-saarthi --only firestore "npm --prefix firestore-tests test"
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib test
Set-Location ../life_saarthi_backend
python -m unittest test_main
Set-Location ../life_saarthi_app
flutter build apk --release --no-pub
Get-FileHash build/app/outputs/flutter-apk/app-release.apk -Algorithm SHA256
Set-Location ..
git diff --check
git diff --cached --check
```

Adapt the focused test to the change. Format only intended Dart paths with `dart format`. Firestore needs Node dependencies, Firebase CLI and Java, with loopback port 8080 free. Python needs FastAPI. Verify APK signature and manifest separately. QA signing does not establish distribution readiness.

## Open risks

Consult the [audit](PRE_REDESIGN_QA_AUDIT.md) for shutdown and Insights defects, formatting debt, Gradle warnings and startup uncertainty. Compare [SQLite measurements](FINANCE_PERFORMANCE_9_24.md) separately from [rendering evidence](RENDERING_STABILITY_AUDIT.md). Retained tabs trade memory for continuity. Measure full teardown before changing their lifetime. Keep device and emulator outcomes separate.
