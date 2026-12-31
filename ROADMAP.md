# Core360 – Roadmap & Acceptance Criteria

Progress per item is tracked in [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md).

| Phase | Scope | Acceptance criteria |
|---|---|---|
| 1 Core foundation | Projects, DB architecture, auth, offline foundation, design system, navigation, settings, dashboard | Backend builds with 0 warnings; auth flows covered by integration tests (register, login, lockout, refresh rotation + reuse revocation, logout, delete, export); user isolation proven by tests; migration applies to PostgreSQL; app analyzes clean and launches to welcome → dashboard in local-only and signed-in modes; dashboard widgets reorderable/hideable. |
| 2 LifeOS MVP | Tasks, planner, shifts, calendar, reminders, goals, notes | Create/edit/complete tasks offline; Kanban moves persist; overnight shift 22:00–06:00 IST yields an 8 h interval ending the next day (unit-tested on both sides); calendar shows tasks/shifts/events per day; reminders fire as local notifications while offline. |
| 3 FinTrack MVP | Accounts, income/expense, transfers, categories, budgets, savings, dashboard, basic reports | All money in minor units; transfers never counted as income/expense (tests); balances derived; budget alert at threshold; month boundaries in user time zone; CSV export opens in Excel with correct amounts. |
| 4 CareerOS MVP | Applications, interviews, skills, roadmaps, projects, work journal | Application Kanban with 9 stages and stage history; scheduling an interview creates exactly one prep task + reminder (offline or via API, never both); skill gaps ranked; roadmap progress by hours; journal summary per month/quarter/year. |
| 5 Advanced | Habits/health, investments, loans/EMI, subscriptions, documents, certifications, advanced reports, global search | Habit streak semantics tested; EMI equals reducing-balance formula (₹10L @ 9 % × 60 = ₹20,758.36); search returns categorised offline results; documents upload/download securely. |
| 6 Sync & integrations | Cross-device sync, conflicts, backups, GitHub, calendar, import/export | Stale edits produce conflicts with server copy; idempotent retries; restores from backup verified; integrations opt-in only. |
| 7 Intelligence | Event processing, rules, personalised planning, reviews, AI | Every insight has an explanation; actions require approval; dismissed insights stay dismissed; rules run offline. |
| 8 Production | Security, performance, accessibility, tests, docs, deployment, release build, DR | CI green; dependency & security review; TalkBack pass; signed AAB; documented restore drill. |

## Prioritised backlog (next)
1. Run the app on Android; produce signed AAB.
2. Device verification of documents, exports and background sync.
3. FCM push.
4. Receipt attachments on transactions.
5. Email service (verification, password reset).
6. ✅ GitHub on projects, read-only (0.16.0). Still open: sign-in through a GitHub app, creating bugs from issues.
7. Google/Outlook calendar sync (needs an OAuth client). Since 0.16.0 events and shifts can be saved as a calendar file.
8. ✅ Assistant with local answers and an optional language model, every change confirmed (0.16.0).
9. AWS costs and resources through a read-only role (needs credentials and a small server part).
10. Pruning of the change feed, refresh tokens and audit log on the server; storage quota and clean-up of deleted documents.
11. Dependency scanner and pinned actions in CI.

## DevDesk (developer workspace) – phases
1. ✅ Foundation: navigation, dashboard, project workspace, development tasks, bug tracking, snippets, knowledge base (v0.5.0).
2. ✅ (except GitHub – waiting for a client id) Development operations: release management with draft changelogs, deployment tracking, time tracking, GitHub (read-only, OAuth device flow – needs a GitHub OAuth App client id), engineering analytics.
3. ✅ Technical workspace: API workspace (Postman import/export, secret variables), database documentation and saved queries (never executed), infrastructure (domains, servers, SSL, DNS, renewals → FinTrack), server-side website/API monitoring.
4. ✅ Advanced integration: freelance clients, quotations, invoices and payments → FinTrack without duplicates; budgets and profitability; portfolio/journal/resume links; DevDesk intelligence rules (approval before changes).
5. ✅ Production readiness (DevDesk): security review, performance, offline/sync tests, accessibility.

## Risks & dependencies
| Risk | Mitigation |
|---|---|
| Flutter's Material split (`material_ui`) and Riverpod 3 API churn | Pinned versions in `pubspec.lock`; analyzer clean. |
| SQLCipher-class encryption on all devices | SQLite3MultipleCiphers via `sqlite3` hooks; key in Keystore; fallback strategy documented if a device fails to open the DB. |
| Exact alarm restrictions on Android 14+ | Inexact `allowWhileIdle` scheduling (minutes of drift acceptable for reminders). |
| Duplicate business logic in C# and Dart | Mirrored calculators with identical test vectors on both sides. |
| Single-user scope today, multi-user later | Every table carries `UserId`, global filters, per-user rate limits; no hard-coded business data. |
