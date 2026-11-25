# Core360 – Database Schema

* **Server:** PostgreSQL (tested with 17/18). Migrations: `backend/src/Core360.Infrastructure/Persistence/Migrations`. Generated idempotent SQL: [`docs/sql/initial_schema.sql`](docs/sql/initial_schema.sql) – **92 tables (+ `__ef_migrations_history`)**. Migrations: `InitialSchema`, `ShiftRoutines`, `EnergyAndWeight`, `CloseOut`, `PassiveSignals`, `PaymentDrafts`, `PlanningAndForecast`, `Commitments`, `RevisionEngine`, `SafeToSpend`, `DevDeskFoundation`, `ReleaseManagement`, `Deployments`, `DevTimeTracking`, `ApiWorkspace`, `DatabaseDocs`, `Infrastructure`, `Monitoring`, `Freelance`, `ProjectFinance`, `Portfolio`.
* **Device:** SQLite (Drift) encrypted with SQLite3MultipleCiphers – generic `records` table + `outbox` + `key_values` (see below).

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
| `day_close_outs` | `Date` (one per day, validated), `WorkShiftId`, `CompletedAtUtc`, `ExpensesLogged`, `DraftsConfirmed`. |
| `energy_check_ins` | `AtUtc`, `Level` 1–5, `Context`, `WorkShiftId`, `Note`. Index `(UserId, AtUtc)`. |
| `planning_profiles` | One live row per user (validated): `SleepTargetMinutes` (default 480), `CommuteMinutes?`, `PaydayDayOfMonth?` (1–31, clamped to the month's last day). |
| `commitments` | `Name`, `Kind`, `WeeklyMinutes`, `IsActive`, `GoalId?` (FK), `RoadmapId?`/`SkillId?`/`ProjectId?` (plain ids, validated – commitments are registered before CareerOS so children can reference them), `SortOrder`. `study_sessions`, `routine_items` and `task_items` have `CommitmentId?` (FK). |
| `notes` | `Kind` (note/journal), Markdown `Content`, `Category`, `Tags`, `IsFavorite`, `EntryDate`, `Mood`. |

### FinTrack
| Table | Key columns / rules |
|---|---|
| `financial_accounts` | `AccountType`, `Currency`, `OpeningBalanceMinor`, `OpeningDate`, `AccountNumberLast4` (only last 4 digits), `CreditLimitMinor`, `IncludeInNetWorth`. **Balances are derived**, never stored. |
| `financial_categories` | `Kind` (Income/Expense), one level of `ParentCategoryId`. 20 editable defaults are seeded per user. |
| `transactions` | `TransactionType` (Income/Expense/**Transfer**/Adjustment), `Status` (Cleared/Pending/Expected), `AmountMinor`, `AccountId`, `ToAccountId`, `CategoryId`, `OccurredAtUtc`, `Merchant`, `PaymentMethod`, `Tags`, `RecurringTransactionId`, `SourceType`/`SourceId` (unique when set → no duplicate generated income). Index `(UserId, OccurredAtUtc)`. |
| `recurring_transactions` | Templates with `Frequency`, `Interval`, `NextDueDate`, `AutoPost`. Postings use deterministic ids. |
| `budgets` | `CategoryId?` (null = overall), `LimitMinor`, `Month?` (null = every month), `AlertThresholdPercent`. |
| `savings_goals`, `savings_contributions` | Target/date; contributions ± with optional transaction link. |
| `investments` | `InvestedAmountMinor`, `CurrentValueMinor` (manual valuation), `Units`, `InterestRateBps`, `SipAmountMinor`, maturity. |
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
| `infra_assets`, `dns_records`, `backup_schedules` | Infrastructure items (`Kind`, `ParentAssetId` → infra_assets, provider/plan/region/IP/endpoint, `Status`, `RenewalDate`, `AutoRenew`, `ReminderDaysBefore`, `CostMinor`, `Cycle`, `SubscriptionId` → subscriptions), DNS records, backup schedules (`Frequency`, `RetentionDays`, `Location`, `LastSucceededOn`, `AssetId`, `DatabaseId`). Index `(UserId, RenewalDate)`. |
| `monitored_endpoints`, `monitor_results`, `monitor_incidents` | Monitor configuration (user-written) and server-generated results (`CheckedAtUtc`, `IsUp`, `StatusCode`, `DurationMs`, `Error`, `SslExpiresAtUtc`, `ConsecutiveFailures`, `IsManual`; index `(EndpointId, CheckedAtUtc)`) and incidents (`StartedAtUtc`, `ResolvedAtUtc`, `Reason`, `FailedChecks`; index `(EndpointId, ResolvedAtUtc)`). Results older than 7 days are deleted with a delete change. |
| `clients`, `quotations`, `invoices`, `billing_lines`, `payment_milestones`, `invoice_payments` | Freelance: clients (contact, `TaxId`, `PaymentTermsDays`, `MaintenanceTerms`), quotations and invoices (`Number` – index `(UserId, Number)`, dates, `Status`), lines (`QuantityMilli`, `UnitPriceMinor`, `TaxRateBps`; quotation XOR invoice), milestones (`AmountMinor`, `Status`, `InvoiceId`), payments (`AmountMinor`, `ReceivedOn`, `AccountId` → financial_accounts). `projects.ClientId`, `projects.BudgetMinor`, `projects.ShowInPortfolio`, `transactions.ProjectId` → projects, `infra_assets.ClientId`. A payment's income is a `transactions` row with `SourceType = 'InvoicePayment'` and a deterministic id (unique source index). |
| `project_environments` | `ProjectId`, `Name`, `Kind` (Development/Testing/Staging/Production), `Url`, `Branch`, `Notes`, `SortOrder`. No credentials. |
| `dev_issues` | `ProjectId`, `Title`, `Description`, `Severity`, `Priority`, `Status` (Open/Investigating/InProgress/Resolved/Verified/Reopened/Closed), `EnvironmentId` → project_environments, `EnvironmentText`, `AffectedVersion`, `FixedVersion`, `FixedInReleaseId` → project_releases, `StepsToReproduce`, `ExpectedBehavior`, `ActualBehavior`, `ErrorLog` (100 000), `RootCause`, `Resolution`, `RelatedRefs`, `Tags`, `TaskItemId` → task_items, `ReportedAtUtc`, `ResolvedAtUtc`, `ClosedAtUtc`. Index `(UserId, ProjectId, Status)`. Screenshots are `documents` with `LinkedEntityType = 'DevIssue'`. |
| `code_snippets` | `Title`, `Description`, `Language`, `Category`, `Tags`, `IsFavorite`, `UsageExample`, `ProjectId`. |
| `snippet_files` | `SnippetId`, `FileName`, `Language`, `Content` (200 000), `SortOrder`. |
| `snippet_revisions` | `SnippetId`, `SnippetFileId`, `FileName`, `Content`, `CapturedAtUtc` – previous versions. |
| `task_items` (additions) | `DevStage` (nullable), `AcceptanceCriteria`, `ActualMinutes`, `ReleaseId` → project_releases. Index `(UserId, ProjectId, DevStage)`. Kinds add Epic/UserStory/Improvement/TechDebt. |
| `notes` (additions) | Kind adds `Knowledge`; `KnowledgeType`, `ProjectId` → projects, `SourceUrl`. |

## Device schema (Drift, `mobile/lib/core/db/app_database.dart`)

| Table | Columns |
|---|---|
| `records` | PK `(entityType, id)`, `data` (JSON in server format), `version` (last server-acknowledged, 0 = never synced), `isDeleted`, `dirty`, `sortKey`, `searchText`, `parentId`, `updatedAtMs`. Indexes `(entityType, isDeleted, sortKey)`, `(dirty)`. |
| `outbox` | `seq`, `mutationId`, `entityType`, `entityId`, `operation`, `baseVersion`, `payload`, `status` (pending/rejected/conflict), `lastError`, `serverPayload`, `serverVersion`, `attempts`. |
| `key_values` | Sync cursor, session, settings, dashboard layout, search history, dismissed insights, signal settings (`signals.settings`), payday checklist. |

The new entities need no new Drift tables (they live in `records`). `SignalDay` and `TransactionDraft` are **device-only** by default: `LocalStore.deviceOnly` writes them without outbox entries until the user enables "Sync signal data", which queues the existing rows.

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
