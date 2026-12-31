# Changelog

All notable changes to Core360. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow SemVer.

## [0.16.1] - 2026-12-31 - Blue again

- The app has its original blue colours again, in light and dark mode. The black and gold look of 0.16.0 is gone; its new pages, side bar and dashboard stay as they are.
- Work shifts in the planner and calendar, night shifts, and "Invested" and "Principal share" in Invest360 are light blue in dark mode, so they can be seen. Before 0.16.0 they were dark blue on a dark card.

## [0.16.0] - 2026-12-31 - Personal operating system

All earlier records, pages and settings are kept. The new features work offline and without an account. Anything that needs a server or an outside service says so and is off until you turn it on.

**Before upgrading a server:** back up the database, and update the server before the apps, because an older server refuses the new record types. The upgrade adds 12 tables and two columns and changes no existing data.

### Assistant and automation

- Add an assistant (⋮ menu, or Ctrl+J) that answers from your own records on the phone, for example "Plan my day", "How much can I spend today?" or "Which projects need attention?".
- Optional: connect a language model – Claude, any OpenAI-compatible service, or a model on your own server. You choose which areas it may read, can check the exact text before it is sent, and confirm every task, reminder, note or learning topic it suggests.
- Add automation (⋮ menu): eight rules that add tasks and reminders, for example when a shift overlaps an event, a salary arrives or a domain is about to expire. All are off by default, never change or delete your records, and can be undone step by step.

### Knowledge, learning and career

- Add a Knowledge page with one search over notes, learning entries, library, snippets and decisions, a graph of linked records, "What I learned" entries with revision dates, and a library for books, articles, videos and courses.
- Notes have a Markdown editor with preview, checklists you can tick while reading, and links to other records.
- Add learning topics (AWS, Linux, networking, databases and more) with five steps – understand, visualise, implement, explain, revise –, a self-test and a suggestion of what to learn next.
- Add a skill matrix, a check of a job description against your skills, and a career timeline.

### Life and money

- Add a decision journal that asks you later how a decision turned out, and a timeline of milestones and important dates.
- Add Net worth & health: emergency fund, savings rate and EMI share, each with its calculation, plus expenses that are unusually high for their category.
- Add assets (property, vehicles, gold, deposits) to the net worth, a salary plan, and a loan payoff calculator for extra payments.
- Add an income tax estimate for India (tax year 2026-27, new and old regime) for salaried residents below 60. Surcharge and capital gains are not included.

### DevDesk

- Add an architecture lab that draws diagrams from a short text, a template or a documented database.
- Add incidents with timeline, root cause and prevention, and client conversations with follow-up dates.
- Projects can show the last push, commits, open issues and the latest release from GitHub (read-only, off by default).
- Servers record their operating system and web server, and show their monitors and backups.

### Analytics, backup and integrations

- Add Analytics & review (⋮ menu): 17 measures compared by day, week, month, quarter or year, each with its definition and a table of its values, and a guided review of a period.
- Backups can be encrypted with a password, include document files and are read back to check them. Restoring first shows what would be added; nothing on the phone is overwritten or deleted.
- Add Settings → Integrations, which shows what is connected, what needs your server and what is not available. Events and shifts can be saved as a calendar file (.ics).

### Design

- New black and gold look in dark and light mode, a side bar and two dashboard columns on wide screens, keyboard shortcuts, and a grouped quick-add menu.
- More dashboard cards: coming up, revision, net worth, websites and incidents, weekly review. Cards without content no longer leave gaps.

### Fixed: data and sync

- Fix: recurring payments due on the 29th to 31st skipped February and then stayed on the 3rd.
- Fix: with several accounts on one server, the second person's close-outs, payday checklists, starter files, revision decks, grocery drafts and drafts of a shared bank account were refused. If this happened to you, delete the refused records and add or import them again.
- Fix: records of a type that your version did not know yet were skipped by sync and stayed missing after the update. The app now fetches everything once after such an update.
- Fix: one restored record with an invalid id stopped the whole sync. Such records are left out and shown in the preview.
- Fix: turning on "Sync signal data" also queued the API request history, which belongs on the phone only.
- Fix: a meal slot without foods broke the whole diet day.
- Fix: leaving a form with unsaved changes discarded them without asking.
- Fix: a monitor whose last check was long ago still looked up or down; old results are now marked as saved.

### Fixed: speed

- Saving and syncing no longer slow down with many unsent changes (restoring 20,000 records: 50 seconds before, about one now).
- With years of data (measured with 40,000 records), saving a task no longer takes seconds, and the dashboard, task list and analytics open more than ten times faster.
- Server search is about ten times faster for words not searched before.

### Fixed: display and accessibility

- Fix: empty pages, quick add, the job stage selector and thirteen dropdowns overflowed on small phones, with large text or with long names. The calendar, coloured cards and labels now also fit with Android's largest text size.
- Fix: the notes page failed when a note had no date.
- Status colours are readable in light mode, checkboxes have names for screen readers, links on dashboard cards are large enough to tap, and income and expenses can be told apart without red and green.

### Security

- Signing out also deletes exported reports and readable backups from the app's private storage.
- Grocery and fitness CSV exports are protected against spreadsheet formulas, like the other exports.
- Server: stronger password hashing (existing passwords are upgraded at the next sign-in), and replies no longer name the server software.
- Diagrams and incidents that contain a password or a private key are refused, as in the other DevDesk records.
- Android: Guava, a library used by the media player, is set to a version without a known vulnerability.
- Details and open points: [SECURITY.md](SECURITY.md).


## [0.15.0] - 2026-12-29 - Timed workouts and Android 7 import

- Add timed workouts that need no rep counting, like "Burn 100 Calories": Chest Day, Back Day, Leg Day, Arm Day, Push Day and Pull Day, with 19 new exercises. Existing setups get them automatically.
- Add a Kegel routine for the pelvic floor and core (about 6 minutes). The timer says when to squeeze and when to relax.
- Add weekly splits with one workout a day: a body part a day, or push, pull, legs. Choose one in Home fitness or the weekly plan; your previous plan can be restored.
- The exercise library can be filtered by chest, back, legs, arms, push, pull and pelvic floor.
- The workout voice uses one word for intervals of 10 seconds or less, so it no longer talks over them.
- Fix: JSON files could not be selected on Android 7 to 9 (starter file, backup restore, revision decks, Postman collections). The same fix covers log and Markdown reports and HEIC documents. A wrong file type is now explained.
- For contributors: a `versioning` skill in `.claude/skills` describes the version, build and release steps and checks them.


## [0.14.2] - 2026-12-28 - Repeats, export and health check

- Fix: repeating tasks completed through the server follow your own time zone, so weekday and month-end repeats no longer land a day off.
- Fix: in the app, yearly repeats from 29 February fall on 28 February, and repeats keep their time of day when the clocks change.
- "Export all my data" now saves the complete export as a file you can share and restore, instead of showing the first 20,000 characters.
- Server: new `GET /health/ready` also checks the database. `GET /health` is unchanged.


## [0.14.1] - 2026-12-28 - Sync fixes and security hardening

### Sync

- Fix: a record linked to one created later (for example a task given a new goal before syncing) was uploaded first and rejected. Linked records now go first.
- Fix: editing and then deleting a synced record before the next sync no longer conflicts with itself. Changes made on another device still ask you.
- Fix: a new record deleted while its first upload was under way, or after the reply was lost, no longer comes back.
- Fix: a change saved at the same moment as another could be missed by your other devices.
- Fix: temporary database problems are retried instead of being shown as rejected changes.
- Fix: many long notes no longer block sync by exceeding the server's request limit. A single record that is too large is set aside for you, and the rest still syncs.
- Fix: correcting a rejected change clears the old rejection, so edits from other devices arrive again.
- Rejected changes in Settings → Sync can be sent again with **Try again**, not only discarded.

### Security

- Password changes and account deletion end every session immediately; the device that changed the password stays signed in.
- Signing in to a different account asks before erasing the previous account's data; it is never mixed or uploaded.
- The PIN cool-down survives app restarts, and nothing is shown until the lock state is known.
- Fix: a dropped connection or busy server no longer signs you out.
- **Before upgrading a server:** the example `JWT_SIGNING_KEY` is refused, and `X-Forwarded-*` is accepted only from private networks unless `ForwardedHeaders:KnownNetworks` is set.
- Details: [security assessment](docs/audits/SECURITY_ASSESSMENT_2026-12-28.md).


## [0.14.0] - 2026-12-27 - Weight-gain plan

- Add a Weight-gain plan page with target-weight progress, charts, estimated dates, weekly summary and recommendations.
- Add an optional upper/lower dumbbell program and six-meal Indian budget plan (vegetarian Saturday); reversible from setup.
- Today's plate shows calories, protein, carbs and fat per meal, preparation tips, affordable swaps, "Ate all" and missed-meal options.
- Meals and workouts avoid cab, preparation and commute time; missed workouts move to a free slot.
- Fix: saved calorie surplus, protein and weekly gain range are now used on the device.


## [Unreleased] - 2026-12-16 - Windows APK builder

- Add `apk-builder.cmd` to open a local HTML page with APK build controls, live status/logs, retry and downloads.
- Add `build-apks.cmd` for native Command Prompt builds without Git Bash, sharing the same version/signing setup and output naming as the existing shell workflow.
- See [builder instructions](scripts/apk_builder/README.md). The page and direct builds use an exclusive lock to prevent overlapping builds.


## [Unreleased] - 2026-12-15

- Preserve completed routine/workout history during shift regeneration; include overtime and cancel completed-activity reminders.
- Reschedule elapsed generated tasks automatically when no explicit planning-mode preference exists; preserve locks and future-day reservations. Account for recorded sleep and workload in energy eligibility.
- Add ProjectRelay, DevMedic, ReleaseGuard and WorkLens entry points using existing DevDesk records, plus dashboard planning and actionable weekly-review enhancements.
- Automated verification and configuration/device limits: [completion report](docs/AUTOMATION_COMPLETION_REPORT.md).


## [0.11.0] - 2026-11-29 - Restore live radio

- Restores Radio Browser live radio independently of Audius: India-first search and language/tag/country filters, favourites, recent stations, Live now, data saver, ICY titles, notification/widget integration, device-only radio listening totals and bounded reconnects.
- Radio defaults off under Settings ? Media ? Live radio. HTTPS streams only; no account, API key or audio downloads. Audius remains removed. Existing local folders and queues are retained.
- Version `0.11.0+18`; no schema or backend changes. See [source terms and privacy](docs/music-sources.md).

## [0.10.1] – 2026-11-29 – Local music folders

### Added
- Music folder browsing with sorted album-art covers, song counts and total duration, Play folder / Shuffle, saved view preference, and header/system Back navigation.
- Private folder-name derivation for Android 7–9 and Android 10+: only folder names and stable ids reach Flutter.

### Changed
- Music remains local-only. The unreleased Audius and live radio experiment, online settings, clients and API-key configuration have been removed.
- Track the Android Gradle wrapper so full/lite CI builds work on a fresh checkout.
- Version `0.10.1+17`; no database schema or backend changes.

## [0.7.0] – 2026-11-27 – Local media player and home screen widgets

### Added
- Offline LifeOS photo gallery, landscape video player with resume, and background music player with artwork, queue, shuffle/repeat and a three-action media notification. Includes device filename search and a Today widget playing-track/pause row.
- Android Tasks (resizable 2×2 to 4×2), Finance (2×1), Habit tracker (4×2), Fitness (4×1), and Now Playing (4×1) widgets alongside Today and Clean streak. Task rows open their editor; habit circles complete today's target without opening the app; Fitness starts the planned routine or shows completed kcal; native music buttons control the audio service.
- Widget refresh after record/playback changes and an offline WorkManager refresh every 15 minutes, including local-only sessions. Finance also has hourly platform refresh. Light/dark widget surfaces use the design tokens.
- Added `photo_manager`, `chewie`, and `on_audio_query` alongside the existing playback/permissions packages. A vendored BSD-3-Clause-licensed `on_audio_query_android` build-only patch supports AGP 9. Existing in-place MediaStore reading and custom video controls remain the media access path; media files are never copied, cached or synced.

### Changed
- Music notifications expose exactly Previous, Play/Pause, Next; dismissal stops playback. Now Playing widgets receive current title, artist and artwork URI with serialized updates.
- Background widget habit actions use `LocalStore.save`, reject stale dates and archived/missing habits, and cannot double-log repeated taps. Shared Drift isolates, a database busy timeout, and a snapshot refresh on app resume support background writes.
- App version is `0.7.0+11`; no backend entities or schema migrations.

## [0.6.0] – 2026-11-26 (unreleased) – Invest360 phase 1 and home fitness

### Added - Goal-aware home fitness and diet
- First-launch gain/lose cards and Settings > Fitness; changing goals requires confirmation, updates targets and switches the stable-id meal plan and strength schedule atomically while keeping all logged history.
- Loss program: equipment-free bodyweight strength circuit (3 sets, 60-second rests), an approval-only progression ladder, and a lighter Indian home-food plan with raita, controlled grain portions and vegetarian Saturdays.
- Goal-aware targets: gain +400 kcal and 1.8 g/kg protein; lose -500 kcal and 2.0 g/kg protein with a BMR floor. Milkshake is a gain-only 500 kcal option. Trend suggestions use goal-specific thresholds and remain approval-only.
- Nullable `PlanningProfile.fitnessGoal` (`gain`/`lose`), additive EF migration `GoalAwareFitness`, regenerated PostgreSQL schema and Drift schema v3. Existing profiles choose their goal on their next fitness visit. Existing sync, planner, capacity, close-out, reviews, search, exports, backup, notifications and Today widget use the same records.
- Decisions: Burn 100 is capped at two scheduled days for both goals, resolving the conflicting four-day loss template. Its 615 seconds cover active work and rests; the 10-second preparation countdown makes 625 seconds elapsed. Trend boundary values are inclusive to match the supplied test vectors.

### Added – Home workout player, weight-gain program and home diet plan
- **12 new LifeOS entities** (now 112): equipment, exercises, workout routines and steps, workout sessions, weekly training slots, foods, meal plans/days/slots/items and diet rules – REST, sync, search, exports, backup/restore and the starter import. Planning profile gains the diet setup; close-out gains "Workout done / partly / skipped" and "Ate to plan". Migration `HomeFitnessAndDiet` (additive, existing profiles get the defaults); device schema v2 (parent index, data kept).
- **Timed workout player** (full screen, offline): get-ready countdown, exercise / rest states, countdown ring, cues, "Next: …" in rests and the last 5 s, 3-2-1 beeps, on-device text-to-speech and vibration (each switchable), pause/resume, skip, previous, +10 s rest, "switch sides" at half time, "Done set" for rep sets with reps and load pre-filled from the last session. Wall-clock timing with the target end stored, an ongoing countdown notification, background cue notifications and restore after the process is killed. Finish screen: duration, exercises done/skipped, kcal estimate, RPE, notes → one `WorkoutSession` and one workout log.
- **Built-ins with stable ids:** 1 × 10 kg and 2 × 5 kg dumbbells, 29 exercises with cues and a variation ladder, "Burn 100 Calories" (14 × 30 s, 15 s rest → 10:15), Full Body A/B (75 s between sets), the Mon/Wed/Fri A/B template with optional Tue/Thu conditioning (max twice a week) and weekend walks, 30 approximate Indian home foods, a 7-day weight-gain plan with a vegetarian Saturday and the banana–peanut milkshake add-on. Seeding twice, on two devices or after a starter import never duplicates.
- **Routine builder:** duplicate built-ins (read-only), drag to reorder, time or reps, sets, load, rest per step; only exercises your equipment allows; warnings for missing equipment.
- **Planner:** workouts in shift-free windows (never inside a shift or within an hour of the sleep block), meals anchored to waking, sleep, the workout and the shift; they move with shifts and keep your edits (server hook and device, same ids). Workouts count towards weekly capacity as Fitness.
- **Diet:** calculated target with every input (BMR, activity, surplus, approved adjustment, conditioning added back), protein/fat/carbs, portions of roti/rice/milk/peanuts scaled to the target, today's plate (tick to log, swap within the diet class), hydration +500 ml on workout days, weekly grocery list (CSV, FinTrack draft that never posts), Saturday rule enforced in the editor and on the server, quick "Log food" with a warning on veg days.
- **Intelligence (approval only):** double progression (add a set → slow tempo → harder variation, with the sessions as the reason), deload weeks, weight-gain rate from 7-day moving averages (+150 / −100 kcal or "weigh in"), also as server insights.
- **Everywhere else:** dashboard cards (today's workout, today's plate, weight trend), weight-goal card with the moving-average rate, reviews (sessions vs planned, training time, progression events, kcal/protein vs target, weight change) and their Excel/PDF exports, a fitness CSV export, notifications (workout, chosen meal slots, Saturday veg-day note – each switchable, quiet hours and snooze), Quick Add (Log food, Workout) and a home-widget line "Workout: Full Body A · 35 min".
- One-time safety note: "Stop if you feel pain; check with a doctor if you have a medical condition." Calorie and nutrition figures are labelled as estimates.

### Added – Invest360
- **Invest360** inside FinTrack: investment accounts and folios (Groww, NJ Wealth or any platform – last 4 characters of a client code only), instruments (stocks, ETFs and fund schemes with ISIN check-digit validation and AMFI scheme codes), buy / sell / dividend / split / bonus transactions with charges, prices with source, market date and freshness, SIP plans with step-up, and an investment profile with exposure limits.
- Portfolio dashboard: current value, cost, unrealised and realised gains, dividends, movement since the previous price, XIRR, holdings, asset / sector / market-cap allocation, concentration alerts, SIP commitments and next instalments, data caveats; holding detail with FIFO lots and review warnings; SIP calculator with three editable scenarios, principal vs growth, inflation-adjusted value and the SIP needed for a target.
- AMFI published NAVs: on-demand refresh and a 6-hourly server job. Other sources (Groww API, licensed exchange data, fundamentals, IPO filings) are listed as not connected – no prices are scraped or invented.
- FinTrack integration: one cash movement per trade (new `investment` transaction type – never income or expense), net worth includes holdings, safe-to-spend reserves SIP instalments. Migration `Invest360Foundation` (additive).
- Audit documents in `docs/invest360/`.
- **Paper portfolios:** test your own ideas with notional cash. Trades are entered at the day's price (pre-filled from your latest recorded price), cannot be backdated or edited later, must fit the notional cash and the units held, and never touch FinTrack, net worth or your real portfolio. Results show cash, holdings value, gain on starting cash and the move since each entry. `GET /invest/paper`. Migration `InvestPaperPortfolio` (additive).
- **Value history:** month-end portfolio values worked out from your recorded trades and prices, with money added or withdrawn, market gain, monthly returns and the largest drawdown; months where a holding had no price are shown at cost and left out of returns. Reviews show the value at the start and end of the period. `GET /invest/history`.
- **Investment review in Reports:** each period's review (and its Excel/PDF export) shows money invested, sale proceeds, realised gains, dividends, SIP instalments recorded or missed, research reviews and decisions, triggered price alerts and today's portfolio value, and flags missed SIPs, due reviews, unpriced or stale holdings and concentration.
- **Research journal:** record the thesis for a company or fund before deciding – supporting data, expected developments, risks, valuation assumptions, planned duration, what would make you reconsider and the decision – with automatic version history of the thesis, "then vs now" (price at research vs latest, holding, duration elapsed) and review reminders. `GET /invest/journal`. Migration `InvestResearchJournal` (additive).
- **Invest360 hardening:** the transaction editor checks over-selling against your other trades before saving and warns before deleting a purchase that later sales depend on; provider price history is thinned after 400 days to month-ends; SIP instalments appear in the LifeOS calendar and a monthly portfolio review reminder is planned.
- **Watchlists and price alerts:** follow instruments with their latest recorded price, its date and the move since you added them; alerts when a newly recorded price rises to / falls to a level, enters your own research range or moves by at least a percentage – once per price, as a local notification after sync (new notification category, quiet hours respected). SIP reminders the day before each instalment. `GET /invest/alerts`. Migration `InvestWatchlistsAndAlerts` (additive).

### Fixed
- FinTrack accent darkened to emerald 700 (`#047857`): white text on filled FinTrack buttons failed WCAG AA contrast (3.77:1, now ≈5.5:1).
- Reminders for website monitoring, domain/SSL/hosting renewals and backups, scheduled deployments and the opt-in energy / pre-shift forecast prompts were never scheduled on the device: the notification service did not load those records. It now loads every record type the planner reads (guarded by a test).

### Added (continued)
- **Import & reconcile** (Invest360 → Import & reconcile): import trades from CSV or Excel exports with automatic column detection, a full preview, duplicate detection by trade reference or identical trade, and safety checks (no uncovered sales, amounts must match quantity × price); optional FinTrack cash recording (off by default for history). Check holdings against a broker or CAS statement without changing records.

## [0.5.0] – 2026-11-25 (unreleased) – DevDesk, phase 1 (developer workspace)

### Added
- **DevDesk – the fourth module** (teal accent). The bottom bar is now Home · Life · Finance · Career · Dev; Quick Add moved to a floating button (with DevDesk actions: dev task, bug, snippet, tech note).
- **DevDesk dashboard:** project counts (active / paused / completed / archived / ideas), pending and overdue development tasks, tasks per workflow stage, open and critical bugs with a severity breakdown, average fix time ("no data" until a bug is resolved), deadlines (overdue + next 14 days: project targets, milestones, dev tasks), upcoming and recent releases, recent technical notes, quick actions. Filter by project; projects section filters by status; sections can be hidden and reordered (Customise DevDesk). `GET /devdesk/summary?projectId=`.
- **Software projects** extend the existing CareerOS projects (no second project store): type (website, mobile app, API, SaaS, desktop, open source, freelance, library), category, priority, current version, card colour, logo document, linked personal goal; environments (development / testing / staging / production with URL and branch – never credentials). Project workspace with Overview (stack, links, environments, milestones, goal, requirements and notes in Markdown, estimate vs actual), Tasks, Bugs, Releases (timeline with linked tasks and fixes) and Docs (technical notes, snippets, attachments). CareerOS project links open the workspace.
- **Development tasks** are ordinary tasks (so they appear in the daily planner and calendar without duplicates) with a workflow stage Backlog → Planned → In progress → Code review → Testing → Completed, new kinds epic / user story / improvement / technical debt, acceptance criteria, actual time and the release they ship in. Stage and status stay consistent on server and device (ticking a task in the planner completes its stage). Kanban (drag between stages), list and 14-day agenda views, per project or across projects.
- **Bug tracker:** severity, priority, status (open, investigating, in progress, resolved, verified, reopened, closed), environment, affected / fixed version and release, steps to reproduce, expected vs actual behaviour, error log, root cause, resolution, related commits / PRs, screenshots and files (attachments), resolved / closed timestamps set automatically. Statistics, severity breakdown, resolution history, "Plan a fix task" (one linked planner task).
- **Snippet library:** snippets with several files, 15 languages (C#, PHP, JavaScript, TypeScript, SQL, Python, Dart, HTML, CSS, Java, Bash, PowerShell, JSON, YAML, text), built-in syntax highlighting, copy to clipboard, favourites, categories and tags, usage examples, related project, search across titles, tags and code, and automatic version history (previous content kept on every change, restore in one tap). Snippets are stored text and never executed.
- **Knowledge base** on the existing notes (kind *Knowledge base*): knowledge type (concept, troubleshooting, error & fix, SQL, command, installation, server config, API docs, architecture decision, best practice, resource), project, source link, Markdown rendering (headings, lists, quotes, code blocks with highlighting, inline code, links), `[[Note title]]` cross-references with backlinks and "create missing note", attachments, full-text search.
- **Release management:** releases get a title, status (planned, in progress, released, cancelled – existing releases count as released), type (major, minor, patch, pre-release, hotfix) with Semantic Versioning checks and next-version suggestions, breaking changes, known issues, GitHub release link and published time. The release screen lists linked completed and open tasks, fixed bugs and open bugs affecting the version, adds completed tasks that are in no release (after you confirm the selection), and generates a **draft changelog** (features, improvements, bug fixes, breaking changes, known issues) that you review and edit before saving or publishing. `GET /devdesk/releases/{id}/changelog-draft` (never saves). Migration `ReleaseManagement`.
- **Deployment tracking:** deployments of a version to an environment (taken from the project environment when chosen) with branch, commit, release, schedule, status (planned, in progress, succeeded, failed, rolled back, cancelled – start/finish times set automatically), release notes, tickable pre-deployment / migration / post-deployment checklists (sensible templates), rollback instructions (shown first after a failure) and notes. History per project or across projects with success rate ("no data" until one finishes) and environment filter; a project *Deploys* tab, release links, a dashboard section and a reminder an hour before a scheduled deployment (new notification category). Marking a deployment succeeded with unticked checklist items asks first. Core360 tracks deployments only – it never runs them. `/devdesk/summary` adds `deployments`, `recentDeployments`, `scheduledDeployments`. Migration `Deployments`.
- **Development time tracking:** start / pause / resume / stop a timer on a project or task (from the DevDesk dashboard, a project, a task or the time screen) with a live clock; only one timer can run at a time (the app offers to stop the current one; the server rejects a second). Add forgotten time as manual entries (start + duration, optional billable flag). *DevDesk → Development time* shows today / this week / this month: total, by day, by project with share, estimate vs actual per task and every session. A task's actual time is its tracked time, or the manually entered value when nothing was tracked. Weekly/monthly reviews show development hours ("Not tracked" when there are none). `GET /devdesk/time?from=&to=&projectId=`. Migration `DevTimeTracking`.
- **Engineering analytics** (*DevDesk → Analytics*, per project or all): completed vs pending tasks, project progress, bugs by severity (all and open), median and mean fix time, estimate accuracy (actual vs estimate for completed tasks with both, overruns), releases and development time per month (last 6 months), deployment success rate, open technical debt and this month's achievements (milestones, releases, critical/high fixes, shipped features). Missing data is shown as such, never as 0; hours and counts are described as activity, not productivity. Computed on the device from your records.
- **API workspace** (*DevDesk → API workspace*): collections of saved requests (method, URL with `{{variables}}`, query, headers, JSON/text/form body, bearer / basic / API-key auth per collection or request, folders) and environments (development / testing / staging / production) with plain variables. **Secret variable values are kept only in the phone's secure storage** – the server rejects stored secret values and literal auth tokens. Requests are sent from the phone only when you tap Send; anything other than GET/HEAD/OPTIONS and anything to a production environment asks first. Response status, time, size, headers and pretty-printed JSON; a run history of the last 30 runs per request stays on this device with secrets, auth headers and cookies masked. Postman v2.0/2.1 import (folders, query, headers, raw/urlencoded bodies, bearer auth, variables – secret-looking values dropped) and export (secrets exported by name only). Migration `ApiWorkspace`.
- **Database workspace** (*DevDesk → Databases*): an inventory of databases (engine, version, environment, host – never credentials), schema documentation with tables, columns (type, nullability, primary key, unique, default, description) and foreign-key relationships ("referenced by"), an importer that reads `CREATE TABLE` statements from a schema dump or migration (PostgreSQL, MySQL, SQL Server and SQLite syntax; table- and column-level keys; re-importing skips documented tables), Markdown export of the schema, saved SQL (queries, views, procedures, functions, triggers, migrations, scripts) with highlighting and favourites, and a migration / backup / restore log with "last successful backup". Documentation only: Core360 never connects to a database or runs SQL. Migration `DatabaseDocs`.
- **Infrastructure** (*DevDesk → Infrastructure*): domains, subdomains, hosting, VPS/dedicated servers, database servers, SSL certificates and services with provider, plan, region, IP, endpoint, environment, status, renewal/expiry date, auto-renew and cost per cycle; DNS records per domain; backup schedules (daily/weekly/monthly, retention, location, "done today"). Renewal states (due soon within the reminder window, overdue/expired), monthly cost overview, reminders at the reminder lead and 3 days before (new notification category) and when a backup is due; a dashboard section for expiring domains, SSL and overdue backups; `/devdesk/summary` adds `renewals` and `backupsOverdue`. **Track cost in FinTrack** creates one linked subscription after you confirm (multi-year costs spread per year) and "Renewed" moves both dates – nothing is duplicated. Passwords and private keys are rejected. Migration `Infrastructure`.
- **Website & API monitoring** (*DevDesk → Monitoring*): monitors for public URLs (GET/HEAD, expected status, interval ≥ 5 min, failure threshold, timeout; at most 25 enabled). A server background worker (`Monitoring:Enabled`, `Monitoring:TickSeconds`, `Monitoring:MaxChecksPerRun`) performs the real checks and records status code, response time, errors and the TLS certificate expiry; an incident opens after the threshold of consecutive failures and resolves on the next success; results are kept 7 days. Check now (one manual check a minute). The app shows status only from recorded checks ("No checks yet" otherwise), 24 h / 7 day uptime, response times, incidents and SSL expiry; a dashboard health section; reminders after sync while a monitor is down (hourly) and when a certificate expires within 14 days. Checks refuse private, loopback, link-local/cloud-metadata and other non-public addresses, both when saving and when connecting (DNS rebinding), never send credentials and never follow redirects. Migration `Monitoring`.
- **Freelance** (*DevDesk → Freelance*): clients (contact, billing address, GSTIN, payment terms, maintenance and hosting/renewal responsibilities; projects and infrastructure items can belong to a client), quotations and invoices with line items (decimal quantities, rates, discounts, tax % per line – totals in exact paise, tax rounded per line), automatic numbering (`INV-2026-001`, `QUO-2026-001`), quotation → invoice and payment milestone → invoice conversions (after confirmation), states derived from payments and the due date (draft, sent, partly paid, paid, overdue, cancelled), invoice/quotation PDF to share, outstanding / overdue / received this month on the freelance screen, the client page and a dashboard section. **Recording a payment adds the income to FinTrack exactly once** (same transaction id on the phone and the server, `sourceType = InvoicePayment`); removing the payment removes it; overpayments and cancelling paid invoices are refused. `GET /devdesk/freelance`. Migration `Freelance`.
- **Project budgets & profitability:** projects get an optional budget and FinTrack transactions an optional DevDesk project. The project overview, analytics and `GET /devdesk/projects/{id}/finance` show income (payments on the project's invoices – counted once – plus other income tagged to it), tagged expenses (expected entries excluded), profit, margin and budget used (over-budget warning), with the project's recurring infrastructure cost shown separately so paid bills are not counted twice. Migration `ProjectFinance`.
- **Career links:** a project's *Career* section suggests – only from its own records – adding "Shipped …" and completed milestones to the work journal as achievements, adding tech-stack items you do not have as skills, and a resume line once something shipped; each is applied only when you tap *Approve* (the resume line is copied). Projects marked *Show in my portfolio* appear in *CareerOS → Portfolio*, shareable as Markdown. Migration `Portfolio`.
- **DevDesk intelligence** (server rules + the same rules on the device, shared thresholds): active projects with no activity for 21 days (*Pause project*), critical bugs open for more than 2 days (*Plan a fix task*), budget at 90 % or over, renewals due without auto-renew or overdue, open tasks over their estimate (*Re-estimate* to actual + 25 %), overdue backups and production databases without a backup schedule (*Add a daily schedule*), 3+ finished items in no release and no release for 30 days (*Plan release x.y.0*), long tasks due on a shift day (*Move to the next free day*). Every insight explains its numbers; actions are applied only after approval, and the approval dialog now says whether it creates or changes a record.
- **Secret masking:** text that looks like credentials (private keys, AWS/GitHub/Slack/Stripe/Google keys, JWTs, bearer tokens, connection-string and URL passwords, `password=`/`api_key:` assignments) is masked in code blocks, Markdown and error logs, with a warning and an explicit reveal.
- Entities (server + device, versioned, soft-deleted, synced): `ProjectEnvironment`, `DevIssue`, `CodeSnippet`, `SnippetFile`, `SnippetRevision`; new fields on `Project`, `TaskItem` (`DevStage`, `AcceptanceCriteria`, `ActualMinutes`, `ReleaseId`) and `Note` (`KnowledgeType`, `ProjectId`, `SourceUrl`). Migration `DevDeskFoundation` (non-destructive; existing projects get type *Other* and priority *Medium*).

### Fixed
- Accessibility (automated guideline tests on DevDesk screens, light and dark): code-block copy/reveal and snippet favourite buttons have full 48 dp tap targets; the DevDesk teal is now teal-800 (#115E59) in light mode for WCAG AA text contrast on tinted pills; DevDesk floating buttons use dark text on the light dark-mode accent; delete/cancel buttons use a lighter red in dark mode.
- Dialogs with text fields (changelog review, schema import, API secrets, record payment) no longer dispose their controllers while the dialog is still closing.

### Changed
- `notes` moved after tasks in the entity registry (parents before children for export/import) because knowledge notes can reference projects.
- `KanbanBoard` accepts a custom column function.

## [0.4.0] – 2026-11-25 (unreleased) – Planning concepts (Batch A)

### Added
- **Sleep debt and energy forecast:** a configurable sleep target (*Settings → Planning settings*) and a rolling 7-day sleep debt from confirmed sleep (by wake-up date, so overnight sleep counts once; days without an entry are unknown, not zero). Before each scheduled shift a rule-based forecast (low / medium / high) scores last sleep vs target, sleep debt, hours awake by the end of the shift, the gap since the previous shift and – after 3 or more – your own check-ins after similar sleep. Every rule is shown with its points and numbers. Dashboard card, `/forecast` screen, opt-in pre-shift notification (90 min before), `GET /dashboard/energy-forecast`. Personal tracking only.
- **Weekly capacity planner:** free hours per (Monday-based) week = 168 h − shifts (only the part inside the week, so overnight shifts across Sunday/Monday are split) − sleep target × 7 − routine meal blocks − commute × shift days (manual commute in planning settings). Commitments (exam prep, job prep, fitness, project, learning) get hours per week; allocated vs free with a *tight* (≥ 90 %) and *overcommitted* (> 100 %) warning. Actual hours per commitment from study sessions, close-out actuals of routine items and completed tasks (new optional `commitmentId`, or the commitment's roadmap/skill/project) – per day the larger of study and close-out so the same time is not counted twice. Life → Weekly capacity, dashboard card, weekly review section, `GET /dashboard/capacity`.
- **Revision engine:** decks of question/answer cards with SM-2 scheduling (integer ease so server and device round identically), review session (Again / Hard / Good / Easy with the next interval shown), due reviews in the daily planner and on the dashboard. **Exam mode:** exam with date, subject → topic syllabus with marks weight, coverage %, accuracy per subject/topic from reviews (including previous-year questions), mock-test log (score, time, weak topics), countdown and required vs actual pace (marks per week). **Interview mode:** decks linked to a job application and/or skill. JSON import for decks and syllabi (`format: core360-revision`, template in `docs/templates/core360-revision-template.json`). `GET /revision/due`, `GET /revision/exams/{id}/progress`.
- **Safe-to-spend today:** from your payday (planning settings), income received this cycle, recurring income still due, spending so far, and commitments still due before payday (bills, subscriptions, recharges, unpaid EMIs, SIPs, savings-goal amounts) → today's safe-to-spend and days until payday. Updates as soon as an expense or payment draft is confirmed; negative when overspent. Dashboard card, Finance → Safe to spend (with the worked-out breakdown), home-screen widget line, `GET /finance/safe-to-spend`.
- **Recharge prediction:** subscriptions can be a *prepaid recharge* with plan validity; the next due date = last recharge + validity (server hook and editor), "Recharged" action, reminder says "recharge due".
- Entities (server + device, versioned, soft-deleted, synced): `PlanningProfile`, `Commitment`, `Exam`, `SyllabusTopic`, `MockTest`, `ReviewDeck`, `ReviewCard`, `CardReview`; new fields `CommitmentId` (StudySession, RoutineItem, TaskItem), `Subscription.Kind/ValidityDays/LastPaidOn`, `PlanningProfile.PaydayDayOfMonth`. Migrations `PlanningAndForecast`, `Commitments`, `RevisionEngine`, `SafeToSpend`.

## [0.3.0] – 2026-11-25 (unreleased) – Shift-worker features

### Added
- **Shift-anchored routines:** routine templates (shift days, off days, optional per shift template) with sleep/meal/study/workout/custom items anchored to shift start/end (± offset) or a time of day, duration and reminder. Creating, editing, bulk-scheduling, cancelling or deleting a shift regenerates that day's planner blocks (deterministic ids, same on server and device); blocks you edited are never overwritten. Short recovery windows (sleep opportunity below your minimum) are flagged in the planner, on the routines screen, on the dashboard and via `GET /dashboard/recovery`.
- **Energy & sleep:** one-tap energy check-ins (1–5, optional note) from the app, the widget or opt-in prompts at shift start, mid-shift and shift end (respect quiet hours, snoozable); post-shift sleep log pre-filled from phone signals or the routine; sleep disruptions (unlocks during confirmed sleep); weight goal card with current/target, 4-week rate and projected date.
- **Shift-end close-out:** one screen for quick expenses with recent-category chips, payment drafts, the day's routine checklist (done / partly / skipped, actual study minutes pre-filled) and an optional energy check-in; opt-in close-out reminder; widget button "Close out today". Planned vs actual is stored per item; plan adherence (items completed, study planned vs actual, meals, days with spending, close-out and spending streaks) on the dashboard, in weekly/monthly reviews and via `GET /dashboard/adherence`.
- **Passive Signals (Android, every signal opt-in, off by default):** screen & unlock aggregates (UsageStats, approximate on Android 7–8.1), longest phone-free stretch, sleep estimate, late-night screen time, distraction/study-app minutes and doomscroll sessions in study blocks, steps and still stretches on shift, workplace geofence → actual shift times and overtime. Read on app open and by one 4-hourly WorkManager job (battery not low, no network); only daily aggregates leave the Kotlin layer; device-only unless you enable syncing; view, export and delete in Settings → Passive signals.
- **Notification-based capture (Android, opt-in):** allow-listed payment/bank/UPI/food apps are parsed (₹/Rs./INR, debited/credited/paid to/received from/spent at) into **draft** transactions, de-duplicated across notifications; confirm in the close-out, the drafts list or from the notification. Food orders can log a meal; salary credits create a customisable payday checklist; per-hour interruption counts (counts only).
- **Insights:** energy after short sleep, after shift changes / short recovery gaps, and after late-night screen time; routine drift; distraction during study blocks; study below plan; flat weight trend; food spending pace vs budget; interruption peaks in study/sleep windows; recurring payments → subscription. Each needs minimum data, shows its numbers and suggests an action that is applied only on approval (device and server).
- Dashboard cards: last night's sleep (estimated or confirmed), phone-free stretch, energy trend, plan adherence, recovery windows, weight goal, food vs budget, payments to confirm (each hidden until it has data). Widget lines: phone-free stretch and pending drafts.
- Entities (server + device, versioned, soft-deleted, synced): `RoutineTemplate`, `RoutineItem`, `RoutineLog`, `DayCloseOut`, `EnergyCheckIn`, `SignalDay`, `TransactionDraft`; new fields on `CalendarEvent`, `HealthRecord`, `Goal`. Migrations `ShiftRoutines`, `EnergyAndWeight`, `CloseOut`, `PassiveSignals`, `PaymentDrafts`.
- Kotlin JVM unit tests (`./gradlew :app:testDebugUnitTest`): signal processing and payment parsing/de-duplication.

### Changed
- Write hooks now also run on deletes (REST); deleting a record on the device runs local hooks too.
- A deleted record can be restored by an upsert whose base version equals the deleted version (generated blocks); on the device an unsent delete is cancelled instead.
- Notification categories: `routine`, `energy` (opt-in), `closeOut` (opt-in); notifications can open a screen when tapped.

## [0.2.0] – 2026-11-24 (unreleased)

### Added
- **Recovery:** clean-day streak (habit marked `icon: recovery`), daily check-in, SOS screen (breathing timer, reasons, coping actions, urge intensity and triggers), journal of urges and slips (a slip restarts the streak), setup checklist.
- **Focus Shield (Android):** on-device DNS filter via `VpnService` – built-in adult domain list and keywords, Cloudflare for Families upstream (1.1.1.3), optional blocking of X/Twitter, Reddit and Tumblr, custom domains, DoH/bypass endpoints blocked, Always-on VPN support, notification when another VPN replaces it, 15-minute cooling-off before it can be turned off or loosened.
- **Home-screen widgets (Android):** "Today" (streak, tasks due, savings pace, month spending, SOS / quick add) and "Clean streak" (days + SOS), updated whenever data changes.
- **Starter file import:** friendly JSON template (rupees, YYYY-MM-DD, tolerant enum names) for habits, goals + milestones, savings goals, accounts, budgets, subscriptions, loans, employment + salary, skills, roadmaps, projects, job applications, certifications, tasks, health baseline and notes; same validation as the editor; deterministic ids make re-imports safe; ChatGPT prompt in `docs/templates/`.
- Savings pace (per day / week / month until the target date) on server (`SavingsPlanCalculator`) and device (`SavingsPace`) with shared test vectors.

### Changed
- Welcome screen leads with "Start using Core360" (local-only); sign-in/registration explain that they need your own Core360 server.
- Document storage: upload/download endpoints, per-user file system blob store, size/type limits, SHA-256, version history; documents screen, attachments on tasks and job applications, open/share on device.
- Exports: PDF personal review, Excel workbook (review, transactions, budgets), shareable CSV; device JSON backup and restore.
- Background sync with WorkManager (15 min, network required); document uploads after each push.
- Docker volume and backups for uploaded files.

### Security
- Server-managed fields (`storageKey`, `sha256`, `sizeBytes`) can no longer be set by clients through the generic write pipeline.

## [0.1.0] – 2026-11-24 – Foundation + MVP modules (unreleased)

### Added
- **Backend (ASP.NET Core 9):** modular monolith, PostgreSQL schema for LifeOS/FinTrack/CareerOS/platform (51 tables) with initial EF migration; generic, validated, versioned entity pipeline exposed through REST (`/api/v1/{resource}`) and offline sync (`/api/v1/sync/push|pull`); JWT auth with rotating refresh tokens, lockout, rate limiting, audit log, export and account deletion; finance read models (balances, month summary, cash flow, net worth), dashboard aggregate, global search, rule-based intelligence engine; Swagger; Dockerfile, docker-compose, backup script; 42 automated tests.
- **Mobile (Flutter 3.50):** encrypted offline-first database with outbox and sync engine (conflict resolution UI); welcome/sign-in/register and local-only mode; PIN/biometric app lock with auto-lock; customisable dashboard; LifeOS (tasks with list/Kanban/calendar, planner, shifts incl. overnight & bulk rota, calendar, habits, health, goals, notes/journal, reminders); FinTrack (accounts, transactions, transfers, budgets, savings, investments, loans/EMI, subscriptions, recurring, categories, charts); CareerOS (applications Kanban, interviews, skills gap analysis, roadmaps, study sessions, projects, work journal summaries, employment & salary → FinTrack, certifications); global search; insights with approval; reports & reviews with CSV export; local notifications with quiet hours and snooze; recurring tasks; light/dark themes; 29 automated tests.
- **Docs:** README, AGENTS, ARCHITECTURE, DATABASE_SCHEMA (ER diagram), API_DOCUMENTATION, DESIGN_SYSTEM, ROADMAP, DEVELOPMENT_PROGRESS, SECURITY.
- **CI:** GitHub Actions workflow (backend build/test/migrate/docker, mobile analyze/test/APK).

### Not yet included
See DEVELOPMENT_PROGRESS.md → "Known issues / remaining work".
