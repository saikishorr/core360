# Invest360 – Progress tracker

Investment tracking inside FinTrack. Audit documents: `docs/invest360/`. Status legend as in `DEVELOPMENT_PROGRESS.md`.

## Reuse analysis (2026-11-26)

* **Reused:** generic entity pipeline (REST, sync, export, search, editor), `UserOwnedEntity` versioning and soft delete, FK ownership checks in `EntityWriteService`, FinTrack accounts/transactions/savings goals, safe-to-spend, net worth, `DeterministicId` for cross-device idempotency, the DevDesk monitor worker pattern, encrypted device store.
* **Kept:** legacy `Investment` entity ("Other investments": FDs, gold, PPF… with manual valuations).
* **Added to FinTrack:** `TransactionType.Investment` – a signed cash movement into/out of holdings (never income or expense), created only from an `InvestmentTransaction`.

## Phase 1 – Portfolio foundation ✅ (🟡 device)

| Item | Status |
|---|---|
| Entities: `InvestmentProfile`, `InvestmentAccount`, `Instrument`, `PricePoint`, `SipPlan`, `InvestmentTransaction` (server + device), migration `Invest360Foundation` (additive: 6 tables) | ✅ applied to local PostgreSQL 18 |
| Validators: ISIN check digit, duplicate ISIN/symbol/scheme code, oversell replay incl. back-dated changes, qty × price vs amount, ratio rules, duplicate order reference, provider-price provenance, profile limits | ✅ |
| FIFO cost basis, realised/unrealised P&L, dividends, charges, splits, bonus issues, average cost (shared C#/Dart vectors) | ✅ |
| XIRR, CAGR, absolute returns, allocation (asset class, sector, market cap), concentration alerts | ✅ |
| FinTrack integration: one deterministic cash mirror per trade (REST hook + device hook), net worth incl. portfolio, safe-to-spend reserves SIP instalments, SIP purchases not counted as spending | ✅ |
| SIPs: schedule, step-up, next instalment, monthly commitment, not-recorded (possibly failed) instalments, record instalment | ✅ |
| SIP calculator: 3 editable scenarios, principal vs growth, inflation-adjusted, required SIP for a target, assumption disclaimer | ✅ (device + `GET /invest/sip-projection`) |
| Market data abstraction: provider interface + manual + AMFI NAV (live, cached, retried, scheduled worker) + explicit "not connected" Groww / exchange vendor / fundamentals / IPO | ✅ |
| Endpoints: `GET /invest/portfolio`, `GET /invest/sip-projection`, `GET /invest/data-sources`, `POST /invest/nav/refresh` | ✅ |
| Device screens: Invest360 dashboard, holdings, holding detail (lots, issues, actions), transactions, instruments + price history, accounts, SIPs, SIP calculator, data sources; FinTrack hub tile; FinTrack transaction list routes investment movements to their source | ✅ (🟡 not seen on a phone) |

Verification (2026-11-26): backend 184 unit + 64 integration passed; Flutter analyze clean, 200 tests passed; PostgreSQL smoke test with a live AMFI refresh. Details: `docs/invest360/PRODUCTION_READINESS_REPORT.md`.

## Phase 2 – Market data and integrations 🟠

| Item | Status |
|---|---|
| Trade import from CSV / .xlsx (broker tradebooks, CAS or registrar exports converted to a spreadsheet): header detection incl. title blocks, editable column mapping, day-first Indian dates, ₹/lakh-formatted amounts, buy/sell/dividend spellings, negative quantities as sales | ✅ (device, `core/domain/invest_import.dart`, `/invest/import`) |
| Duplicate detection: trade/order reference already recorded or repeated in the file → skipped; identical trade without a reference → "possible duplicate", imported only when ticked | ✅ |
| Import safety: rows replayed by date per instrument – uncovered sales, quantity × price ≠ amount, >4-decimal units, invalid ISINs, unreadable dates and future dates are reported and never imported; missing instruments created (shown before confirming); FinTrack cash mirroring off by default for history | ✅ |
| Holdings reconciliation against a statement (match / quantity differs / missing in Core360 / not in statement, average-price differences) – read-only | ✅ |
| CAMS / KFintech / MFCentral CAS **PDF** parsing | ⬜ – password-protected PDFs need a PDF text extractor (none in the app); convert to CSV/Excel meanwhile |
| Groww read-only API | ⬜ – waiting for API access from the user |
| Published NAV sync | ✅ (phase 1) |
| Watchlists (latest price, date, freshness, move since added, notes) | ✅ (`/invest/watchlists`; migration `InvestWatchlistsAndAlerts`, additive: 3 tables) |
| Price alerts: at/above, at/below, enters own research range, moves by ≥ x % – fire once per newly recorded price that makes the condition true (crossing), never for prices recorded before the alert; state in `GET /invest/alerts` (shared `AlertMath`, same vectors) | ✅ |
| Delivery: local notification after sync (new category "Invest360 price alerts & SIP reminders", quiet hours respected, deferred time remembered so nothing fires twice or is lost); SIP instalment reminder the day before | ✅ (🟡 device) |
| Fix: the notification service now loads every record type the planner reads (monitoring, infrastructure, deployment, energy/forecast reminders were never scheduled before) – guarded by a test | ✅ |

Verification (2026-11-26, phase 2 step): Flutter analyze clean, 208 tests passed (8 new import tests incl. an end-to-end screen test); backend unchanged since the phase-1 run (184 + 64 passed). Coverage: `invest_import.dart` 95.4 % lines, import screen 70.1 %.

Verification (2026-11-26, watchlists & alerts): backend 191 unit + 65 integration passed; Flutter analyze clean, 215 tests passed; migration applied to local PostgreSQL 18 (0 errors).

## Hardening & cross-module (2026-11-26) ✅ (🟡 device)

| Item | Status |
|---|---|
| Transaction editor replays the holding before saving (new, edited, moved trades) – same rule as the server; deleting a purchase that later sales depend on shows a specific warning | ✅ (form engine gained `validateStored` / `deleteWarning`) |
| Price-history retention: provider prices daily for 400 days, then the last point per month; manual/imported prices never pruned; runs after the scheduled NAV refresh; deletions sync to devices | ✅ |
| LifeOS calendar shows SIP instalments (derived from plans, never stored); monthly portfolio review reminder on the 1st at 10:00 | ✅ |
| Widget + accessibility tests for all 13 Invest360 screens (tap targets, labels, contrast; light and dark) | ✅ – found and fixed: white text on the FinTrack emerald failed WCAG AA (3.77:1); accent darkened to emerald 700 `#047857` (≈5.5:1) |

Verification: backend 192 unit + 66 integration passed; Flutter analyze clean, 220 tests passed; Invest360 screen coverage 83.6 % lines (was 40.6 %), watch/alert screens 81.0 %, import screen 70.6 %, device maths 97.1 %.

Deprioritised: a server-side import endpoint – device imports already reach the server through the batched, idempotent sync push, and a second parser in C# would have to be kept identical.

## Research journal (2026-11-26) ✅ (🟡 device)

| Item | Status |
|---|---|
| Journal entries per company/fund: thesis, research date, supporting data (with source and date), expected developments, risks, valuation assumptions, planned duration, "reconsider if" conditions, decision (researching / watching / invested / rejected / exited), what actually happened | ✅ (`research-notes`; migration `InvestResearchJournal`, additive: 2 tables) |
| Thesis version history: the previous thesis fields are kept whenever one changes (server hook on REST, device hook on sync – same rule) | ✅ |
| "Then vs now": price snapshot at research vs latest recorded price, current holding, share of the planned duration elapsed | ✅ (`GET /invest/journal`, note screen) |
| Reviews: due 90 days after research / last review (or a chosen date) for open theses; reminder on the review date; "Mark reviewed" | ✅ |

Verification: backend 194 unit + 67 integration passed; Flutter analyze clean, 224 tests passed (journal tests + 15 screens in the accessibility sweep); migration applied to PostgreSQL 18 (0 errors).

## Periodic investment review (2026-11-26) ✅

Reports (day / week / month / quarter / year) gain an **Investments** section – invested, sale proceeds, realised gain of sales in the period (FIFO: realised up to the end minus realised before the start), dividends after TDS, SIP instalments recorded / not recorded / still due, research notes written and reviews done, decisions, price alerts triggered, and today's portfolio value – plus "Needs attention" items (SIP instalments without a purchase, thesis reviews due, unpriced or stale holdings, concentration). Included in the Excel and PDF exports. Period figures come from transactions dated in the period; the portfolio value is today's (no historical valuations are stored) and is labelled so.

Verification: Flutter analyze clean, 226 tests passed (2 new with a hand-worked month); backend unchanged since the journal run (194 + 67 passed).

## Value history and drawdown (2026-11-26) ✅

Month-end portfolio values are **derived from stored records, not stored separately**: on each date, the trades dated on or before it valued at the latest price recorded on or before it (at cost and flagged when there is none). Price retention already keeps the last point of every month, so no new table or migration was needed. Per period: money added or withdrawn, market gain (value change not explained by flows) and a simple Dietz return; the largest drawdown comes from the chained return index. Periods with an unpriced holding are excluded (the index restarts) and are counted, not filled in.

| Item | Status |
|---|---|
| `PortfolioHistory` in C# and Dart with shared hand-worked vectors | ✅ |
| `GET /invest/history?months=12` (1–60) with method and missing-price notes | ✅ |
| "Value history" screen (12 / 24 / 60 months, value today, market gain, largest drawdown, month by month) | ✅ |
| Reviews: value at start → end of the period and market gain excluding money added or withdrawn | ✅ |

Verification: backend 198 unit + 68 integration passed; Flutter analyze clean, 231 tests passed (5 history tests, review assertions). Correction: the history screen was only added to the accessibility sweep in the paper-portfolio step below.

## Paper portfolio (2026-11-26) ✅

Practice portfolios with **notional cash** for testing your own ideas. They are separate record types (`paper-portfolios`, `paper-trades`; migration `InvestPaperPortfolio`, additive: 2 tables), so they can never reach the real portfolio, FinTrack cash, net worth, safe-to-spend or reviews.

| Rule | Why |
|---|---|
| A trade is dated the day it is entered (server allows up to 7 days back for late offline sync) | No hindsight backdating |
| Price, units, side, instrument, date and charges are fixed once saved; only the rationale can change | Original prices are kept |
| Price is pre-filled from the latest recorded price (≤ 10 days old) and marked "recorded price"; a typed price is marked "typed" | Shows where the price came from |
| Purchases cannot exceed the notional cash; sales cannot exceed units held (FIFO, same rules as real holdings) | Realistic constraints |
| Starting cash and start date are fixed once the portfolio has trades | Results stay comparable |
| Results: cash, holdings value at the latest recorded price (unpriced at cost and flagged), gain and return on starting cash, move since entry per trade; no model scores | Evidence only, with a disclaimer |

`GET /invest/paper`. Device screens: paper portfolio list and detail (from the Invest360 hub), forms with the same rules on the device.

Verification: backend 200 unit + 69 integration passed; Flutter analyze clean, 236 tests passed (5 paper tests; accessibility sweep now 18 screens, light and dark, including value history and both paper screens); migration applied to PostgreSQL 18; `docs/sql/initial_schema.sql` regenerated.

## Next (prioritised)

1. Phase 2 remainder: CAS PDF parsing (needs a PDF text library – evaluate licence first); Groww read-only integration once the user provides API access (token kept server-side only).
2. Blocked on you: a sample CAS PDF (to build and verify a parser – evaluate PdfPig, Apache-2.0, server-side) and Groww API access.
3. Invest360 system health page (no external data needed): NAV refresh history and failures, price freshness per holding, records needing review (oversold holdings, unpriced positions, paper-portfolio issues).
4. Phases 3–6 (research data, IPO, assistant) – each gated on authorised data sources; see `docs/invest360/KNOWN_LIMITATIONS.md`.
