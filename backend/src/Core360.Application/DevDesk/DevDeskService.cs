using Core360.Application.Common;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.DevDesk;

public sealed record ProjectCountsDto(int Total, int Active, int Paused, int Completed, int Archived, int Ideas);

public sealed record ProjectProgressDto(Guid ProjectId, string Name, ProjectStatus Status, int? ProgressPercent, int OpenTasks, int OpenBugs, DateOnly? TargetDate);

public sealed record ReleaseDto(Guid Id, Guid ProjectId, string VersionName, DateOnly ReleasedOn);

public sealed record TimeReportDto(DateOnly From, DateOnly To, Guid? ProjectId, TimeSummary Summary, DevTimeEntry? Active, long? ActiveElapsedSeconds);

public sealed record RenewalDto(Guid Id, string Name, InfraAssetKind Kind, DateOnly RenewalDate, int DaysLeft, RenewalState State, bool AutoRenew);

public sealed record InvoiceSummaryDto(Guid Id, string Number, Guid ClientId, string? ClientName, DateOnly DueOn, long TotalMinor, long PaidMinor, InvoiceState State);

/// <param name="OutstandingMinor">Unpaid amount of sent invoices.</param>
public sealed record FreelanceSummaryDto(long OutstandingMinor, long OverdueMinor, long ReceivedThisMonthMinor, long PendingMilestonesMinor, IReadOnlyList<InvoiceSummaryDto> Invoices);

/// <param name="RecurringInfraMonthlyMinor">Monthly cost of the project's active infrastructure (shown separately – actual payments are already expenses).</param>
public sealed record ProjectFinanceDto(Guid ProjectId, ProjectFinanceResult Finance, long InvoicedIncomeMinor, long OtherIncomeMinor, long RecurringInfraMonthlyMinor, int Transactions);

public sealed record DeploymentDto(Guid Id, Guid ProjectId, string VersionName, EnvironmentKind EnvironmentKind, DeploymentStatus Status, DateTime? ScheduledAtUtc, DateTime? DeployedAtUtc);

public sealed record KnowledgeNoteDto(Guid Id, string Title, KnowledgeType? KnowledgeType, Guid? ProjectId, DateTime UpdatedAtUtc);

/// <param name="TasksByStage">Open development tasks (with a workflow stage) per stage.</param>
public sealed record DevDeskSummaryDto(
    DateOnly Today,
    Guid? ProjectId,
    ProjectCountsDto Projects,
    int PendingTasks,
    int OverdueTasks,
    IReadOnlyDictionary<DevStage, int> TasksByStage,
    BugStatsResult Bugs,
    IReadOnlyList<DeadlineItem> Deadlines,
    IReadOnlyList<ReleaseDto> UpcomingReleases,
    IReadOnlyList<ReleaseDto> RecentReleases,
    IReadOnlyList<KnowledgeNoteDto> RecentNotes,
    int Snippets,
    IReadOnlyList<ProjectProgressDto> ProjectProgress,
    DeploymentStatsResult Deployments,
    IReadOnlyList<DeploymentDto> RecentDeployments,
    IReadOnlyList<DeploymentDto> ScheduledDeployments,
    IReadOnlyList<RenewalDto> Renewals,
    int BackupsOverdue);

public sealed record TaskRefDto(Guid Id, string Title, TaskKind Kind, DateTime? CompletedAtUtc);

/// <param name="Markdown">Generated draft – nothing is saved; the client shows it for review and saves it explicitly.</param>
/// <param name="UnreleasedCompleted">Completed tasks of the project not linked to any release (candidates to add, with the user's approval).</param>
public sealed record ChangelogDraftDto(
    Guid ReleaseId,
    string VersionName,
    string Markdown,
    int Tasks,
    int FixedBugs,
    int KnownIssues,
    IReadOnlyList<TaskRefDto> UnreleasedCompleted,
    IReadOnlyDictionary<ReleaseType, string> SuggestedNextVersions);

/// <summary>DevDesk dashboard read model. The device computes the same figures offline (<c>devdesk.dart</c>).</summary>
public sealed class DevDeskService(IAppDbContext db, ICurrentUser currentUser, IClock clock)
{
    /// <summary>Draft changelog for a release from linked completed tasks, fixed bugs and open bugs affecting the version. Read-only.</summary>
    public async Task<ChangelogDraftDto> GetChangelogDraftAsync(Guid releaseId, CancellationToken ct)
    {
        var release = await db.Set<ProjectRelease>().AsNoTracking().FirstOrDefaultAsync(r => r.Id == releaseId && !r.IsDeleted, ct) ?? throw new NotFoundException();
        var tasks = await db.Set<TaskItem>().AsNoTracking().Where(t => !t.IsDeleted && t.ProjectId == release.ProjectId).ToListAsync(ct);
        var issues = await db.Set<DevIssue>().AsNoTracking().Where(i => !i.IsDeleted && i.ProjectId == release.ProjectId).ToListAsync(ct);
        var version = release.VersionName.Trim();
        var linked = tasks.Where(t => t.ReleaseId == release.Id).ToList();
        var fixedBugs = issues.Where(i => i.FixedInReleaseId == release.Id).ToList();
        var affecting = issues.Where(i => i.FixedInReleaseId != release.Id && string.Equals(i.AffectedVersion?.Trim(), version, StringComparison.OrdinalIgnoreCase)).ToList();
        var markdown = ChangelogBuilder.Build(new ChangelogInput(release.VersionName, release.Title, release.ReleasedOn, release.BreakingChanges, release.KnownIssues), linked, fixedBugs, affecting);
        return new ChangelogDraftDto(
            release.Id,
            release.VersionName,
            markdown,
            linked.Count(t => t.Status == TaskItemStatus.Done),
            fixedBugs.Count(b => !IssueRules.IsOpen(b.Status)),
            affecting.Count(b => IssueRules.IsOpen(b.Status)),
            tasks.Where(t => t.Status == TaskItemStatus.Done && t.ReleaseId == null && t.Kind != TaskKind.Epic)
                .OrderByDescending(t => t.CompletedAtUtc).Select(t => new TaskRefDto(t.Id, t.Title, t.Kind, t.CompletedAtUtc)).ToList(),
            Enum.GetValues<ReleaseType>().ToDictionary(t => t, t => SemVersion.Next(release.VersionName, t)));
    }

    /// <summary>Development time between two local dates (inclusive; default: the last 7 days), optionally for one project.</summary>
    public async Task<TimeReportDto> GetTimeReportAsync(DateOnly? from, DateOnly? to, Guid? projectId, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = TimeZoneHelper.Resolve(await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct));
        var now = clock.UtcNow;
        var end = to ?? TimeZoneHelper.LocalDate(now, tz);
        var start = from ?? end.AddDays(-6);
        if (end < start || end.DayNumber - start.DayNumber > 366)
        {
            throw new ValidationAppException(new Dictionary<string, string[]> { ["from"] = ["Choose a range of at most one year with from ≤ to."] });
        }

        var fromUtc = TimeZoneHelper.LocalToUtc(start, TimeOnly.MinValue, tz);
        var toUtc = TimeZoneHelper.LocalToUtc(end.AddDays(1), TimeOnly.MinValue, tz);
        var entries = await db.Set<DevTimeEntry>().AsNoTracking()
            .Where(x => !x.IsDeleted && x.StartedAtUtc >= fromUtc && x.StartedAtUtc < toUtc && (projectId == null || x.ProjectId == projectId)).ToListAsync(ct);
        var active = await db.Set<DevTimeEntry>().AsNoTracking().FirstOrDefaultAsync(x => !x.IsDeleted && x.State != TimerState.Stopped, ct);
        return new TimeReportDto(start, end, projectId, TimeTracking.Summarize(entries, now, tz), active, active is null ? null : TimeTracking.ElapsedSeconds(active, now));
    }

    /// <summary>Freelance overview: what clients owe (sent, partly paid, overdue), money received this month and pending milestones.</summary>
    public async Task<FreelanceSummaryDto> GetFreelanceAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = TimeZoneHelper.Resolve(await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct));
        var today = TimeZoneHelper.LocalDate(clock.UtcNow, tz);
        var invoices = await db.Set<Invoice>().AsNoTracking().Where(i => !i.IsDeleted).ToListAsync(ct);
        var ids = invoices.Select(i => i.Id).ToList();
        var lines = await db.Set<BillingLine>().AsNoTracking().Where(l => !l.IsDeleted && l.InvoiceId != null && ids.Contains(l.InvoiceId.Value)).ToListAsync(ct);
        var payments = await db.Set<InvoicePayment>().AsNoTracking().Where(p => !p.IsDeleted).ToListAsync(ct);
        var clients = await db.Set<Client>().AsNoTracking().ToDictionaryAsync(c => c.Id, c => c.Name, ct);
        var milestones = await db.Set<PaymentMilestone>().AsNoTracking().Where(m => !m.IsDeleted && m.Status == MilestoneStatus.Pending).SumAsync(m => (long?)m.AmountMinor, ct) ?? 0;
        var rows = invoices.Select(i =>
        {
            var total = BillingMath.Totals(lines.Where(l => l.InvoiceId == i.Id)).TotalMinor;
            var paid = payments.Where(p => p.InvoiceId == i.Id).Sum(p => p.AmountMinor);
            return new InvoiceSummaryDto(i.Id, i.Number, i.ClientId, clients.GetValueOrDefault(i.ClientId), i.DueOn, total, paid, BillingMath.State(i.Status, total, paid, i.DueOn, today));
        }).OrderBy(r => r.DueOn).ThenBy(r => r.Number, StringComparer.Ordinal).ToList();
        var open = rows.Where(r => r.State is InvoiceState.Sent or InvoiceState.PartiallyPaid or InvoiceState.Overdue).ToList();
        var monthStart = new DateOnly(today.Year, today.Month, 1);
        return new FreelanceSummaryDto(
            open.Sum(r => r.TotalMinor - r.PaidMinor),
            open.Where(r => r.State == InvoiceState.Overdue).Sum(r => r.TotalMinor - r.PaidMinor),
            payments.Where(p => p.ReceivedOn >= monthStart && p.ReceivedOn <= today).Sum(p => p.AmountMinor),
            milestones,
            rows);
    }

    /// <summary>Income (payments on the project's invoices + other income tagged to it), tagged expenses, profit, margin and budget use.</summary>
    public async Task<ProjectFinanceDto> GetProjectFinanceAsync(Guid projectId, CancellationToken ct)
    {
        var project = await db.Set<Project>().AsNoTracking().FirstOrDefaultAsync(p => p.Id == projectId && !p.IsDeleted, ct) ?? throw new NotFoundException();
        var invoiceIds = await db.Set<Invoice>().AsNoTracking().Where(i => i.ProjectId == projectId && !i.IsDeleted).Select(i => i.Id).ToListAsync(ct);
        var invoiced = await db.Set<InvoicePayment>().AsNoTracking().Where(p => invoiceIds.Contains(p.InvoiceId) && !p.IsDeleted).SumAsync(p => (long?)p.AmountMinor, ct) ?? 0;
        var txs = await db.Set<Core360.Domain.FinTrack.Transaction>().AsNoTracking()
            .Where(t => t.ProjectId == projectId && !t.IsDeleted && t.Status != Core360.Domain.FinTrack.TransactionStatus.Expected).ToListAsync(ct);
        var otherIncome = txs.Where(t => t.TransactionType == Core360.Domain.FinTrack.TransactionType.Income && t.SourceType != nameof(InvoicePayment)).Sum(t => t.AmountMinor);
        var expenses = txs.Where(t => t.TransactionType == Core360.Domain.FinTrack.TransactionType.Expense).Sum(t => t.AmountMinor);
        var infra = await db.Set<InfraAsset>().AsNoTracking().Where(a => a.ProjectId == projectId && !a.IsDeleted && a.Status == InfraStatus.Active).ToListAsync(ct);
        var monthly = infra.Select(a => InfraMath.MonthlyCostMinor(a.CostMinor, a.Cycle)).Where(v => v is not null).Sum(v => v!.Value);
        return new ProjectFinanceDto(projectId, ProjectFinance.Compute(project.BudgetMinor, invoiced + otherIncome, expenses), invoiced, otherIncome, monthly, txs.Count);
    }

    public async Task<DevDeskSummaryDto> GetSummaryAsync(Guid? projectId, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tzName = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct);
        var tz = TimeZoneHelper.Resolve(tzName);
        var now = clock.UtcNow;
        var today = TimeZoneHelper.LocalDate(now, tz);

        var projects = await db.Set<Project>().AsNoTracking().Where(p => !p.IsDeleted && (projectId == null || p.Id == projectId)).ToListAsync(ct);
        if (projectId is not null && projects.Count == 0)
        {
            throw new NotFoundException();
        }

        var ids = projects.Select(p => p.Id).ToList();
        var tasks = await db.Set<TaskItem>().AsNoTracking().Where(t => !t.IsDeleted && t.ProjectId != null && ids.Contains(t.ProjectId.Value)).ToListAsync(ct);
        var issues = await db.Set<DevIssue>().AsNoTracking().Where(i => !i.IsDeleted && ids.Contains(i.ProjectId)).ToListAsync(ct);
        var milestones = await db.Set<ProjectMilestone>().AsNoTracking().Where(m => !m.IsDeleted && !m.IsCompleted && ids.Contains(m.ProjectId)).ToListAsync(ct);
        var releases = await db.Set<ProjectRelease>().AsNoTracking().Where(r => !r.IsDeleted && ids.Contains(r.ProjectId)).ToListAsync(ct);
        var notes = await db.Set<Note>().AsNoTracking()
            .Where(n => !n.IsDeleted && n.Kind == NoteKind.Knowledge && (projectId == null || n.ProjectId == projectId))
            .OrderByDescending(n => n.UpdatedAtUtc).Take(5)
            .Select(n => new KnowledgeNoteDto(n.Id, n.Title, n.KnowledgeType, n.ProjectId, n.UpdatedAtUtc)).ToListAsync(ct);
        var deployments = await db.Set<Deployment>().AsNoTracking().Where(d => !d.IsDeleted && ids.Contains(d.ProjectId)).ToListAsync(ct);
        var assets = await db.Set<InfraAsset>().AsNoTracking().Where(a => !a.IsDeleted && a.Status == InfraStatus.Active && a.RenewalDate != null && (projectId == null || a.ProjectId == projectId)).ToListAsync(ct);
        var backups = await db.Set<BackupSchedule>().AsNoTracking().Where(b => !b.IsDeleted && b.IsActive).ToListAsync(ct);
        static DeploymentDto D(Deployment d) => new(d.Id, d.ProjectId, d.VersionName, d.EnvironmentKind, d.Status, d.ScheduledAtUtc, d.DeployedAtUtc);
        var snippets = await db.Set<CodeSnippet>().AsNoTracking().CountAsync(s => !s.IsDeleted && (projectId == null || s.ProjectId == projectId), ct);

        static bool Open(TaskItem t) => t.Status is not (TaskItemStatus.Done or TaskItemStatus.Archived);
        var open = tasks.Where(Open).ToList();
        var startOfToday = TimeZoneHelper.LocalToUtc(today, TimeOnly.MinValue, tz);

        var deadlineInputs = new List<DeadlineItem>();
        deadlineInputs.AddRange(projects.Where(p => p.TargetDate is not null && p.Status is not (ProjectStatus.Completed or ProjectStatus.Archived))
            .Select(p => new DeadlineItem("project", p.Id, p.Name, p.Id, p.TargetDate!.Value)));
        deadlineInputs.AddRange(milestones.Where(m => m.DueDate is not null).Select(m => new DeadlineItem("milestone", m.Id, m.Title, m.ProjectId, m.DueDate!.Value)));
        deadlineInputs.AddRange(open.Where(t => t.DueAtUtc is not null)
            .Select(t => new DeadlineItem("task", t.Id, t.Title, t.ProjectId, TimeZoneHelper.LocalDate(t.DueAtUtc!.Value, tz))));

        static ReleaseDto R(ProjectRelease r) => new(r.Id, r.ProjectId, r.VersionName, r.ReleasedOn);

        return new DevDeskSummaryDto(
            today,
            projectId,
            new ProjectCountsDto(
                projects.Count,
                projects.Count(p => p.Status is ProjectStatus.Active or ProjectStatus.Planning),
                projects.Count(p => p.Status == ProjectStatus.OnHold),
                projects.Count(p => p.Status == ProjectStatus.Completed),
                projects.Count(p => p.Status == ProjectStatus.Archived),
                projects.Count(p => p.Status == ProjectStatus.Idea)),
            open.Count,
            open.Count(t => t.DueAtUtc < startOfToday),
            Enum.GetValues<DevStage>().Where(s => s != DevStage.Completed).ToDictionary(s => s, s => open.Count(t => t.DevStage == s)),
            BugStats.Compute(issues, now),
            DevDeskMath.Deadlines(deadlineInputs, today),
            releases.Where(r => r.ReleasedOn > today).OrderBy(r => r.ReleasedOn).Take(5).Select(R).ToList(),
            releases.Where(r => r.ReleasedOn <= today).OrderByDescending(r => r.ReleasedOn).Take(5).Select(R).ToList(),
            notes,
            snippets,
            projects.Where(p => p.Status is not ProjectStatus.Archived)
                .Select(p => new ProjectProgressDto(
                    p.Id, p.Name, p.Status,
                    DevDeskMath.ProgressPercent(tasks.Where(t => t.ProjectId == p.Id)),
                    open.Count(t => t.ProjectId == p.Id),
                    issues.Count(i => i.ProjectId == p.Id && IssueRules.IsOpen(i.Status)),
                    p.TargetDate))
                .OrderBy(p => p.Name, StringComparer.Ordinal).ToList(),
            DeploymentStats.Compute(deployments, now),
            deployments.Where(d => d.DeployedAtUtc is not null).OrderByDescending(d => d.DeployedAtUtc).Take(5).Select(D).ToList(),
            deployments.Where(d => d.Status == DeploymentStatus.Planned && d.ScheduledAtUtc >= now).OrderBy(d => d.ScheduledAtUtc).Take(5).Select(D).ToList(),
            assets.Select(a => (a, s: InfraMath.Renewal(a.RenewalDate!.Value, a.ReminderDaysBefore, today)))
                .Where(x => x.s.State != RenewalState.Ok).OrderBy(x => x.a.RenewalDate).ThenBy(x => x.a.Name, StringComparer.Ordinal)
                .Select(x => new RenewalDto(x.a.Id, x.a.Name, x.a.Kind, x.a.RenewalDate!.Value, x.s.DaysLeft, x.s.State, x.a.AutoRenew)).ToList(),
            backups.Count(b => InfraMath.BackupOverdue(b.LastSucceededOn, b.Frequency, today)));
    }
}
