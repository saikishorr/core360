# Personal OS upgrade (0.16.0)

Next step: stage 14 – security notes and remaining docs, CHANGELOG, Kotlin tests if `android/` changed, APKs, API start-up, final summary here.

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
- [ ] 14 Full verification, docs, version, APKs
  - [x] Backend suites on SQLite and PostgreSQL 18, migration upgrade and rollback with data in all 117 old tables, API process checks
  - [x] Large data: 40,000 records on the phone side, 5,000 offline changes and 5,000 tasks on the server (`test/large_data_test.dart`)
  - [ ] Docs, CHANGELOG, APKs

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

## Notes
- `test/navigation_test.dart` checks that every link in the source opens a screen.
