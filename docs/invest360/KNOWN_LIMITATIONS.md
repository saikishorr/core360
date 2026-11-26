# Invest360 – Known limitations

Status as of 2026-11-26 (Invest360 phase 1, app build 0.5.0+9, uncommitted working tree on `feature/devdesk`).
Invest360 is a **personal tracking tool**. It does not give investment advice and is not validated for decision-making beyond record keeping.

## Not built yet (roadmap phases 2–6)

| Area | Status | Why / what is needed |
|---|---|---|
| Stock research, scoring, fair value, Multibagger Radar, risk engine (phase 3) | Not implemented | Needs a documented, licensed source of company financial statements. No scores are shown anywhere; nothing is fabricated in their place. |
| IPO centre, IPO research, application tracker (phase 4) | Not implemented | Needs SEBI/exchange filing ingestion. |
| Investment assistant, news feed, fund overlap, backtesting (phase 5) | Not implemented | Depends on phase 2–3 data. Backtesting requires point-in-time fundamentals and survivorship-free price history – none is available. |
| Groww read-only integration | Not implemented | Requires the user's Groww Trading API subscription and access token (credentials the user must supply). Listed as "Not connected". |
| NJ Wealth integration | Not implemented | No documented public API was identified; manual entry is the supported path. |
| CAMS / KFintech / MFCentral CAS **PDF** import | Not implemented | Statements are password-protected PDFs and the app has no PDF text extractor. CSV / .xlsx exports (broker tradebooks, CAS converted to a spreadsheet) can be imported, and holdings can be reconciled against a statement. |
| Live / delayed exchange prices and market indices (NIFTY 50, SENSEX, Midcap, Smallcap) | Unavailable | Needs a licensed NSE/BSE data vendor. The dashboard says "unavailable"; no values are scraped or estimated. |
| Smart alerts beyond prices (earnings, debt, pledging, dividends, NAV-update, IPO dates) | Not implemented | Need fundamentals / corporate-action / IPO sources. Price alerts and SIP reminders exist. |
| Paper portfolio realism | By design limited | Paper results ignore taxes, slippage, liquidity and order execution; prices are the ones recorded (manual or AMFI NAV), not live quotes. The server accepts trades dated up to 7 days back so late offline sync works – a determined user could backdate within that window. |
| Value history accuracy | Limited by recorded prices | Month-end values use the latest price recorded on or before each date; a holding without one is shown at cost and that period is excluded from returns and drawdown. Returns are simple Dietz (flows at mid-period), an approximation of time-weighted return. Older than 400 days only month-end prices are kept, so dates other than month-ends may use an earlier price (flagged stale). |
| In-app System Health & Financial Safety dashboard (§30.13) | Not implemented | Planned for phase 6; this document set is the current substitute. |
| LifeOS planner tasks for SIP dates / reviews | Calendar only | SIP instalments appear in the LifeOS calendar and a monthly review reminder is planned; no tasks are created. |
| Tax estimates (STCG/LTCG) | Not implemented | FIFO lots with acquisition dates are kept, which is the input a tax estimate needs. |
| Mergers, demergers, rights entitlements | Not modelled | Rights subscriptions can be recorded as a Buy at the rights price. Mergers/demergers need manual sell/buy entries and lose the original acquisition date. |
| Transfers of holdings between accounts | Not modelled | Recording a sell + buy would realise a gain that did not happen. |

## Behavioural limitations of what exists

1. **Over-selling** is rejected on create/update by the server and checked by the device editor before saving (back-dated and moved trades included). Deleting a purchase that later sales depend on is allowed after a specific warning (deletes never run validators in Core360); the holding then shows "Needs review".
2. **Price history** from providers is thinned after 400 days to the last price of each month; manual and imported prices are kept in full.
3. **Unpriced holdings are valued at cost** in totals and net worth and are always flagged ("N at cost (no price)"). Portfolio XIRR is withheld while any open holding is unpriced.
4. **"Since previous price"** compares each holding's latest recorded price with the previous one, which may be days apart. It is labelled "Not a live market move" and is not "today's movement".
5. **XIRR** uses bisection on [-99.99 %, +10,000 %]. Results outside that range (e.g. −90 % within two months) return "no solution" rather than an extreme number. Periods under a year are flagged as extrapolated.
6. **Dividends** are stored net of TDS (gross amount + tax deducted are both recorded on the transaction).
7. **Bonus shares** are recorded as a zero-cost lot on the allotment date (Indian tax treatment). Average cost therefore falls after a bonus, as brokers also show.
8. **Fractional entitlements** from splits/bonuses are truncated to 0.0001 unit (cash-in-lieu must be recorded as a sale).
9. **Sector allocation** uses the sector typed on each instrument. Mutual funds are grouped as "Mutual funds (see fund factsheet)" – fund look-through needs portfolio disclosures (phase 5).
10. **SIP "not recorded"** means no SIP purchase was recorded within −3/+7 days of a due date. It can indicate a failed debit or simply a missing entry.
11. **AMFI NAVs** are end-of-day values for the published valuation date. They are cached for 30 minutes server-side and refreshed every 6 hours by a background worker. Schemes are matched by AMFI scheme code; an ISIN that does not belong to the scheme is reported, not overwritten.
12. **Legacy "Other investments"** (manual valuations from FinTrack phase 3) remain. Entering the same stocks/funds there and in Invest360 counts them twice in net worth; the screen warns about this.
13. **Net worth** includes Invest360 at the latest recorded prices (server `GET /finance/net-worth` → `portfolioMinor`; device FinTrack hub).

14. **Imports** run on the device and save record by record (thousands of rows are slower than a server import). Header names are matched against common export names; unusual files need the column mapping adjusted by hand. Numeric dates are read day-first (Indian format). Excel numbers are read to 4 decimals. A trade without a reference that exactly matches a recorded one is only imported when ticked – two genuine identical fills without references need that tick.
15. **Reconciliation** compares quantities exactly and flags average prices differing by more than 0.5 % (brokers may average differently after corporate actions). It never changes records.

16. **Price alerts** evaluate the prices Core360 has (manual entries, AMFI NAVs) – not live exchange prices. There is no push channel: notifications are planned on the device after a sync (foreground or the 15-minute background sync), so an alert can arrive hours after the price was published. A crossing is detected only between two consecutive recorded prices; a move that happens and reverses between them is not seen. Reinstalling the app forgets which alerts were already shown (the latest crossing may notify once more).

## Unverified

* On-device behaviour of the new screens (no phone or emulator available on this machine – see `DEVELOPMENT_PROGRESS.md`).
* Behaviour over long periods of daily AMFI refreshes (volume, pruning) – no retention policy for price history yet.
* The Groww, exchange-vendor, fundamentals and IPO sources: not connected, therefore untested.
