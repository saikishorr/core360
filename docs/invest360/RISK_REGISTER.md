# Invest360 – Risk register

Date: 2026-11-26. Likelihood / impact: L = low, M = medium, H = high.

| # | Risk | L | I | Mitigation in place | Residual / owner action |
|---|---|---|---|---|---|
| R1 | Investment purchases counted as spending or twice in net worth | M | H | Dedicated `Investment` transaction type excluded from income/expense; one deterministic mirror per trade; tests on both platforms | Legacy "Other investments" can still duplicate Invest360 holdings – UI warning only |
| R2 | Same payment recorded manually in FinTrack *and* via the trade's cash account | M | M | Field help text ("leave empty if already entered") | No automatic detection yet (phase 2 reconciliation) |
| R3 | Stale or missing prices presented as current | M | H | Freshness per holding, totals count stale/unpriced, cost valuation flagged, XIRR withheld, "since previous price" not labelled as today | Manual prices depend on the user updating them |
| R4 | Fabricated provider data | L | H | Clients cannot write provider sources; only AMFI is connected; others listed as not connected | – |
| R5 | AMFI format change or outage | M | M | Layout-tolerant parser, skip-not-guess, retries, cache, clear error, last NAV kept; live test available (`CORE360_NET_TESTS=1`) | No alerting on repeated failures |
| R6 | Wrong scheme matched | L | H | Scheme-code match + ISIN cross-check reported as a problem | Instruments without ISIN rely on the code alone |
| R7 | Over-selling / corrupted holdings | L | H | Full replay validation on the server and in the device editor (incl. back-dated and moved trades); delete warning; issues surfaced per holding | A confirmed delete can still orphan later sales (shown as "Needs review") |
| R8 | Cross-user data access | L | H | Global user filter, FK ownership check, explicit `UserId` scope in background jobs; isolation tests | – |
| R9 | Unauthorised trading | L | H | No order endpoints exist; no broker credentials are stored | Keep integrations read-only (§27) |
| R10 | Credentials / PII exposure | L | H | Only last 4 characters of client codes; no tokens stored; workers log counts and exception types only | Groww tokens must go to server-side secret storage when added |
| R11 | Users reading tracking figures as advice or forecasts | M | M | Disclaimer on dashboard; SIP projections labelled as assumptions; no scores or recommendations | Regulatory review required before any recommendation feature (SEBI RA/IA) |
| R12 | Untested on a real device | H | M | Widget tests for dashboard and calculator; analyzer clean | Needs a phone/emulator run |
| R13 | Price history growth | L | L | Retention (daily 400 days, then monthly) after each scheduled refresh; queries load ~40 days per instrument | – |
