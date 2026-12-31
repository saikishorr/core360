# Personal OS upgrade (0.16.0)

Next step: stage 3 – theme and wide-screen navigation, then the screens of stages 6 to 11.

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
- [ ] 3 Theme (black/gold), navigation rail, keyboard shortcuts
- [x] 4 Automation engine and screen
- [x] 5 Assistant: local answers, providers, consent, history, usage, confirmed actions
- [ ] 6 Knowledge: hub, graph, what I learned, library
- [ ] 7 Life: decision journal, timeline, daily plan
- [ ] 8 Finance: health, anomalies, salary plan, tax, assets
- [ ] 9 Career: learning workspace, skill matrix, job description analysis, timeline
- [ ] 10 Dev: architecture lab, incidents, client log, cloud accounts
- [ ] 11 Analytics and review engine
- [ ] 12 Encrypted and verified backup, GitHub, integrations status
- [ ] 13 Dashboard cards, search, hubs
- [ ] 14 Full verification, docs, version, APKs
