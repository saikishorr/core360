# Changelog

All notable changes to Core360. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow SemVer.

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
