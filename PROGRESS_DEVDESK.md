# Progress – DevDesk (developer workspace, 4th Core360 module)

Next step: P2.4 – GitHub (read-only). Blocked on the user: needs a GitHub OAuth App client id (device flow, no secret). Without it, continue with P2.5 engineering analytics, then Phase 3.

Resume with: `continue — read PROGRESS_DEVDESK.md and resume from "Next step".`
Branch: `feature/devdesk` (from `feature/concepts-batch-a` @ `7586cec`). One commit per ticked sub-task.

## Reuse analysis (what already exists)
- **Projects**: CareerOS `Project` (name, description, tech stack, repo/deployment URL, status Idea/Planning/Active/OnHold/Completed/Archived, dates, requirements, notes, `ExternalRepoRef`), `ProjectMilestone`, `ProjectRelease`. DevDesk *extends* these – no second project table. OnHold = "paused".
- **Tasks**: LifeOS `TaskItem` already has `ProjectId`, `ParentTaskId` (subtasks), `Kind` (task/feature/bug/chore…), estimates, `TaskDependency`, `TaskChecklistItem`, a shared `KanbanBoard` widget and the planner. Development tasks stay `TaskItem`s, so they appear in the planner/calendar without duplicates.
- **Notes**: LifeOS `Note` (Markdown content, tags, category, favourite). The knowledge base is `Note` with `Kind = Knowledge` – one notes store.
- **Attachments/screenshots**: `Document` is `ILinkable` (`LinkedEntityType/Id`), reused for bug screenshots, logos and project files.
- **Reminders/notifications, search, export/import, sync, conflict handling**: driven by `EntityRegistry` / `entity_types.dart` – new entities get them automatically.
- **Finance**: `Subscription`, `RecurringTransaction`, `Transaction` – reused for hosting/domain costs and freelance income (Phase 3/4), never duplicated.

## Design decisions (fixed)
- New domain namespace `Core360.Domain.DevDesk`; module key `dev` (device `AppModule.dev`, teal accent).
- **Dev workflow** on `TaskItem.DevStage` (Backlog → Planned → InProgress → CodeReview → Testing → Completed), nullable so personal tasks are untouched. Stage and the generic `Status` are kept consistent by one pure rule (`DevWorkflow.Normalize`) on both sides: a stage change sets the status; a status change (e.g. ticking a task in the planner) moves the stage.
- New task kinds: epic, userStory, improvement, techDebt (enums are strings – existing rows unaffected).
- **Bugs** are a dedicated entity `DevIssue` (severity, environment, versions, repro steps, expected/actual, logs, root cause, resolution, refs, timestamps, statuses Open/Investigating/InProgress/Resolved/Verified/Reopened/Closed). Optional `TaskItemId` links a planner task that works on it. Legacy `kind = bug` tasks keep working.
- **Snippets**: `CodeSnippet` + `SnippetFile` (multi-file) + `SnippetRevision` (previous content captured automatically when a file changes – server hook + device hook). Snippets are inert text, never executed.
- **Knowledge base**: `Note.Kind = Knowledge` + `KnowledgeType`, optional `ProjectId`, `SourceUrl`. Cross-references are `[[Note title]]` links with backlinks; rendered by an in-app Markdown subset renderer (no new package).
- Navigation: bottom bar becomes Home · Life · Finance · Career · Dev, with Quick Add moved to a centre floating button (5 destinations max, all four modules one tap away).
- Missing data is reported as `null` ("no data"), never as 0.

## Checklist
### Phase 1 – Core DevDesk foundation
- [x] P1.1 Server domain: Project extensions, `ProjectEnvironment`, TaskItem dev fields, `DevIssue`, `CodeSnippet`/`SnippetFile`/`SnippetRevision`, Note knowledge fields, `DevDeskMath` (workflow normalize, progress, bug stats, summary) + unit tests (shared vectors)
- [x] P1.2 Server: registry, FKs/indexes, validators, hooks (issue timestamps, snippet revisions), migration `DevDeskFoundation`, `GET /devdesk/summary`, integration tests, regenerate initial_schema.sql
- [x] P1.3 Device: entity types, parent fields, forms, `devdesk.dart` maths (same vectors), workflow normalisation in `LocalStore.save`, snippet-revision local hook, unit tests
- [x] P1.4 Device: navigation (Dev tab + centre quick add), DevDesk dashboard (counts, deadlines, bugs, releases, notes, quick actions, show/hide + order, project/status filter), routes
- [x] P1.5 Device: project workspace (Overview, Tasks Kanban/list/calendar, Bugs, Releases, Docs, Environments), bug tracker with statistics, widget tests
- [x] P1.6 Device: snippet library (syntax highlighting, copy, favourites, files, version history, filters) + knowledge base (Markdown, [[links]], backlinks, type filter), global search routing, widget tests
- [x] P1.7 Docs (CHANGELOG, ARCHITECTURE, DATABASE_SCHEMA, API, README, ROADMAP, DEVELOPMENT_PROGRESS), full runs, APK

### Phase 2 – Development operations
- [x] P2.1a Release management (server): `ProjectRelease` status/type/title/changelog/breaking changes/known issues/GitHub URL/published time, `SemVer` + `ChangelogBuilder` shared maths + unit tests, validator, migration `ReleaseManagement`, `GET /devdesk/releases/{id}/changelog-draft` (never saves), integration tests, schema SQL
- [x] P2.1b Release management (device): same maths (vectors), release form, release screen (linked tasks/bugs, assign unreleased completed work with confirmation, generate draft → edit → publish), tests
- [x] P2.2a Deployment tracking (server): `Deployment` entity + validator, `DeploymentRules`/`DeploymentStats` shared maths + unit tests, migration `Deployments`, deployments in `/devdesk/summary`, integration tests, schema SQL
- [x] P2.2b Deployment tracking (device): same maths, form with checklist templates, deployment history + detail with tickable checklists and rollback notes, dashboard section, reminders for scheduled deployments, tests
- [x] P2.3a Time tracking (server): `DevTimeEntry` (timer state + manual entries) + validator (one active timer, consistent times), `TimeTracking` shared maths (start/pause/resume/stop, elapsed, task actuals, day/project totals) + unit tests, migration `DevTimeTracking`, `GET /devdesk/time`, integration tests, schema SQL
- [x] P2.3b Time tracking (device): same maths, timer controls (hub, task detail, project), manual entries, time report (day/week/month, per project, estimate vs actual), LifeOS weekly review hours, tests
- [ ] P2.4 GitHub (read-only): OAuth device flow, token in secure storage/server data protection, repos import, commits/branches/issues/PRs/releases/workflows with caching, pagination, rate limits – *needs a GitHub OAuth App client id from the user*
- [ ] P2.5 Engineering analytics screen

### Phase 3 – Technical workspace
- [ ] P3.1 API workspace (collections, requests, environments with secret variables, history, Postman import/export, no auto-run of destructive methods)
- [ ] P3.2 Database documentation (inventory, schema/tables/columns, saved queries – never executed)
- [ ] P3.3 Infrastructure (domains, servers, SSL, DNS, plans, renewals → FinTrack subscriptions, backup schedules; no passwords/keys in fields)
- [ ] P3.4 Website/API monitoring (server-side scheduled checks, thresholds, incidents, notifications; no simulated results)

### Phase 4 – Advanced integration
- [ ] P4.1 Freelance: clients, quotations, invoices, payment milestones → FinTrack income without duplicates
- [ ] P4.2 Budgets/profitability, career portfolio/journal/resume links, DevDesk intelligence rules (approval before changes)

### Phase 5 – Production readiness
- [ ] P5.1 Security review (secret masking/scanner, export protection, logs), performance, offline/sync tests, accessibility, docs

## Log
- P1.1 ✅ Domain/DevDesk/DevDeskEntities.cs (ProjectEnvironment, DevIssue, CodeSnippet, SnippetFile, SnippetRevision, enums), Project/TaskItem/Note extensions, Common/DevDeskServices.cs (DevWorkflow, IssueRules, BugStats, DevDeskMath), DevDeskTests (16 vectors).
- P1.2 ✅ Registry (+5 entities, notes moved after tasks so knowledge notes can reference projects), FKs + 2 indexes, DevDeskRules.cs (project/env/issue/snippet validators, SnippetRevisionHook), TaskItemValidator runs DevWorkflow.Normalize, DevDeskService + GET /devdesk/summary, migration DevDeskFoundation (applied to local PostgreSQL), DevDeskApiTests (2), initial_schema.sql regenerated. dotnet 77+44 green.
- P1.3 ✅ AppModule.dev (teal), 5 entity types (+ note moved after tasks to match the registry), parent fields, forms (project type/priority/version/colour/goal, dev stage/acceptance/actual/release on tasks, knowledge fields on notes, environment, bug, snippet, file), core/domain/devdesk.dart (same vectors), snippets.dart (highlighter + languages), secrets.dart (secret scanner/masking), LocalStore.save applies DevWorkflow/IssueRules, snippet-revision local hook. flutter 117/117, analyze clean.
- P1.4 ✅ Shell: Home · Life · Finance · Career · Dev + Quick Add floating button (dev quick actions added); DevDesk hub (devdesk_hub.dart) with overview, workflow pipeline, deadlines, bugs, projects (status filter), releases, recent notes, quick actions; project filter; show/hide + reorder (devdesk.layout); /dev routes. Built together with P1.5–P1.6 (shared imports), committed once.
- P1.5 ✅ project_workspace.dart: projects list, workspace tabs Overview/Tasks/Bugs/Releases/Docs (environments, milestones, links, goal, markdown requirements, release timeline, attachments), DevTaskBoard (Kanban by stage with drag, list, 14-day agenda, kind filter), /dev/tasks; CareerOS project routes now open the workspace (old duplicate screens removed); KanbanBoard gains columnOf. bug_screens.dart: tracker with stats, severity breakdown, filters, resolution history, detail with status change, plan-a-fix task link, attachments.
- P1.6 ✅ snippet_screens.dart (search incl. code, language/favourite filters, highlighted multi-file view, copy, secret masking, version history + restore), knowledge_screens.dart (search, type filter, Markdown view, [[links]] resolve/create, backlinks, attachments), core/widgets/code_view.dart + markdown_view.dart, core/domain/knowledge.dart, search routes for new types. devdesk_ui_test (7). flutter 124/124, analyze clean.
- P1.7 ✅ CHANGELOG 0.5.0, API (DevDesk resources + /devdesk/summary), DATABASE_SCHEMA (70 tables, DevDesk section), ARCHITECTURE (DevDesk module), README, ROADMAP (DevDesk phases), DEVELOPMENT_PROGRESS (verification log + phase). App 0.5.0+5; dist/Core360-0.5.0-{universal,arm64-v8a,armeabi-v7a}.apk. Final: dotnet 77+44, flutter 124, analyze clean.
- P2.1a ✅ ProjectRelease gains Title, Status (Planned/InProgress/Released/Cancelled, existing rows Released), ReleaseType, Changelog, BreakingChanges, KnownIssues, GitHubReleaseUrl, PublishedAtUtc; Common/ReleaseServices.cs (SemVersion parse/compare/next, ChangelogBuilder); ProjectReleaseValidator (semver when typed, unique version per project, published time follows status); GET /devdesk/releases/{id}/changelog-draft (read-only, unreleased completed tasks, suggested versions); migration ReleaseManagement applied locally; ReleaseTests (21 vectors), ReleaseApiTests. dotnet 98+45.
- P2.1b ✅ core/domain/release.dart (SemVersion, ReleaseRules, ChangelogBuilder, ReleaseWork – same vectors), LocalStore normalises releases, release form (title/type/status/breaking/known issues/changelog/GitHub URL, semver check), release_screens.dart (/dev/releases/:id: linked/open tasks, fixed and affecting bugs, add unreleased completed work after confirmation, draft review dialog → save or publish, copy), New release menu with next versions, releases tab/dashboard/search open the release screen; docs updated. release_test (7). flutter 131/131, analyze clean.
- P2.2a ✅ Deployment entity (project, release, environment + kind taken from it, versionName, branch, commit, status Planned/InProgress/Succeeded/Failed/RolledBack/Cancelled, scheduled/deployed/finished times, release notes, migration/pre/post checklists as Markdown task lists, rollback, notes) – named VersionName because Version is the sync version; DeploymentRules (timestamps, checklist progress) + DeploymentStats (success rate, null without finished) in ReleaseServices.cs; DeploymentValidator; summary gains deployments/recent/scheduled; migration Deployments applied locally; DeploymentTests (3), DeploymentApiTests. dotnet 101+46.
- P2.2b ✅ Deployment entity type + parent field, LocalStore takes the environment kind and normalises times, DeploymentRules/DeploymentStats + checklist items/toggle in release.dart (same vectors), deployment form with checklist templates, deployment_screens.dart (history with stats + environment filter, detail with Start/Succeeded/Failed/Rolled back/Cancel, tickable checklists, warning before success with open items, rollback first after failure, copy commit), project Deploys tab, release screen deployments, dashboard section, NotifyCategory.deployment (1 h before), search route; docs. deployment_test (6). flutter 137/137, analyze clean.
- P2.3a ✅ DevTimeEntry (project, task, description, state Running/Paused/Stopped, started/lastResumed/stopped, accumulatedSeconds, manual, billable); Common/TimeTrackingServices.cs (Start/Pause/Resume/Stop/Manual, ElapsedSeconds, Validate, Summarize by local start day/project/task, TaskActualMinutes = tracked else manual); DevTimeEntryValidator (one active timer per user, task in same project); GET /devdesk/time (from/to/projectId, active timer); migration DevTimeTracking applied locally; TimeTrackingTests (3), TimeTrackingApiTests. dotnet 104+47.
- P2.3b ✅ DevTimeEntry entity type, core/domain/time_tracking.dart (same vectors, startTimer with single-active check, formatElapsed), manual-entry form (start + duration → stopped entry), time_screens.dart (ActiveTimerCard with live clock + pause/resume/stop, project/task picker, /dev/time report: today/week/month, by day, by project, estimate vs actual, sessions), timer section on the DevDesk dashboard, Start timer/Time report on project overview, Track time on task detail, tracked actuals on the board and project overview, development hours in reviews; docs. time_tracking_test (6). flutter 143/143, analyze clean.
