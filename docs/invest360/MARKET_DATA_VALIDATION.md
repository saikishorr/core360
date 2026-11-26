# Invest360 – Market data validation

Date: 2026-11-26. Scope: Invest360 phase 1.

## Sources

| Id | Source | Capabilities | Basis | Status | Licensing |
|---|---|---|---|---|---|
| `manual` | Prices the user records | quotes, history | Manual | **Available** | User's own records |
| `amfi` | AMFI `NAVAll.txt` (`https://portal.amfiindia.com/spages/NAVAll.txt`) | mutual fund NAV | NAV (end of day) | **Available** | Public data published by AMFI |
| `groww` | Groww Trading API (read-only) | holdings, quotes, history | Real-time | Not connected – needs the user's API subscription + token | Groww API terms |
| `exchange-vendor` | Licensed NSE/BSE vendor | quotes, history, indices, corporate actions, announcements | Delayed | Not connected | Exchange data licence |
| `fundamentals` | Company financial statements | fundamentals | – | Not connected | Provider terms |
| `ipo` | SEBI / exchange filings | IPO data | – | Not connected | Provider terms |

Listed by `GET /api/v1/invest/data-sources` and on the device under Invest360 → Data sources. No undocumented APIs, scraping, session reuse or credential automation are used.

## Provenance rules (implemented)

* Every `PricePoint` stores `Source`, `Basis`, `PriceDate` (market/NAV date) and `RetrievedAtUtc`.
* Clients may only write `source = manual | import` with `basis = manual`; provider prices (`amfi`) are written by the server only. Verified: `POST /price-points` with `source = "amfi"` → 400 (integration test).
* Provider points use a deterministic id (instrument, date, source) – re-fetching never duplicates. Verified: second refresh → `updated 0, unchanged 1`.
* Freshness rule (identical on server and device): EOD/NAV/manual prices are *current* ≤ 4 days old, *stale* ≤ 10, *outdated* after; real-time/delayed quotes are current only on their own day. Each holding shows a freshness pill and a warning when not current; totals report the number of stale holdings.
* Missing prices are never substituted: holdings are valued at cost, flagged, and XIRR is withheld.

## Tests executed

| Scenario (§30.6) | Evidence | Result |
|---|---|---|
| Real AMFI file layout | Downloaded 2026-11-26 (1,533,452 bytes, redirect `www` → `portal`). Header is now 8 columns (`…;Scheme Name;Plan;Option;Net Asset Value;Date`). Parser reads NAV/date from the last two columns so both the 6- and 8-column layouts work. | Pass (`Amfi_parser_reads_the_current_eight_column_layout…`) |
| ISIN mapping | Every ISIN in the full live file validated with the check-digit routine (`CORE360_AMFI_FILE=<file>` run of `Every_isin_in_a_real_amfi_file_validates`); a bundled 9-line excerpt runs in CI. | Pass |
| Incorrect ISIN for a scheme | Instrument with scheme 135762 and another scheme's ISIN → reported "ISIN does not match", no price written | Pass |
| Unknown scheme code | 424242 → "Scheme code not found", no price written | Pass |
| Missing NAV (`N.A.`) / malformed line | Skipped and counted, never guessed | Pass |
| More than 4 decimals | 105.36865 → 1,053,687 (×10⁴, half away from zero) | Pass |
| Provider downtime | Fake feed throws → API returns 400 "AMFI could not be reached – your last recorded NAVs are unchanged"; existing price kept | Pass |
| Rate limiting / caching | One download serves repeated refreshes for 30 min (`Downloads == 1`); endpoint uses the `Heavy` rate-limit policy; 3 attempts with 2 s / 4 s back-off | Pass (cache), back-off not timed in tests |
| Duplicate securities | Duplicate ISIN, duplicate exchange+symbol, duplicate AMFI code → 400 | Pass |
| Invalid symbols / ISIN | Bad check digit, missing symbol on a listed instrument, scheme code on a stock → 400 | Pass |
| Stale / outdated prices | Freshness vectors (9 cases) on both platforms; outdated holding after 32 days | Pass |
| Live end-to-end on PostgreSQL 18 | API in Development against local PostgreSQL; real AMFI refresh wrote NAV 31.6224 dated 25-Nov-2026 for scheme 135762 (matches the published file); portfolio and net worth reflected it; 0 errors / 0 warnings in the server log | Pass (manual smoke run) |
| Incorrect corporate actions | Ratio validation (1–1000, 1:1 split rejected, ratio-less actions flagged) | Pass |
| Expired IPO information, delayed exchange data, incomplete financial statements | – | **Not applicable / unverified** – no such source connected |

## Gaps

* No automated monitoring of AMFI file-format changes beyond the parser skipping unparseable lines (a format change would show as "Scheme code not found" for every scheme).
* No price-history retention policy yet.
