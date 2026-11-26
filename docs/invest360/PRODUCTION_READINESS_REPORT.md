# Invest360 – Production readiness report

| | |
|---|---|
| Date | 2026-11-26 |
| Scope | Invest360 phase 1 (portfolio foundation) + phase 2 CSV/xlsx import, holdings reconciliation, watchlists and price alerts – Groww, CAS PDF and phases 3–6 not built |
| Application version | 0.5.0+9 (mobile), API v1 |
| Commit | Uncommitted working tree on `feature/devdesk`, based on `952ed1e`. **This audit applies to that working tree; any later change makes it outdated until re-run.** |
| Environment | Windows 10, .NET SDK 9, Flutter 3.50.1 / Dart 3.14, PostgreSQL 18 (local), no Android device or emulator |

## Test results (executed on this machine)

| Suite | Executed | Passed | Failed | Skipped |
|---|---|---|---|---|
| Backend unit (`Core360.UnitTests`) | 200 | 200 | 0 | 0 |
| Backend integration (`Core360.IntegrationTests`, full HTTP pipeline, SQLite) | 69 | 69 | 0 | 0 |
| Flutter (`flutter test`) – after the paper portfolio | 236 | 236 | 0 | 0 |
| Live AMFI download test (`CORE360_NET_TESTS=1`; counted as a no-op pass in the 184 above when the flag is off) | 1 | 1 | 0 | 0 |
| Real AMFI file – every ISIN validates (`CORE360_AMFI_FILE`) | 1 | 1 | 0 | 0 |
| PostgreSQL smoke run (manual, live AMFI refresh) | 1 | 1 | 0 | 0 |
| **Total** | **505** | **505** | **0** | **0** |

Of these, new for Invest360: 28 backend unit, 6 backend integration, 22 Flutter (14 phase 1 + 8 import), 1 live test. Watchlists & alerts added 7 unit, 1 integration and 7 Flutter tests and the additive migration `InvestWatchlistsAndAlerts` (applied to PostgreSQL 18). Device coverage re-measured after hardening: Invest360 screens 83.6 %, watch/alert screens 81.0 %, import screen 70.6 %, maths 97.1 % (lines); backend coverage figures are from the phase-1 run. Baseline before the change: 156 + 58 backend and 186 Flutter, all still passing (regression).
`flutter analyze`: no issues. `dotnet build`: 0 errors. Migration `Invest360Foundation` (6 new tables, no changes to existing tables) applied to local PostgreSQL 18; `docs/sql/initial_schema.sql` regenerated.
Kotlin unit tests were not re-run (no Android code changed).

## Coverage

Invest360 backend 94.7 % lines / 82.6 % branches; shared maths 99.7 % / 95.9 %; device maths 96.4 % lines; device screens 40.5 % lines. Details and uncovered paths: `CODE_QUALITY_REPORT.md`.

## Findings summary

* Security: 0 critical, 0 high in shipped code (1 pre-existing high in test-only dependencies), 0 medium, 2 low – `SECURITY_AUDIT.md`.
* Financial calculations: all reference checks pass on both platforms – `FINANCIAL_CALCULATION_VALIDATION.md`.
* Market data: manual + AMFI only, provenance enforced, outage handled – `MARKET_DATA_VALIDATION.md`.
* Recommendation model: **does not exist; nothing validated** – `INVESTMENT_MODEL_VALIDATION.md`, `BACKTESTING_REPORT.md`.
* Database: additive migration, deterministic ids, idempotent offline sync tested; interruption, backup/restore of the new tables not tested.
* Performance: not measured for Invest360.

## Unverified functionality

On-device behaviour of all new screens; app crash / interrupted write during a trade; backup and restore including Invest360 tables; large portfolios (performance); long-running NAV history growth; Groww, CAS imports, exchange data, research, IPO, alerts, assistant, paper portfolio (not implemented).

## System safety score (§30.9) – evidence-based

| Category | Max | Awarded | Basis |
|---|---:|---:|---|
| Financial calculation accuracy | 20 | 15 | Independent references pass on both platforms; but tax, rights, mergers not implemented and maths branch coverage 95.9 % (< 100 % target). |
| Application security and privacy | 20 | 13 | No findings in shipped code; isolation and provenance tested. No pen test / DAST, device storage not inspected, test dependency advisory open. |
| Market data reliability | 15 | 7 | Provenance, freshness and outage handling verified; only manual prices and AMFI NAVs exist – no exchange prices, indices or corporate-action feed. |
| Recommendation engine validation | 15 | 0 | No engine and no validation evidence. |
| Automated testing quality | 10 | 6 | Strong unit/integration tests with meaningful assertions; weak UI coverage, no E2E on device, no performance tests. |
| Database and transaction integrity | 10 | 6 | Additive migration on PostgreSQL, idempotent sync, single cash mirror; no interruption or backup/restore tests for the new tables. |
| Code quality and maintainability | 5 | 4 | Analyzer/build clean, shared vectors, no placeholders; some test-coverage targets unmet. |
| Performance and failure recovery | 5 | 2 | Provider outage and sync retry tested; no performance or crash-recovery tests. |
| **Total** | **100** | **53** | |

**Classification: below 70 – not ready for financial decision-making.** The score reflects that most of the requested platform (research, risk, IPO, integrations) is not built yet and that device and resilience testing could not be done here. It is not a measure of investment accuracy.

## Mandatory safety gates (§30.10)

| Gate | Result |
|---|---|
| Critical / exploitable high vulnerabilities | Pass (none in shipped code) |
| Failed critical financial calculation tests | Pass (0 failures) |
| Incorrect portfolio balances | Pass (tested) |
| Duplicate or missing financial transactions | Pass (deterministic mirror, idempotent sync, duplicate-reference guard) |
| Exposed API credentials | Pass (none stored) |
| Unauthorised access to financial information | Pass (isolation tests) |
| Fabricated or misleading market data | Pass (no invented prices; provider sources locked) |
| Unvalidated recommendations presented as reliable | Pass (no recommendations exist) |
| Broken database migrations | Pass (applied to PostgreSQL 18) |
| Failed critical backup or recovery tests | **Unverified** – not run for Invest360 tables |
| Unresolved critical defects | Pass (none known) |
| Unauthorised trading capabilities | Pass (none exist) |
| Materially outdated data presented as current | Pass (freshness labels, stale counts) |

## Remaining technical debt

Device-side oversell pre-check; widget/E2E tests for the remaining screens; price-history retention; worker coverage; upgrade of the test-only SQLite package; validation of deletes.

## Deployment recommendation

**Do not treat as production-ready.** Suitable for the owner's personal record keeping in development builds (tracking holdings, SIPs and published NAVs), with the documented limitations. Next steps before any wider use: device testing, backup/restore drill including Invest360 tables, phase 2 imports with reconciliation, and – before any research or recommendation feature – licensed data, a validated model and a regulatory assessment.
