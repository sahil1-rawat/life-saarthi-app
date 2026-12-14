# Step 9.24 Finance performance protocol

Use disposable SQLite databases and the isolated Android QA package. Run the host measurement with the emulator paused and without a release build or regression run in parallel. Record wall time, query plans and read counts separately from Flutter framework and Android process measurements.

## Host SQLite and repository measurements

Run `flutter test --no-pub --reporter expanded test/benchmarks/finance_performance.dart` from `life_saarthi_app`. The benchmark is an explicit host run outside ordinary test discovery. It uses 1,000, 10,000 and 100,000 rows, a 90% primary account, multiple calendar months, income, expense, transfers and tombstones. Loading the fixture is outside the timed samples.

For each size, warm each operation once and time five samples on the same connection. Record median and slowest wall time in milliseconds. Verify the two account balances against an independent calculation and stable page boundaries without duplicate IDs. Verify exact report, budget and analytics expenses against that calculation. Count SQLite SELECT calls at the executor boundary, counting a cursor as one SELECT. Cursor batches and transaction control statements are outside the SELECT count.

| Operation | Read count ceiling per call | Review ceiling for the slowest sample at 100,000 rows |
|---|---:|---:|
| Combined history first and next page, 50 rows each | 2 | 500 ms |
| One bounded page of literal history search | 1 | 750 ms |
| Exact balance for both transfer endpoints | 4 | 3,000 ms |
| Current-month budget progress | 2 | 2,000 ms |
| Current-month all-account report with accurate opening balance | 2 | 5,000 ms |
| Current-month analytics with previous period, trends and budget limits | 3 | 6,000 ms |

Record whether SQLite uses the chronological and endpoint indexes. Any query exceeding its read or latency ceiling requires investigation. History search uses a separate literal-match query. The combined checklist also checks typing and filter responsiveness on a physical device.

The focused Analytics widget test counts rebuilds of the screen after switching just the local trend. It expects one screen rebuild and zero additional repository reads. The framework debug callback is restored before the test continues.

## Android emulator measurements

Use the SDK 36 emulator with its original configured viewport and an isolated QA fixture that reopens a saved SQLite ledger on cold starts. Record five `am start -W` cold runs with emulator connectivity available and five with connectivity disabled, force-stopping only the fixture before each. Record median and slowest `TotalTime` in milliseconds. The slowest emulator review ceiling is 8,000 ms in each mode. Restore the original network settings and verify the installed app and display settings afterward.

For animation and memory, warm each path before capturing baseline data. Exercise 15 dashboard-to-analytics-and-back cycles. Wait 15 seconds after baseline and the final cycle before sampling package total PSS. The final PSS review ceilings are an increase of 40 MiB and 25% of the baseline. Review Flutter's emitted frame timings for the measured cycles against a 100 ms p90 total-span ceiling. These broad review ceilings apply to a shared debug emulator and include frame scheduling.

Run a second 15-cycle PSS sample for Accounts → Categories → Search → Back, the workflow deferred in 9.15. Warm the route and keyboard first, use the same settle period and PSS ceilings, and verify the same fixture process remains alive across both samples.

The QA fixture has no Firebase authentication or remote startup request. Its results characterize the Flutter Finance routes and local storage on the emulator. Physical release timings, real-device memory, and online authenticated startup remain separate. Keep the deferred physical measurements from 9.15 in the combined checklist.

## Workstation results

All three explicit SQLite fixtures passed with 1,000, 10,000 and 100,000 rows. The emulator guest was idle and unresponsive during this host run. No Android capture or build ran concurrently. The 100,000-row sample results were:

| Operation | Median | Slowest of five | SQLite SELECTs |
|---|---:|---:|---:|
| First and next history pages | 1.36 ms | 1.75 ms | 2 |
| Literal history search | 1.40 ms | 1.79 ms | 1 |
| Two exact account balances | 1,540.67 ms | 2,722.46 ms | 4 |
| Monthly budget progress | 24.18 ms | 27.22 ms | 2 |
| Financial report | 1,053.92 ms | 1,079.42 ms | 2 |
| Spending analytics | 792.54 ms | 805.57 ms | 3 |

The first run with a 128-row balance cursor batch reached 4,817.37 ms, over the 3,000 ms review ceiling. Raising the batch size to 1,024 for the three-column balance cursor reduced channel round trips while retaining the same SELECT count, indexes, and exact paise accumulation. The rerun passed all original ceilings. The history query used the date index and sorted tied dates by ID. SQLite used both transfer endpoint indexes for balances and date-index range scans for budget and report data.

The widget test counted one Analytics screen rebuild and no repository reload when switching the local trend. Review confirmed route-local controllers and search focus are disposed. Session guards and request identity checks prevent completion of obsolete reads from updating a replacement session. The new Finance workflows use the authenticated SQLite service. The branch has no changes to Firebase rules, Android signing configuration, package dependencies, or Python source. Only the approved v7, v8 and v9 schema migrations are present.

QA-C01.02.3 rerun (2026-12-14): after `TaskRepository` came under `DatabaseService.runOperation()` draining, the same explicit benchmark was rerun on this workstation (`flutter test --no-pub --reporter expanded test/benchmarks/finance_performance.dart`; log `life_saarthi_app/build/qa_c01_02_substep3_finance_benchmark.log`). All three fixtures passed (01:22). The 100,000-row medians/maxima were: history pages 4.35/6.20 ms (2 SELECTs), literal search 4.15/4.82 ms (1), two exact balances 1,791.44/1,850.41 ms (4), budget 67.73/84.39 ms (2), report 2,202.38/2,328.59 ms (2), analytics 1,990.32/2,345.30 ms (3) — all within the review ceilings above, with identical SELECT counts and index plans. QA-C01.02 changed no Finance query path; the rerun confirms the shared service path still meets its ceilings with the Tasks lifecycle gate in place.

## Android emulator results

The original SDK 36 emulator became unresponsive after its APK, display, and navigation settings were verified following the older-APK compatibility fixture. Its exited process retained the emulator ports and prevented reopening that saved image. The remaining measurements used a fresh disposable SDK 36 image with 320×640 display, density override 136, font scale 1.15 and gesture navigation. The saved original AVD was preserved. The new guest returned to its initial network and display settings after the isolated APK was removed.

| Measurement | Result |
|---|---|
| Online cold startup, Android TotalTime | 5,554, 4,837, 3,126, 2,779, 2,668 ms. Median 3,126 ms, maximum 5,554 ms. |
| Offline cold startup, Android TotalTime | 3,709, 2,887, 2,818, 3,121, 2,942 ms. Median 2,942 ms, maximum 3,709 ms. |
| Analytics rendering across 15 cycles | 461 Flutter frames. p90 total span 39.986 ms. |
| Analytics process PSS | 291,934 KiB before and 303,006 KiB after 15 cycles. Increase 11,072 KiB. |
| Accounts → Categories → Search → Back process PSS | 285,919 KiB before and 266,773 KiB after 15 cycles. Decrease 19,146 KiB. |

All measurements stayed within the protocol ceilings. Each PSS pair used the same process. These are runtime measurements of the disposable emulator and its QA dataset. The physical startup and memory measurements from 9.15 remain pending.
