# Invest360 – Investment model validation

Date: 2026-11-26.

## Status: no recommendation model exists – research signals disabled

Invest360 phase 1 contains **no stock recommendation, ranking, scoring, fair-value or Multibagger model**. Consequently:

* No research score, safety score, data-confidence score, fair value range, entry range or bull/base/bear scenario is shown anywhere in the app or API.
* The only forward-looking figure is the **SIP projection**, which uses return rates the user types in, shows three user-editable scenarios, separates principal from growth and states that the rates are assumptions, not expected or guaranteed outcomes.
* XIRR / CAGR describe the user's own past cash flows only.

## Validation requirements before any model may be enabled (§30.5)

A future scoring engine stays in **research-only mode** and labelled *unvalidated* until all of the following exist and are reported in `BACKTESTING_REPORT.md`:

1. A licensed, point-in-time fundamentals source (statements as known on each historical date) and survivorship-free price history including delisted companies.
2. Calibration and out-of-sample periods that do not overlap; walk-forward testing.
3. Bull, bear, sideways and crash regimes for Indian markets, each reported separately.
4. Transaction costs (brokerage, STT, stamp duty, GST, slippage) and benchmark comparison (NIFTY 50 / NIFTY 500 TRI).
5. Metrics: total and annualised return, maximum drawdown, Sharpe, Sortino, hit rate, average gain/loss, profit factor, worst outcome, sample sizes, false-positive analysis, sensitivity of each weight.
6. Versioned methodology with retained historical scores so results cannot be revised after the fact.

None of these inputs are available today, so **no model validation has been performed and none is claimed.**
