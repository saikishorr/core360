# Progress – Concepts (Batch A: sleep debt & forecast, capacity, revision, safe-to-spend · Batch B later)

Next step: Batch A wrap-up – docs (CHANGELOG, DEVELOPMENT_PROGRESS, API_DOCUMENTATION, DATABASE_SCHEMA, README), full test run, migrations on local PostgreSQL, release APK into dist/.

Resume with: `continue — read PROGRESS_CONCEPTS.md and resume from "Next step".`
Branch: `feature/concepts-batch-a` (baseline commit `b18ef55`). One commit per ticked sub-task.

## Design decisions (fixed)
- **Settings that drive the maths** (sleep target, manual commute, payday) live in a new synced singleton entity `PlanningProfile` (one live row per user, validated), not in device-only prefs, so server and device compute the same numbers.
- Device keeps the generic `records` table – new entities need no Drift tables (Drift codegen is still re-run).
- **Sleep debt** = max(0, Σ over the last 7 wake-up dates *with* confirmed sleep (target − slept)); naps on the same date add up; oversleep repays debt; days without a confirmed entry are *unknown*, not zero (the result reports how many of the 7 days were logged).
- **Energy forecast** = integer rule score from last sleep vs target, 7-day debt, hours awake at shift end, recovery gap since the previous shift, and the user's own past check-ins after similar sleep (≥ 3 needed). Every rule that fires is returned as a reason with its numbers. Personal tracking only – no health claims.
- **Capacity** per week (week start from preferences, default Monday) = 7×24 h − shift overlap with the week − sleep target × 7 − routine meal blocks − commute × shift days. Commute comes from the manual profile value (a single workplace geofence cannot see when you leave home – documented).
- **Commitments** (new entity) carry weekly allocated minutes; actuals come from study sessions, close-out routine logs and completed linked tasks via new optional `CommitmentId` fields.
- **Revision**: SM-2 with integer ease (permille) so both sides round identically; decks/cards/reviews/exams/syllabus topics/mock tests are new entities; JSON import follows the starter-template importer.
- **Safe-to-spend**: payday cycle from `PlanningProfile.PaydayDayOfMonth` (clamped to month end); floor division so negative (overspent) values match on both sides. Recharges reuse `Subscription` with new `Kind`, `ValidityDays`, `LastPaidOn`.

## Checklist – Batch A
### A1. Sleep debt and energy forecast
- [x] A1.1 Server: `PlanningProfile` entity + validator, `SleepDebt` + `EnergyForecast` maths, unit tests with shared vectors (midnight crossing, missing days, rule vectors)
- [x] A1.2 Server: migration `PlanningAndForecast`, `GET /dashboard/energy-forecast`, integration tests, regenerate initial_schema.sql
- [x] A1.3 Device: entity type + form, `core/domain/forecast.dart` (same vectors), tests
- [x] A1.4 Device: dashboard card with reasoning, settings for sleep target, opt-in pre-shift notification, widget/notification tests

### A2. Weekly capacity planner
- [x] A2.1 Server: `Commitment` entity, `CommitmentId` on StudySession/RoutineItem/TaskItem, `CapacityCalculator` + unit tests (capacity maths, overnight shifts across week boundary, overcommit threshold)
- [x] A2.2 Server: migration `Commitments`, `GET /dashboard/capacity`, integration tests, schema SQL
- [x] A2.3 Device: entity + form + `capacity.dart` (same vectors) + tests
- [x] A2.4 Device: capacity planner screen (allocated vs free, overcommit warning), dashboard card, weekly review section, widget test

### A3. Revision engine
- [x] A3.1 Server: `ReviewDeck`, `ReviewCard`, `CardReview`, `Exam`, `SyllabusTopic`, `MockTest` + validators, SM-2 `Scheduler`, exam coverage / accuracy / pace maths + unit tests
- [x] A3.2 Server: migration `RevisionEngine`, review hook (card schedule updated from a review on REST), `GET /revision/due`, `GET /revision/exams/{id}/progress`, integration tests, schema SQL
- [x] A3.3 Device: entity types + forms, `revision.dart` (same vectors), local hook, tests
- [x] A3.4 Device: decks/review session screens, exam screen (countdown, coverage, accuracy per topic, mocks, required vs actual pace), interview mode links, planner "due reviews", JSON import for decks and syllabi, widget tests

### A4. Safe-to-spend today
- [x] A4.1 Server: `PlanningProfile.PaydayDayOfMonth`, `Subscription.Kind/ValidityDays/LastPaidOn`, `SafeToSpend` + `RechargePredictor` + unit tests (mid-cycle, overspent, payday rollover, month-end clamp)
- [x] A4.2 Server: migration `SafeToSpend`, recharge hook (next due from validity), `GET /finance/safe-to-spend`, integration tests, schema SQL
- [x] A4.3 Device: `safe_to_spend.dart` (same vectors), recharge local hook, forms, tests
- [x] A4.4 Device: dashboard card + widget line (updates on expense/draft confirmation), recharge reminders, tests

### Batch A wrap-up
- [ ] Docs: CHANGELOG, DEVELOPMENT_PROGRESS, API_DOCUMENTATION, DATABASE_SCHEMA, README; full test run; release APK into `dist/`

## Checklist – Batch B (start only after Batch A is ticked)
- [ ] B1 Energy-aware scheduling (deep/light tag, slot suggestions from energy by time since waking, approve)
- [ ] B2 Rotation transition coach (gradual anchor shift + caffeine cutoff, approve)
- [ ] B3 Job track scorecard (track field, funnel + conversion per track)
- [ ] B4 Home-food planner (dish library, daily target from weight goal + weekly adjustment, grocery list → budget)
- [ ] B5 Doctor report (symptom timeline, on-device PDF with sleep/energy/weight trends, never auto-shared)
- [ ] B6 Connection planner (people, time zones, overlapping call windows, important dates, linked savings goal)
- [ ] B7 Offline voice quick-capture (on-device speech, rule parser → drafts)
- [ ] B8 Idea icebox + project WIP limit (cooldown, active cap)

## Log
- A1.1 ✅ `PlanningProfile` (Domain/LifeOS/PlanningEntities.cs, registry, PlanningRules.cs validator), `SleepDebt` + `EnergyForecast` (Domain/Common/ForecastServices.cs), ForecastTests (11 vectors). dotnet 45 unit / 35 integration pass.
- A1.2 ✅ Migration `PlanningAndForecast`, `GET /dashboard/energy-forecast` (ShiftWorkService), PlanningApiTests (2), initial_schema.sql regenerated (58 tables). dotnet 45/37 pass.
- A1.3 ✅ EntityType.planningProfile + form, core/domain/forecast.dart (Planning, SleepDebt, EnergyForecast), test/forecast_test.dart (6, same vectors). analyze clean.
- A1.4 ✅ features/shiftwork/forecast_screens.dart (ForecastCard, /forecast screen with reasons + how it works), DashWidget.forecast, Settings → Planning settings, opt-in NotifyCategory.forecast (90 min before shifts in the next 36 h). flutter 83/83, analyze clean.
- A2.1 ✅ `Commitment` entity (+ validator), `CommitmentId` on StudySession/RoutineItem/TaskItem (FKs), `CapacityCalculator` (Compute, StatusOf, Actuals) in Domain/Common/CapacityServices.cs, CapacityTests (7). Weeks start Monday on both sides.
- A2.2 ✅ Migration `Commitments`, `GET /dashboard/capacity?weekStart=` (ShiftWorkService.GetCapacityAsync), CapacityApiTests (2, incl. foreign roadmap rejected), schema SQL regenerated (59 tables).
- A2.3 ✅ EntityType.commitment + form (hours/week ↔ weeklyMinutes), commitmentId on study session/routine item/task forms, core/domain/capacity.dart (compute, statusOf, actuals, forWeek), test/capacity_test.dart (5, same vectors).
- A2.4 ✅ features/planning/capacity_screens.dart (CapacityScreen /life/capacity with week navigation and breakdown, CapacityCard, overcommit message), DashWidget.capacity, Life hub tile, weekly review 'Commitments (actual / allocated)'. capacity_test 7. Full flutter suite green.
- A3.1 ✅ Domain/CareerOS/RevisionEntities.cs (Exam, SyllabusTopic, MockTest, ReviewDeck, ReviewCard, CardReview), Domain/Common/RevisionServices.cs (Sm2 with integer ease, ExamMath), Application/Validation/RevisionRules.cs (validators + CardReviewHook), registry/FKs/indexes, RevisionTests (4).
- A3.2 ✅ Migration `RevisionEngine`, Application/Revision/RevisionService.cs, `GET /revision/due`, `GET /revision/exams/{id}/progress`, RevisionApiTests (2: REST review reschedules card + copies topic; synced review leaves card to device; cross-exam parent, bad grade, score > max rejected). Schema SQL 65 tables.
- A3.3 ✅ 6 entity types + parent fields, forms (exam, syllabus topic w/ coveredOn default, mock test, deck with exam/interview mode, card), core/domain/revision.dart (Sm2, Revision.due/newCard/reviewOf, ExamMath), CardReview local hook, test/revision_test.dart (6, same vectors).
- A3.4 ✅ features/revision/revision_screens.dart (hub with exams/decks/due, deck screen, review session Again/Hard/Good/Easy with next intervals, exam screen: countdown, coverage, actual vs required pace, accuracy by subject + weakest topics, syllabus tree with tap-to-advance status, mocks), interview decks show linked application/skill, DueReviewsCard in planner + dashboard, Career hub tile, revision_import.dart (format core360-revision, deterministic ids) + docs/templates/core360-revision-template.json, revision_ui_test (4). Full flutter suite green.
- A4.1 ✅ PlanningProfile.PaydayDayOfMonth, Subscription.Kind/ValidityDays/LastPaidOn (+ validators, RechargeDueHook), Domain/Common/SafeToSpendServices.cs (Cycle with month-end clamp, FloorDiv, Compute, RechargePredictor), SafeToSpendTests (5: mid-cycle, overspent, rollover, clamp, floor/recharge).
- A4.2 ✅ Migration `SafeToSpend` (existing subscriptions default Kind = Subscription), FinanceService.GetSafeToSpendAsync + `GET /finance/safe-to-spend` (configured=false until a payday is set), SafeToSpendApiTests (recharge hook, transfers ignored, payday rollover, payday 32 rejected). Schema SQL regenerated.
- A4.3 ✅ core/domain/safe_to_spend.dart (cycle w/ clamp, floorDiv, compute, of, widgetLine, RechargePredictor), payday in planning settings, subscription editor: type, validity, last recharged → next due predicted, safe_to_spend_test (5, same vectors).
- A4.4 ✅ features/finance/safe_to_spend_screens.dart (card: safe today / over today, payday countdown; screen: worked-out breakdown, commitments due before payday, 'Recharged' action), DashWidget.safeToSpend, Finance hub tile, widget line safe_line (+ Kotlin today_safe view, deep link), recharge reminders say 'recharge due' and open safe-to-spend. safe_to_spend_ui_test (3, incl. live update after expense + confirmed draft). flutter 108/108, Kotlin unit tests green.
