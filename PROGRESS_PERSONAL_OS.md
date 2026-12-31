# Personal OS upgrade (0.16.0)

Next step: none, all stages are finished. The branch is local; pushing, merging and releasing are up to the owner.

## Summary (2026-12-31)

**Built:** 12 new record types on server and phone, assistant, automation, knowledge hub, learning workspace, skill matrix, decisions and
timeline, money health, salary plan, tax estimate, assets, architecture lab, incidents, client conversations, analytics and review,
encrypted backup with checked restore, GitHub (read-only), calendar file, new look. Details: [CHANGELOG.md](CHANGELOG.md).

**Verified:** 638 Flutter tests, clean analysis, 88 Kotlin tests, 262 backend unit tests, 127 integration tests on SQLite and 132 on
PostgreSQL 18, migration up/down/up with data, 46 checks against a running API, every screen at 320, 360 and 1280 px with large text,
release APKs built.

**Assumptions:** Android only; external models, GitHub, automation and signal sync stay off until switched on; the salary plan moves no
money; there is no combined health score; settings and the sign-in are not part of a backup.

**Partly as worded in the request:** the deadline rule adds a check task and does not change priorities; a learning session does not raise
a skill level by itself; a written learning plan needs a connected model; rich text means Markdown; resume versions are documents with a
version history.

**Not verified, to try by hand:**
- [ ] Install the APK over an older version on a phone (data, backup, restore on a second phone)
- [ ] TalkBack and the largest text size on a phone; keyboard shortcuts on a tablet
- [ ] GitHub with a read-only token; one question to a model service; the `.ics` file in a calendar app
- [ ] Upgrade a copy of the real server database

**Remaining:** Google Calendar sync, AWS, live share prices, brokers; recovery and confirmation of e-mail addresses; clean-up of old rows in
`sync_changes`, `refresh_tokens` and `audit_logs`; own signing key for the APKs. See [ROADMAP.md](ROADMAP.md) and [SECURITY.md](SECURITY.md).

Branch: `feature/personal-os`. One task = one version (0.16.0+26), several checkpoint commits. Continue with
"read PROGRESS_PERSONAL_OS.md and resume from Next step".

## Decisions
- 12 new synced entities (112 → 124). Automation log and assistant chats are device-only.
- Automation runs on the device: deterministic ids, audit log, undo; it only creates records and never edits manual ones.
- Assistant answers locally from real records. An external model is optional: off by default, consent per module, preview of what is sent.
- Tax estimate: tax year 2026-27, salaried resident below 60, surcharge not included (shown as such).
- Integrations that need an OAuth client (Google Calendar) or cloud credentials (AWS) are listed as not available, never faked.

## Stages
- [x] 1 Backend: entities, registry, relations, validators, migration, finance maths, endpoints, tests, SQL script
- [x] 2 Mobile mirror: entity types, parents, forms, routes, finance maths with the same vectors
- [x] 3 Theme (black/gold), navigation rail, keyboard shortcuts (`features/shell/app_shortcuts.dart`), grouped quick add
- [x] 4 Automation engine and screen
- [x] 5 Assistant: local answers, providers, consent, history, usage, confirmed actions
- [x] 6 Knowledge (`features/knowledge/`): hub with one search, graph, what I learned, library, revision; Markdown editor
  (`core/widgets/markdown_editor.dart`); reading view with checklists and links for every note; tests
- [x] 7 Life: decision journal with reviews, timeline (`features/life/decision_screens.dart`, `timeline_screen.dart`); due reviews,
  follow-ups, incidents, revisions, EMIs and dates as recommendations (`personal_insights.dart` = `PersonalInsightRules.cs`); tests
- [x] 8 Finance: `features/finance/wealth_screens.dart` (health, anomalies, salary plan, tax, assets), loan payoff, tests
- [x] 9 Career: learning workspace with five steps, self-test and suggestions (`features/career/learning_screens.dart`), skill matrix,
  skill evidence, job description check, career timeline (`skill_screens.dart`); diagram drawing (`core/widgets/diagram_view.dart`); tests
- [x] 10 Dev: architecture lab with templates and diagrams from documented databases (`features/devdesk/architecture_screens.dart`),
  incidents and client conversations (`incident_screens.dart`), old monitoring results marked as such, operating system / web server /
  backups / monitors on the server page (migration `InfraDetails`), diagrams and incidents in the project workspace; tests
- [x] 11 Analytics and review engine (`features/analytics/`, `core/domain/review.dart`, `core/domain/knowledge_graph.dart`), tests
- [x] 12 Encrypted backup that is read back after writing, restore with preview and verification, document files included
  (`core/backup/`, `features/settings/backup_screen.dart`); outbox index (local schema 5); GitHub read-only and calendar file
  (`core/integrations/`, `features/devdesk/github_section.dart`), status of all integrations (`integrations_screen.dart`); tests
- [x] 13 Dashboard: new cards (coming up, revision, net worth, websites and incidents, weekly review), two columns from 840 px (`core/widgets/card_columns.dart`), `core/domain/coming_up.dart`; search opens every record type and filters DevDesk; linked records on goal and task pages; briefing names incidents and follow-ups; dropdowns fit long names; tests `dashboard_ui_test.dart`. Full Flutter suite: 623 passed, 1 skipped
- [x] 14 Full verification, docs, version, APKs
  - [x] Backend suites on SQLite and PostgreSQL 18, migration upgrade and rollback with data in all 117 old tables, API process checks
  - [x] Large data: 40,000 records on the phone side, 5,000 offline changes and 5,000 tasks on the server (`test/large_data_test.dart`)
  - [x] Security review, docs, CHANGELOG, large-text check (`test/large_text_test.dart`), API checks, APKs

## Existing bugs fixed on the way (for the changelog)
- Recurring payments due on the 29th to 31st skipped February and then stayed on the 3rd.
- Day close-outs and payday checklists of a second account on the same server never synced (ids without the account).
- A meal slot without foods broke the whole diet day.
- Empty states overflowed on small phones; quick add overflowed on wide and low screens.
- Turning on signal sync marked device-only records (API request history) as syncable.
- Green, amber and blue status text was too weak in light mode.
- Leaving a form with the back button threw away what was entered without asking.
- The stage selector of a job application overflowed with large text.
- Income and expenses could not be told apart with red-green colour blindness; the cash-flow chart had no legend.
- Saving and syncing got slower with every unsent change (no index on the outbox): restoring 20,000 records took 50 s, now 1.2 s.
- Signing out left exported reports and readable backups in the app's private storage.
- A monitor whose last check was long ago still looked up or down.
- Checkboxes of tasks, reminders and roadmap topics had no name for screen readers; the links on dashboard cards were too small to tap safely.
- Dashboard cards without content left empty gaps; the greeting was cut off on phones.
- Thirteen dropdowns could overflow with long account, project or column names.
- With years of data, saving a task took seconds and the shift plan card was calculated again every second: every event searched all tasks.
- Task list, analytics and dashboard converted the same dates again and again; records were decoded on the UI thread.
- The server compiled about 110 search queries again for every new word (838 ms, now 84 ms with 5,000 tasks).
- The API named its server software in a header.
- Close-outs, checklists, starter files, revision decks, grocery and account drafts of a second person on one server were refused: their ids
  did not contain the account.
- The id of a refused record could not be used again after the record was deleted.
- One restored record with an invalid id stopped the whole sync.
- Record types that an older version did not know were skipped and stayed missing after the update.
- Grocery and fitness CSV files had no protection against spreadsheet formulas.
- Password hashing used 100,000 iterations (now 220,000); the media player used a Guava version with a known flaw.
- Diagrams and incidents accepted private keys.
- Coloured cards, calendar days, labels and the fitness setup overflowed with the largest text; the notes page failed on a note without a date.

## Notes
- `test/navigation_test.dart` checks that every link in the source opens a screen.
