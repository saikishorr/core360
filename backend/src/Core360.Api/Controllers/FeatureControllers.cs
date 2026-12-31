using Core360.Domain.DevDesk;
using Core360.Application.Monitoring;
using Core360.Api.Infrastructure;
using Core360.Application.Common;
using Core360.Application.Dashboard;
using Core360.Application.DevDesk;
using Core360.Application.Documents;
using Core360.Application.Finance;
using Core360.Application.Search;
using Core360.Application.Sync;
using Core360.Domain.Common;
using Core360.Domain.Platform;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Core360.Application.Intelligence;
using Core360.Application.Revision;

namespace Core360.Api.Controllers;

[Route("api/v1/sync")]
[Authorize]
public sealed class SyncController(SyncService sync) : ApiControllerBase
{
    /// <summary>Applies queued offline mutations in order. Each result is applied, duplicate, conflict or rejected.</summary>
    [HttpPost("push")]
    [RequestSizeLimit(5 * 1024 * 1024)]
    public async Task<ActionResult<ApiResponse<SyncPushResponse>>> Push(SyncPushRequest request, CancellationToken ct) =>
        Ok(await sync.PushAsync(request, ct));

    /// <summary>Returns records changed after <paramref name="cursor"/>. Repeat with nextCursor while hasMore is true.</summary>
    [HttpGet("pull")]
    public async Task<ActionResult<ApiResponse<SyncPullResponse>>> Pull([FromQuery] long cursor = 0, [FromQuery] int limit = 500, CancellationToken ct = default) =>
        Ok(await sync.PullAsync(cursor, limit, ct));
}

[Route("api/v1/dashboard")]
[Authorize]
public sealed class DashboardController(DashboardService dashboard, ShiftWorkService shiftWork) : ApiControllerBase
{
    [HttpGet]
    public async Task<ActionResult<ApiResponse<DashboardDto>>> Get(CancellationToken ct) => Ok(await dashboard.GetAsync(ct));

    /// <summary>Plan adherence (planned vs actual routine items, study, meals, spending days, streaks). Defaults to the last 7 days.</summary>
    [HttpGet("adherence")]
    public async Task<ActionResult<ApiResponse<AdherenceSummary>>> Adherence([FromQuery] DateOnly? from, [FromQuery] DateOnly? to, CancellationToken ct) =>
        Ok(await shiftWork.GetAdherenceAsync(from, to, ct));

    /// <summary>Upcoming short recovery windows between shifts (requires a routine template).</summary>
    [HttpGet("shiftsync")]
    public async Task<ActionResult<ApiResponse<ScheduleResult>>> ShiftSync(CancellationToken ct) =>
        Ok(await shiftWork.GetShiftSyncAsync(ct));

    [HttpGet("recovery")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<RecoveryGapDto>>>> Recovery([FromQuery] int days = 7, CancellationToken ct = default) =>
        Ok(await shiftWork.GetRecoveryGapsAsync(days, ct));

    /// <summary>Weekly capacity (Monday-based week containing <paramref name="weekStart"/>, default this week): free vs allocated hours and actuals per commitment.</summary>
    [HttpGet("capacity")]
    public async Task<ActionResult<ApiResponse<CapacityDto>>> Capacity([FromQuery] DateOnly? weekStart, CancellationToken ct) =>
        Ok(await shiftWork.GetCapacityAsync(weekStart, ct));

    /// <summary>7-day sleep debt and a transparent energy forecast (low/medium/high with reasons) for shifts starting in the next <paramref name="hours"/> (default 48).</summary>
    [HttpGet("energy-forecast")]
    public async Task<ActionResult<ApiResponse<EnergyForecastDto>>> EnergyForecast([FromQuery] int hours = 48, CancellationToken ct = default) =>
        Ok(await shiftWork.GetEnergyForecastAsync(hours, ct));
}

[Route("api/v1/revision")]
[Authorize]
public sealed class RevisionController(RevisionService revision) : ApiControllerBase
{
    /// <summary>Cards due today (or overdue) per deck, with an estimated review time.</summary>
    [HttpGet("due")]
    public async Task<ActionResult<ApiResponse<DueReviewsDto>>> Due(CancellationToken ct) => Ok(await revision.GetDueAsync(ct));

    /// <summary>Exam coverage %, required vs actual pace, accuracy per subject/topic and mock-test trend.</summary>
    [HttpGet("exams/{id:guid}/progress")]
    public async Task<ActionResult<ApiResponse<ExamProgress>>> ExamProgress(Guid id, CancellationToken ct) => Ok(await revision.GetExamProgressAsync(id, ct));
}

[Route("api/v1/devdesk")]
[Authorize]
public sealed class DevDeskController(DevDeskService devDesk) : ApiControllerBase
{
    /// <summary>
    /// DevDesk dashboard: project counts, pending and overdue development tasks, tasks per workflow stage, bug statistics,
    /// deadlines (overdue and next 14 days), releases, recent knowledge notes and per-project progress. Optional project filter.
    /// </summary>
    [HttpGet("summary")]
    public async Task<ActionResult<ApiResponse<DevDeskSummaryDto>>> Summary([FromQuery] Guid? projectId, CancellationToken ct) =>
        Ok(await devDesk.GetSummaryAsync(projectId, ct));

    /// <summary>
    /// Draft changelog (Markdown) for a release, generated from its completed tasks, fixed bugs and open bugs affecting the version,
    /// plus completed tasks not yet linked to any release and suggested next versions. Nothing is saved.
    /// </summary>
    [HttpGet("time")]
    public async Task<ActionResult<ApiResponse<TimeReportDto>>> Time([FromQuery] DateOnly? from, [FromQuery] DateOnly? to, [FromQuery] Guid? projectId, CancellationToken ct) =>
        Ok(await devDesk.GetTimeReportAsync(from, to, projectId, ct));

    /// <summary>Runs one real check of a monitor now (at most once a minute per monitor) and returns the result.</summary>
    [HttpPost("monitors/{id:guid}/check-now")]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task<ActionResult<ApiResponse<MonitorResult>>> CheckNow(Guid id, [FromServices] MonitorService monitors, [FromServices] ICurrentUser user, CancellationToken ct) =>
        Ok(await monitors.CheckNowAsync(user.RequireUserId(), id, ct));

    /// <summary>Outstanding and overdue invoice amounts, money received this month, pending milestones and every invoice with its derived state.</summary>
    [HttpGet("freelance")]
    public async Task<ActionResult<ApiResponse<FreelanceSummaryDto>>> Freelance(CancellationToken ct) => Ok(await devDesk.GetFreelanceAsync(ct));

    /// <summary>Project profitability: invoiced and other income, tagged expenses, profit, margin, budget use and recurring infrastructure cost.</summary>
    [HttpGet("projects/{id:guid}/finance")]
    public async Task<ActionResult<ApiResponse<ProjectFinanceDto>>> ProjectFinance(Guid id, CancellationToken ct) => Ok(await devDesk.GetProjectFinanceAsync(id, ct));

    [HttpGet("releases/{id:guid}/changelog-draft")]
    public async Task<ActionResult<ApiResponse<ChangelogDraftDto>>> ChangelogDraft(Guid id, CancellationToken ct) =>
        Ok(await devDesk.GetChangelogDraftAsync(id, ct));
}

[Route("api/v1/finance")]
[Authorize]
public sealed class FinanceController(FinanceService finance) : ApiControllerBase
{
    [HttpGet("balances")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<AccountBalanceDto>>>> Balances(CancellationToken ct) => Ok(await finance.GetBalancesAsync(ct));

    [HttpGet("summary")]
    public async Task<ActionResult<ApiResponse<MonthSummaryDto>>> Summary([FromQuery] int? year, [FromQuery] int? month, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        return Ok(await finance.GetMonthSummaryAsync(year ?? now.Year, month ?? now.Month, ct));
    }

    [HttpGet("cash-flow")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<CashFlowPointDto>>>> CashFlow([FromQuery] int months = 6, CancellationToken ct = default) =>
        Ok(await finance.GetCashFlowAsync(months, ct));

    [HttpGet("net-worth")]
    public async Task<ActionResult<ApiResponse<NetWorthDto>>> NetWorth(CancellationToken ct) => Ok(await finance.GetNetWorthAsync(ct));

    /// <summary>Safe-to-spend today, days until payday and the commitments still due this pay cycle (needs a payday in the planning profile).</summary>
    [HttpGet("safe-to-spend")]
    public async Task<ActionResult<ApiResponse<SafeToSpendDto>>> SafeToSpend(CancellationToken ct) => Ok(await finance.GetSafeToSpendAsync(ct));

    /// <summary>Emergency-fund months, savings rate and EMI share from the last three complete months.</summary>
    [HttpGet("health")]
    public async Task<ActionResult<ApiResponse<FinancialHealthDto>>> Health(CancellationToken ct) => Ok(await finance.GetHealthAsync(ct));

    /// <summary>Expenses of the last 30 days far above the usual amount of their category.</summary>
    [HttpGet("anomalies")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<SpendingAnomalyDto>>>> Anomalies(CancellationToken ct) => Ok(await finance.GetAnomaliesAsync(ct));

    /// <summary>Estimated income tax on a salary under both regimes (tax year 2026-27, resident below 60, no surcharge). Nothing is stored.</summary>
    [HttpPost("tax-estimate")]
    public ActionResult<ApiResponse<TaxComparisonDto>> TaxEstimate([FromBody] TaxEstimateRequest r) =>
        Ok(FinanceService.EstimateTax(r.GrossSalaryMinor, new TaxDeductions(r.Section80CMinor, r.Section80DMinor, r.HomeLoanInterestMinor, r.HraExemptMinor, r.OtherMinor)));
}

public sealed record TaxEstimateRequest(long GrossSalaryMinor, long Section80CMinor = 0, long Section80DMinor = 0, long HomeLoanInterestMinor = 0, long HraExemptMinor = 0, long OtherMinor = 0);

[Route("api/v1/search")]
[Authorize]
public sealed class SearchController(SearchService search) : ApiControllerBase
{
    [HttpGet]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<SearchGroup>>>> Search(
        [FromQuery] string q, [FromQuery] string[]? module, [FromQuery] string[]? type, [FromQuery] int perType = 5, CancellationToken ct = default) =>
        Ok(await search.SearchAsync(q ?? string.Empty, module, type, perType, ct));
}

[Route("api/v1/documents")]
[Authorize]
public sealed class DocumentContentController(DocumentService documents) : ApiControllerBase
{
    /// <summary>Uploads (or replaces) the file of an existing document record. Multipart field name: "file".</summary>
    [HttpPut("{id:guid}/content")]
    [RequestSizeLimit(30 * 1024 * 1024)]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task<ActionResult<ApiResponse<Document>>> Upload(Guid id, IFormFile file, CancellationToken ct)
    {
        await using var stream = file.OpenReadStream();
        return Ok(await documents.UploadAsync(id, stream, file.ContentType ?? "application/octet-stream", ct));
    }

    /// <summary>Downloads the stored file as an attachment.</summary>
    [HttpGet("{id:guid}/content")]
    public async Task<IActionResult> Download(Guid id, CancellationToken ct)
    {
        var content = await documents.DownloadAsync(id, ct);
        return File(content.Stream, content.ContentType, content.FileName);
    }
}

[Route("api/v1/insights")]
[Authorize]
public sealed class InsightsController(IntelligenceEngine engine) : ApiControllerBase
{
    /// <summary>Evaluates all intelligence rules and returns open insights. Accept/dismiss via PUT /api/v1/insights/{id}.</summary>
    [HttpPost("refresh")]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<Insight>>>> Refresh(CancellationToken ct) => Ok(await engine.RunAsync(ct));
}
