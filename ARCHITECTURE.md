# Core360 – System Architecture

Core360 is a personal operating system made of four connected modules – **LifeOS**, **FinTrack**, **CareerOS** and **DevDesk** – plus shared platform services (dashboard, recommendations, knowledge, assistant, automation, analytics, search, notifications, reports, sync, backup, security).

```
┌──────────────────────── Flutter app (Android first, iOS-ready) ─────────────────────────┐
│ features/  dashboard · life · finance · career · devdesk · knowledge · assistant · …    │
│   │  Riverpod providers (state)          GoRouter (navigation, auth/lock guards)        │
│ core/                                                                                   │
│   forms/      schema-driven editor used by every entity                                 │
│   domain/     calculators, insights, automation, analytics, knowledge graph, snapshots  │
│   db/         Drift + SQLite3MultipleCiphers (encrypted)  ─ LocalStore + Outbox         │
│   sync/       SyncEngine: push outbox → pull changes → conflict queue                   │
│   network/    Dio ApiClient (JWT, single-flight refresh)                                │
│   security/   PIN / biometric app lock, secure storage (Keystore)                       │
│   assistant/  local answers, optional language model     backup/  integrations/         │
│   notifications/ planner (pure) + local notification scheduler                          │
└───────────────────────────────────────────┬─────────────────────────────────────────────┘
                                            │ HTTPS · JSON · /api/v1
┌───────────────────────── ASP.NET Core 9 modular monolith ───────────────────────────────┐
│ Core360.Api            controllers, JWT auth, rate limiting, exception envelope, Swagger│
│ Core360.Application    EntityWriteService · SyncService · Auth · Finance · Dashboard ·  │
│                        Search · IntelligenceEngine · validators & cross-module hooks    │
│ Core360.Domain         entities (LifeOS / FinTrack / CareerOS / DevDesk), calculators   │
│ Core360.Infrastructure EF Core (PostgreSQL), JWT, migrations                            │
└───────────────────────────────────────────┬─────────────────────────────────────────────┘
                                            │
                                  PostgreSQL (129 tables)
```

## Key decisions

| Decision | Choice | Why |
|---|---|---|
| Backend shape | Modular monolith, 4 projects (Domain → Application → Infrastructure → Api) | Clear layers without microservice overhead (spec §3). |
| Entity pipeline | **One generic write path** (`EntityWriteService`) for all 124 user-owned entities, driven by `EntityRegistry` | Validation, ownership checks, versioning, soft delete and change feed are implemented once and apply to REST and sync alike. Entity-specific rules live in `IEntityValidator<T>` / `IEntityWriteHook<T>`. |
| Ids | Client-generated GUIDs | Records can be created offline without collisions (spec §13). |
| Money | `long` minor units (paise) everywhere – C#, SQL `bigint`, Dart `int` | No floating point in financial maths (spec §6.10). |
| Time | UTC in storage (`timestamptz`), `DateOnly` for calendar dates, `TimeOnly` for wall-clock shift times; presentation in the user's IANA zone (default `Asia/Kolkata`) | Correct overnight shifts and month boundaries. |
| Enums | Stored as strings | Readable data, safe to add values. Never compare enum order in SQL. |
| Mobile storage | Generic `records` table (JSON + indexed sort/search/parent columns) instead of one table per type | Mirrors the server registry, schema stays stable as entities evolve, sync is generic. Measured with 40,000 records (`test/large_data_test.dart`). |
| Local encryption | SQLite3MultipleCiphers via `sqlite3` build hooks, random 256-bit key in Android Keystore | Encryption of sensitive local data (spec §14). |
| Business logic on device | Dart mirrors of the C# calculators (`core/domain/calculators.dart`), covered by tests on both sides with identical expected values | Dashboards, balances, budgets and insights work fully offline. |
| Intelligence | Deterministic rules on both server (`Application/Intelligence`) and device (`core/domain/insights.dart`). Every insight carries an explanation; suggested actions need user approval | Spec §8. The assistant is separate and cannot change data by itself (see below). |

## Write pipeline (server)

`POST/PUT/DELETE /api/v1/{resource}` and `POST /api/v1/sync/push` both call `EntityWriteService.ExecuteAsync`:

1. **Idempotency** – a `mutationId` already present in `sync_changes` returns `duplicate`.
2. **Isolation** – the record is looked up ignoring query filters; an id owned by another user is rejected.
3. **Optimistic concurrency** – updates must carry the current `version`; mismatch → `conflict` with the server copy. Nothing is silently overwritten.
4. **Normalisation** – trim strings, lower-case tags.
5. **Generic validation** – required names, max lengths from the EF model, colour/URL formats, and **every foreign key must reference a live record of the same user**.
6. **Entity validators** – e.g. transfers need two distinct same-currency accounts and no category; budgets are expense-only; dependency cycles are rejected.
7. **Hooks** – cross-module side effects, e.g. application stage history, interview → LifeOS preparation task + reminder.
8. **Version++, timestamps, append to `sync_changes`** (server-assigned monotonic sequence), single `SaveChanges` transaction.

All queries are additionally scoped by a global EF query filter `UserId == currentUser`.

## Synchronisation protocol

* **Push** `POST /api/v1/sync/push` – ordered list of `{mutationId, entityType, entityId, operation, baseVersion, payload}`. Each result is `applied | duplicate | conflict | rejected`.
* **Pull** `GET /api/v1/sync/pull?cursor=N` – latest state of every record changed after cursor `N` (server sequence, not device clock), parents before children, paginated with `hasMore`.
* **Device** – `LocalStore.save` writes the record and an outbox mutation in one transaction (coalescing un-sent edits). `SyncEngine` pushes, then pulls; pulled rows never overwrite records with pending local edits. Conflicts and rejections stay in the outbox for the user (*Settings → Sync*: field-level diff, keep mine / keep server / discard). Failures back off exponentially (5 s → 5 min). Sync runs on launch, resume, 2 s after edits and every 5 min in the foreground.
* **Duplicate prevention** – GUID ids, idempotent mutation ids, deterministic UUIDv5 ids for generated records (recurring postings, salary → income) and a unique `(UserId, SourceType, SourceId)` index on transactions.

## Cross-module links

| Trigger | Effect |
|---|---|
| Interview scheduled (CareerOS) | Prep task (LifeOS, `kind=interviewPrep`) + reminder; application moves to *Interview scheduled*; insight with shift-free days and study-session suggestion |
| Job application stage change | `ApplicationStageChange` row → conversion analytics |
| Salary payout / bonus (CareerOS) | One-tap income transaction in FinTrack, linked by `SourceType=SalaryRecord` (cannot be duplicated) |
| Salary income recorded | Savings allocation insight with approve-to-create contribution |
| Budget threshold | Insight listing contributing categories |
| Shift timing change / night shift | Sleep & study adjustment insight |
| Shift created / moved / cancelled / deleted (LifeOS) | Routine blocks (sleep, meals, study, workout) regenerated for that shift and the off-day routine for affected dates; user-edited blocks untouched (server `RoutineShiftHook` ⇔ device `reconcileRoutineForShift`) |
| Close-out | Routine logs (planned vs actual), quick expenses, energy check-in, draft confirmation → plan adherence on dashboard and reviews |
| Payment notification (opt-in) | Draft → on confirmation one transaction (+ meal log for food orders, payday checklist task for salary) |
| Passive signals (opt-in) | Sleep log pre-fill, sleep disruptions, study-time suggestions, shift actual times/overtime, signal-based insights |
| Card review (revision) | SM-2 reschedules the card (server `CardReviewHook` ⇔ device local hook); accuracy per syllabus topic, due reviews in the planner |
| Shift scheduled (opt-in) | Pre-shift energy forecast notification from sleep debt, last sleep, hours awake, recovery gap and past check-ins |
| Expense / draft confirmed | Safe-to-spend and the widget line recompute immediately (derived, nothing stored) |
| Recharge logged | Next due date = last recharge + validity (server `RechargeDueHook` ⇔ editor) → reminder |
| Project deadline / learning delay / certification expiry / subscription renewal / goal deadline | Insights + local notifications |
| Decision due for review, client follow-up, open incident, revision date, EMI, application without an answer | Insights on both sides (`PersonalInsightRules.cs` ⇔ `personal_insights.dart`) |
| Automation rules (opt-in, device only) | One task or reminder per trigger, logged and undoable: shift conflict, salary received, project deadline, learning session, expiring domain or certificate, end of the week, decision review, client follow-up |

## Passive Signals module (Android)

```
Kotlin (android/app/src/main/kotlin/com/core360/core360/signals)
  SignalMath.kt      pure streaming processor (JVM unit tests)     PaymentParser.kt  pure parser + DraftDedupe (JVM unit tests)
  SignalsEngine.kt   UsageStats reader, step sensor, geofence,       PaymentNotificationListener.kt  allow-list capture,
                     native WorkManager job (4 h, battery not low)   interruption counts, Add/Ignore actions (DraftQueue)
  SignalStore.kt     app-private SharedPreferences (aggregates only)
  SignalsChannel.kt  MethodChannel core360/signals ── status · configure · setPlan · refresh · getDays · takeDrafts · countUnlocks · deleteAll …
Flutter
  core/platform/signals.dart   settings, permissions, import on app open (SignalDay / TransactionDraft via LocalStore, device-only by default)
  core/domain/signals_model.dart · drafts.dart · insight_math.dart · shift_insights.dart
```

## DevDesk module

DevDesk (module key `dev`, teal accent) is the developer workspace. It reuses CareerOS `Project`/`ProjectMilestone`/`ProjectRelease`, LifeOS `TaskItem` (development tasks carry a `DevStage` so they stay in the planner), `Note` (knowledge base = `Kind.Knowledge`) and `Document` attachments, and adds `ProjectEnvironment`, `DevIssue`, `CodeSnippet`, `SnippetFile` and `SnippetRevision`. Shared rules live in `Core360.Domain/Common/DevDeskServices.cs` and `mobile/lib/core/domain/devdesk.dart` (same test vectors): `DevWorkflow.Normalize` (stage ↔ status, run by `TaskItemValidator` and `LocalStore.save`), `IssueRules.Normalize` (resolved/closed timestamps), `BugStats`, `DevDeskMath.ProgressPercent/Deadlines`. Releases use `SemVersion` and `ChangelogBuilder` (`Common/ReleaseServices.cs` ↔ `core/domain/release.dart`, same vectors); a changelog draft is generated on request and only stored when the user saves it. Time tracking (`Common/TimeTrackingServices.cs` ↔ `core/domain/time_tracking.dart`) keeps timer state on the entry itself (accumulated seconds + start of the current run), so a timer survives app restarts and syncs like any record; the single-active-timer rule is checked on the device before starting and by the server validator. The API workspace sends requests only from the device (`core/network/api_runner.dart`, a separate Dio without the Core360 auth interceptor) and only on an explicit tap; secret variables are read from the keystore at send time (`ApiSecrets`), and every stored or displayed request/response goes through `maskSecrets`/`maskHeaders`. `ApiRequestRun` is device-only (`LocalStore.defaultDeviceOnly`). Infrastructure costs are not stored twice: "Track cost in FinTrack" creates or updates one `Subscription` linked by `InfraAsset.SubscriptionId` (only after confirmation), so FinTrack bills, safe-to-spend and reminders use it; renewal maths is `InfraMath` (`Common/InfraServices.cs` ↔ `core/domain/infra.dart`). Monitoring is the first background job: `MonitorWorker` (Api, `PeriodicTimer`) calls `MonitorService.RunDueChecksAsync`, which reads enabled monitors across users with `IgnoreQueryFilters()` and then scopes every read/write by the monitor's own `UserId`; results and incidents are server-generated records with a `SyncChange` each (`ClientWritable: false`). `HttpEndpointProbe` resolves the host in `ConnectCallback` and refuses any non-public address (`NetworkGuard`), so DNS rebinding cannot reach internal services; redirects are not followed. The device has no push channel, so down/SSL alerts are local reminders planned after sync. Freelance income is never stored twice: a payment's FinTrack transaction has a deterministic UUIDv5 id (`BillingMath.PaymentTransactionId` ↔ `billing.dart`, checked against Python's `uuid5`) and `SourceType/SourceId`, created by `InvoicePaymentHook` on REST and by the device's local hook on sync clients; invoice states are derived from payments, never stored. DevDesk insight rules live in `Intelligence/DevDeskInsightRules.cs` (server) and `core/domain/dev_insights.dart` (device) with the same thresholds (`DevInsightThresholds`); server insights carry no actions, device insights may carry a `SuggestedAction` that is saved only after approval. Snippet version history is a write hook on the server (`SnippetRevisionHook`, REST only) and a local hook on the device. Syntax highlighting (`core/domain/snippets.dart`), the Markdown subset renderer (`core/domain/knowledge.dart`, `core/widgets/markdown_view.dart`) and secret masking (`core/domain/secrets.dart`) are dependency-free and run on the device only; nothing in DevDesk executes stored code or sends notes, code or infrastructure data to external services. Later phases (GitHub, releases/deployments, time tracking, API/database workspaces, infrastructure, monitoring, freelance) are tracked in `PROGRESS_DEVDESK.md`.

## Folder structure

```
backend/
  src/Core360.Domain/          Common · Identity · LifeOS · FinTrack · CareerOS · DevDesk · Platform
  src/Core360.Application/     Auth · Account · Entities · Sync · Validation · Finance · Dashboard · Search · Intelligence · Invest
  src/Core360.Infrastructure/  Persistence (DbContext, Migrations) · Security (JWT)
  src/Core360.Api/             Controllers · Infrastructure (middleware, current user) · Program.cs
  tests/Core360.UnitTests/         domain calculators
  tests/Core360.IntegrationTests/  full HTTP pipeline on SQLite in-memory
mobile/lib/
  core/   config · theme · utils · entities · db · network · auth · sync · security · domain · assistant · backup · integrations · documents · forms · notifications · platform · router · widgets
  features/ auth · shell · dashboard · quick_add · life · finance · invest · career · devdesk · knowledge · assistant · automation · analytics · fitness · shiftwork · revision · search · insights · reports · settings · forms · common
deploy/   docker-compose.yml · .env.example · backup.sh
docs/sql/ initial_schema.sql (generated, idempotent)
```

## Personal operating system layer (0.16.0)

This layer connects the modules. Basic use never depends on it, and nothing leaves the phone without an explicit choice.

* **Knowledge** (`features/knowledge`, `core/domain/knowledge_graph.dart`, `knowledge_search.dart`): notes stay `Note` records in Markdown; learning entries, learning topics, library items and decisions are entities of their own. `KnowledgeGraph` reads three kinds of connections: `[[links]]` in notes, `RecordLink` rows made by hand, and references such as the project of a note.
* **Assistant** (`core/assistant`): `LocalAssistant` recognises a fixed set of questions, calculates the answer from the records and names its source; everything else becomes a search. `AiClient` is the optional language model: Claude through the Messages API, or any OpenAI-compatible endpoint. `AiContext.records` builds the text from the allowed areas only and masks what looks like a password, key or token. It runs when the user presses send, never in the background. A model can propose tasks, reminders, notes and learning topics in one fenced block; each is shown for confirmation and saved through `LocalStore.save`. Conversations are device-only records, keys are in the Android keystore.
* **Automation** (`core/domain/automation.dart`): `Automation` turns records, settings and the time into steps; `AutomationRunner` saves them when the app opens or resumes. A step only adds a task or a reminder. Its id comes from the account, the rule and the trigger, so two devices create the same record and an undone step is not repeated. The log (`automationRun`) is device-only.
* **Finance maths**: `Common/PersonalFinance.cs` ⇔ `core/domain/personal_finance.dart` with the same test vectors (financial health, unusual expenses against the median of their category, tax estimate). Salary plan and loan payoff are calculated on the device only.
* **Analytics and review** (`core/domain/analytics.dart`, `review.dart`): every `Metric` has a definition that is shown with it and is null when there is nothing to measure. The review lists facts and does not grade.
* **Diagrams** (`core/domain/architecture.dart`, `core/widgets/diagram_view.dart`): stored as text, laid out and drawn on the device.
* **Backup** (`core/backup`): an SQLite file encrypted as a whole with ChaCha20-Poly1305 by SQLite3MultipleCiphers, the library that also encrypts the app's database. The key comes from the password (PBKDF2-HMAC-SHA256, random salt). The file is opened again and compared with the source before it is offered. Restoring shows a preview first, then adds the missing records in one transaction and never replaces one.
* **Integrations** (`core/integrations`): GitHub data of linked repositories (read-only, only `api.github.com`, optional token in the keystore, saved with its time) and a calendar file. The status page is `features/settings/integrations_screen.dart`.

### Rules for new code

* **Ids of generated records** come from `LocalStore.scopedId(key)`, which includes the account, or from `recordId` when an earlier version already gave such records another id. A UUIDv5 of the origin alone is the same for two accounts of one server, and the server refuses the second one.
* **New entity types:** an app skips types it does not know. After an update that adds types, `SyncEngine` pulls everything once more, so no further step is needed. Update the server before the apps.
* **Many records:** dashboards and rules run over all records after every change. Build a lookup (`snapshot.index`, a map by day) before a loop instead of searching inside it, and calculate day limits once. `test/large_data_test.dart` fails when this gets slow.
* **Spreadsheet files:** every text cell goes through `csvCell` (`core/utils/csv.dart`).
* **Outside services:** store results with their time and show it; list what is not connected as not available.

## Integrations that are not connected

`ILinkable` on events and documents (Google Calendar, Drive), `Document.StorageKey` (cloud storage) and `Transaction.SourceType/SourceId` (statement import, receipts) prepare later integrations. Google Calendar needs an OAuth client, AWS needs credentials with a least-privilege role, and live share prices and brokers need a licensed source; the app lists them as not available. Nothing accesses accounts, email or documents by itself.

## Invest360 (FinTrack)

Invest360 adds market-linked investments to FinTrack (module key `finance`, so conflicts always need explicit resolution). Holdings are never stored: `InvestMath.Position` replays an account's `InvestmentTransaction`s in one instrument (FIFO lots, same-day corporate actions before trades, `Int128`/`BigInt` products rounded half away from zero) and `PortfolioMath.Build` values them at the latest `PricePoint` – unpriced holdings at cost and flagged, XIRR withheld (`Common/InvestServices.cs` ↔ `core/domain/invest.dart`, same vectors). The cash side is mirrored once into FinTrack as the signed `TransactionType.Investment` (dividends as income) with a deterministic id, by `InvestmentCashHook` on REST and `syncInvestmentCash` on the device; it changes balances but never income, expense or budgets, and safe-to-spend reserves SIP instalments instead. Market data goes through `IMarketDataProvider` (`Application/Invest/MarketData.cs`): manual prices and AMFI NAVs (`AmfiNavProvider` + `HttpAmfiFeed`: 30-minute shared cache, retries, https only) written as server-generated price points with a `SyncChange` by `NavSyncService` (explicit `UserId` scope) on request and by `NavRefreshWorker` every 6 h; unconnected sources are listed explicitly. Clients cannot write provider prices. No endpoint places orders. Status and audits: `PROGRESS_INVEST360.md`, `docs/invest360/`.

## Home fitness and diet (LifeOS)

Twelve entities (equipment, exercises, routines/steps, sessions, weekly training slots, foods, meal plan/day/slot/item, diet rules) on the generic pipeline; body weight, workout minutes and meals eaten stay in `HealthRecord`. Shared maths in `Common/FitnessServices.cs` ⇔ `core/domain/fitness.dart` (same vectors): `WorkoutMath.Timeline` (exact play order, rest between sets vs between exercises, none after the last set), `PlayerClock` (wall-clock state – target end stored, catch-up after background/restart), `DietMath` (Mifflin–St Jeor in integer milli-units, half-up), `DietRules` (Saturday rule), `Progression` (double progression, deload), `GainFeedback` (7-day moving averages), `TrainingWeek` (A/B parity) and `FitnessPlanner` (workout in shift-free time, meals anchored to wake/sleep/workout/shift). Planner blocks are routine `CalendarEvent`s with deterministic ids, re-planned by `FitnessPlanSync` (called from `RoutineShiftHook` after the routine blocks, and from schedule/meal-slot hooks) ⇔ `reconcileFitnessDays` (device local hook and start-up upkeep); edited blocks are kept. Built-in data is seeded on the device only (`core/domain/fitness_seed.dart`, UUIDv5 per user namespace, never overwrites or resurrects deleted rows). Progression, deload and gain-rate insights run on both sides; only the device carries approve-to-apply actions. The player (`features/fitness/player_screen.dart`) persists its state in `key_values`, keeps the screen on and plays cues through the `core360/workout` channel (`WorkoutChannel.kt`: on-device TTS, `ToneGenerator`, vibration), shows an ongoing countdown notification and schedules fallback cue notifications.

The weight-gain plan adds no entities: the target is a `Goal` with `targetMetric = weight`, targets come from `PlanningProfile`, and `GainProgram` writes ordinary routines, schedule slots, foods and a meal plan. `FitnessPlanner.PlanDay` / `planDay` take cab travel and user-moved blocks; missed-session rescheduling is device-only and sets `isUserEdited`, which both planners respect.
