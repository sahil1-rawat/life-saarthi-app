# Life Saarthi • future module roadmap

**2026-12-18 · Planning only · FM-01–15 proposed.** [Product register](PRODUCT_ROADMAP_2027.md) · [Project roadmap](ROADMAP.md) · [Decision register](DECISIONS.md) · [Android gate](QA_ANDROID_9_24.md)

The owner approved the permanent 145-item roadmap and coordinated light/dark direction. Implementation authorization covers only the first slice (Home cleanup and shortcuts NG-017/023a, Finance empty and archive states NG-081/086, task cards and details NG-033/051, related reusable components, NG-131/132 verification). Remaining 9.24.04 Android cases move to that combined release gate. Keep 9.24.04 open, retain all defect evidence, and record no physical passes. Cash UI stays deferred. The subsequent FM planning request leaves the slice first in queue, with no source edits started.

The FM identifiers expand existing proposals. They never renumber NG, M or 9.x work. For each FM entry, **.1** identifies the MVP and **.2** the advanced scope. FM-04 uses **.A**, **.B** and **.C** instead. Numbers are permanent, independent of delivery order. An accepted roadmap would authorize sequencing only.

**Owner priority · 2026-12-21.** Complete the approved Home, Finance and Tasks slice and combined physical gate, including outstanding 9.24.04 cases. [Automatic financial transaction detection, AT-01–09](AUTOMATIC_TRANSACTION_DETECTION.md) takes first priority after that gate, followed by 9.30-B UPI feasibility and the other future modules. The owner approved AT-01 and the review-only Android pilot (AT-02 through AT-05 and applicable AT-07 through AT-09) after the approved batch and combined physical QA gate. Qualify PhonePe first, Google Pay India second and YONO SBI third through consented physical Android trials using sanitized evidence. Use synthetic fixtures and transient local review. No raw sensitive payload storage, automatic posting, SMS ingestion or migration. After pilot verification, present one consolidated AT-06 durable inbox and recording proposal.

## What to build first, if approved later

| Milestone | Order and priority | Deliverable and dependency | Exit decision |
|---|---|---|---|
| Current | Approved first slice, high | Complete the recorded scope and combine old and new physical cases on one verified build. | Owner records results. No FM work is part of this release. |
| 9.30-B | FM-04, after automatic transaction detection | [UPI role and access review](UPI_MILESTONE_9_30_B.md) ahead of FM-M1–M6. | Separate decisions on handoff, reconciliation, processing and ingestion. |
| FM-M1 | FM-06.1 → FM-01.1, high | Demonstrate restart-safe Focus, then habit tracking. Use existing session and task IDs. Start each through a single More entry. | Review the two local data contracts separately. Validate restart, clock changes and account switching. |
| FM-M2 | FM-07.1 → FM-02.1, high | Compose a read-only agenda before creating events. Add plain notes once draft recovery and retention are defined. | Prove bounded reads, recovery and link isolation. |
| FM-M3 | FM-15.1 → FM-09.1 → FM-10.1, medium | Add discovery when three destinations work, then optional spiritual and trip workflows using existing components. | Verify opt-in visibility and broken-link behavior. |
| FM-M4 | FM-05.1 → FM-08.1 → FM-13.1 → FM-03.1, medium | Review media rights, private storage and health access separately. Each can be skipped without blocking the others. | Require platform prototypes with disposable data, device evidence and rights/privacy sign-off. |
| FM-M5 | FM-11.1 → FM-12.1, conditional | Start with manual records. Review accounting and payment boundaries before connecting money flows. | Reconcile fixtures to the unchanged Finance ledger. UPI follows the separate 9.30-B decision gates. |
| FM-M6 | FM-14.1, low | Evaluate rules-based input only after stable typed commands and access controls. | No provider, remote model or autonomous action by default. |

**Suggested portfolio demonstration after UPI feasibility** — finish a focus session linked to a task, log a reading habit and see both sources in their own reports. Add a planner once both work independently. FM-M1 is approximately 23–35 developer days. FM-M2 adds 17–27 days. Do not attempt all 15 in one release.

Estimates below are ranges for one developer including feature tests and an initial device pass, in working days. Advanced ranges are incremental. Reserve 2–4 days per candidate for consolidated regression and physical QA plus any defect fixes. Review, store enrollment, provider wait time, hardware and legal work are excluded. A **study** estimates investigation only. Discovery dates remain unset pending approval. No platform capability or service price is guaranteed.

## Repository evidence and shared contracts

Inspected source c3ab6e9 and evidence 6acdee5. Flutter features are auth, dashboard, tasks, finance, insights and more. Existing [dependencies](../life_saarthi_app/pubspec.yaml) include Riverpod, sqflite, UUID, intl and Firebase. No dedicated health, playback, encrypted-vault, notifications or inference package was identified there. The main Android manifest declares Internet. Check merged manifests before any later permission review. The recorded APK targets Android 36 with minimum 24. The iOS project declares 13.0. Neither proves API availability or device support.

These defaults apply to **every** module unless explicitly restricted below.

- **Session and storage.** [UserSession](../life_saarthi_app/lib/core/session/user_session.dart) owns its ProviderContainer and databaseProvider. Use feature repositories, typed immutable models, pure calculations and screen-scoped projections. All SQLite work goes through [DatabaseService.runOperation](../life_saarthi_app/lib/core/services/database_service.dart). Drain accepted writes, reject new work on close and drop stale callbacks. Dispose streams, timers, file handles, searches and caches. Resolve IDs again inside the active session before navigation. No cross-user fallback.
- **Migration review.** Names below describe candidate entities only. Keep v11 intact. Before each approved addition propose keys, references, unique constraints, per-user indexes, retention, schema version and upgrade path. Preserve historical records with archive or explicit unlink. Exercise fresh install, populated v11 and supported older upgrades, interrupted transactions, rollback on failure and reopen. Never assume an older binary can safely open a newer schema. No speculative shared tables.
- **Offline and cost.** Default local reads and writes only, no new sync, permissions, background execution, vendor dependency or recurring service charge. Existing Tasks alone retain their existing outbox, revisions, security rules, retry and conflict handling. A link never syncs private module data into a task. No extra Firestore listeners or Finance upload. Network, cloud recovery, native bridges, packages and recurring costs need approval individually.
- **Time and performance.** Use injected TimeService, UTC instants, explicit local day keys and defined time-zone policy. Compute visible ranges in bounded indexed queries. Invalidate only affected ranges after commit. Keep previous data only for the same user and scope, label pending reads, and distinguish missing data from zero. Avoid per-row lookups, polling, extra startup work and hidden-tab timers. Measure reads and frames before optimizing.
- **Privacy.** Treat per-user databases as isolation, with encryption a separate requirement. Exclude sensitive payloads from logs, navigation arguments beyond IDs, notifications, search, widgets, screenshots in QA and backups by default. AppLogger diagnostics use redacted error classes. For private features require a reviewed key store, authenticated encryption, device-lock behavior, backup exclusions, key loss and deletion tests before collecting data. Biometrics can gate key access only after NG-113 review.
- **Verification.** Listed D10 levels cover proposed implementation. Documentation alone requires scope, references and whitespace checks. L1 focused UI, L2 affected and dependent suites, L3 full app regression for data changes, infrastructure, auth, permissions with security impact, sync, money and releases. Include analysis, format and whitespace for code changes. Test two users, offline restart, late responses, denied access, controller cleanup and duplicate actions. Run real SQLite fixtures when data changes. At each authorized release run the full host gate including applicable Firestore, Python and performance checks, verify one APK, then one physical checklist. Record Android and iOS results separately. Unsupported or unmeasured cases stay pending.

## Navigation and interface proposal

Keep **Home · Tasks · Finance · Insights · More**. More opens a searchable module directory grouped into Plan (Focus, Habits, Planner), Personal (Notes, Diary, Spiritual, Documents), Activity (Walking, Audio, Trips) and Money (Bills, Investments). Payment handoff belongs inside Finance after review. Assistant is an optional action. Hide unavailable destinations. Start with a small static list and add directory search only when useful.

Use the session navigator, lazy route creation, Back to origin, and typed references to a module and record ID. Return a safe unavailable state for missing, hidden or archived destinations. Never keep every module alive in the shell. Home can show two user-selected summaries after NG-030 approval. Insights can display explicitly scoped data only. Keep private modules excluded until unlocked and individually authorized. Use the [approved theme roles](PRODUCT_ROADMAP_2027.md), 48 dp controls, labeled alternatives, 2× text, inset-safe sheets and responsive two-pane layouts where appropriate.

## Module contracts

### FM-01 · Habit Tracker · NG-133, 046–047

**Story and reuse.** I can track ten pages daily without creating recurring tasks. Reuse task date presentation and Insights charts. A habit observation is distinct from task completion.

**.1 MVP · L3 · 13–20 days.** Create, edit and archive daily or selected-weekday habits. Today shows a check or quantity, units and remaining target. Persist habit, effective-dated schedule and observations with unique operation IDs and an index by habit/day. A retry must not increment twice. A target change applies prospectively. Archive removes future prompts and preserves the calendar.

**.2 Advanced · L3 · 10–18 days.** Weekly quotas and custom schedules, groups, categories, morning/evening routines, water, meditation and exercise templates, opt-in reminders, reports and Home/Insights summaries. Store integer quantities in a chosen unit. No sensor dependency or prescribed health targets. Keep wellness labels out of notifications by default.

**Acceptance and gates.** Automated tests cover 6 + 4 pages, corrected entries, unplanned days, streak boundaries and schedule edits. Consistency uses completed eligible periods divided by elapsed eligible periods, with no ratio for none. Physical tests cover midnight, travel, offline restart and archive. Approve weekly windows, exceptions, backdating, timezone, quantities and notification policy.

### FM-02 · Smart Notes · NG-134, 143

**Story and reuse.** I can capture a checklist offline and recover unsaved work. Reuse existing form validation, discard handling and task navigation. Checklist ticks stay in Notes.

**.1 MVP · L3 · 12–19 days.** Plain text, checklist rows, folders, pin/favorite, title/body search, sorting, archive, recycle bin and restore. Candidate note, ordered item and draft records use revision checks, bounded local autosave and a flush on navigation. Surface unsaved status, recover the latest committed draft and never overwrite a newer edit. Use paged literal search first. No perpetual save timer.

**.2 Advanced · L3 · 15–30 days.** Versioned rich text with safe paste, tags/categories, task/goal links, optional picker-selected images via FM-13, export/backup assessment and protected notes using FM-08 controls. Private notes must never enter a plaintext index. Check editor license and document format portability first.

**Acceptance and gates.** Automated checks cover save races, trash/restore, malformed text, search escaping and logout mid-save. Physically test process death, keyboard rotation and low storage. Approve retention, irreversible purge confirmation, draft conflict resolution, encryption scope and attachment limits.

### FM-03 · Step Counter and Walking · NG-136

**Story and reuse.** I can see a dated step count with source and freshness, or learn why it is unavailable. Reuse date ranges and charts, keeping health records separate from habits.

**.1 MVP · L3 · 15–25 days after a 3–5 day device study.** One read-only source per user, device and reporting interval. Opt in explicitly on a shared phone. Show today, a personal goal, daily history, gaps and permission recovery. Store only permitted day totals with source, coverage and last refresh. Upsert aggregates instead of adding repeated snapshots. For a cumulative counter keep an epoch baseline, detect decreases/reboots and mark uncovered intervals unknown. Never assign a multi-day delta entirely to today.

**.2 Advanced · L3 · 12–24 days.** Weekly and monthly trends, walking streaks and optional Home/Insights tiles. Source switches replace overlapping windows only after confirmation. Distance and active time require supported measurements or a separately labeled, documented estimate. No GPS, continuous sensor sampling or accuracy guarantee. Never combine phone counts with a health-store total for the same interval.

**Platform and gates.** On Android check [step sensor availability and activity recognition](https://developer.android.com/develop/sensors-and-location/sensors/sensors_motion). Prefer [Health Connect aggregate reads](https://developer.android.com/health-and-fitness/health-connect/aggregate-data) when supported and authorized. On iOS evaluate [CMPedometer](https://developer.apple.com/documentation/coremotion/cmpedometer) and, separately, [HealthKit read access](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data). Treat absent samples as unavailable where denial cannot be distinguished. Start with foreground reads on demand. Review platform declarations, store eligibility, historic access, encrypted retention and any background right separately. No mandatory hosted service.

**Acceptance.** Automated fixtures cover repeated snapshots, missed midnight, overlapping sources, revoked access and two app users sharing one sensor. Physically test supported and unsupported Android/iOS hardware, permission denial, reboot, battery impact and gaps after termination. Require approval for source, consent wording, data deletion and health-store linkage.

### FM-04 · UPI and Finance · NG-145, 9.30-B

Follows automatic transaction detection. [9.30-B](UPI_MILESTONE_9_30_B.md) refines the preliminary A/B/C scope, estimates and access restrictions below. Its twenty items govern planning.

**Story and reuse.** I want a convenient way to pay and later record the correct entry exactly once. Preserve MoneyUtils, integer paise, local-date checks, historical references and existing active-account selection. External app choice does not prove which bank account funded a payment. Never collect PINs, payment credentials or SMS. Keep raw callbacks and payment details out of logs.

**.A Handoff MVP · L3 · 8–15 days after feasibility approval.** Choose an active bookkeeping account, validated positive amount, intended recipient and optional note. Preview precisely what leaves the app. Only after explicit confirmation launch a supported payment app through a reviewed platform adapter. Offer a manual fallback if absent, offline or canceled. A launch, timeout, return URI or success message is unverified. Let the user check the real outcome independently, reconfirm the actual funding account and open the normal prefilled Finance form. Only its explicit Save may write. Never label a self-report bank verified. No schema needed for an in-memory draft. Discard on logout. A durable attempt or idempotency link requires its own migration review.

**.B Import · L3 · 18–30 days.** Start with one documented, user-selected statement format, parsed locally with size and row limits. Preview rejected rows, debit/credit direction, transfers, refunds, account mapping and categories. Compare scoped stable bank IDs where available and flag probable matches by date, signed amount and normalized description. Equal amounts alone never prove duplication. Require explicit per-row or batch confirmation. Propose import provenance and unique source keys linked to existing transactions. Recheck before atomic commit, never retain raw statements unnecessarily. No SMS, screen scraping or silent categorization.

**.C Official integration · L3 · 5–10 day study only.** Determine whether this is consumer handoff, merchant acceptance or regulated participation before choosing a partner. Verify onboarding, supported platforms, contracts, security audit, settlement, reversals, disputes, retention and jurisdiction with provider and qualified counsel. Obtain written setup, platform, per-event, tax, support, compliance and backend hosting quotes. [Provider pricing](https://razorpay.com/pricing/) is an example, not a project quote. Review [NPCI UPI guidance](https://www.npci.org.in/what-we-do/upi/faqs), [RBI payment aggregator directions](https://www.rbi.org.in/Scripts/NotificationPreVersion.aspx?Histid=361&id=12896) for applicability and [Google Pay India prerequisites](https://developers.google.com/pay/india/api/android/overview). Merchant documentation does not authorize arbitrary personal transfers. Require server-side provider confirmation bound to order, amount, currency and recipient, signed-event validation, idempotent replay handling and reconciliation of pending, failed and reversed outcomes. Keep secrets off the client. No client-led automatic posting.

**Acceptance and gates.** Independently approve A, B and C, including recipient validation, provider eligibility, import provenance, reconciliation and any backend contract. Automated tests cover forged returns, duplicate callbacks, wrong amounts, reimport, rollback and closed sessions. Physical checks use approved sandbox fixtures, missing apps, cancellation, network loss and app switching. Live payments are outside QA scope.

### FM-05 · Music and Focus Audio · FM-06, FM-09

**Story and reuse.** I can play a selected local focus track offline, stop after a duration and keep my library private. Reuse session lifecycle and Focus controls.

**.1 MVP · L3 · 10–17 days.** Use the system file picker for individual audio files. Keep per-user references, playlist order and favorites in SQLite. Show missing access and allow relinking. Skip inaccessible or cloud-only files offline. Start foreground-only with play/pause, seek, interruptions and sleep deadline. Stop and release player, metadata and handles on sign-out. Review codec coverage and plugin license versus native adapter cost.

**.2 Advanced · L3 · 10–20 days.** Opt-in background playback, lock-screen commands, focus/meditation playlists and licensed ambient rain or nature clips. Evaluate [Android document access](https://developer.android.com/training/data-storage/shared/documents-files) and [Media3 session service](https://developer.android.com/media/media3/session/background-playback) with playback service declarations. On iOS evaluate picker-scoped file access, [audio session and playback mode](https://developer.apple.com/documentation/avfoundation/configuring-your-app-for-media-playback) and [remote controls](https://developer.apple.com/documentation/mediaplayer/mpremotecommandcenter). External music links open the provider’s app under its terms. No scraping, downloads from streaming services or expectation of free API access.

**Rights, acceptance and gates.** Prefer user-selected local files with no catalog fee. For bundled recordings verify both recording and underlying work. Keep origin, author, rights evidence, license version, changes and attribution. Prefer original or verified [CC0](https://creativecommons.org/public-domain/) assets, consider [CC BY](https://creativecommons.org/share-your-work/cclicenses/) with attribution, exclude unclear, noncommercial and no-derivatives content by default. Budget app size and distribution. Approve rights, playback mode and permissions. Test queue, invalid handles, deadline and session disposal automatically. Physically test calls, Bluetooth disconnect, screen lock, revoked access and power use on both platforms.

### FM-06 · Focus and Productivity · NG-028, 050

**Story and reuse.** I can focus on an existing task without changing its status. Reuse TimeService, task links, Riverpod and local statistics presentation.

**.1 MVP · L3 · 10–15 days.** Pomodoro presets and custom work/break intervals with start, pause, resume, cancel and finish. Persist a single active state per user, optional task ID, interval type, start, remaining duration at pause, deadline and terminal outcome. Atomically transition once. Derive display from the deadline and tick only while visible. On restart validate elapsed time, detect clock anomalies, prompt on ambiguous recovery and never fabricate unattended rounds. Preserve history when a linked task disappears.

**.2 Advanced · L2 for views, L3 for new persistence or delivery · 5–10 days.** Daily/weekly totals, goals, FM-05 audio and optional end reminders. Exclude breaks and paused time. Do not rely on a continuously running process.

**Acceptance and gates.** Fake-clock tests cover rapid taps, pause at deadline, late events, midnight and backward changes. Physical tests cover kill/restart, lock, navigation and logout. Approve completion credit, partial sessions, day splitting and reminder semantics.

### FM-07 · Unified Calendar and Daily Planner · NG-036, 135

**Story and reuse.** I can see one agenda without copying tasks or habits. Extend the proposed task calendar with typed source links and consistent local date grouping.

**.1 MVP · L2 · 5–8 days.** Read-only day/week/month, today’s agenda, upcoming deadlines, morning plan, evening review and weekly review from existing due dates and available FM-01 occurrences. Bound reads to visible ranges, distinguish all-day items and expose undated tasks separately. No new schema for projections. Editing opens the original module.

**.2 Advanced · L3 · 12–22 days.** Local planned events, time blocks, milestones and reminder references need approved records and conflict rules. Review optional device-calendar handoff before requesting read/write access. No silent imports or bidirectional sync. Never expose private diaries through the agenda.

**Acceptance and gates.** Check leap dates, local boundaries, overlaps, source deletion, repeated IDs across modules and partial failures automatically. Test large text, tablet panes, rapid month paging and revoked external access physically. Approve week start, time zones, event ownership and calendar permissions.

### FM-08 · Personal Diary and Wellness · NG-134, 113

**Story and reuse.** I can reflect privately without seeing personal text on shared surfaces. Reuse editor layout, calendar and draft UX, with a separate protected repository.

**.1 MVP · L3 · 15–25 days after privacy review.** Daily journal, optional mood, gratitude and reflection fields, local calendar and unlock/lock screens. Encrypt content, tags and drafts. Minimize date metadata, use opaque IDs, no plaintext FTS or crash attachments. Keep keys scoped by user in a reviewed platform-backed design. Lock on background/session change and purge decrypted state. No backup until recovery is defined.

**.2 Advanced · L3 · 8–15 days.** Local prompts, tags, unlocked search and opt-in descriptive trends only for recorded days. No inferred moods, diagnosis or remote analysis.

**Acceptance and gates.** Test incorrect keys, tamper, lost keys, interrupted writes, missing-day trends and absence of plaintext in storage/logs. Physically inspect recents, background lock, accessibility, offline recovery and user switching. Approve key custody, fallback, retention, screenshot policy and recovery before storage.

### FM-09 · Spiritual Wellness · FM-01, 02, 05, 06

**Story and reuse.** If I opt in, I can track a personal practice without adding a new tab. Reuse daily Gita content where licensed, quantity habits, focused intervals and private notes.

**.1 MVP · L3 · 5–9 days after FM-01.** Naam-jap counter with correction, daily targets, meditation preset and spiritual habit history. Reuse quantity observations, avoid a second streak engine. Review private opt-in storage and visibility. No religious data on Home by default.

**.2 Advanced · L3 · 6–12 days.** Prayer and reading reminders, reading bookmarks keyed by edition/chapter/verse, protected reflections and selected devotional files. Add bookmark storage only after reviewing edition identity and text/audio rights. Never infer reading progress from a displayed quote.

**Acceptance and gates.** Test rapid counts, correction, midnight and hidden state. Physically check screen-reader counting, restart and lock-screen privacy. Approve visibility, consent, reminder wording and content licenses.

### FM-10 · Trip Planner · NG-137, 142

**Story and reuse.** I can follow a day plan without connectivity. Reuse planner dates, Notes checklists, task links and Finance history.

**.1 MVP · L3 · 10–17 days.** Persist trip, dates, destinations, ordered itinerary, packing state and optional accommodation/transport notes. Provide an offline day view, upcoming task links and completion summary. Preserve links when dates move. No location permission. Avoid storing identity documents or booking secrets.

**.2 Advanced · L3 · 10–18 days.** Add reminders, planned budget and explicit transaction links after approving one-to-many allocation rules. Count eligible linked ledger entries once and handle edits, refunds and deletion. Preserve planned amounts separately. AI itineraries depend on FM-14. Maps, travel data and booking require separate licensing, location, network, pricing and cancellation studies.

**Acceptance and gates.** Test travel-day boundaries, moving an itinerary, revoked references and linked totals. Physically verify airplane mode, timezone changes and large itineraries. Approve destination time policy, sensitive fields, currency and expense attribution.

### FM-11 · Bills and Subscriptions · NG-026, 138–139

**Story and reuse.** I can see commitments without inflating spending. Reuse FinanceDateUtils, MoneyUtils, Planner and existing transaction lookup.

**.1 MVP · L3 · 12–20 days.** Templates for recurring bills, mobile recharge, streaming, insurance renewals and EMI due dates. Persist amount in integer paise, frequency, effective dates and overrides keyed to a unique occurrence. Generate upcoming dates in bounded windows. Show due, skipped and user-confirmed paid states, monthly planned totals and manual history. Keep unknown amounts separate. No auto-debit, loan amortization or ledger creation.

**.2 Advanced · L3 · 8–14 days.** Opt-in reminders and explicit links to existing eligible transactions. Detect conflicts on reused links and flag reversals for review. Separate paid evidence from projected expenses. Never adjust balances on a reminder or manual confirmation.

**Acceptance and gates.** Test month end, leap day, changed amount, cancellation, double confirmation, partial payment and deleted links. Physically verify restart, denied reminders, privacy and offline confirmation. Approve recurrence, paid/partial semantics and link cardinality before implementation.

### FM-12 · Investment and Savings Tracker · NG-138

**Story and reuse.** I can record investments manually without distorting ordinary expense or savings totals. Reuse money formatting and period calculations. Existing savings goals and allocations retain their own meaning.

**.1 MVP · L3 · 15–25 days after accounting review.** Candidate instrument, dated contribution, valuation and maturity records support SIP plans, fixed and recurring deposits, Post Office products and PPF. Record actual contributions separately from scheduled amounts and latest user valuations. Use signed, bounded integer paise for INR values and explicit source/as-of dates. Keep missing valuations unknown. No automatic balance, income or expense effects.

**.2 Advanced · L3 · 15–30 days.** Maturity reminders, investment goals, allocation, historical snapshots and an opt-in net-worth view. Require approved valuation precedence, liabilities, currencies, ownership, stale-price rules and overlap exclusions. Example: ₹1,000 contributed and a ₹1,100 valuation represent one ₹1,100 asset at that date. Never add the contribution again. Avoid showing net worth until required coverage is known. Do not invent past prices, returns or recommendations.

**Acceptance and gates.** Test exact arithmetic, overflow, corrections, duplicate contributions, stale valuations and unchanged ledger totals. Physically compare offline snapshots before and after edits. Approve accounting examples for transfers, redemption, fees, gains, tax and liabilities before linking to Finance. Price feeds would add licensing and service costs and are excluded.

### FM-13 · Personal Document Organizer · NG-143, 112

**Story and reuse.** I can locate a warranty or expiry date without uploading an identity file. Reuse task reminders, private storage review and typed links to trips, tasks and notes.

**.1 MVP · L3 · 8–14 days.** Metadata-only references with a user alias, category, optional expiry/warranty date and private search. Store minimal scoped reference metadata, no document numbers, scans or broad storage grants. Keep titles out of Home, logs and notification previews. No automated file discovery.

**.2 Advanced · L3 · 12–24 days.** Evaluate picker-selected references versus encrypted copies, persistent access, quotas, revocation, safe preview, orphan cleanup, expiry reminders and encrypted export/recovery. Keep blobs out of routine row queries. Stage and validate attachments before committing references. Remove temporary decrypted files on exit.

**Acceptance and gates.** Test traversal attempts, unsupported types, quota exhaustion, broken references and export integrity. Physically remove files, revoke access, switch user and test restore on a disposable device. Approve metadata sensitivity, keys, backup exclusions and secure deletion limitations.

### FM-14 · AI Personal Assistant · NG-140–142

**Story and reuse.** I can review an interpreted request before it changes my records. Reuse existing typed forms and validators. Models never receive repository, payment or unrestricted database access.

**.1 MVP · L2 · 8–14 days for local parsing only.** A deterministic grammar extracts a task or search filter into a visible draft with editable dates, source text and ambiguity prompts. A manual form always works offline. No model or external inference required. Start with task fields and allowlisted search. Reject instructions embedded in retrieved notes.

**.2 Advanced · L3 · 5–10 day model study before estimation.** Natural-language expense drafts, habit suggestions, daily planning, trip conversations, note organization, authorized summaries, observations and semantic search. Limit retrieval by session, module, explicit user choice and unlock state. Show supporting local records for claims. Finance amounts come from deterministic code. Require explicit preview and confirmation for every financial or destructive action, revalidate against current state and route through existing controls. Never generate a payment instruction from untrusted text.

| Option | Trade-off and decision |
|---|---|
| Local rules | No provider charge. Limited grammar. Ask for missing fields or open the original editor. |
| On-device model | Assess device RAM, storage, battery, latency, redistribution license, model updates and supported languages on representative hardware. Optional download requires consent. |
| Remote inference | A free tier can expire or throttle. Compare input/output charges, retrieval, hosting, egress and monitoring against a monthly cap. Require a protected broker, minimized payload, retention terms and per-request consent. Fall back locally on denial, offline state, timeout or exhausted budget. |

**Acceptance and gates.** Use synthetic labeled prompts to measure field accuracy, abstentions, unsupported claims, adversarial instructions and cross-user leaks. Require zero unconfirmed writes. Physically test low-memory devices, airplane mode and cancellation. Approve datasets, accuracy thresholds, providers, cost ceiling and retention separately. No external service in this plan.

### FM-15 · App-wide intelligent experience · NG-029–030, 103–113, 144

**Story and reuse.** I can find and create items without navigating fifteen tabs. Reuse AppShell, More, dashboard, existing quick actions and profile/session controls.

**.1 MVP · L2 · 8–13 days.** Directory, contextual quick-add sheet and typed links to enabled features, with current-user checks and accessible Back behavior. Start with read-only search over approved non-private sources using bounded existing adapters, explicit source selection and latest-request guards. No global table or new startup fetch. Limit unsupported sources to navigation links.

**.2 Advanced · L3 · 15–30 days plus platform studies.** Per-user Home order, daily/weekly summaries and display settings require a versioned preference and reset contract. Evaluate widgets using minimal, expiring redacted snapshots cleared on sign-out. One reminder coordinator would deduplicate module/item/occurrence identifiers, reschedule after supported restarts and cancel on logout. Review platform limits, exact timing and notification denial before use. Study biometric lock, encrypted versioned export, recovery rehearsal and conflict-safe import outside live data. Existing Task sync cannot restore other local modules.

**Acceptance and gates.** Test pending-search reversal, stale deep links, inaccessible sources, cache purge, repeated quick-add and isolated restore failure. Physically verify navigation, tablet layouts, TalkBack/VoiceOver, lock-screen redaction, reboot and account replacement. Approve searchable fields, customizations, reminder ownership, widget visibility, keys and restore scope. Cross-device hosting requires a separate cost and security contract.

## Consolidated owner decision

The owner placed automatic transaction detection ahead of UPI feasibility after the approved slice and physical gate. FM-M1 through FM-M6 remain subsequent proposals. No module implementation decision is implied.

Approval of this document grants no implementation, permissions, schema versions, sync changes, provider onboarding, spending, deployment or data collection. Before each selected module, group its open decisions above into one bounded design request. Require fresh platform, licensing, security and regulatory review before committing to integrations. Keep separate sign-offs for FM-04.A/B/C and private, health, notification, AI and backup boundaries.
