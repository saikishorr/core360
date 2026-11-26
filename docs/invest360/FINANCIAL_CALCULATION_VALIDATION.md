# Invest360 – Financial calculation validation

Date: 2026-11-26 · Scope: Invest360 phase 1 · Code: `backend/src/Core360.Domain/Common/InvestServices.cs` (server) and
`mobile/lib/core/domain/invest.dart` (device). Tests: `backend/tests/Core360.UnitTests/InvestMathTests.cs`, `mobile/test/invest_test.dart`.

## Number representation

| Quantity | Representation | Why |
|---|---|---|
| Money | `long`/`int` paise (`…Minor`) | No binary floating point for money (AGENTS.md rule). |
| Units | `QuantityE4` = units × 10,000 | Fund units are allotted to 3–4 decimals. |
| Prices / NAV | `PriceE4` = rupees × 10,000 per unit | AMFI publishes NAVs to 4 decimals; stock prices to 2. |
| Products (qty × price, cost × fraction) | `Int128` (C#) / `BigInt` (Dart), then rounded half away from zero | Prevents 64-bit overflow (10⁷ units × ₹10⁶ exceeds 2⁶³ when scaled). |
| Rates (XIRR, CAGR, SIP growth) | `double` | Rates are not money; results are rounded to paise / basis points before display. The SIP projection rounds the balance to the paisa every month on both platforms. |

The database stores the same integers (`bigint`), so frontend, backend and database agree by construction.

## Independent reference checks

Each expected value below was derived **outside the code under test** (hand calculation, published reference or closed-form formula).

| Calculation | Reference | Result |
|---|---|---|
| Trade value | 12.345 units × NAV 31.6224 = ₹390.378528 → 39,038 paise; 0.5 paisa → 1 (half away from zero) | Pass (both platforms) |
| FIFO cost basis, realised gain, split, bonus, dividend, charges | Hand-worked ledger: buy 10 @ ₹1,000 + ₹20; buy 5 @ ₹600 + ₹10; 1→2 split; sell 25 for ₹4,000 − ₹30; 1:1 bonus; dividend ₹50 − ₹5 TDS → 10 units, cost ₹305, realised ₹2,645, dividends ₹45, charges ₹60, average ₹30.50, lots (5 @ ₹305 from 5-Mar, 5 @ ₹0 bonus) | Pass |
| Partial-sale rounding | 3 units costing ₹10 sold one at a time → cost released 3.33 + 3.34 + 3.33 = ₹10.00 exactly (no paisa lost) | Pass |
| XIRR | Microsoft Excel XIRR documentation example → 0.373362535 (±10⁻⁶) | Pass |
| XIRR, one leap year | (1.1)^(365/366) − 1 (closed form) | Pass (±10⁻⁹) |
| XIRR, loss | −₹1,000 → ₹800 after 365 days = −20 % | Pass |
| XIRR, invalid flows | Same-sign flows, single flow, empty → null | Pass |
| CAGR | 2^(1/3) − 1 for doubling over 1,095 days | Pass (±10⁻¹²) |
| Absolute return / weights | 9,500 / 30,500 = 31.147 % → 3,115 bps; −1/6 → −1,667 bps | Pass |
| SIP future value | Annuity-due closed form ₹10,000 × ((1.01¹² − 1)/0.01) × 1.01 = ₹1,28,093.28; implementation with monthly paisa rounding = 12,809,327 paise (within 12 paise of the formula, the bound for 12 roundings) | Pass |
| SIP step-up | ₹10,000 × 12 + ₹11,000 × 12 = ₹2,52,000 invested at 0 % | Pass |
| Inflation adjustment | ₹2,52,000 / 1.06² | Pass |
| Required monthly SIP | Inverse of the projection: target = FV(₹10,000) → ₹10,000; target + 1 paisa → ₹10,001 | Pass |
| SIP schedule | Monthly / quarterly / weekly calendars incl. start-date cut-off, end date, quarter jump | Pass |
| SIP instalment matching | −3/+7-day window; recorded / due / not recorded / upcoming | Pass |
| Monthly commitment | weekly ₹1,000 × 52/12 = ₹4,333.33; quarterly ₹3,000.01/3 | Pass |
| ISIN check digit | Apple US0378331005 (standard example) + every ISIN in the live AMFI file (≈14,000 schemes, 26-Nov-2026) | Pass |
| Portfolio valuation | Priced holding at latest price; unpriced holding at cost, unrealised = null, XIRR withheld; deleted prices ignored | Pass |
| Price freshness | 9 boundary cases (0/1/4/5/10/11 days; real-time vs EOD) | Pass |
| FinTrack cash side | Buy → −(amount + charges) investment movement; sell → +(amount − charges); dividend → income net of TDS; split/bonus → none; balance includes it; monthly expense excludes it | Pass |
| Safe-to-spend | Stepped-up monthly SIP (₹4,400) + 5 weekly instalments reserved; paused SIP ignored; purchase not counted as spending | Pass |
| Net worth | Accounts + manual investments + Invest360 value (+ receivables − liabilities); API run: ₹9,584 + ₹720 | Pass (integration) |

## Cross-platform consistency

The same vectors are asserted on both platforms, including the deterministic ids (`CashTransactionId(…c0de)` =
`b65124a8-a5df-5fc1-a841-f9a1fd0d65c5`, `PricePointId(…c0de, 2026-11-25, amfi)` = `1c5685c9-4a71-5563-88cc-6387c126ed54`) and the
SIP vector 12,809,327. A record mirrored on the device and the server therefore has the same id and the same amount.

## Edge cases covered

Negative returns (loss XIRR, negative SIP return), zero values (zero-month SIP, zero target, zero base), missing values (no price, no
ratio, null basis), extreme values (Int128 products; amount/quantity limits in validators), decimal precision (4-decimal units and NAVs,
5-decimal NAV rounding, more-than-4-decimal input rejected), rounding boundaries (half-paisa, half-bps), invalid inputs (oversell,
back-dated oversell, 1:1 split, qty × price ≠ amount, charges > sale, future dates, bad ISIN, client-labelled provider prices).

## Not validated (no implementation yet)

Tax estimates, rights entitlements, mergers/demergers, fair value / margin of safety, research scores, IPO application and
blocked-fund maths – see `KNOWN_LIMITATIONS.md`.
