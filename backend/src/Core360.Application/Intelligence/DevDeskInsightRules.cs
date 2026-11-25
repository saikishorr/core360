using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Intelligence;

/// <summary>Thresholds shared with <c>mobile/lib/core/domain/dev_insights.dart</c>.</summary>
public static class DevInsightThresholds
{
    public const int StaleDays = 21;
    public const int CriticalBugAgeDays = 2;
    public const int BudgetWarnPermille = 900;
    public const int UnreleasedMinItems = 3;
    public const int UnreleasedAgeDays = 30;
    public const int LongTaskMinutes = 120;
    public const int ConflictHorizonDays = 7;
}

/// <summary>Active projects with no recorded activity (tasks, bugs, time, deployments) for three weeks.</summary>
public sealed class StaleProjectRule : IInsightRule
{
    public string Key => "dev.stale_project";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var cutoff = ctx.NowUtc.AddDays(-DevInsightThresholds.StaleDays);
        var projects = await ctx.Db.Set<Project>().AsNoTracking().Where(p => !p.IsDeleted && p.Status == ProjectStatus.Active && p.CreatedAtUtc < cutoff).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var p in projects)
        {
            var latest = new[]
            {
                p.UpdatedAtUtc,
                await ctx.Db.Set<TaskItem>().AsNoTracking().Where(t => t.ProjectId == p.Id && !t.IsDeleted).MaxAsync(t => (DateTime?)t.UpdatedAtUtc, ct) ?? DateTime.MinValue,
                await ctx.Db.Set<DevIssue>().AsNoTracking().Where(i => i.ProjectId == p.Id && !i.IsDeleted).MaxAsync(i => (DateTime?)i.UpdatedAtUtc, ct) ?? DateTime.MinValue,
                await ctx.Db.Set<DevTimeEntry>().AsNoTracking().Where(e => e.ProjectId == p.Id && !e.IsDeleted).MaxAsync(e => (DateTime?)e.StartedAtUtc, ct) ?? DateTime.MinValue,
                await ctx.Db.Set<Deployment>().AsNoTracking().Where(d => d.ProjectId == p.Id && !d.IsDeleted).MaxAsync(d => (DateTime?)d.UpdatedAtUtc, ct) ?? DateTime.MinValue,
            }.Max();
            if (latest >= cutoff) continue;
            var days = (int)(ctx.NowUtc - latest).TotalDays;
            list.Add(new InsightCandidate($"{p.Id}:{latest:yyyy-MM-dd}", "dev", $"No activity on {p.Name} for {days} days",
                $"Nothing was recorded for this active project (tasks, bugs, time or deployments) since {TimeZoneHelper.LocalDate(latest, ctx.Zone):dd MMM yyyy}. Pause it or plan the next step.",
                Domain.Platform.InsightSeverity.Suggestion, nameof(Project), p.Id));
        }

        return list;
    }
}

/// <summary>Open critical bugs older than two days.</summary>
public sealed class CriticalBugRule : IInsightRule
{
    public string Key => "dev.critical_bugs";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var cutoff = ctx.NowUtc.AddDays(-DevInsightThresholds.CriticalBugAgeDays);
        var bugs = await ctx.Db.Set<DevIssue>().AsNoTracking()
            .Where(i => !i.IsDeleted && i.Severity == IssueSeverity.Critical && i.ReportedAtUtc < cutoff
                        && (i.Status == IssueStatus.Open || i.Status == IssueStatus.Investigating || i.Status == IssueStatus.InProgress || i.Status == IssueStatus.Reopened))
            .ToListAsync(ct);
        return bugs.Select(b => new InsightCandidate(b.Id.ToString(), "dev", $"Critical bug still open: {b.Title}",
            $"Reported {(int)(ctx.NowUtc - b.ReportedAtUtc).TotalDays} days ago and not resolved{(b.TaskItemId is null ? " – no fix task is planned" : string.Empty)}.",
            Domain.Platform.InsightSeverity.Warning, nameof(DevIssue), b.Id));
    }
}

/// <summary>Project expenses at 90 % of the budget or above.</summary>
public sealed class ProjectBudgetRule : IInsightRule
{
    public string Key => "dev.project_budget";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var projects = await ctx.Db.Set<Project>().AsNoTracking().Where(p => !p.IsDeleted && p.BudgetMinor > 0 && p.Status != ProjectStatus.Archived).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var p in projects)
        {
            var spent = await ctx.Db.Set<Transaction>().AsNoTracking()
                .Where(t => t.ProjectId == p.Id && !t.IsDeleted && t.TransactionType == TransactionType.Expense && t.Status != TransactionStatus.Expected).SumAsync(t => (long?)t.AmountMinor, ct) ?? 0;
            var f = ProjectFinance.Compute(p.BudgetMinor, 0, spent);
            if (f.BudgetUsedPermille is not { } used || used < DevInsightThresholds.BudgetWarnPermille) continue;
            list.Add(new InsightCandidate($"{p.Id}:{(f.OverBudget ? "over" : "near")}", "dev", f.OverBudget ? $"{p.Name} is over budget" : $"{p.Name} has used {used / 10}% of its budget",
                $"Expenses tagged to the project: {InsightContext.Inr(spent)} of the {InsightContext.Inr(p.BudgetMinor!.Value)} budget.",
                f.OverBudget ? Domain.Platform.InsightSeverity.Warning : Domain.Platform.InsightSeverity.Suggestion, nameof(Project), p.Id));
        }

        return list;
    }
}

/// <summary>Domain, SSL, hosting and server renewals inside their reminder window (not auto-renewing) or overdue.</summary>
public sealed class InfraRenewalRule : IInsightRule
{
    public string Key => "dev.renewals";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var assets = await ctx.Db.Set<InfraAsset>().AsNoTracking().Where(a => !a.IsDeleted && a.Status == InfraStatus.Active && a.RenewalDate != null).ToListAsync(ct);
        return assets.Select(a => (a, r: InfraMath.Renewal(a.RenewalDate!.Value, a.ReminderDaysBefore, ctx.Today)))
            .Where(x => x.r.State == RenewalState.Overdue || (x.r.State == RenewalState.DueSoon && !x.a.AutoRenew))
            .Select(x => new InsightCandidate($"{x.a.Id}:{x.a.RenewalDate:yyyy-MM-dd}", "dev",
                x.r.State == RenewalState.Overdue ? $"{x.a.Name} {(x.a.Kind == InfraAssetKind.SslCertificate ? "has expired" : "renewal is overdue")}" : $"{x.a.Name} renews in {x.r.DaysLeft} day(s)",
                $"{(x.a.Kind == InfraAssetKind.SslCertificate ? "Certificate expiry" : "Renewal date")} {x.a.RenewalDate:dd MMM yyyy}{(x.a.AutoRenew ? " (set to auto-renew – check the payment method)" : " and it does not auto-renew")}.",
                x.r.State == RenewalState.Overdue ? Domain.Platform.InsightSeverity.Warning : Domain.Platform.InsightSeverity.Suggestion, nameof(InfraAsset), x.a.Id));
    }
}

/// <summary>Open tasks whose tracked time already exceeds the estimate.</summary>
public sealed class TaskOverEstimateRule : IInsightRule
{
    public string Key => "dev.task_over_estimate";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var tasks = await ctx.Db.Set<TaskItem>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.ProjectId != null && t.EstimatedMinutes > 0 && t.Status != TaskItemStatus.Done && t.Status != TaskItemStatus.Archived).ToListAsync(ct);
        var ids = tasks.Select(t => (Guid?)t.Id).ToList();
        var entries = await ctx.Db.Set<DevTimeEntry>().AsNoTracking().Where(e => !e.IsDeleted && ids.Contains(e.TaskItemId)).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var t in tasks)
        {
            var actual = TimeTracking.TaskActualMinutes(t, entries, ctx.NowUtc);
            if (actual is not { } a || a <= t.EstimatedMinutes) continue;
            list.Add(new InsightCandidate($"{t.Id}:{t.EstimatedMinutes}", "dev", $"{t.Title} is over its estimate",
                $"{a} min spent against an estimate of {t.EstimatedMinutes} min. Re-estimate it so plans stay realistic.",
                Domain.Platform.InsightSeverity.Suggestion, nameof(TaskItem), t.Id));
        }

        return list;
    }
}

/// <summary>Overdue backup schedules and production databases without any backup schedule.</summary>
public sealed class BackupRule : IInsightRule
{
    public string Key => "dev.backups";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var schedules = await ctx.Db.Set<BackupSchedule>().AsNoTracking().Where(b => !b.IsDeleted && b.IsActive).ToListAsync(ct);
        var list = schedules.Where(b => InfraMath.BackupOverdue(b.LastSucceededOn, b.Frequency, ctx.Today))
            .Select(b => new InsightCandidate($"{b.Id}:{b.LastSucceededOn:yyyy-MM-dd}", "dev", $"Backup overdue: {b.Name}",
                b.LastSucceededOn is null ? "No successful backup has been recorded yet." : $"Last successful {b.Frequency.ToString().ToLowerInvariant()} backup on {b.LastSucceededOn:dd MMM yyyy}.",
                Domain.Platform.InsightSeverity.Warning, nameof(BackupSchedule), b.Id)).ToList();
        var covered = schedules.Where(b => b.DatabaseId != null).Select(b => b.DatabaseId!.Value).ToHashSet();
        var prodDbs = await ctx.Db.Set<DatabaseInstance>().AsNoTracking().Where(d => !d.IsDeleted && d.EnvironmentKind == EnvironmentKind.Production).ToListAsync(ct);
        list.AddRange(prodDbs.Where(d => !covered.Contains(d.Id)).Select(d => new InsightCandidate($"nodb:{d.Id}", "dev", $"No backup schedule for {d.Name}",
            "This production database has no backup schedule recorded.", Domain.Platform.InsightSeverity.Suggestion, nameof(DatabaseInstance), d.Id)));
        return list;
    }
}

/// <summary>Completed features waiting for a release: at least 3 done items in no release and no release in 30 days.</summary>
public sealed class UnreleasedWorkRule : IInsightRule
{
    public string Key => "dev.unreleased";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var projects = await ctx.Db.Set<Project>().AsNoTracking().Where(p => !p.IsDeleted && (p.Status == ProjectStatus.Active || p.Status == ProjectStatus.Planning)).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var p in projects)
        {
            var done = await ctx.Db.Set<TaskItem>().AsNoTracking().CountAsync(t => !t.IsDeleted && t.ProjectId == p.Id && t.Status == TaskItemStatus.Done && t.ReleaseId == null
                && (t.Kind == TaskKind.Feature || t.Kind == TaskKind.UserStory || t.Kind == TaskKind.Improvement || t.Kind == TaskKind.Bug), ct);
            if (done < DevInsightThresholds.UnreleasedMinItems) continue;
            var last = await ctx.Db.Set<ProjectRelease>().AsNoTracking().Where(r => r.ProjectId == p.Id && !r.IsDeleted && r.Status == ReleaseStatus.Released).MaxAsync(r => (DateOnly?)r.ReleasedOn, ct);
            if (last is { } l && ctx.Today.DayNumber - l.DayNumber < DevInsightThresholds.UnreleasedAgeDays) continue;
            list.Add(new InsightCandidate($"{p.Id}:{done}", "dev", $"{done} finished item(s) in {p.Name} are not released",
                last is null ? "Completed features and fixes are not in any release yet." : $"The last release was on {last:dd MMM yyyy}. Plan a release to ship the finished work.",
                Domain.Platform.InsightSeverity.Suggestion, nameof(Project), p.Id));
        }

        return list;
    }
}

/// <summary>Long development tasks due on a day with a work shift – suggests moving them to a free day.</summary>
public sealed class DeadlineShiftConflictRule : IInsightRule
{
    public string Key => "dev.deadline_conflict";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var until = ctx.NowUtc.AddDays(DevInsightThresholds.ConflictHorizonDays);
        var tasks = await ctx.Db.Set<TaskItem>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.ProjectId != null && t.DueAtUtc >= ctx.NowUtc && t.DueAtUtc <= until && t.EstimatedMinutes >= DevInsightThresholds.LongTaskMinutes
                        && t.Status != TaskItemStatus.Done && t.Status != TaskItemStatus.Archived).ToListAsync(ct);
        if (tasks.Count == 0) return [];
        var shifts = await ctx.Db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.Status == ShiftStatus.Scheduled && s.ShiftDate >= ctx.Today && s.ShiftDate <= ctx.Today.AddDays(DevInsightThresholds.ConflictHorizonDays))
            .Select(s => s.ShiftDate).ToListAsync(ct);
        var days = shifts.ToHashSet();
        return tasks.Where(t => days.Contains(TimeZoneHelper.LocalDate(t.DueAtUtc!.Value, ctx.Zone)))
            .Select(t => new InsightCandidate($"{t.Id}:{t.DueAtUtc:yyyy-MM-dd}", "dev", $"{t.Title} is due on a shift day",
                $"About {t.EstimatedMinutes} min of work is due {TimeZoneHelper.LocalDate(t.DueAtUtc!.Value, ctx.Zone):ddd dd MMM}, when you are working a shift. Consider moving it to a free day.",
                Domain.Platform.InsightSeverity.Suggestion, nameof(TaskItem), t.Id));
    }
}
