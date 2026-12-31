# Core360 – Database Schema

* **Server:** PostgreSQL (tested with 17/18). Migrations: `backend/src/Core360.Infrastructure/Persistence/Migrations`. Generated idempotent SQL: [`docs/sql/initial_schema.sql`](docs/sql/initial_schema.sql) – **129 tables (+ `__ef_migrations_history`)**. Migrations: `InitialSchema`, `ShiftRoutines`, `EnergyAndWeight`, `CloseOut`, `PassiveSignals`, `PaymentDrafts`, `PlanningAndForecast`, `Commitments`, `RevisionEngine`, `SafeToSpend`, `DevDeskFoundation`, `ReleaseManagement`, `Deployments`, `DevTimeTracking`, `ApiWorkspace`, `DatabaseDocs`, `Infrastructure`, `Monitoring`, `Freelance`, `ProjectFinance`, `Portfolio`, `Invest360Foundation`, `InvestWatchlistsAndAlerts`, `InvestResearchJournal`, `InvestPaperPortfolio`, `HomeFitnessAndDiet`, `GoalAwareFitness`, `WorkoutHabitAutomation`, `ShiftSyncCab`, `PersonalOs`, `InfraDetails`.
* **Device:** SQLite (Drift) encrypted with SQLite3MultipleCiphers – generic `records` table + `outbox` + `key_values` + `media_days` (see below).

## Conventions (all user-owned tables)

| Column | Type | Notes |
|---|---|---|
| `Id` | `uuid` PK | Client-generated GUID (offline creation). |
| `UserId` | `uuid` FK → `users` `ON DELETE CASCADE` | Ownership. Every query is filtered by it (EF global query filter). |
| `CreatedAtUtc`, `UpdatedAtUtc` | `timestamptz` | Always UTC. |
| `Version` | `bigint`, concurrency token | Incremented by the server on each accepted change. |
| `IsDeleted`, `DeletedAtUtc` | `boolean`, `timestamptz` | Soft delete; deletions sync like edits. |
| Money columns `*Minor` | `bigint` | Integer minor units (paise). Never floating point. |
| `Currency` | `varchar(3)` | ISO 4217, default `INR`. |
| Enums | `varchar(40)` | Stored as names (e.g. `Expense`). |
| Calendar dates | `date` | `DateOnly` (e.g. `ShiftDate`, `TargetDate`). |
| Wall-clock times | `time` | `TimeOnly` in the user's zone (shift templates, habit reminders). |
| Text | `varchar(500)` default; long-form fields up to 20 000 (notes 200 000) | Limits enforced by validation too. |
| Intra-user FKs | `ON DELETE NO ACTION` | Soft deletes never cascade; account deletion removes children first in one transaction. |

Table names are snake_case plurals; column names are PascalCase (EF default, quoted in SQL).

## Entity-relationship diagram

```mermaid
erDiagram
  users ||--|| user_preferences : has
  users ||--o{ refresh_tokens : has
  users ||--o{ sync_changes : "change feed"
  users ||--o{ audit_logs : "audited"

  goals ||--o{ goal_milestones : has
  goals ||--o{ task_items : "linked tasks"
  task_items ||--o{ task_items : subtasks
  task_items ||--o{ task_checklist_items : checklist
  task_items ||--o{ task_dependencies : "depends on"
  task_items ||--o{ calendar_events : "time blocks"
  shift_templates ||--o{ work_shifts : template
  shift_templates ||--o{ routine_templates : "optional binding"
  routine_templates ||--o{ routine_items : items
  work_shifts ||--o{ calendar_events : "generated blocks (RoutineShiftId, no FK)"
  calendar_events ||--o| routine_logs : "planned vs actual (CalendarEventId, no FK)"
  habits ||--o{ habit_logs : logs

  financial_accounts ||--o{ transactions : "from account"
  financial_accounts ||--o{ transactions : "to account (transfer)"
  financial_categories ||--o{ transactions : categorises
  financial_categories ||--o{ financial_categories : parent
  financial_categories ||--o{ budgets : limits
  recurring_transactions ||--o{ transactions : generates
  savings_goals ||--o{ savings_contributions : funded_by
  transactions ||--o| savings_contributions : "optional link"
  loans ||--o{ loan_payments : "EMI schedule"
  transactions ||--o| loan_payments : "optional link"
  financial_accounts ||--o{ subscriptions : "paid from"
  financial_accounts ||--o{ investments : holds

  companies ||--o{ job_applications : "applied to"
  job_applications ||--o{ interviews : rounds
  job_applications ||--o{ application_stage_changes : history
  job_applications ||--o{ task_items : "prep tasks"
  interviews ||--o{ task_items : "prep tasks"
  documents ||--o{ job_applications : "resume version"
  skills ||--o{ skill_progress_logs : progress
  skills ||--o{ learning_roadmaps : targets
  learning_roadmaps ||--o{ roadmap_topics : topics
  roadmap_topics ||--o{ roadmap_topics : subtopics
  learning_roadmaps ||--o{ study_sessions : sessions
  projects ||--o{ task_items : "features / bugs"
  projects ||--o{ project_milestones : milestones
  projects ||--o{ project_releases : releases
  employments ||--o{ salary_records : compensation
  employments ||--o{ work_journal_entries : journal
  salary_records ||--o| transactions : "SourceType=SalaryRecord"
  documents ||--o{ documents : "version chain"
  documents ||--o{ certifications : certificate
  goals ||--o{ commitments : "optional"
  commitments ||--o{ study_sessions : "counts towards"
  commitments ||--o{ routine_items : "counts towards"
  commitments ||--o{ task_items : "counts towards"
  learning_roadmaps ||--o{ exams : "optional"
  exams ||--o{ syllabus_topics : syllabus
  syllabus_topics ||--o{ syllabus_topics : "subject → topic"
  exams ||--o{ mock_tests : mocks
  exams ||--o{ review_decks : "exam decks"
  job_applications ||--o{ review_decks : "interview decks"
  skills ||--o{ review_decks : "optional"
  review_decks ||--o{ review_cards : cards
  syllabus_topics ||--o{ review_cards : "topic"
  review_cards ||--o{ card_reviews : reviews
  goals ||--o{ decision_entries : "optional"
  goals ||--o{ life_events : "optional"
  skills ||--o{ learning_topics : "optional"
  skills ||--o{ library_items : "optional"
  learning_roadmaps ||--o{ learning_topics : "optional"
  learning_topics ||--o{ learning_entries : "what was learned"
  projects ||--o{ architecture_diagrams : "optional"
  infra_assets ||--o{ service_incidents : "optional"
  deployments ||--o{ service_incidents : "optional"
  clients ||--o{ client_interactions : conversations
  loans ||--o{ asset_items : "financed by"
  transactions ||--o{ salary_allocations : "salary, optional"
```

## Tables by module

### Identity & platform
| Table | Purpose / key columns |
|---|---|
| `users` | `Email`, unique `NormalizedEmail`, `PasswordHash` (PBKDF2 via ASP.NET Identity hasher), `DisplayName`, `TimeZone` (default `Asia/Kolkata`), `Currency`, `SecurityStamp`, `FailedLoginCount`, `LockoutEndUtc`. |
| `user_preferences` | 1:1. `Theme`, `DashboardLayoutJson`, `NotificationSettingsJson`, quiet hours, `WeekStartsOn`, `IntelligenceEnabled`, `Version`. |
| `refresh_tokens` | `TokenHash` (SHA-256, unique), `FamilyId`, `ExpiresAtUtc`, `RevokedAtUtc`, `RevokedReason`, `ReplacedByTokenId`. Raw tokens are never stored. |
| `audit_logs` | `Action`, `UserId?`, `EntityType`, `EntityId`, `IpAddress`, `Details` (no financial values or secrets). |
| `sync_changes` | Append-only change feed: identity `Sequence` (cursor), `EntityType`, `EntityId`, `Version`, `IsDeleted`, `ClientMutationId` (unique per user → idempotency). |
| `notifications` | Server-side notification records (`Category`, `Status`, `ScheduledAtUtc`, `SnoozedUntilUtc`, link). |
| `insights` | Intelligence output: `RuleKey`, unique `(UserId, DedupeKey)`, `Title`, `Explanation`, `Severity`, `Status` (New/Accepted/Dismissed/Expired), `SuggestedActionJson`. |
| `signal_days` | Daily Passive-Signals aggregates (unique `(UserId, Date)` among live rows): screen-on minutes, unlocks, longest phone-free stretch, sleep estimate, late-night screen, distraction/study-app minutes, doomscroll sessions, steps, still-on-shift minutes, workplace arrival/departure, 24 hourly notification counts. No raw events, app names, URLs, locations or notification text. |
| `documents` | File metadata & attachments: `Category`, `FileName`, `ContentType`, `SizeBytes`, `StorageKey`, `Sha256`, `VersionLabel`, `PreviousVersionId`, polymorphic `LinkedEntityType/Id`. |

### LifeOS
| Table | Key columns |
|---|---|
| `task_items` | `Title`, `Status`, `Priority`, `Kind` (task/feature/bug/chore/study/interviewPrep), `Category`, `Tags`, `StartAtUtc`, `DueAtUtc`, `ReminderAtUtc`, `CompletedAtUtc`, `EstimatedMinutes`, `RecurrenceRule` (RRULE subset), `ParentTaskId`, `GoalId`, `ProjectId`, `JobApplicationId`, `InterviewId`. Index `(UserId, Status, DueAtUtc)`. |
| `task_checklist_items`, `task_dependencies` | Checklist rows; dependency edges (cycle-checked). |
| `calendar_events` | `EventType` (incl. `TimeBlock`, `Interview`, `FinancialDeadline`), `StartUtc`, `EndUtc`, `AllDay`, `RecurrenceRule`, `ReminderMinutesBefore`, `TaskId`; routine blocks: `RoutineItemId`, `RoutineShiftId`, `RoutineDate`, `RoutineKind`, `IsUserEdited` (indexes `(UserId, RoutineShiftId)`, `(UserId, RoutineDate)`). |
| `reminders` | `RemindAtUtc`, `Category`, `RecurrenceRule`, `IsCompleted`, `SnoozedUntilUtc`, link. |
| `shift_templates` | `StartTime`, `EndTime` (`time`; end ≤ start = overnight), `BreakMinutes`, `ShiftType`. |
| `work_shifts` | `ShiftDate` (local start date), `StartUtc`, `EndUtc` (true interval, handles overnight), `Status`, `BreakMinutes`, `OvertimeMinutes`. Index `(UserId, ShiftDate)`. |
| `leave_records`, `holidays` | Leave periods with type/status; holiday calendar. |
| `habits`, `habit_logs` | Frequency, `TargetCount`, `DaysOfWeekMask` (Mon=bit0); one log per habit per day. |
| `health_records` | `Date` (sleep: wake-up date), `Metric`, `Value numeric(18,4)`, `Unit`, `StartUtc`/`EndUtc`, `Source` (Manual/Routine/PhoneSignals/PaymentNotification), `Interruptions` (sleep: unlocks in the confirmed period). Tracking only – no diagnoses. |
| `goals`, `goal_milestones` | `Horizon`, `Area`, `Status`, `TargetDate`, `TargetAmountMinor` (e.g. CTC goal), `TargetMetric` + `TargetValue numeric(18,4)` (weight goal, kg). |
| `routine_templates` | `Name`, `AppliesTo` (ShiftDay/OffDay), `ShiftTemplateId?` (FK), `IsActive`, `MinSleepMinutes`, `RecoveryBufferMinutes`. |
| `routine_items` | `RoutineTemplateId` (FK), `Title`, `Kind` (Sleep/Meal/Study/Workout/Custom), `Anchor` (ShiftStart/ShiftEnd/DayStart), `OffsetMinutes`, `DurationMinutes`, `ReminderMinutesBefore`, `SortOrder`, `IsActive`. |
| `routine_logs` | `Date` (routine date), `CalendarEventId`, `RoutineItemId` (plain ids – blocks may be regenerated), `Kind`, `Title`, `Status` (Done/Partial/Skipped), `PlannedMinutes`, `ActualMinutes`, `PlannedStartUtc`. Index `(UserId, Date)`. |
| `day_close_outs` | `Date` (one per day, validated), `WorkShiftId`, `CompletedAtUtc`, `ExpensesLogged`, `DraftsConfirmed`, `WorkoutStatus?` (Done/Partial/Skipped), `AteToPlan?` (Yes/Mostly/No). |
| `energy_check_ins` | `AtUtc`, `Level` 1–5, `Context`, `WorkShiftId`, `Note`. Index `(UserId, AtUtc)`. |
| `planning_profiles` | One live row per user (validated): `SleepTargetMinutes` (default 480), `CommuteMinutes?`, `PaydayDayOfMonth?` (1–31, clamped to the month's last day). Diet setup: `Sex?`, `BirthYear?`, `HeightCm?` (120–230), `ActivityLevel?` (Sedentary/Light/Moderate/Active = 1.2/1.375/1.55/1.725), `CalorieSurplusKcal` (250–500, default 400), `CalorieAdjustmentKcal` (approved feedback, ±500), `ProteinPerKg` (1.6–2.2, default 1.8), `FatPercent` (25–30), `GainRateMin/MaxGramsPerWeek` (250/500), `DeloadUntil?`, `FitnessSafetyAcknowledgedAtUtc?`. |
| `commitments` | `Name`, `Kind`, `WeeklyMinutes`, `IsActive`, `GoalId?` (FK), `RoadmapId?`/`SkillId?`/`ProjectId?` (plain ids, validated – commitments are registered before CareerOS so children can reference them), `SortOrder`. `study_sessions`, `routine_items` and `task_items` have `CommitmentId?` (FK). |
| `notes` | `Kind` (note/journal), Markdown `Content`, `Category`, `Tags`, `IsFavorite`, `EntryDate`, `Mood`. |

### LifeOS – home fitness and weight-gain diet (migration `HomeFitnessAndDiet`)

Body weight stays in `health_records` (`Metric = Weight`, kg); sessions and ticked foods are also written there (`Workout` minutes, `Meal` kcal) so health history, reviews and the weight-goal card keep working. Equipment loads are **integer grams**. Calorie and nutrition values are estimates.

| Table | Notes |
|---|---|
| `equipment_items` | `Name`, `Type` (Dumbbell/Kettlebell/Band/Mat/Bench/PullUpBar/Other), `LoadGrams?` (per item, required for dumbbells/kettlebells), `Quantity` (1–50), `IsBuiltIn`, `Notes`. A mat and body weight are always available. |
| `exercise_definitions` | `Name`, `Kind` (Timed/Reps), `MuscleGroups`, `RequiredEquipment` (comma-separated types), `DefaultDurationSeconds?` / `RepMin?`–`RepMax?`, `Met` (1–20), `Cues` (≤ 5 lines, 2 000), `IsPerSide`, `IllustrationKey`, `DefaultLoadCount?` × `DefaultLoadGrams?`, `HarderVariationId?` (FK → exercise_definitions, the variation ladder), `IsBuiltIn`. |
| `workout_routines` | `Name`, `Goal` (Conditioning/Strength/Hypertrophy/Mobility), `GetReadySeconds` (default 10), `RestBetweenExercisesSeconds` (15), `RestBetweenSetsSeconds` (75), `Rounds` (1–10), `Tags`, `IsBuiltIn` (read-only except approved step progression). Rests 0–600 s. |
| `routine_steps` | `WorkoutRoutineId` (FK), `ExerciseId` (FK), `SortOrder`, `Sets` (1–10), `DurationSeconds?` (> 0, timed) or `RepMin?`/`RepMax?` (reps), `LoadCount?` × `LoadGrams?`, `RestSecondsOverride?` (0–600, between sets), `IsPerSide`, `SlowTempo`. Index `(WorkoutRoutineId, SortOrder)`. |
| `workout_sessions` | `WorkoutRoutineId?` (FK), `RoutineName`, `Date`, `StartedAtUtc`/`EndedAtUtc` (≤ 6 h), `Status` (Completed/Partial/Abandoned), `ActiveSeconds`, `Rpe?` (1–10), `EstimatedKcal`, `BodyWeightKg?`, `Results` (JSON array per step: `stepId`, `exerciseId`, `name`, `actualSeconds`, `reps[]`, `loadCount`, `loadGrams`, `skipped`; 20 000), `HealthRecordId?` (plain id = UUIDv5 `core360:fitness:session-log:{id}`, not an FK so the log may sync after the session). Indexes `(UserId, Date)`, `(UserId, WorkoutRoutineId, StartedAtUtc)`. |
| `workout_schedule_slots` | Weekly template: `DayOfWeek` (Weekday), `WeekParity` (0 every week, 1 week A, 2 week B – weeks counted from Monday 2024-01-01), `Kind` (Strength/Conditioning/Walk), `WorkoutRoutineId?` (FK, required unless Walk), `IsOptional`, `DurationMinutes?` (walks), `IsActive`, `SortOrder`. Conditioning at most twice a week (validated). |
| `food_items` | `Name`, `ServingDescription`, `ServingSize` + `ServingUnit` (g/ml), `Kcal`, `ProteinG`, `CarbsG`, `FatG` (per serving, numeric), `DietClass` (Veg/Egg/NonVeg), `IsScalable` (portion follows the target), `Category` (grocery section), `IsBuiltIn`. |
| `meal_plans` → `meal_plan_days` → `meal_slots` → `meal_slot_items` | Plan (`Name`, `IsActive`, `IsBuiltIn`); one day per weekday (unique, validated against diet rules); slots (`Name`, `Kind`, `Anchor` Wake/SleepStart/WorkoutStart/WorkoutEnd/ShiftStart/ShiftEnd/DayStart, `OffsetMinutes` ±1440, `DurationMinutes` 5–240, `ReminderEnabled`, `SortOrder`); items (`FoodItemId` FK, `Servings` 0.25–20). Index `(MealSlotId, SortOrder)`. |
| `diet_rules` | `DayOfWeek`, `ForbiddenClasses` (e.g. `nonVeg`), `TreatEggAsNonVeg` (default on), `IsActive`. One active rule per weekday. Seeded: Saturday → no non-veg (and eggs). |

Generated planner blocks are ordinary `events` rows: `RoutineKind` Workout/Meal, `RoutineItemId` = the schedule slot or meal slot (not an FK), `LinkedEntityType` = `WorkoutRoutine` (with the routine id) / `WorkoutScheduleSlot` (walks) / `MealSlot`, `RoutineDate`, deterministic ids `core360:fitness:{workout|meal}:{date}:{slotId}`, `IsUserEdited` respected.

### FinTrack
| Table | Key columns / rules |
|---|---|
| `financial_accounts` | `AccountType`, `Currency`, `OpeningBalanceMinor`, `OpeningDate`, `AccountNumberLast4` (only last 4 digits), `CreditLimitMinor`, `IncludeInNetWorth`. **Balances are derived**, never stored. |
| `financial_categories` | `Kind` (Income/Expense), one level of `ParentCategoryId`. 20 editable defaults are seeded per user. |
| `transactions` | `TransactionType` (Income/Expense/**Transfer**/Adjustment/**Investment** – signed Invest360 cash movement, never income or expense), `Status` (Cleared/Pending/Expected), `AmountMinor`, `AccountId`, `ToAccountId`, `CategoryId`, `OccurredAtUtc`, `Merchant`, `PaymentMethod`, `Tags`, `RecurringTransactionId`, `SourceType`/`SourceId` (unique when set → no duplicate generated income). Index `(UserId, OccurredAtUtc)`. |
| `recurring_transactions` | Templates with `Frequency`, `Interval`, `NextDueDate`, `AutoPost`. Postings use deterministic ids. |
| `budgets` | `CategoryId?` (null = overall), `LimitMinor`, `Month?` (null = every month), `AlertThresholdPercent`. |
| `savings_goals`, `savings_contributions` | Target/date; contributions ± with optional transaction link. |
| `investments` | "Other investments" (FDs, gold, PPF…): `InvestedAmountMinor`, `CurrentValueMinor` (manual valuation), `Units`, `InterestRateBps`, `SipAmountMinor`, maturity. |
| `investment_profiles` | One per user: `RiskTolerance`, `HorizonMonths`, `MaxPositionBps`, `MaxSectorBps`, `EmergencyFundMonths`, `PreferredSectors`. |
| `investment_accounts` | Broker / platform / folio: `Platform`, `Kind`, `CashAccountId?` → financial_accounts, `ReferenceLast4`. |
| `instruments` | `AssetClass`, `Exchange`, `Symbol`, `Isin` (check digit validated), `Sector`, `Industry`, `MarketCap`, fund fields (`Amc`, `SchemeCode`, `FundPlan`, `FundOption`, `FundCategory`, `ExpenseRatioBps`, `ExitLoad`), `Benchmark`. Indexes `(UserId, Isin)`, `(UserId, SchemeCode)`. |
| `investment_transactions` | Single source of truth for holdings: `InvestmentAccountId`, `InstrumentId`, `TxType` (Buy/Sell/Dividend/Split/Bonus), `TradeDate`, `QuantityE4`, `PriceE4?`, `AmountMinor`, `ChargesMinor`, `RatioNew`/`RatioOld`, `CashAccountId?`, `SipPlanId?`, `ExternalRef` (duplicate-import guard), `Source`, `Purpose`. Indexes `(UserId, InvestmentAccountId, InstrumentId, TradeDate)`, `(UserId, ExternalRef)`. Holdings, FIFO cost and gains are **derived**, never stored. |
| `price_points` | Quotes, history and NAV history: `InstrumentId`, `PriceDate` (market date), `PriceE4`, `Basis` (RealTime/Delayed/EndOfDay/Nav/Manual), `Source`, `RetrievedAtUtc`. Index `(UserId, InstrumentId, PriceDate)`. |
| `watchlists`, `watchlist_items` | Followed instruments with `AddedOn`, optional `AddedPriceE4`, `Note`. |
| `price_alerts` | `InstrumentId`, `Kind`, `ThresholdE4` / `RangeLowE4`+`RangeHighE4` / `MoveBps`, `IsActive`. No trigger state is stored: crossings are evaluated from price points (index `(UserId, InstrumentId)`). |
| `research_notes`, `research_note_revisions` | Journal entries (thesis, data, risks, assumptions, horizon, reconsider-if, decision, price snapshot, review dates, outcome) and previous versions of the thesis fields (`ResearchNoteId`, `CapturedAtUtc`). |
| `paper_portfolios`, `paper_trades` | Notional practice portfolios (starting cash, start date, strategy, closed) and their trades (side, date, units, entry price, charges, recorded-price date, rationale). Not linked to FinTrack or the real portfolio. |
| `sip_plans` | `AmountMinor`, `Frequency`, `DayOfMonth`, `StartDate`, `EndDate?`, `Status`, `StepUpBps`, `CashAccountId?`, `SavingsGoalId?`. |
| `loans`, `loan_payments` | `Direction` (Borrowed/Lent), `PrincipalMinor`, `InterestRateBps`, `TenureMonths`, `EmiAmountMinor`, `EmiDayOfMonth`; payments split principal/interest. Outstanding = principal − paid principal. |
| `subscriptions` | `AmountMinor`, `BillingCycle`, `NextRenewalDate`, `Status`, `ReminderDaysBefore`, `Kind` (Subscription/Recharge/Bill, existing rows `Subscription`), `ValidityDays?`, `LastPaidOn?` (recharges: next due = last + validity). |
| `transaction_drafts` | Parsed payment notifications awaiting confirmation: `Status`, `Direction`, `Kind`, `AmountMinor`, `Currency`, `Merchant`, `OccurredAtUtc`, `SourceApp`, `DedupeKey`, `TransactionId`. Never part of balances. Index `(UserId, Status, OccurredAtUtc)`. |

**Accounting rules:** Income/Expense change one account. Transfers debit the source and credit the destination (net zero, never counted as income/expense, no category, same currency). Adjustments are signed corrections excluded from reports. Expected transactions do not affect balances.

### CareerOS
| Table | Key columns |
|---|---|
| `companies` | Name, industry, location, website. |
| `job_applications` | `CompanyId`, `JobTitle`, description, location, `WorkMode`, URL, `ExpectedSalaryMinor`, `RequiredSkills`, `AppliedOn`, `Stage` (Saved → … → Accepted/Rejected/Withdrawn), recruiter fields, `ResumeDocumentId`, `FollowUpAtUtc`. |
| `application_stage_changes` | `FromStage`, `ToStage`, `ChangedAtUtc` – conversion analytics. |
| `interviews` | `RoundName`, `RoundType`, `ScheduledAtUtc`, duration, mode, link, interviewers, prep notes, questions, feedback, `Outcome`. |
| `skills`, `skill_progress_logs` | `Category`, `Proficiency` 0-5, `TargetProficiency` 0-5 (gap analysis). |
| `learning_roadmaps`, `roadmap_topics`, `study_sessions` | Roadmap kind/status/target; topics with sub-topics, `EstimatedHours`, due date, assessment score; logged study minutes. |
| `projects`, `project_milestones`, `project_releases` | Tech stack, repo/deploy URLs, status, requirements, notes, `ExternalRepoRef` (future GitHub); DevDesk adds `ProjectType` (default Other), `Category`, `Priority` (default Medium), `CurrentVersion`, `ColorHex`, `LogoDocumentId` → documents, `GoalId` → goals. Development tasks are `task_items` with `ProjectId`. |
| `work_journal_entries` | Daily log typed as activity / issue resolved / assignment / responsibility / achievement / learning / feedback. |
| `employments`, `salary_records` | Roles & dates; joining/revision/promotion/bonus/incentive/payout with CTC, monthly net, one-off amount. |
| `certifications` | Issuer, credential id/URL, issued/expiry, `ReminderDaysBefore`. |
| `exams` | `Name`, `ExamDate`, `Status`, `RoadmapId?`, `MaxScore?`/`TargetScore?` (`numeric`). |
| `syllabus_topics` | `ExamId`, `ParentTopicId?` (subject → topic, same exam, acyclic), `Title`, `MarksWeight`, `Status` (NotStarted/InProgress/Covered/Revised), `CoveredOn?`, `SortOrder`. |
| `mock_tests` | `ExamId`, `TakenOn`, `Score`, `MaxScore`, `DurationMinutes?`, `WeakTopics?`. |
| `review_decks` | `Name`, `Kind` (General/Exam/Interview), `ExamId?`, `SkillId?`, `RoadmapId?`, `JobApplicationId?`, `IsArchived`. |
| `review_cards` | `DeckId`, `Question`, `Answer?`, `Topic?`, `Tags?`, `SyllabusTopicId?`, `Source` (Manual/PreviousYear/Import), `Year?`; SM-2 state `Repetitions`, `IntervalDays`, `EasePermille` (ease ×1000), `Lapses`, `DueDate`, `LastReviewedOn?`, `IsSuspended`. Index `(UserId, DueDate)`. |
| `card_reviews` | `CardId`, `DeckId?`, `SyllabusTopicId?` (copied for accuracy statistics), `ReviewedAtUtc`, `Grade` 0–5, `DurationSeconds?`. Index `(UserId, ReviewedAtUtc)`. |

### DevDesk
| Table | Key columns |
|---|---|
| `project_releases` (additions) | `Title`, `Status` (Planned/InProgress/Released/Cancelled, default Released), `ReleaseType`, `Changelog` (50 000), `BreakingChanges`, `KnownIssues`, `GitHubReleaseUrl`, `PublishedAtUtc`. |
| `deployments` | `ProjectId`, `ReleaseId` → project_releases, `EnvironmentId` → project_environments, `EnvironmentKind`, `VersionName`, `Branch`, `CommitRef`, `Status`, `ScheduledAtUtc`, `DeployedAtUtc`, `FinishedAtUtc`, `ReleaseNotes`, `PreDeployChecklist`, `MigrationChecklist`, `PostDeployChecklist`, `RollbackInstructions`, `Notes`. Index `(UserId, ProjectId, ScheduledAtUtc)`. |
| `dev_time_entries` | `ProjectId`, `TaskItemId` → task_items, `Description`, `State` (Running/Paused/Stopped), `StartedAtUtc`, `LastResumedAtUtc`, `StoppedAtUtc`, `AccumulatedSeconds` (bigint), `IsManual`, `IsBillable`. Indexes `(UserId, StartedAtUtc)`, `(UserId, State)`. |
| `api_collections`, `api_environments`, `api_requests` | Collections (auth type + variable reference), environments (plain `Variables`, `SecretNames` only), requests (`Method`, `Endpoint`, `Headers`, `QueryParams`, `Body` 200 000, `BodyType`, auth override, `Folder`). Secret values and run history never reach the server; on the device history is the device-only `ApiRequestRun` type. |
| `database_instances`, `db_tables`, `db_columns`, `saved_queries`, `db_change_records` | Database documentation: inventory (`Engine`, `EngineVersion`, `EnvironmentKind`, `Host`), tables (`SchemaName`, `Name`), columns (`DataType`, `IsNullable`, `IsPrimaryKey`, `IsUnique`, `DefaultValue`, `ReferencesTableId` → db_tables, `ReferencesColumn`), saved SQL (`Kind`, `Sql` 200 000), migrations/backups/restores (`Kind`, `Status`, `OccurredAtUtc`, `Location`, `SizeBytes`). |
| `infra_assets`, `dns_records`, `backup_schedules` | Infrastructure items (`Kind`, `ParentAssetId` → infra_assets, provider/plan/region/IP/endpoint, `Status`, `RenewalDate`, `AutoRenew`, `ReminderDaysBefore`, `CostMinor`, `Cycle`, `SubscriptionId` → subscriptions, `OperatingSystem?`, `WebServer?`), DNS records, backup schedules (`Frequency`, `RetentionDays`, `Location`, `LastSucceededOn`, `AssetId`, `DatabaseId`). Index `(UserId, RenewalDate)`. |
| `monitored_endpoints`, `monitor_results`, `monitor_incidents` | Monitor configuration (user-written) and server-generated results (`CheckedAtUtc`, `IsUp`, `StatusCode`, `DurationMs`, `Error`, `SslExpiresAtUtc`, `ConsecutiveFailures`, `IsManual`; index `(EndpointId, CheckedAtUtc)`) and incidents (`StartedAtUtc`, `ResolvedAtUtc`, `Reason`, `FailedChecks`; index `(EndpointId, ResolvedAtUtc)`). Results older than 7 days are deleted with a delete change. |
| `clients`, `quotations`, `invoices`, `billing_lines`, `payment_milestones`, `invoice_payments` | Freelance: clients (contact, `TaxId`, `PaymentTermsDays`, `MaintenanceTerms`), quotations and invoices (`Number` – index `(UserId, Number)`, dates, `Status`), lines (`QuantityMilli`, `UnitPriceMinor`, `TaxRateBps`; quotation XOR invoice), milestones (`AmountMinor`, `Status`, `InvoiceId`), payments (`AmountMinor`, `ReceivedOn`, `AccountId` → financial_accounts). `projects.ClientId`, `projects.BudgetMinor`, `projects.ShowInPortfolio`, `transactions.ProjectId` → projects, `infra_assets.ClientId`. A payment's income is a `transactions` row with `SourceType = 'InvoicePayment'` and a deterministic id (unique source index). |
| `project_environments` | `ProjectId`, `Name`, `Kind` (Development/Testing/Staging/Production), `Url`, `Branch`, `Notes`, `SortOrder`. No credentials. |
| `dev_issues` | `ProjectId`, `Title`, `Description`, `Severity`, `Priority`, `Status` (Open/Investigating/InProgress/Resolved/Verified/Reopened/Closed), `EnvironmentId` → project_environments, `EnvironmentText`, `AffectedVersion`, `FixedVersion`, `FixedInReleaseId` → project_releases, `StepsToReproduce`, `ExpectedBehavior`, `ActualBehavior`, `ErrorLog` (100 000), `RootCause`, `Resolution`, `RelatedRefs`, `Tags`, `TaskItemId` → task_items, `ReportedAtUtc`, `ResolvedAtUtc`, `ClosedAtUtc`. Index `(UserId, ProjectId, Status)`. Screenshots are `documents` with `LinkedEntityType = 'DevIssue'`. |
| `code_snippets` | `Title`, `Description`, `Language`, `Category`, `Tags`, `IsFavorite`, `UsageExample`, `ProjectId`. |
| `snippet_files` | `SnippetId`, `FileName`, `Language`, `Content` (200 000), `SortOrder`. |
| `snippet_revisions` | `SnippetId`, `SnippetFileId`, `FileName`, `Content`, `CapturedAtUtc` – previous versions. |
| `task_items` (additions) | `DevStage` (nullable), `AcceptanceCriteria`, `ActualMinutes`, `ReleaseId` → project_releases. Index `(UserId, ProjectId, DevStage)`. Kinds add Epic/UserStory/Improvement/TechDebt. |
| `notes` (additions) | Kind adds `Knowledge`; `KnowledgeType`, `ProjectId` → projects, `SourceUrl`. |

### Personal operating system (0.16.0, migrations `PersonalOs` and `InfraDetails`)

Twelve tables with the usual columns and foreign keys to records of the same user. All links to goals, projects, skills and similar are optional, except `client_interactions.ClientId`.

| Table | Key columns and rules |
|---|---|
| `decision_entries` | `Title`, `DecidedOn`, `Context`, `Options` (one per line), `Choice`, `Reasoning`, `ExpectedOutcome`, `Confidence` 1–5, `ReviewOn` (not before the decision), `ReviewedOn`, `ActualOutcome`, `OutcomeRating` 1–5, `GoalId`, `ProjectId`, `Tags`. |
| `life_events` | `Title`, `Kind`, `EventDate`, `RepeatsYearly`, `Description`, `GoalId`, `Tags`. Index `(UserId, EventDate)`. |
| `period_reviews` | `Kind` (Week/Month/Quarter/Year), `StartDate`, `EndDate`, the answers (`WentWell`, `DidNotWork`, `Improved`, `Unfinished`, `TimeWasted`, `NextChanges`) and `Rating` 1–5. One per kind and start date (validated). The figures of a review are calculated, never stored. |
| `library_items` | `Title`, `Author`, `Kind` (Book/Article/Video/Course/Paper/Documentation/Other), `Status` (Later/InProgress/Finished/Dropped), `Url`, `TotalUnits`, `CurrentUnit` (≤ total), `StartedOn`, `FinishedOn`, `Rating`, `Notes`, `Tags`, `SkillId`. |
| `record_links` | A link between any two records: `FromType`, `FromId`, `ToType`, `ToId`, `Label`. No foreign keys, because the target can be of any type; one link per pair, in either direction. Indexes `(UserId, FromId)`, `(UserId, ToId)`. |
| `learning_topics` | `Title`, `Area`, long texts (`Concept`, `HowItWorks`, `Architecture`, `Examples`, `OwnExplanation`, 50 000), `Exercises`, `Notes`, the date of each step (`UnderstoodOn`, `VisualizedOn`, `ImplementedOn`, `ExplainedOn`, `RevisedOn`), `NextRevisionDate`, `AssessmentScore` 0–100 with `AssessedOn`, `SkillId`, `RoadmapId`, `ProjectId`, `SortOrder`. |
| `learning_entries` | `Topic`, `LearnedOn`, `Details`, `WhyItMatters`, `PracticalUse`, `Examples`, `RelatedConcepts`, `SelfAssessment` 1–5, `NextRevisionDate`, `RevisedOn`, `LearningTopicId`, `SkillId`, `ProjectId`. |
| `architecture_diagrams` | `Title`, `Kind`, `DiagramText` (50 000, one connection per line, drawn on the device; text with credentials is refused), `Notes`, `ProjectId`, `InfraAssetId`. |
| `service_incidents` | `Title`, `Severity`, `Status` (Investigating/Identified/Monitoring/Resolved), `StartedAtUtc`, `ResolvedAtUtc` (required when resolved), `Impact`, `Timeline`, `RootCause`, `Resolution`, `Prevention`, `ProjectId`, `InfraAssetId`, `DeploymentId`. Written by the user; `monitor_incidents` are the automatic ones. |
| `client_interactions` | `ClientId`, `ProjectId`, `Channel`, `OccurredAtUtc`, `Summary`, `Agreed`, `FollowUpOn`, `FollowUpDone`. |
| `asset_items` | Things owned or owed that are no account, investment or loan: `Name`, `Kind` (Property/Vehicle/Gold/Electronics/Deposit/Receivable/OtherAsset/OtherLiability), `ValueMinor`, `Currency`, `ValuedOn`, `PurchaseCostMinor`, `PurchasedOn`, `LoanId`, `IncludeInNetWorth`, `IsClosed`, `Notes`. |
| `salary_allocations` | One plan per `Month` (first day): `SalaryMinor` and its split into `CommitmentsMinor`, `EssentialsMinor`, `EmergencyMinor`, `GoalsMinor`, `InvestmentsMinor`, `FlexibleMinor` (the parts must add up to the salary), `TransactionId`, `ConfirmedAtUtc`, `Notes`. A plan only: it never creates or changes a transaction. |

`infra_assets` gains `OperatingSystem` and `WebServer` (nullable) and the kind `CloudAccount`.

## Device schema (Drift, `mobile/lib/core/db/app_database.dart`)

| Table | Columns |
|---|---|
| `records` | PK `(entityType, id)`, `data` (JSON in server format), `version` (last server-acknowledged, 0 = never synced), `isDeleted`, `dirty`, `sortKey`, `searchText`, `parentId`, `updatedAtMs`. Indexes `(entityType, isDeleted, sortKey)`, `(dirty)`, `(entityType, parentId)` (schema v2). |
| `outbox` | `seq`, `mutationId`, `entityType`, `entityId`, `operation`, `baseVersion`, `payload`, `status` (pending/rejected/conflict), `lastError`, `serverPayload`, `serverVersion`, `attempts`. Index `(entityType, entityId)` (schema v5). |
| `key_values` | Sync cursor and the record types known at the last pull (`sync.cursor`, `sync.types`), session, settings, dashboard layout, search history, dismissed insights, signal settings (`signals.settings`), payday checklist, automation rules, assistant consent, time of the last backup. Keys and tokens for outside services are in the Android keystore, not here. |
| `media_days` | Playing time per day, kind and media id (schema v4). Never synced. |

The new entities need no new Drift tables (they live in `records`). **Schema version 2** (home fitness) adds the index `idx_records_type_parent (entityType, parentId)` for routine-step and meal-plan child lookups; the upgrade only creates the index and keeps every row (tested v1 → v2). Built-in rows keep a local tombstone when deleted so re-seeding never brings them back; the player's running state is `workout.player` and cue settings `workout.cues` in `key_values`. `SignalDay` and `TransactionDraft` are **device-only** by default: `LocalStore.deviceOnly` writes them without outbox entries until the user enables "Sync signal data", which queues the existing rows. `apiRequestRun`, `automationRun`, `assistantChat` and `assistantMessage` exist on the device only and are **never** synced (`LocalStore.neverSynced`). Schema versions 4 (`media_days`) and 5 (outbox index) only add. An app skips record types it does not know; after an update that adds types, the sync engine pulls everything once more.

**Ids of generated records** are UUIDv5 values of the account and the origin of the record (`LocalStore.scopedId`), so two devices of one account create the same record and two accounts never share one. `LocalStore.recordId` keeps an id that an earlier version gave the record.

**Android-side store (Kotlin, `SharedPreferences` `core360_signals`, app-private, excluded from backups):** signal settings, the plan pushed by the app (sleep/study/shift windows), the streaming carry state (screen on/off, current foreground app, step-counter baseline), daily aggregates (pruned after 60 days), per-hour notification counts (`notif:{date}`), parsed payment drafts (kept 2 days for de-duplication) and the workplace geofence centre. Raw usage events and notification text are never stored.

## Migrations

```bash
cd backend
dotnet tool restore
# create a migration after changing entities
dotnet ef migrations add <Name> -p src/Core360.Infrastructure -o Persistence/Migrations
# apply (uses CORE360_DESIGN_CONNECTION or the default local connection)
CORE360_DESIGN_CONNECTION="Host=localhost;Database=core360;Username=core360;Password=..." dotnet ef database update -p src/Core360.Infrastructure
# regenerate the reviewed SQL script
dotnet ef migrations script -i -p src/Core360.Infrastructure -o ../docs/sql/initial_schema.sql
```
The API can also apply migrations at start-up with `Database__MigrateOnStartup=true` (default in Development and in docker-compose).

### Rolling back 0.16.0

`PersonalOs` and `InfraDetails` only add twelve tables and two nullable columns. To go back to 0.15.0, remove them before starting the older API. This drops the new tables with their records, so export the data first:

```bash
dotnet ef database update ShiftSyncCab -p src/Core360.Infrastructure
```

Upgrade, rollback and a second upgrade were checked on PostgreSQL 18 with a row in each of the 117 older tables; the older data stayed unchanged.

### Goal-aware fitness profile (0.6.0)

`planning_profiles.FitnessGoal` is a nullable string enum (`gain`, `lose` in JSON; `Gain`, `Lose` in EF storage). Null requests the first-launch goal selection. The existing planning profile owns fitness settings; no parallel profile or weight history is introduced. EF migration `GoalAwareFitness` adds the nullable column. Device schema v3 stores the optional field in the existing JSON records and preserves pending mutations and history.
