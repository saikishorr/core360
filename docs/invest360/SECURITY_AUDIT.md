# Invest360 – Security and privacy audit

Date: 2026-11-26 · Scope: Invest360 phase 1 code and the FinTrack changes it required. Method: code inspection + automated tests + dependency scan. **Not performed:** external penetration test, DAST, on-device storage inspection.

## Findings by severity

| Severity | Count | Items |
|---|---|---|
| Critical | 0 | – |
| High | 0 in shipped code | 1 pre-existing, **test-only**: transitive `SQLitePCLRaw.lib.e_sqlite3` 2.1.10 in `Core360.UnitTests` / `Core360.IntegrationTests` ([GHSA-2m69-gcr7-jv3q](https://github.com/advisories/GHSA-2m69-gcr7-jv3q)). Not referenced by the API or the app; upgrade the test SQLite provider when a fixed `SQLitePCLRaw` is available. |
| Medium | 0 | – |
| Low | 2 | L1: deleting a purchase is not validated for later sales (platform-wide: deletes skip validators) – surfaced as "Needs review", no data loss. L2: the device editor cannot pre-check over-selling – the server rejects it on sync. |

## Controls verified

| Control (§30.7) | Evidence | Result |
|---|---|---|
| Authorization / ownership | Global per-user query filter; generic FK ownership check; `NavSyncService` uses `IgnoreQueryFilters()` only with an explicit `UserId` scope. Tests: another user sees an empty portfolio, cannot create a transaction or price against someone else's instrument, cannot read someone else's transaction; the scheduled refresh writes each user's prices only to that user. | Pass |
| No trading capability | `InvestController` exposes 3 GETs and `POST /nav/refresh`; no order, mandate or broker write endpoint exists anywhere; Groww is not integrated. | Pass (inspection) |
| Credential handling | No broker passwords, PINs, OTPs or API tokens are requested or stored. Client codes / folios: last 4 characters only (validated server + device). | Pass |
| Data provenance / integrity | Clients cannot write provider prices (`source` must be `manual`/`import`) or FinTrack `investment` movements without an Invest360 source (both rejected, tested). | Pass |
| Injection | EF Core LINQ only – no raw SQL in the new code (searched for `FromSql`, `ExecuteSql`, `SqlQuery`). AMFI file is parsed field by field; malformed lines are skipped. | Pass |
| SSRF / outbound calls | Only one fixed outbound URL (AMFI), https enforced in code, configurable only by the operator (`MarketData:Amfi:Url`); no user-supplied URLs. | Pass |
| Rate limiting / abuse | `POST /invest/nav/refresh` uses the `Heavy` per-user policy; downloads are shared through a 30-minute cache. | Pass |
| Logging | `NavRefreshWorker` logs counts and exception type names only. No portfolio data or URLs are logged. | Pass (inspection) |
| Input validation | Ranges for amounts, quantities, prices, ratios, dates, percentages; string length limits from the shared model conventions. | Pass |
| Storage encryption | Device: existing SQLCipher-encrypted store (unchanged). Server: PostgreSQL as configured for Core360 (no new secrets). | Inherited – not re-tested |
| Data deletion / export | New tables cascade on user deletion (`UserId` FK on every registry entity) and are included in export through the entity registry. | By construction – not separately tested for Invest360 |
| Dependency vulnerabilities | `dotnet list package --vulnerable --include-transitive`: 0 in Api/Application/Domain/Infrastructure. `flutter pub get`: no security advisories reported. Invest360 added no new packages. | Pass (see High test-only item) |

## Regulatory note

Invest360 is a personal tracking tool. It produces no stock-specific recommendations or personalised advice. Before any recommendation or research-score feature is released to other people, SEBI Research Analyst / Investment Adviser requirements and market-data licensing must be assessed; a disclaimer is not compliance.
