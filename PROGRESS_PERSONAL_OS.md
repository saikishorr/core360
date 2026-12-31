# Personal OS upgrade (0.16.0)

Next step: stage 9 – learning workspace and skill matrix (`features/career/`), then stages 10, 12 and 13.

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
- [ ] 9 Career: learning workspace, skill matrix, job description analysis, timeline
- [ ] 10 Dev: architecture lab, incidents, client log, cloud accounts
- [x] 11 Analytics and review engine (`features/analytics/`, `core/domain/review.dart`, `core/domain/knowledge_graph.dart`), tests
- [ ] 12 Encrypted and verified backup, GitHub, integrations status
- [ ] 13 Dashboard cards, search, hubs
- [ ] 14 Full verification, docs, version, APKs

## Existing bugs fixed on the way (for the changelog)
- Recurring payments due on the 29th to 31st skipped February and then stayed on the 3rd.
- Day close-outs and payday checklists of a second account on the same server never synced (ids without the account).
- A meal slot without foods broke the whole diet day.
- Empty states overflowed on small phones; quick add overflowed on wide and low screens.
- Turning on signal sync marked device-only records (API request history) as syncable.
- Green, amber and blue status text was too weak in light mode.
- Income and expenses could not be told apart with red-green colour blindness; the cash-flow chart had no legend.

## Notes
- `test/navigation_test.dart` checks that every link in the source opens a screen; it is committed with stage 9, when `/learning` and
  `/career/skill-matrix` exist.
