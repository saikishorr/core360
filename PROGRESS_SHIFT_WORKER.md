# Progress – Shift-worker features (routine, energy, close-out, signals, notification capture)

## Summary (complete, 2026-11-25)
Built: shift-anchored routines with regeneration and recovery warnings; energy check-ins, sleep log and weight goal; shift-end close-out with planned-vs-actual adherence; an opt-in Passive Signals module (Kotlin) for screen/unlock/app-usage aggregates, steps and a workplace geofence; opt-in notification-based payment capture with drafts, food→meal, subscription suggestions and a payday checklist; 10 explainable insights on device and server; dashboard cards and widget lines. Final runs: dotnet 69/69, flutter 74/74 (analyze clean), Kotlin 20/20, debug APK built, migrations applied to local PostgreSQL.

Assumptions: device keeps the generic `records` table (no new Drift tables); signal aggregates and drafts are device-only until the user opts in to syncing; a phone-free stretch belongs to the day it ends (wake-up day); sleep records are dated on the wake-up day; "payday" = an income credit of ₹20,000 or more; food budget = the budget on the "Food & Dining" category; recovery warnings and routine generation need at least one routine template; step "still" stretches are only as fine as the 4-hour job interval; notification energy prompts open the check-in screen (two taps) rather than recording a level directly from the notification.
Not done: commute time (a single workplace geofence cannot see when you leave home).
Unverified (needs a physical phone): UsageStats on real devices and the API 24–27 fallback, the NotificationListenerService and Add/Ignore actions, geofencing, the step sensor, the native WorkManager job, widget rendering, notification tap routing from a cold start, the release R8 build on a device.

Next step: none – all stages complete. Remaining items need a physical Android phone (see DEVELOPMENT_PROGRESS.md → "Shift-worker features: device checks").

Resume with: `continue — read PROGRESS_SHIFT_WORKER.md and resume from "Next step".`
No git commits are made (AGENTS.md: commit only when asked); progress is tracked here.

## Design decisions (fixed)
- Device keeps the generic `records` table (ARCHITECTURE.md) – new entities need no new Drift tables.
- Generated planner blocks = `CalendarEvent` + `routineItemId/routineShiftId/routineDate/routineKind/isUserEdited`; ids are UUIDv5 (`core360:routine:{shiftId}:{itemId}` / `core360:routine:{yyyy-MM-dd}:{itemId}`), identical on server and device. Edited blocks are never touched; deleting a generated block in the UI first marks it edited.
- Server hook `RoutineShiftHook` (also runs on deletes now) ⇔ device `reconcileRoutineForShift`. Off-day blocks: server per affected date; device additionally ensures the next 7 days on app start.
- Recovery warnings only when a routine template exists (template of the next shift gives min sleep + buffer).
- Signal aggregates (`SignalDay`) and `TransactionDraft` are device-only unless the user opts in to syncing them (LocalStore device-only types).

## Checklist
### Stage 1 – Shift-anchored routine
- [x] Server: `RoutineTemplate`, `RoutineItem`, CalendarEvent routine fields, `DeterministicId`, `RoutinePlanner`, `RecoveryCalculator` (Domain/Common/RoutineServices.cs, Domain/LifeOS/RoutineEntities.cs)
- [x] Server: validators + `RoutineShiftHook`, hooks on delete, `WriteContext.ClientRunsHooks` (Application/Validation/RoutineRules.cs, EntityWriteService.cs)
- [x] Migration `ShiftRoutines` (also adds HealthRecord.Source/Interruptions, Goal.TargetMetric/TargetValue, notification categories)
- [x] Server tests: RoutineTests (unit, shared vectors) + RoutineApiTests (integration) – 26 unit / 29 integration pass
- [x] Mobile: `core/domain/routine.dart`, WorkShift local hook (save + delete; LocalStore.remove now runs hooks, keeps tombstones for generated records, restoring a deleted record cancels an unsent delete), entity types + forms (calendarEvent beforeSave/beforeDelete mark edited)
- [x] Mobile: `features/shiftwork/routine_screens.dart` (list, detail, RecoveryWarningCard), planner routine tags + warning, dashboard `recovery` card, routine notification category, upkeep on open/resume (`app.dart`)
- [x] Server: restoring a deleted record allowed when baseVersion == deleted version (EntityWriteService)
- [x] Tests: test/routine_test.dart (8). flutter analyze clean, flutter test 43/43, dotnet 26+29; initial_schema.sql regenerated (53 tables)
### Stage 2 – Energy, sleep, weight goal
- [x] EnergyCheckIn entity (server+device), validators (energy, health interruptions, goal weight target), migration `EnergyAndWeight`
- [x] `/checkin` screen (tap = saved), opt-in `energy`/`closeOut` notification categories (`NotificationPrefs.enabledOptIn`), prompts at shift start+15/mid/end-10, tap routes via `NotificationService.onOpenRoute` (also cold start); widget deep link `core360://checkin` handled (button added in widget stage)
- [x] `/life/sleep` sleep log (prefill: signals hook → routine sleep block → 23–07), `WeightTrend` (Domain/Common/WellbeingServices.cs ⇔ core/domain/wellbeing.dart) + WeightGoalCard on Health screen
- [x] Tests: WeightTrendTests (unit), WellbeingApiTests (integration), test/wellbeing_test.dart – dotnet 28+31, flutter 49, analyze clean
### Stage 3 – Close-out & adherence
- [x] RoutineLog, DayCloseOut (one per day, validator), `AdherenceCalculator` (Domain/Common/AdherenceServices.cs ⇔ core/domain/adherence.dart, integer maths), `ShiftWorkService` + `GET /dashboard/adherence`, `GET /dashboard/recovery`, migration `CloseOut`
- [x] `/closeout` screen (features/shiftwork/closeout_screen.dart): quick expenses + recent-category chips, routine checklist done/partly/skipped + study actual minutes, optional energy; extension points `closeOutExtraSections` (drafts, stage 5) and `suggestedActualMinutes` (signals, stage 4); only marked items saved; deterministic ids (CloseOutIds)
- [x] Opt-in close-out reminders (shift end +20 min; off days at `offDayCloseOutMinutes`), dashboard `adherence` card, Reports "Plan adherence" section, widget buttons "Close out today" + "Energy"
- [x] Tests: AdherenceTests, CloseOutApiTests, test/closeout_test.dart – dotnet 30+32, flutter 54, analyze clean
### Stage 4 – Passive signals (Android)
- [x] SignalDay entity (Domain/Platform/SignalEntities.cs, unique per date, validator), migration `PassiveSignals`; LocalStore `deviceOnly` types + `setDeviceOnly` (opt-in sync queues existing rows)
- [x] Kotlin `signals/SignalMath.kt` (pure streaming processor: screen/unlock, phone-free stretch, sleep estimate, late-night, distraction/study/doomscroll, API 24–27 fallback, steps, geofence, notification counts) + 10 JUnit tests (`./gradlew :app:testDebugUnitTest`); `SignalStore.kt` (prefs JSON), `SignalsEngine.kt` (UsageStats reader, step sensor one-shot, native WorkManager 4 h battery-not-low job, geofence register/receiver, workplace fix), `SignalsChannel.kt` (`core360/signals`), manifest permissions, play-services-location + work-runtime deps
- [x] Flutter `core/platform/signals.dart` (settings, status, import on open), `core/domain/signals_model.dart` (record mapping, plan, sleep prefill, study suggestion), `features/signals/signals_screens.dart` (opt-in + explanation per signal, app pickers, workplace, sync toggle, view/export/delete), `signal_features.dart` (close-out study suggestion, workplace shift actuals/overtime)
- [x] Sleep log pre-fills from the estimate; interruptions = unlocks in confirmed period (countUnlocks)
- [x] Tests: test/signals_test.dart (6), SignalApiTests – dotnet 30+33, flutter 60, analyze clean, Kotlin 10/10
- Open: commute time cannot be derived from a single workplace geofence (documented as limitation)
### Stage 5 – Notification capture
- [x] TransactionDraft (Domain/Platform/SignalEntities.cs; no reopen, unique dedupe key; confirmation = Transaction with SourceType "TransactionDraft"), migration `PaymentDrafts`, device-only by default
- [x] Kotlin `PaymentParser.kt` + `DraftDedupe` (pure, 10 JUnit tests with real Indian samples), `PaymentNotificationListener.kt` (allow-list, text discarded after parsing, per-hour interruption counts in `notif:{date}` keys, Add/Ignore notification via `DraftActionReceiver`, `DraftQueue`), channel `takeDrafts`, manifest service
- [x] Flutter `core/domain/drafts.dart` (import, dedupe mirror, category suggestion, confirm → 1 transaction, food → meal, payday checklist once per month), `features/signals/drafts_screens.dart` (/finance/drafts, confirm sheet, close-out section, payday checklist editor), payments + interruptions opt-ins in Signals settings
- [x] Tests: test/drafts_test.dart (4), DraftApiTests – dotnet 30+34, flutter 64, Kotlin 20, analyze clean
- Moved to insights: subscription suggestion, food budget pace
### Insights
- [x] Shared maths `Domain/Common/InsightMath.cs` ⇔ `core/domain/insight_math.dart` (energy comparison in tenths, food pace, recurring payments, sleep drift, interruption peaks, merchant key) + identical vectors
- [x] Device `core/domain/shift_insights.dart` (10 rules, hooked into computeInsights) ⇔ server `Application/Intelligence/ShiftWorkRules.cs` (actions `{type:"create", entityType, record}`)
- [x] Tests: InsightMathTests (4), ShiftWorkInsightTests (integration), test/insights_shiftwork_test.dart (8) – dotnet 34+35, flutter 72
### Dashboard & widgets
- [x] `core/domain/shiftwork_summary.dart` (pure) → dashboard cards sleep / phoneFree / energy / weightGoal / foodBudget / drafts (+ recovery, adherence) hidden until data; widget lines `signals_line`, `drafts_line` (hidden when empty) in HomeWidgetSummary + widget_today.xml/HomeWidgets.kt; test/dashboard_shiftwork_test.dart (2)
### Docs
- [x] CHANGELOG (0.3.0), DEVELOPMENT_PROGRESS (verification log + device checks), API_DOCUMENTATION, DATABASE_SCHEMA, SECURITY (permissions/data handling), README, ARCHITECTURE, AGENTS (Kotlin test command)
- [x] Migrations applied to local PostgreSQL 18 + smoke test (routine generation, adherence, insights, account deletion) – 0 errors
