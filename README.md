# Core360 – Personal operating system

**Life, Wealth and Career in Sync.** An offline-first personal operating system for Android, with an optional self-hosted sync server, for people who want to run their tasks, shifts, money, learning and projects from one app.

![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14-0175C2?logo=dart&logoColor=white)
![.NET](https://img.shields.io/badge/.NET-9-512BD4?logo=dotnet&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17%2B-4169E1?logo=postgresql&logoColor=white)
![Android](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)

## Overview

Core360 joins four connected modules: **LifeOS** (time and wellbeing), **FinTrack** (money, including the **Invest360** portfolio tracker), **CareerOS** (work and learning) and **DevDesk** (developer workspace). A customisable dashboard, a knowledge base, analytics, automation rules, explained recommendations and an assistant connect them. The Flutter app stores everything in an encrypted on-device database and works fully offline, with no account needed. If you deploy the ASP.NET Core backend, you can sign in and sync across devices: every record is versioned, conflicts are detected, and you resolve them yourself instead of having changes overwritten silently.

Version **0.16.1** (build 27). Media: local music folders plus opt-in live radio. Enable Settings → Media → Live radio, then open Music → Radio. Audius remains removed. See [CHANGELOG.md](CHANGELOG.md) and the [APK downloads](https://github.com/saikishorr/core360/releases/latest).

## Features

### LifeOS

- Local photo/video browsing and music playback with Songs, Albums, Artists and Folders, folder Play / Shuffle, background controls, a Now Playing widget and device-only listening reports. No online music account or API key is needed.

- Tasks with subtasks, checklists, dependencies (cycle-checked), priorities, tags, recurrence rules and reminders, in list, Kanban and calendar views
- Daily planner with time blocks; rotational and overnight shifts with templates, bulk rota scheduling, overtime, leave and holidays
- A month calendar and agenda covering tasks, shifts, events, interviews, renewals, leave and holidays
- Habits (streaks, consistency), health tracking (sleep, water, weight, workouts, meals, steps, mood), goals and milestones, notes and a journal – plus home fitness and a weight-gain diet (below)
- Recovery: a clean-day streak, daily check-in, SOS screen and a journal of urges and slips
- A decision journal (options, reasoning, expected and actual outcome) with review dates, and a timeline of milestones and important dates

### Assistant, automation, knowledge and analytics

- **Assistant:** answers questions such as "Plan my day", "How much can I spend today?" or "What should I learn next?" from your own records, on the phone and without a network. A language model (Claude, any OpenAI-compatible service or your own server) is optional and off by default. Each area of your data must be allowed separately, the exact text can be checked before it is sent, and suggested records are saved only after you confirm them.
- **Automation:** eight rules, all off by default, add tasks and reminders when something happens (shift conflicts, salary received, project deadlines, expiring domains and certificates, decisions and clients to follow up, and others). They never change or delete records, and every step is logged and can be undone.
- **Knowledge:** one search over notes, learning entries, library, snippets and decisions; links between any two records, shown as a graph; revision dates; a library for books, articles, videos and courses; a Markdown editor with preview and checklists.
- **Analytics & review:** 17 measures compared by day, week, month, quarter or year, each with its definition and a table of values, and a guided review of a period.

### For late, overnight and rotating shifts

- **Shift-anchored routines:** plan sleep, meals, study and workouts relative to your shift start or end. When a shift moves, its plan moves too, but blocks you edited stay as you left them. You get a warning when two shifts leave too little time for sleep.
- **Energy and sleep:** two-tap energy check-ins (optionally prompted during the shift), a post-shift sleep log pre-filled for you to confirm, and a weight-goal card with a projected date.
- **Shift-end close-out:** about 30 seconds for expenses, payments to confirm, plan done/partly/skipped and energy. Plan adherence appears on the dashboard and in your reviews.
- **Passive signals (Android, opt-in):** screen and unlock totals, phone-free stretches and a sleep estimate, distraction and study-app time in study blocks, steps, and workplace arrival and departure. Only daily totals are kept, on the phone unless you choose to sync them.
- **Payment capture (Android, opt-in):** payment, bank, UPI and food-app notifications become draft transactions that you confirm, with meal suggestions, subscription suggestions and a payday checklist.

### Home fitness and weight gain

- **Timed workout player:** full screen, offline, wall-clock timing (correct after the screen locks, the app goes to the background or the process restarts). Get ready → exercise → rest, countdown ring, cue lines, "Next: …", 3-2-1 beeps, on-device voice and vibration (each can be turned off), pause, skip, previous, +10 s rest, "switch sides" on per-side moves, an ongoing notification with the time left and a "Done set" flow for rep sets pre-filled from your last session. Finishing saves a session (RPE, notes, kcal estimate) and a workout log.
- **Built-in routines:** "Burn 100 Calories" (14 × 30 s, 15 s rest, 10:15 + 10 s get ready, calories estimated from your weight) and a dumbbell weight-gain program (Full Body A/B) that uses only your 1 × 10 kg and 2 × 5 kg dumbbells. Equipment inventory, an exercise library with cues, and a routine builder (duplicate, drag to reorder, time/reps, sets, load, rest) that offers only what your equipment allows.
- **Timed workouts:** Chest, Back, Leg, Arm, Push and Pull Day (three timed sets of 40–60 s per exercise, 30 s rest) and a short Kegel routine for the pelvic floor and core, all run by the timer. Weekly plan → *Choose a weekly split* schedules one a day: a body part a day, or push/pull/legs. Your earlier plan can be restored.
- **Weekly template:** Mon/Wed/Fri strength alternating A/B, optional conditioning at most twice a week, rest-day walks – placed in shift-free time as planner blocks and counted as the Fitness commitment.
- **Progressive overload (approval only):** top of the rep range on every set twice in a row → one more set → slow tempo → a harder variation, with the reason shown; deload weeks after 6 weeks or high RPE.
- **Weight-gain diet:** Mifflin–St Jeor target with every input shown, Indian home-food plan with a vegetarian Saturday (eggs optional), shift-anchored meal times, today's plate with kcal/protein rings, swaps, hydration (+500 ml on workout days), a grocery list (CSV, FinTrack draft) and a weight-trend feedback loop (+150 / −100 kcal suggestions). All figures are estimates; no medical advice.

### Planning, revision and money for this week

- **Sleep debt and energy forecast:** set a sleep target and see your 7-day sleep debt. Before each shift you get a low / medium / high energy forecast with every reason and its effect shown. A notification 90 minutes before the shift is optional.
- **Weekly capacity:** free hours after shifts, sleep, meals and commute, against the hours you give each commitment (exam prep, job prep, fitness, a project). You get a warning when you have planned more than you have, and your actual hours appear in the weekly review.
- **Revision:** spaced-repetition decks with due reviews in the planner. Exam mode adds a syllabus with marks weight, coverage, accuracy by topic, previous-year questions, mock tests and required vs actual pace. Interview mode links decks to job applications and skills. Decks and syllabi can be imported from JSON.
- **Safe to spend today:** what you can spend today until payday, after bills, subscriptions, recharges, EMIs, SIPs and savings goals. Prepaid recharges predict their next due date from the plan validity.

### FinTrack (all amounts are exact integer paise)

- Accounts (cash, bank, credit card, wallet, investment, custom) with derived balances
- Income, expenses, transfers and adjustments with validation, plus recurring transactions that post automatically
- Budgets with alert thresholds, savings goals with a savings-pace calculator, investments, loans and EMI (principal/interest split), subscriptions
- Financial dashboard: savings rate, category breakdown, 6-month cash flow, net worth
- Net worth & health: emergency fund, savings rate and EMI share with their calculation, unusually high expenses, assets (property, vehicles, gold, deposits) and liabilities; a salary plan; a loan payoff calculator
- Income tax estimate for India (tax year 2026-27, new and old regime, salaried residents below 60, without surcharge and capital gains; not tax advice)
- **Invest360** (in progress): investment accounts and folios, stocks/ETFs/funds, FIFO holdings with XIRR and allocation, SIP plans and calculator, AMFI NAV refresh, value history and drawdown, paper portfolios, research journal, watchlists and price alerts, and CSV/Excel trade import with reconciliation

### CareerOS

- Job application pipeline (9 stages, Kanban) with stage history
- Interviews: scheduling one creates a prep task and a reminder and moves the application forward
- Skills and gap analysis, learning roadmaps and study sessions, projects (milestones, releases), work journal with achievement summaries
- Employment and salary history (linked to FinTrack), certifications with renewal reminders
- Learning topics for technical subjects in five steps (understand, visualise, implement, explain, revise) with a self-test and a suggestion of what to learn next; "What I learned" entries with revision dates
- Skill matrix with evidence, a check of a job description against your skills, and a career timeline

### DevDesk (developer workspace)
- Dashboard with projects by status, pending/overdue dev tasks, workflow pipeline, bugs by severity, deadlines, releases, recent technical notes and quick actions (customisable, filter by project).
- Software projects (website, app, API, SaaS, desktop, open source, freelance…) with environments, milestones, releases and a workspace: Overview · Tasks · Bugs · Releases · Docs.
- Development tasks (epics, features, stories, tasks, improvements, tech debt) on a Backlog → Completed Kanban that also feeds the daily planner.
- Bug tracker with repro steps, logs, root cause, fixed version, attachments, statistics and resolution history.
- Snippet library (multi-file, syntax highlighting for 15 languages, copy, favourites, version history) and a Markdown knowledge base with `[[links]]` and backlinks. Secrets in stored text are masked.
- Releases with SemVer suggestions and a reviewed draft changelog; deployment tracking with checklists and rollback steps; development time tracking (one timer, manual entries, reports); engineering analytics.
- API workspace (environments, keystore secrets, request runner with confirmations, masked history, Postman import/export); database documentation (CREATE TABLE import, saved SQL – never executed, backups); infrastructure (domains, SSL, servers, DNS, renewals → FinTrack); server-side website/API monitoring with SSRF protection.
- Freelance clients, quotations, invoices (GST per line, PDF), milestones and payments recorded in FinTrack exactly once; project budgets and profitability; career portfolio and achievement suggestions; DevDesk insight rules with approval-only actions.
- Architecture lab: diagrams drawn from a short text, a template or a documented database. Incidents with timeline, root cause and prevention. Client conversations with follow-up dates. Read-only GitHub data on projects (off by default).

### Platform

- Encrypted local database (SQLite3MultipleCiphers), PIN or biometric app lock with auto-lock
- Offline sync: an outbox, push/pull with idempotent mutations, a conflict-resolution UI, and background sync through WorkManager
- Global offline search; weekly, monthly and yearly reviews; exports to CSV, Excel, PDF and JSON
- Device backup encrypted with your password, checked by reading it back, with document files included; restoring shows first what would be added and overwrites nothing
- Side bar, two dashboard columns and keyboard shortcuts on wide screens; dark and light mode
- An integrations page that shows what is connected, what needs your server and what is not available; events and shifts as a calendar file (.ics)
- Explainable insights (budget alerts, certification expiry, interview prep, overdue tasks and more). An insight changes data only after you approve it.
- Document management with version history, plus attachments on tasks and job applications
- Local notifications with quiet hours and snooze
- Starter-file import for pre-filling your data from a JSON template
- Android only: **Focus Shield**, a local DNS filter through `VpnService`, and home-screen widgets (*Today* with close-out, energy, phone-free and drafts lines; *Clean streak*)

### Backend API

- A generic, validated REST pipeline for 124 synchronisable entity types (`/api/v1/{resource}`)
- JWT authentication with rotating refresh tokens and reuse detection, account lockout, rate limiting and an audit log
- Data export and account deletion, health checks (`/health`, `/health/ready`) and Swagger/OpenAPI

## Tech stack

| Layer | Technologies |
|---|---|
| Mobile | Flutter 3.50, Dart 3.14, Riverpod 3, GoRouter, Drift + SQLite3MultipleCiphers, Dio, flutter_secure_storage, local_auth, fl_chart, flutter_local_notifications, WorkManager, home_widget, pdf, excel |
| Android native | Kotlin (`FocusShieldVpnService`, home widgets); min SDK 24 (Android 7.0) |
| Backend | ASP.NET Core 9 Web API (modular monolith: Domain / Application / Infrastructure / Api), EF Core 9, Npgsql, JWT bearer auth, Swashbuckle |
| Database | PostgreSQL (server); encrypted SQLite (device) |
| Testing | xUnit, ASP.NET Core `WebApplicationFactory` with SQLite in-memory, `flutter_test` |
| DevOps | Docker (multi-stage, non-root), Docker Compose, GitHub Actions |
| Hosting | Self-hosted Linux + Docker behind a TLS reverse proxy (Caddy or Nginx) |

## Screenshots / demo

> Add screenshots here (dashboard, tasks Kanban, finance dashboard, career pipeline).

<!-- TODO: add screenshots. No public demo or live URL exists in the repository. -->

## Getting started

### Prerequisites

| Tool | Version | Needed for |
|---|---|---|
| .NET SDK | 9.0 | Backend |
| PostgreSQL | 17+ (CI uses 17; local development verified on 18) | Backend |
| Flutter SDK | stable 3.50+ (Dart 3.14) | Mobile app |
| Android SDK / Android Studio | current SDK, NDK installed | Android builds |
| JDK | 17 (as used in CI) | Android builds |
| Docker + Docker Compose | any recent version | Production deployment only |

### 1. Clone

```bash
git clone <repository-url> core360   # TODO: add the repository URL
cd core360
```

### 2. Backend (local)

```bash
cd backend

# One-time: create a database and a dedicated role
psql -U postgres -c "CREATE USER core360 WITH PASSWORD '<strong-password>';" \
                 -c "CREATE DATABASE core360 OWNER core360;"

# Store secrets in .NET user-secrets (never commit them)
dotnet user-secrets --project src/Core360.Api set "ConnectionStrings:Core360" "Host=localhost;Port=5432;Database=core360;Username=core360;Password=<strong-password>"
dotnet user-secrets --project src/Core360.Api set "Jwt:SigningKey" "$(openssl rand -base64 48)"

dotnet restore
dotnet run --project src/Core360.Api --urls http://0.0.0.0:5080
```

In Development, migrations are applied on startup and Swagger is available at <http://localhost:5080/swagger>. Uploaded documents are stored under `Storage:Root` (default `<app>/data/blobs`).

### 3. Mobile

```bash
cd mobile
flutter pub get
dart run build_runner build --delete-conflicting-outputs     # Drift code generation
flutter run --flavor full --dart-define=API_BASE_URL=http://10.0.2.2:5080   # Android emulator → host machine
```

- Without `API_BASE_URL` the app still works. Choose **Start using Core360** (local-only mode), then sign in later to upload and sync your data.
- You can also enter the server address on the sign-in screen. Non-local servers must use `https://`. Debug builds allow plain HTTP only to the emulator host or localhost.
- The Android emulator needs the **Android Emulator Hypervisor Driver**, installed once as administrator from `<android-sdk>/extras/google/Android_Emulator_Hypervisor_Driver/silent_install.bat`.

### Environment variables and configuration

#### Backend (ASP.NET Core configuration)

Set these with user-secrets locally, or as environment variables, where `__` stands for `:`. Defaults come from `appsettings.json`.

| Key / env var | Purpose | Required | Default |
|---|---|---|---|
| `ConnectionStrings__Core360` | PostgreSQL connection string | **Yes** | – |
| `Jwt__SigningKey` | HMAC-SHA256 signing key, at least 32 bytes (startup fails otherwise) | **Yes** | – |
| `Jwt__Issuer` / `Jwt__Audience` | JWT issuer and audience | No | `core360` / `core360-clients` |
| `Jwt__AccessTokenMinutes` / `Jwt__RefreshTokenDays` | Token lifetimes | No | `15` / `30` |
| `Auth__MaxFailedLogins` / `Auth__LockoutMinutes` / `Auth__MinPasswordLength` | Lockout and password policy | No | `5` / `15` / `8` |
| `RateLimits__AuthPerMinute` / `__HeavyPerMinute` / `__GlobalPerMinute` | Fixed-window rate limits | No | `10` / `30` / `600` |
| `Database__MigrateOnStartup` | Apply EF migrations at startup | No | `false` (`true` in Development) |
| `Swagger__Enabled` | Serve Swagger UI at `/swagger` | No | `false` (`true` in Development) |
| `Storage__Root` | Directory for uploaded document files | No | `<app>/data/blobs` |
| `Documents__MaxBytes` | Maximum upload size | No | `26214400` (25 MB) |
| `CORE360_DESIGN_CONNECTION` | Connection string used only by `dotnet ef` design-time tooling | No | local placeholder |

#### Docker Compose (`deploy/.env`, copied from [`deploy/.env.example`](deploy/.env.example))

| Variable | Purpose | Required |
|---|---|---|
| `POSTGRES_PASSWORD` | Database password | **Yes** |
| `JWT_SIGNING_KEY` | JWT signing key, at least 32 random bytes (`openssl rand -base64 48`) | **Yes** |
| `POSTGRES_DB` / `POSTGRES_USER` | Database name and user (default `core360`) | No |
| `JWT_ISSUER` / `JWT_AUDIENCE` | JWT issuer and audience | No |
| `MIGRATE_ON_STARTUP` | Apply migrations when the API starts (default `true`) | No |
| `SWAGGER_ENABLED` | Expose Swagger in production (default `false`) | No |

**Backup script (`deploy/backup.sh`)**: `BACKUP_DIR` (default `/var/backups/core360`) and `RETENTION_DAYS` (default `14`).

#### Mobile (build-time `--dart-define`)

| Define | Purpose | Required |
|---|---|---|
| `API_BASE_URL` | Default sync server URL | No. You can also set it on the sign-in screen, or skip it for local-only use. |

**Android release signing**: `mobile/android/key.properties`, copied from [`key.properties.example`](mobile/android/key.properties.example) (git-ignored).

## Usage

- **First launch:** choose **Start using Core360** to work offline, or sign in or create an account against your own Core360 server. Local data is uploaded when you sign in later.
- **Quick Add:** create tasks, transactions and other records from the bottom navigation bar.
- **Pre-fill your data:** go to Settings → *Get the starter template*. Fill it in by hand, or with ChatGPT using [docs/templates/CHATGPT_STARTER_PROMPT.md](docs/templates/CHATGPT_STARTER_PROMPT.md). Then go to Settings → *Import my starter file*. Re-importing never creates duplicates.
- **Insights:** suggestions explain their reasoning and change data only when you approve them.
- **Assistant, analytics, automation:** open the ⋮ menu at the top right. Automation rules and the language model are off until you turn them on.
- **Knowledge, decisions, timeline:** go to Life. **Net worth & health, salary plan, assets, tax estimate:** go to Finance. **Architecture lab, incidents:** go to Dev.
- **Backup:** go to Settings → Backup and restore, choose a password and save the file outside the phone. The password cannot be recovered. Settings and sign-in are not part of the backup.
- **Integrations:** go to Settings → Integrations to connect GitHub or save a calendar file.
- **Keyboard:** Ctrl+1 to Ctrl+5 open the tabs, Ctrl+K search, Ctrl+J the assistant and Ctrl+N quick add.
- **Focus Shield (Android):** go to Recovery → Focus Shield. It blocks adult sites in every app and can optionally block X/Twitter, Reddit and Tumblr. To keep it on, make it the *Always-on VPN* in system settings. Only one VPN can run at a time, so a VPN or proxy app switches it off, and you get a notification when that happens.
- **Widgets (Android):** long-press the home screen → Widgets → Core360 → *Today* or *Clean streak*.
- **Shift routines:** go to Life → Shift routines. Create a shift-day routine, and optionally an off-day routine, then add items such as "Sleep, 60 min after shift end, 7 h". Generated blocks appear in the planner.
- **Close-out:** use the reminder (Settings → Notification preferences → *Shift close-out reminder*), the widget's *Close out today* button, or the dashboard's *Plan adherence* card.
- **Passive signals and payment capture (Android):** go to Settings → Passive signals. Each signal explains what it reads and keeps before it asks for a permission. Everything is off until you turn it on, and you can view, export or delete the data there.

**API example**: record an expense of ₹450.75. Money is always sent in integer minor units:

```http
POST /api/v1/transactions
Authorization: Bearer <accessToken>
Content-Type: application/json

{ "transactionType": "expense", "amountMinor": 45075, "accountId": "…", "categoryId": "…",
  "occurredAtUtc": "2026-03-10T07:15:00Z", "merchant": "Cafe", "paymentMethod": "upi" }
```

Every response uses the envelope `{ success, data, error, meta }`. Main route groups: `auth`, `account`, `{resource}`, `sync/push|pull`, `dashboard`, `finance/*`, `search`, `insights/refresh`, `documents/{id}/content`. The full reference is in [API_DOCUMENTATION.md](API_DOCUMENTATION.md).

### Supported Android versions

The minimum is **Android 7.0 (API 24)**. Notes for older devices:

- Let's Encrypt's ISRG Root X1 is bundled in the app, because Android 7.0 and 7.1.0 don't trust it natively.
- 32-bit ARM phones (`armeabi-v7a`) are supported, including the encrypted SQLite library.
- Biometric unlock uses the fingerprint sensor where one exists; otherwise use the PIN lock.
- Notification permission prompts appear only on Android 13+.

## Project structure

```
.
├── backend/
│   ├── Core360.sln
│   ├── Dockerfile                 # multi-stage build, runs as non-root on :8080
│   ├── src/
│   │   ├── Core360.Domain/        # entities (LifeOS, FinTrack, CareerOS, Identity, Platform) + domain maths
│   │   ├── Core360.Application/   # entity registry, validation, auth, sync, finance, search, intelligence, documents
│   │   ├── Core360.Infrastructure/# EF Core DbContext + migrations, JWT, file-system blob store
│   │   └── Core360.Api/           # Program.cs, controllers, middleware, appsettings
│   └── tests/
│       ├── Core360.UnitTests/         # domain calculators
│       └── Core360.IntegrationTests/  # full HTTP pipeline on SQLite in-memory
├── mobile/
│   ├── lib/
│   │   ├── core/                  # db (Drift), sync, auth, security, domain, assistant, backup, integrations, entities, theme, widgets, router…
│   │   └── features/              # dashboard, life, finance, career, devdesk, knowledge, assistant, automation, analytics, insights, settings…
│   ├── android/                   # Gradle config, Kotlin (Focus Shield VPN, home widgets), key.properties.example
│   ├── assets/starter/            # starter-file JSON template
│   └── test/                      # domain, local store / sync, backup & export, widget tests
├── deploy/
│   ├── docker-compose.yml         # PostgreSQL 17 + API (bound to 127.0.0.1:8080)
│   ├── .env.example
│   └── backup.sh                  # nightly pg_dump + uploaded files, retention, integrity check
├── docs/
│   ├── sql/initial_schema.sql     # generated idempotent PostgreSQL schema
│   └── templates/                 # ChatGPT starter-file prompt
└── .github/workflows/ci.yml       # backend + mobile CI
```

Further reading: [ARCHITECTURE.md](ARCHITECTURE.md) · [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) · [API_DOCUMENTATION.md](API_DOCUMENTATION.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) · [SECURITY.md](SECURITY.md) · [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md) · [ROADMAP.md](ROADMAP.md) · [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md) · [AGENTS.md](AGENTS.md)

## Available scripts

There is no npm or Makefile. The project uses the standard .NET and Flutter CLIs.

| Command (working directory) | What it does |
|---|---|
| `dotnet build` (`backend/`) | Build the solution |
| `dotnet test` (`backend/`) | Run unit and integration tests |
| `dotnet run --project src/Core360.Api` (`backend/`) | Start the API |
| `dotnet tool restore` (`backend/`) | Install the pinned `dotnet-ef` 9.0.10 local tool |
| `dotnet tool run dotnet-ef migrations add <Name> -p src/Core360.Infrastructure -o Persistence/Migrations` (`backend/`) | Add an EF Core migration |
| `dotnet tool run dotnet-ef migrations script -i -p src/Core360.Infrastructure -o ../docs/sql/initial_schema.sql` (`backend/`) | Regenerate the idempotent SQL schema script |
| `dart run build_runner build --delete-conflicting-outputs` (`mobile/`) | Generate Drift database code |
| `flutter analyze` (`mobile/`) | Static analysis (`flutter_lints`) |
| `flutter test` (`mobile/`) | Run mobile tests |
| `./gradlew :app:testFullDebugUnitTest :app:testLiteDebugUnitTest` (`mobile/android/`) | Kotlin unit tests (signal processing, payment parsers) |
| `flutter build apk --release --flavor full` / `flutter build appbundle --release --flavor full` (`mobile/`) | Build Android release artefacts |
| `deploy/backup.sh` | Back up the database and uploaded files from the Compose stack |

## Deployment

### Backend (Linux + Docker)

```bash
cp deploy/.env.example deploy/.env      # set POSTGRES_PASSWORD and JWT_SIGNING_KEY
docker compose -f deploy/docker-compose.yml --env-file deploy/.env up -d --build
```

- The API listens only on `127.0.0.1:8080`. Put Caddy or Nginx with TLS in front of it (for example `api.yourdomain.com`). Outside Development the API enables HSTS and HTTPS redirection and honours `X-Forwarded-*` headers from loopback and private networks (add public proxy ranges with `ForwardedHeaders__KnownNetworks`, comma-separated CIDRs).
- Health checks: `GET /health` (the process answers) and `GET /health/ready` (it can also reach the database; 503 otherwise). Point uptime monitors at `/health/ready`, but restart the container only on `/health`. Probe them from the reverse proxy or an uptime monitor, because the runtime image ships without curl or wget.
- PostgreSQL data and uploaded files live in the `db-data` and `blobs` Docker volumes.
- Schedule backups with cron, for example `15 2 * * * /opt/core360/deploy/backup.sh >> /var/log/core360-backup.log 2>&1`. Test restores regularly. The restore command is in the script header.

### APK build page (Windows Command Prompt)

```cmd
cd /d D:\Saikishor\App
apk-builder.cmd
```

The local HTML page opens in your browser. Choose Full/Lite and click **Build APKs** to see progress and download the result. APKs are also saved in `dist`. Keep the Command Prompt open during builds. Python 3 and the existing Flutter/Android tools are required; Git Bash is not needed.

To build directly in Command Prompt: `build-apks.cmd -Flavor full -Package universal`. With no options, `build-apks.cmd` creates all six packages. See [build page instructions](scripts/apk_builder/README.md).

### Android release build

1. Create a keystore:
   ```bash
   keytool -genkey -v -keystore mobile/android/core360-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias core360
   ```
2. Copy `mobile/android/key.properties.example` to `mobile/android/key.properties` and fill it in. Both files are git-ignored.
3. Build:
   ```bash
   cd mobile
   flutter build apk --release --flavor full --dart-define=API_BASE_URL=https://api.yourdomain.com
   flutter build appbundle --release --flavor full --dart-define=API_BASE_URL=https://api.yourdomain.com
   ```
   Outputs: `build/app/outputs/flutter-apk/app-full-release.apk` and `build/app/outputs/bundle/fullRelease/app-full-release.aab`.

   Use `--flavor lite` for sideload distribution without notification capture (outputs use `lite` in place of `full`). Payment capture and interruption counts display "Not available in this build"; manual transactions, music, videos and other signals remain available. Both flavors use `com.core360.core360` and the same signing configuration, so they update each other and share existing data; they cannot be installed side by side. Updates must have a compatible version code (ABI splits have Flutter's ABI offsets). `bash scripts/build-apks.sh` builds both flavors into `dist/Core360-<version>-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`. Keep the same ABI when updating from a split APK.


### CI

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on pushes to `main` and on pull requests:

- **backend:** restore, build and test (Release), apply migrations against a PostgreSQL 17 service, then build the Docker image
- **mobile:** `pub get`, code generation, `flutter analyze`, `flutter test`, then a release APK build

## Testing

```bash
cd backend && dotnet test                     # unit + integration tests (SQLite in-memory, no database needed)
cd mobile  && flutter analyze && flutter test --timeout 60s
cd mobile/android && ./gradlew :app:testFullDebugUnitTest :app:testLiteDebugUnitTest   # Kotlin (JAVA_HOME = Android Studio JBR)
```

Last recorded run (2026-12-31, v0.16.0): 262 backend unit tests, 127 integration tests on SQLite and 132 on PostgreSQL 18, 638 app tests with a clean analyzer, and 88 Kotlin tests, all passed (one app test that only writes pictures is skipped). The app hasn't been run on a physical device or emulator, so passive signals, notification capture, geofencing, widgets and the media player haven't been verified on a phone. The Docker build hasn't been run locally. [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md) has the verification log and the remaining work.

## Contributing

1. Read [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md), [ARCHITECTURE.md](ARCHITECTURE.md) and [AGENTS.md](AGENTS.md). AGENTS.md covers the architecture rules, such as how to add an entity on both server and device.
2. Create a feature branch from `main`.
3. Follow the key design rules:
   - Money is integer minor units (`*Minor`), never floating point. Transfers are never income or expense.
   - Timestamps are stored in UTC and shown in the user's time zone (default `Asia/Kolkata`).
   - Every record is user-owned, versioned and soft-deleted. Nothing is silently overwritten during sync.
   - Business maths and automation hooks must stay equivalent on server and device, with identical test vectors.
4. Before you open a pull request, make sure `dotnet test` passes, `flutter analyze` reports no issues and `flutter test` passes. Update [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md) and [CHANGELOG.md](CHANGELOG.md).
5. Never commit secrets: `.env`, `key.properties`, keystores or `appsettings.Local.json`. Report vulnerabilities as described in [SECURITY.md](SECURITY.md).

## License

Add a license. The repository doesn't contain a LICENSE file yet. <!-- TODO: choose and add a LICENSE -->

## Author / contact

Developed by **saikishorr**. <!-- TODO: verify the display name and add a preferred contact link (GitHub profile, website) -->
