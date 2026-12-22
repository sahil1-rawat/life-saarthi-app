# Consolidated Android QA for Steps 9.17 through 9.24

The owner accepts the NG-132 signer blocker and defers physical Android QA until the compatible signing identity is available. Step 9.24.04 stays open. AT-02 through AT-05 and applicable AT-07 through AT-09 may proceed now as a local, review-only pilot. PhonePe, Google Pay India and YONO SBI remain unqualified until consented physical trials. Preserve the installation, schema v11 and manual Finance ledger. SMS, automatic posting and durable inbox storage require separate approval.

Physical retesting is pending, with PF-13 and PF-14 deferred. Record the device and Android version, build identity, navigation mode, and each result as Pass, Fail, Skipped, or Pending. Use disposable QA accounts and an authorized isolated authentication setup. Screenshots and checks from the SDK 36 emulator are host evidence.

## Combined NG-131/132 and 9.24.04 physical checklist

Candidate source is local checkpoint 5ec4a20. Physical verification is pending. Use the verified APK identity recorded below before beginning. Record device model, Android version, navigation mode, theme, text scale and a result for each case. Use sanitized QA evidence.

### Local QA APK

- Path: life_saarthi_app/build/qa-ng-5ec4a20/app-release.apk
- SHA-256: BA0AF33988D76EDBFEDCACBDEE0FA4BB51C52926B8F434F854F377F91FA3B579 (61,712,385 bytes)
- Package: com.lifesaarthi.app, version 1.0.0+1, min SDK 24, target SDK 36.
- Signer SHA-256: b7d590875ffbc742822cccc5ec921f49f311b4beabcb69859ab2d0db33a1e049. APK v2 verified. 16 KiB native-library alignment check passed.

The signer differs from the recorded c3ab6e9 signer. Compare the installed certificate before any installation. If different, preserve the existing installation and data. A separate compatible QA device can cover fresh-install cases; upgrade-continuity cases require a compatible signed candidate and remain pending.

### Upgrade signer check · 2026-12-21

**Blocked for data-preserving upgrade of the historical QA installation.** Source checkpoint 5ec4a20 and verification checkpoint 65b398f have identical application trees, including dependency lockfiles and Android configuration. The configured release signing report and the alternate local Android debug keystore both yielded the current candidate certificate. No matching historical QA signing identity was found in the checked Android, project or backup locations.

| Certificate or artifact | Verified SHA-256 |
|---|---|
| Required signer, recorded for c3ab6e9 | 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a |
| Configured signer, alternate local signer and existing candidate signer | b7d590875ffbc742822cccc5ec921f49f311b4beabcb69859ab2d0db33a1e049 |
| Existing 5ec4a20 APK, rehashed | BA0AF33988D76EDBFEDCACBDEE0FA4BB51C52926B8F434F854F377F91FA3B579 |

Android Build Tools 35.0.0 verified the existing APK v2 signature and 16 KiB alignment. The manifest identifies com.lifesaarthi.app 1.0.0 (code 1), minimum SDK 24 and target SDK 36. No rebuild, installation or device operation took place. Prior Level 3 regression remains tied to 65b398f.

**Next action:** rebuild 5ec4a20 on the original QA workstation after confirming its release signing report matches the required signer above. Verify the new APK certificate, manifest, alignment and file digest; register the new digest and compare the installed package, version and signer before attempting an in-place update. Keep the existing installation and data intact.

**Recheck from b1bc340.** Offline Gradle verification found the same certificate in the configured release store and the alternate Android debug store. The latter contains a key entry. A fresh filename search of Android, project and backup locations found only these two QA candidates. The existing APK again passed signature, digest, manifest and alignment checks with the values above. The required signer remains unavailable in the checked locations. No replacement APK was built or installed.

| Cases | Exercise on this candidate | Acceptance |
|---|---|---|
| NG-017/023a | Open Home at narrow width and 2× text, then tap Task and Open Finance, return and switch tabs. | Greeting and date remain readable; shlok heading wraps. Both shortcuts reach their intended destinations once. |
| NG-081/086 | Switch periods/accounts with empty, balanced and populated activity. Inspect archived accounts and categories, restore one and exercise an existing name conflict. | Filter guidance matches the selected scope, zero-net activity remains visible, amounts and history reconcile, row labels identify the archived entity, restore outcomes are visible. |
| NG-033/051 | With TalkBack, read a long task, toggle it, open details, edit in landscape and return. Repeat with keyboard, enlarged text and both navigation modes. | Title, status, due date, priority and description are understandable in order. Editing, completion and the task menu are reachable. |
| Deferred 9.24.04 corrections, PF-01 through PF-12 and TC-01 through TC-19 | Run the detailed cases below, including startup, memory and rendering measurements. | Record each result against this build. Preserve previous observations under their original candidate. |
| PF-13/14 | Carry the separate physical cash verification deferral forward. | Remain deferred until the owner authorizes those device checks. |

## Historical 9.24.04 correction candidate

**9.24.04 correction candidate.** The signer is for local QA only. Check installed identity and compatibility before any upgrade. Do not clear data or uninstall.

| Field | Current value |
|---|---|
| Implementation checkpoint (full Git SHA) | c3ab6e9bb176761280d61d8f31df18be1424fd21 |
| Repository-relative APK path | life_saarthi_app/build/qa-pf-c3ab6e9/app-release.apk |
| APK SHA-256 | 3F331F1353F8E1F4038AB4140484F96ADAC17767BB5FB77A21C56E252973D618 |
| Version name and build number | com.lifesaarthi.app 1.0.0+1 (min SDK 24, target 36) |
| Signing certificate identity or SHA-256 fingerprint | Android Debug QA, v2 verified, SHA-256 8f8766358fea4b1f1145d1cdeb570f134d031d1834006f1cc7b881528fb47c8a |
| Build date | 2026-12-18 |
| Host verification date | 2026-12-18 |
| Physical QA status | Corrections, PF-01–12 and TC-01–19 pending. PF-13/14 deferred. |

When replacing a candidate, archive its identity and outcomes in the [development log](DEVELOPMENT_LOG.md). Bind device results to the exact APK digest. Never carry results forward to another build.

## Historical builds

The d2652d8 candidate prompted the owner feedback in the defect register. Its full digest and signer are archived in DEVELOPMENT_LOG.md.

The [9.24.03 record](DEVELOPMENT_LOG.md#92403--host-gate-and-final-qa-apk) below and the subsequent [pre-redesign build](PRE_REDESIGN_QA_AUDIT.md) are historical evidence only.

- Historical 9.24.03 file `life_saarthi_app/build/qa-finance-roadmap/9.24-release.apk`
- Host SHA-256 `913611A4243A75C546ECEACC5D791D94B36114543CEC0770C1940EECAA3FB6AC`
- `com.lifesaarthi.app` version `1.0.0+1`, with the existing local Android Debug QA signer

## 9.24.04 corrections and PF retest

Use one build for the following cases and TC-01 through TC-19. PF-13 and PF-14 are deferred by the owner. Their cases remain for historical continuity and have no physical pass. Record any failure with a timestamp and the last successful action.

- [ ] **Filters (00:02.90–03.15)** Start with Income and Filters on a second line. Alternate All types and Income before reads finish. Inspect intermediate frames. Chip sizes, Filters, total and first row stay in position until results change. Verify final rows and paise against the last selection and TalkBack selected state.
- [ ] **Dashboard (00:36–39)** Use two active accounts with different opening and current values. Pull, tap refresh and return from a transaction edit. Retained figures stay visible with pending feedback. No interim zero, blank or partial total. Check the settled sum, including a negative balance. Verify failure and retry where reproducible.
- [ ] **Preview (01:23–25)** Enter, erase and rapidly retype a signed amount, name and masked bank details. Change type, rotate, show and hide keyboard, validate and save. One current preview, no faded or overlapping amounts. Save and error fields remain reachable.
- [ ] **Duplicate and Back (01:27)** Select Cash In Hand as the second carousel account. Open Add and submit blank. Correct the name and check errors clear before Save. Choose Cash and double-tap Create. One specific duplicate message, intact draft, no new account. Change only spaces or case, then correct the name or type. Back leaves no save banner. Check card ID, scroll and layout on return, cancel, refresh, reorder and List/Grid round trip.
- [ ] **Recovery** On a disposable account force a failed refresh or stale archive if possible. Verify heading and actions remain tappable in Accounts and Categories. Scroll long notices, dismiss and retry. Check fixed content positions. Record unavailable failure paths as skipped.
- [ ] **Related forms and isolation** Correct invalid category, transaction, transfer, budget, savings, task title and profile inputs without resubmitting. Check sign-in, reset and registration validation without sending requests. Switch users during pending work. No old notices, balances, selections or drafts appear in the next session.

## PF batch checks (pending except deferred cash cases)

Run PF-01 through PF-12 and TC-01 through TC-19 below against the same signed candidate. Record Pass, Fail, Skipped or Pending for each, with device, OS, navigation mode, text size, reproduction steps and evidence. Use disposable test data. Compare screen recordings frame by frame for movement during pending reads. Repeat at narrow width, landscape with the keyboard, 2× text, both themes and both navigation modes. Confirm TalkBack announces status and actions remain reachable.

| ID | Exercise | Pass condition |
|---|---|---|
| PF-01 | Record installed package version and signer before upgrade. Compare candidate hash, upgrade in place with adb install -r only when compatible, pull the installed base APK and compare SHA-256. | Same signed build and data retained. Stop on signature mismatch. Never uninstall or clear data. |
| PF-02 | Open Home with healthy data, then use an isolated QA read failure if available. Recover and retry. | Initial failure shows Retry promptly, valid content survives a refresh and recovery restores tasks. Mark fault cases skipped if unavailable. |
| PF-03 | Scroll Categories, search, change grid/list, refresh repeatedly, create, edit, archive, restore, navigate back and retry a failed read. | Notices do not push cards. Selection, scroll and valid counts persist, except intentional data changes. |
| PF-04 | With a long history, type rapid searches, change chips, account, category, dates and pages. Switch user while a read is pending. | No collapse or stale actions. Previous results clearly labeled until replacement. Totals reconcile in paise, transfers excluded, latest request wins. No previous user data. |
| PF-05 | Refresh Accounts, save a transaction, restore a deleted item, page allocation history, refresh budgets and transfer estimates, run a bulk task change. Include failed reads and retry. | Notices do not move loaded rows. Budget cards remain. Estimates do not flash a loading bar over valid balances. Committed writes occur once. |
| PF-06 | Edit ordinary, referenced and archived entries and transfers. Change amount and endpoints, swap accounts and retry failed checks. | Date and note stay in place during checks. Financial fields remain locked when required. Verify estimates, keyboard, save, cancel and Back. |
| PF-07 | In History, Reports and Analytics try tomorrow by calendar and keyboard, then today and a past range. Check month boundaries, All dates, future tasks and savings targets. | Completed custom ranges reject future dates, presets cannot advance into future periods, today is inclusive and planning remains available. |
| PF-08 | On a disposable session with an initial read failure, tap Insights Retry immediately, tap repeatedly, recover and switch users. | No duplicate manual write, stale user content or error as empty. Default automatic retry may perform another read. Device observation alone cannot establish read counts. |
| PF-09 | Compare light and dark themes at 320px and with large text. Refresh signed balances and change archived status. | The larger current total uses active accounts only. Opening totals stay distinctly labelled. |
| PF-10 | Switch among List, Carousel and Grid. Swipe, use both arrows and TalkBack, change active/archive filters and switch tabs. | Position survives tab switches. The first and last controls respect boundaries. Account actions remain accessible. |
| PF-11 | Inspect long category names, large amounts, dates and notes. Search and edit with a keyboard and 2× text. | Labels wrap and actions remain reachable. Dates group entries correctly. Direction and exact amount remain readable without color. |
| PF-12 | Exercise account, category, transaction and transfer validation. Open advanced filters, reset, cancel and apply. Rotate with keyboard open. | Insets leave save and cancel accessible. Typed date errors do not overflow. A cancelled filter does not alter history. |
| PF-13 (deferred) | Upgrade from a compatible v9 QA installation. In Finance tools → Cash tracker add notes and coins including equal face values of different kinds. Try zero, extra decimals and duplicates. Edit, remove, restart offline and switch users. | Existing Finance and Tasks rows survive. Only positive unique values per kind persist, independently per user. |
| PF-14 (deferred) | On a cash account with ₹4.00 through the selected day, count three ₹1.25 coins. Try repeated taps, a second same-day count, zero, future and pre-opening dates, then edit denominations and ledger entries. Check history offline, after archive and under another account. | The first snapshot stays ₹3.75 against ₹4.00 with −₹0.25 variance. A double tap saves once. Explicit repeat counts remain distinct. Invalid dates fail. History retains original denominations. No account balance or ledger entry changes from counting. Archived history is read-only and isolated. |

The host checks do not establish physical performance, APK identity on the phone or stable release status.

## Physical checks

For an upgrade, use an existing disposable installation with the same signer and known Tasks, Finance account and category, and a transaction. Record those values first. Prepare two active accounts such as Bank and Wallet. Set aside a distinct expense category for boundary checks. Where there is no compatible older fixture, record the upgrade as pending and test fresh installation separately. Avoid downgrading an installation with migrated data.

| Case | Testing steps | Expected result |
|---|---|---|
| TC-01 — Build and upgrade | Compare the exact APK file SHA-256 to the host record. Install the candidate over the compatible disposable QA install. Open Tasks, Finance and History and compare the pre-install data. | SHA-256 matches if independently checked. Installation retains tasks, the account and category, transaction amounts, dates and references. Report checksum and install outcomes separately. |
| TC-02 — Finance navigation and current balance | Open Finance. Compare current aggregate to the sum of Active account balances. Switch List and Grid, open an account's History, return, then open Transactions, Categories and Finance tools. Try rapid taps. Check Refresh, Add Account and the Archived toggle. | One route opens per action. Back preserves the account layout and view. Current balance reflects the labeled active scope. Opening balance remains a separate secondary figure. |
| TC-03 — Income, Expense and Transfer validation | Save Income of ₹2.05 and Expense of ₹1.29 with unique notes and a valid date. Switch the category type. Try zero, ₹1.234, a date before an opening date, and tomorrow through calendar and typed date input. Select eligible Bank, Cash or Wallet accounts in Transfer. Try with only one active account. | Amounts and dates persist exactly. Invalid entries make no changes. Categories follow the selected type. Transfer excludes the opposing endpoint and explains when another active account is needed. |
| TC-04 — Draft and repeat actions | Enter an ordinary transaction draft and press Back. Choose Keep editing, then Discard. Repeat with Transfer. Rapidly tap Save on a valid ordinary entry and then on a valid transfer. | Saved drafts create exactly one row each. Keep editing preserves values. Discard leaves the ledger unchanged. |
| TC-05 — Edits and balances | Change an expense's note and amount, keep its date, then move it to another account while filtered. Revert a second edit. Compare the preview and results of a ₹3.25 transfer. Edit the transfer amount, swap endpoints, reassign to a third active account, and inspect both account histories. | IDs stay stable and edits apply once. Date and values remain after a reverted or unchanged edit. The preview reverses the original effect before applying the draft. Transfer debits and credits offset. Ordinary totals exclude transfers. |
| TC-06 — Archived references | Archive a transaction category and one endpoint of an already committed transfer. Open their existing rows, edit their notes, then inspect the choices for new transactions and transfers. | The historical labels remain visible. Protected entries permit eligible note changes. Archived accounts and categories are absent from new selections. |
| TC-07 — History search and pages | Search a note containing a literal percent sign in mixed case and find a transfer by both account names. Stage then apply or clear account, category, type and date filters. Include a future day in a selected history range. Test a filter with no matches and use Next page and First page on a ledger with enough entries. | Search preserves the literal character. Compact rows group by date and show signed directions. Totals follow all matching rows. Transfers are outside ordinary Income and Expense figures. Clearing filters or returning to the first page works without duplicate rows on unchanged data. |
| TC-08 — Offline process recreation | With a disposable account signed in, go offline. Save a small ordinary entry, a transfer, and a virtual savings contribution. Force-stop, relaunch offline, and inspect Tasks, History, the account balances and savings progress. | The workspace and all local data open offline. Committed entries and progress persist once. Allocations leave the ledger balance unchanged. |
| TC-09 — Session isolation | Reconnect after TC-08. Create a distinctive note and goal in QA account A. Sign out from More. Open Finance in QA account B through the isolated authentication setup and then return to A. | B sees its own records and no pending feedback, routes or draft values belonging to A. A's committed rows and goal reappear on return. |
| TC-10 — Recoverable deletions | On a disposable expense and transfer, cancel deletion once, then confirm. Compare active history, both endpoint balances, the matching budget and the report. Open Recently Deleted, inspect the original values and restore both. | Cancellation preserves both records. Confirmed deletion removes the ordinary expense or both transfer balance effects from live views. Restore retains identity, amounts, dates and references and reinserts each effect once. No accounts reactivate. |
| TC-11 — Budget reconciliation | In the current month, add an overall ₹100 limit and a ₹50 limit for the QA expense category. Create or edit its expense through ₹40, ₹50 and ₹60. Compare both scopes. Archive the category budget, try adding its occupied slot, restore the existing budget, and switch to a past month. | The category budget shows 80% warning, reached at 100%, then overspent. The overall budget follows the same expense separately and limits are never added. Archived slots remain occupied and can be explicitly restored when eligible. Past limits are read-only. Spending indicators never block a transaction. |
| TC-12 — Financial reports | Open Reports and switch Day, Week, Month, Year and a custom range. Compare all accounts with one account. Include archived history from TC-06 and an opening balance date within a selected period. Open the linked History. | Week starts on Monday. Each range matches the shown local dates and drill-down. Opening capital is separate from income. For each view, opening balance plus capital and income minus expenses plus incoming minus outgoing transfers equals closing balance. All-account internal transfers cancel. |
| TC-13 — Spending analytics | Use the same month and category from TC-11 and TC-12. Compare spending distribution, trend, previous period, budget comparison and savings. Drill down the expense category. Switch to a range with no matching ordinary entries. | Exact chart amounts and budget progress match the report and History. The linked History retains category, expense type and dates. Zero values show an unfilled or neutral track and a readable amount. Savings and spending trends remain separate from Tasks Insights. |
| TC-14 — Virtual savings lifecycle | Add a goal with a positive target and optional future date. Record a contribution above target, a release, a valid correction and a correction that would make the total negative. Edit the target, archive the goal, and read its history. | Progress can exceed target with zero remaining. Negative resulting totals are rejected. Contributions remain readable after archive and the goal becomes read-only. Check the wording under Virtual allocations and verify balances, budgets and reports remain unchanged. |
| TC-15 — Accessibility and layout | Revisit a transaction form, the transfer form and the savings form with their keyboards open. Verify Finance controls and a chart drill-down using TalkBack, 2× text, both themes, portrait and short landscape, and both gesture and three-button navigation. Include a long account, category or goal name. | Controls are labeled, fit around insets, and remain reachable or scrollable. Errors and Save are visible. Direction and chart meaning can be read without relying on color. |
| TC-16 — App-wide regression | Open Home, Tasks, Insights and More. Create and complete a QA task. Compare its Home and Insights state and verify it survives a relaunch. Check offline status and the return to connectivity with disposable data. | Home and Insights agree with Tasks. Navigation and local persistence work. Isolated Task synchronization resumes when its authorized test environment is available. Record external synchronization separately if unavailable. |
| TC-17 — Online cold startup | If measurement tools are available, force-stop the candidate. On the same device and dataset, collect five launches with network available and report median and slowest time to the first usable workspace. | Record the dataset, method and each timing. Workspace opens and input is usable. If measurement is unavailable, keep the quantitative timing pending. |
| TC-18 — Offline cold startup | Repeat the five-launch method offline with the same device and dataset. Verify the signed-in local workspace. | Workspace launches from local data and accepts input. Record offline measurements separately or keep timing pending. |
| TC-19 — Navigation memory | After warming Finance and Analytics, record process PSS. Repeat Accounts → Categories → Search → Back 15 times. Return and wait 15 seconds before recording PSS. Repeat the measurement for Finance → Analytics → Back and record both sets of readings separately. | Report both readings and the measurement method. Record functional responsiveness separately if quantitative profiling is unavailable. The 9.15 memory measurement remains pending until device metrics are reported. |

## Mapping prior pending cases

| Source | New case |
|---|---|
| [9.17 TC-01 to TC-04](QA_ANDROID_9_17.md) | TC-01 to TC-04 respectively |
| 9.17 TC-05 and TC-08 | TC-05 |
| 9.17 TC-06 and TC-07 | TC-06 and TC-07 respectively |
| 9.17 TC-09 | TC-08 |
| 9.17 TC-10 | TC-09 and TC-15 |
| [9.18 TC-01 to TC-08](QA_ANDROID_9_18.md) | TC-01 to TC-08 respectively |
| 9.18 TC-09 | TC-09 and TC-15 |
| [Deferred 9.15 startup and memory measurements](ROADMAP.md#future-application-performance-audit) | TC-17, TC-18 and TC-19 |

Host fixtures verify concurrency, stale writes, dependent historical rows, rollback, rejected legacy future-date restoration, post-commit read recovery and exact migration references. The previous 9.15 and 9.16 APK device checksum outcomes remain unverified. Enter device results here before closing 9.24.04.

## Automatic tracking pilot — physical cases pending (2026-12-21)

The review-only pilot (AT-02–05/07–09) is host-verified only; see the [pilot status](AUTOMATIC_TRANSACTION_DETECTION.md#pilot-implementation-status--2026-12-21-host-verified). No pilot APK exists yet — device builds require the compatible QA signing identity (NG-132 blocker) first. Record device model, Android version, navigation mode, theme, text scale and each result below against the eventual registered candidate. Never carry results forward to another build.

| Case | Exercise | Acceptance |
|---|---|---|
| AT-P1 Consent and access | Open Finance tools → Automatic tracking before granting access. Attempt activation without consent, then grant via Settings, then revoke in Settings and resume the app. | No Settings launch before disclosure; activation blocked without consent; after revocation the pilot stops and intake is impossible; sign-out clears the inbox. |
| AT-P2 Source filtering | With detection active for one source, post notifications from a non-allowlisted app and from the selected source. Force a redacted (Android 15+) and an ongoing/group notification. | Only the selected source's qualified templates enter the inbox; everything else is dropped unread; redacted/ongoing items never appear. |
| AT-P3 Parsing on device | Receive real completed sent/received (or debited/credited) alerts for each qualified source in order: PhonePe, Google Pay India, YONO SBI. Capture sanitized amount/direction/masked-account/reference evidence. | Amount, direction, masked account, reference and time match the bank app; ambiguous, pending, failed, OTP or promotional alerts never enter. A source stays unqualified until its own sanitized evidence is recorded. |
| AT-P4 Mapping and duplicates | Map an alert suffix to two different active accounts across sessions; present two identical payments and an updated notification. | Missing/ambiguous/archived mappings go to review; one mapping per masked suffix; updated notifications deduplicate; distinct equal payments stay separate. |
| AT-P5 Review actions | Compare Finance history for a mapped alert, link a recorded entry, ignore and clear the inbox. | Comparison is read-only; recorded requires account + selected entry; clearing removes all transient state; no ledger row is ever written by the pilot. |
| AT-P6 Lifecycle | Background the app with detection active, lock the screen, restart the process, switch users A→B→A. | Intake only while the same session is live; process restart starts detached; user B never sees user A's inbox; stale callbacks cannot publish. |
| AT-P7 Layout and accessibility | Run the pilot screen at 320px width, 2× text, both themes, TalkBack, keyboard and both navigation modes. | Controls reachable and labeled; no overflow; states readable without color; synthetic preview works without OS access. |

## AT-06 durable recording — physical cases pending (2026-12-22)

The durable review inbox / recording feature (AT-06 sub-steps 1–6, checkpoints through `0fc3189`) is host-verified only; the consolidated host gate (criterion 15) ran in sub-step 7. Criterion 16 (physical gate) is fully PENDING and is recorded here. These cases extend the pilot cases above: the durable surface stays disabled by default and has no production activation path, so every case below runs only under the preconditions. Host fixtures, the two-JVM delivery-identity replay and the Dart interop suite are NOT substitutes for any case here; no physical result may be inferred from host evidence, and no physical pass is recorded in any host document.

Preconditions (all mandatory before any AT-D case may run):

1. A registered QA build signed with the NG-132-compatible signing identity (the signer blocker must be resolved first; step 9.24.04 stays open until then).
2. Owner-supplied, owner-verified publisher certificate digests configured as the `BuildConfig.AT_CERT_*` pins for exactly the sources under trial. Pins are empty today and the listener fails closed; no case may run with empty pins, and no pin may be filled from anything other than owner-verified digests.
3. Explicit owner enablement of durable recording for the trial session (the feature gate defaults to false; enabling it is a per-build, per-session owner action, never automatic).
4. Session-memory consent granted in-app during the trial session; notification access granted through the OS disclosure flow only after the in-app disclosure.
5. Sanitized evidence only: record amounts, directions, masked accounts, references and times; never raw notification payloads, keys, tags, full notification text, full account numbers or any credential material.
6. The installed database migrates v11 → v12 on first open of the QA build (criterion 1 physical residual): confirm the ledger, opening balances and manual entries are intact after the upgrade, and that the review structures start empty.
7. Record device model, Android version, navigation mode, theme, text scale and the build checksum for every result. Never carry results forward to another build.

| Case | Exercise | Acceptance |
|---|---|---|
| AT-D1 Ordered real-delivery trials | With pins configured and durable recording enabled, receive real completed alerts for each qualified source strictly in order: PhonePe, then Google Pay India, then YONO SBI. Include a re-post/update of one notification per source and one reused-key scenario if the publisher produces one. Capture sanitized evidence per proposal §6.1/§10. | Only pinned, allowlisted sources admit; each source's amounts, direction, masked account, reference and time match the bank app; re-posted notifications deduplicate to one reviewable row; reused keys yield two independently reviewable rows and never overwrite a recorded original; a source stays UNQUALIFIED until its own sanitized evidence is recorded here. Ambiguous, pending, failed, OTP or promotional alerts never enter. |
| AT-D2 Durable lifecycle and listener reconnection | With detection active, background the app, lock the screen, force-stop the process, restart, and switch users A→B→A. Compare the durable inbox and ledger across each step. | Committed recordings survive process death and restart with no duplicate rows (delivery identity is stable); after restart the listener reattaches only under the same live session; user B never sees user A's durable inbox; stale callbacks cannot publish; sign-out and uninstall behavior match the per-user file scoping. |
| AT-D3 Process death mid-recording | Begin a recording confirmation and kill the process during the write (repeat across ordinary, refund and transfer flows). | No torn states: a killed recording leaves either the full commit or nothing — never a ledger row without its inbox link and never a recorded row without its ledger entry; the next confirmation of the same alert commits cleanly; balances and summaries stay consistent. |
| AT-D4 Battery and intake overhead | Run a day with detection active (durable recording on) versus detection inactive; observe battery stats and listener behavior. | Intake is system edge-triggered only — no polling, no timers while intake is inactive; battery impact equals the current pilot baseline; no wakelocks or foreground service appear. |
| AT-D5 Recording surface layout and accessibility | Run the durable inbox screen, the recording confirmation sheet (all five flows including refund original selection) and the settings/consent/privacy sheet at 320px width, 2× text, both themes, TalkBack, keyboard open, display cutout and both navigation modes. | Controls reachable and labeled; primary actions remain reachable with the keyboard open; sheets scroll when short; no overflow; validation, loading, empty, error and success states readable without color; the "Detected — not verified as settled" wording and correction labels read correctly under TalkBack; financial-impact preview never shows unavailable values as genuine zero. |
| AT-D6 Backup and restore verification (Option A condition) | On API 24 (min SDK, auto-backup) and API 31+ (device-transfer rules), complete a backup of the app data including the per-user database, then restore onto a fresh installation and reopen. | Per proposal §0.1 item 1 and §12.3: Option A accepts inclusion of the review tables in the platform backup; verify and record the ACTUAL backup/restore behavior (including whether review rows and tombstones survive) before any production release; existing Finance backup behavior is preserved exactly; the restore path re-validates schema v12 and session isolation. This is a production-gate item, not a blocker for the QA trial. |
| AT-D7 Retention and tombstone timeline (optional confirmation) | With a controlled or accelerated timeline in the QA build, observe the 30-day unresolved expiry, the 90-day recorded-evidence expiry with tombstone, post-tombstone admission, and the 120-day tombstone TTL sweep. | Boundaries match the host-verified policy (inclusive ages; sweeps bounded); a post-tombstone redelivery yields a duplicate row that is never recordable without explicit re-review; ledger totals are unchanged by every purge variant. Host repository tests already pin the arithmetic; this case only confirms device-timeline behavior. |
