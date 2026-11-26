# Invest360 – Test plan

Date: 2026-11-26 · Scope: phase 1. "Executed" means run on this machine on 2026-11-26 with the results in `PRODUCTION_READINESS_REPORT.md`.

## How to run

```bash
cd backend && dotnet test                                    # unit + integration (SQLite in-memory, full HTTP pipeline)
CORE360_NET_TESTS=1 dotnet test tests/Core360.UnitTests --filter ProbeLive   # live AMFI download (network)
CORE360_AMFI_FILE=<NAVAll.txt> dotnet test tests/Core360.UnitTests --filter InvestMath  # every ISIN in a real AMFI file
dotnet test --collect:"XPlat Code Coverage"                  # Cobertura coverage
cd mobile && flutter analyze && flutter test --coverage --timeout 60s
```

## Matrix

| Category | Tests | Status |
|---|---|---|
| Unit – maths | `InvestMathTests` (26 cases): trade value, FIFO, rounding, split/bonus/dividend, oversell, XIRR, CAGR, bps, SIP projection/required SIP/schedules/instalments/commitment, ISIN, freshness, portfolio, allocation, cash flows, ids, AMFI parser; `SafeToSpendTests` SIP case; `invest_test.dart` mirror (same vectors) | Executed – pass |
| Unit – forms | Transaction/instrument/price form conversion and validation (`invest_test.dart`) | Executed – pass |
| Integration – API | `InvestApiTests` (6): trades + FinTrack mirror + balances + summary + portfolio + net worth + edits/deletes + fabricated movements rejected + isolation; NAV refresh incl. mismatch, unknown code, cache, outage; SIPs + projection; profile limits + moving trades; scheduled refresh for all users + sync pull; offline sync batch idempotency | Executed – pass |
| Integration – PostgreSQL | Manual smoke run (API in Development on PostgreSQL 18, live AMFI) | Executed – pass |
| Integration – live provider | `Real_amfi_nav_file_downloads_and_parses` | Executed – pass |
| Device | Local hook mirror create/update/delete, balance (`invest_test.dart`) | Executed – pass |
| Paper portfolio | `PaperMathTests` (2) ↔ `invest_paper_test.dart` (5): hand-worked cash/value/gain/return, FIFO realised gain, unpriced at cost, since-entry move, cash and oversell issues; device rules (no backdating, fixed price, cash, holdings, closed portfolio, fixed starting cash, form date/price source); screen; API test (rules on REST, values, exclusion from real portfolio / FinTrack / net worth, isolation) | Executed – pass |
| Value history | `PortfolioHistoryTests` (4) ↔ `invest_history_test.dart` (5): month-end dates (incl. leap year), hand-worked values, flows, market gain, Dietz returns, drawdown with peak/trough, unpriced holding at cost with excluded periods, empty portfolio, screen; API test (values from recorded prices, validation 1–60, isolation) | Executed – pass |
| Periodic review | `invest_review_test.dart` (2): hand-worked month – in/out-of-period trades, FIFO realised gain of in-period sales, dividends, SIPs recorded/missed, journal counts, triggered alert, attention items, export rows, no section without data | Executed – pass |
| Research journal | `JournalMathTests` (2) ↔ `invest_journal_test.dart` (4): review dates, due state, horizon, thesis-change detection, version history (device), price snapshot, review reminder, note screen; API test (validation, revisions on REST, then-vs-now, isolation) | Executed – pass |
| Accessibility / screens | `invest_a11y_test.dart`: all 18 screens with data, light and dark – no exceptions, tap targets, labels, contrast | Executed – pass (after fixing the FinTrack accent contrast) |
| Editor & retention | Device replay check, delete warning, editor refuses an uncovered edit; `PriceRetentionTests` + integration prune incl. sync deletions; monthly review reminder | Executed – pass |
| Watchlists & alerts | `AlertMathTests` (7) ↔ `invest_alerts_test.dart` (7): crossing vectors, pre-creation prices, inactive alerts, event keys; planner fires once / survives re-planning / defers for quiet hours / respects disabled category; SIP reminder; guard that the service loads every planner input; form; watchlist and alert screens; API test (validation, duplicates, cleared fields, state after a NAV refresh, isolation) | Executed – pass |
| Import & reconciliation | `invest_import_test.dart` (8): CSV/xlsx parsing, header detection, date/amount/type parsing, plan statuses (duplicate reference in file and in records, possible duplicate, oversell by date, invalid ISIN/date/type, amount mismatch, >4 decimals, dividends, negative quantity), apply once + re-import = duplicates, optional cash mirror, reconciliation statuses, end-to-end screen flow | Executed – pass |
| Widget / E2E | Dashboard empty → unpriced → priced with alerts; SIP calculator | Executed – pass. Full on-device E2E: **not run** (no device) |
| Regression | Entire backend and Flutter suites | Executed – pass |
| Security | Isolation, reference to other user's records, provider-source spoofing, fabricated FinTrack movements, input validation | Executed – pass. Penetration testing / DAST: **not run** |
| Performance | Portfolio of large size | **Not run** for Invest360 (existing DevDesk smoke test only) |
| Failure recovery | Provider outage (fake), retried sync push (idempotent) | Executed – pass. App crash mid-write, interrupted DB transaction: **not run** (relies on existing Drift/EF transactions) |
| Groww, CAS import, IPO, research | – | Not applicable – not implemented |
