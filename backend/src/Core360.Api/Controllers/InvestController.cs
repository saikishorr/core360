using Core360.Api.Infrastructure;
using Core360.Application.Common;
using Core360.Application.Invest;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Core360.Api.Controllers;

/// <summary>
/// Invest360 read models. Records (accounts, instruments, transactions, prices, SIPs) use the generic resources
/// (<c>/api/v1/investment-accounts</c>, <c>/instruments</c>, <c>/investment-transactions</c>, <c>/price-points</c>, <c>/sip-plans</c>,
/// <c>/investment-profiles</c>). No endpoint places, modifies or cancels orders.
/// </summary>
[Route("api/v1/invest")]
[Authorize]
public sealed class InvestController(InvestService invest) : ApiControllerBase
{
    /// <summary>Holdings (FIFO cost, realised and unrealised gains, dividends), price source/date/freshness per holding, allocation, exposure alerts, SIPs and data caveats.</summary>
    [HttpGet("portfolio")]
    public async Task<ActionResult<ApiResponse<PortfolioDto>>> Portfolio(CancellationToken ct) => Ok(await invest.GetPortfolioAsync(ct));

    /// <summary>SIP projection under user-supplied assumptions (amounts in paise, rates in basis points); optional target returns the monthly SIP needed.</summary>
    [HttpGet("sip-projection")]
    public ActionResult<ApiResponse<SipProjectionDto>> SipProjection([FromQuery] long monthlyMinor, [FromQuery] int months, [FromQuery] int annualReturnBps,
        [FromQuery] int stepUpBps = 0, [FromQuery] int inflationBps = 0, [FromQuery] long? targetMinor = null) =>
        Ok(invest.Project(monthlyMinor, months, annualReturnBps, stepUpBps, inflationBps, targetMinor));

    /// <summary>Portfolio value at each of the last <c>months</c> month-ends (1–60, default 12) and today, per-period returns (simple Dietz) and the largest drawdown, from recorded trades and prices.</summary>
    [HttpGet("history")]
    public async Task<ActionResult<ApiResponse<PortfolioHistoryDto>>> History([FromQuery] int months = 12, CancellationToken ct = default) => Ok(await invest.GetHistoryAsync(months, ct));

    /// <summary>Paper portfolios (notional cash) valued at the latest recorded prices, with entry prices and the move since each trade. Never part of the real portfolio or net worth.</summary>
    [HttpGet("paper")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<PaperPortfolioDto>>>> Paper(CancellationToken ct) => Ok(await invest.GetPaperAsync(ct));

    /// <summary>Price alerts with their state at the latest recorded price (condition met, fired once per triggering price, freshness).</summary>
    [HttpGet("alerts")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<PriceAlertStateDto>>>> Alerts(CancellationToken ct) => Ok(await invest.GetAlertsAsync(ct));

    /// <summary>Research journal: decision, next review (due flag), share of the planned horizon elapsed, price at research vs latest, units held, revision count.</summary>
    [HttpGet("journal")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<JournalEntryDto>>>> Journal(CancellationToken ct) => Ok(await invest.GetJournalAsync(ct));

    /// <summary>Market data sources with what they provide, their price basis, whether they are connected and their licensing terms.</summary>
    [HttpGet("data-sources")]
    public ActionResult<ApiResponse<IReadOnlyList<MarketDataSourceDto>>> DataSources() => Ok(invest.DataSources());

    /// <summary>Fetches the latest AMFI-published NAV for your mutual fund schemes that have an AMFI scheme code (end-of-day values, cached 30 minutes).</summary>
    [HttpPost("nav/refresh")]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task<ActionResult<ApiResponse<NavRefreshDto>>> RefreshNav([FromServices] NavSyncService nav, [FromServices] ICurrentUser user, CancellationToken ct)
    {
        try
        {
            return Ok(await nav.RefreshUserAsync(user.RequireUserId(), ct));
        }
        catch (MarketDataUnavailableException)
        {
            throw new ValidationAppException(new Dictionary<string, string[]> { ["amfi"] = ["AMFI could not be reached – your last recorded NAVs are unchanged. Try again later."] });
        }
    }
}
