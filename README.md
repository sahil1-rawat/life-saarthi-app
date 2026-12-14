# Life Saarthi

Life Saarthi is an offline-first personal life manager for tasks, productivity insights and finances. Its long-term goal is a comprehensive LifeOS.

| Directory | Contents |
|---|---|
| [life_saarthi_app](life_saarthi_app) | Flutter and Dart, Riverpod, SQLite via sqflite, Firebase Authentication and Firestore task sync |
| [life_saarthi_backend](life_saarthi_backend) | Python FastAPI time service |
| [docs](docs) | Project memory, development history and verification evidence |

## Start here

Developers and AI agents should follow [AGENTS.md](AGENTS.md) in order. Read [current state](docs/CURRENT_STATE.md), [architecture and setup](docs/AI_HANDOFF.md) and [decisions](docs/DECISIONS.md). Check local history and changes against the [roadmap](docs/ROADMAP.md), [development log](docs/DEVELOPMENT_LOG.md) and [coverage matrix](docs/TEST_COVERAGE_MATRIX.md). Confirm scope before editing.

1. Follow the [workstation preflight](docs/AI_HANDOFF.md#workstation-preflight). Use an isolated QA environment and keep private configuration outside version control.
2. For app work, run `flutter pub get` in `life_saarthi_app/` after verifying the SDK. For backend work, use a dedicated Python virtual environment and run `python -m pip install -r requirements.txt` in `life_saarthi_backend/`.
3. Use the [verification commands](docs/AI_HANDOFF.md#workstation-and-verification) one heavy job at a time.

## Current development status

Finance passed host checks through 9.24.03. [Step 9.24.04](docs/QA_ANDROID_9_24.md#physical-qa-candidate) remains open with no final APK selected and all 19 physical cases pending. [QA-C01](docs/ROADMAP.md#corrective-tasks) is the next priority, subject to explicit authorization. Check current state for changes since this snapshot.
