using System.Globalization;
using System.Text.Json;
using Core360.Application.Common;
using Core360.Application.Finance;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Intelligence;

public sealed record InsightCandidate(
    string DedupeKey,
    string Module,
    string Title,
    string Explanation,
    InsightSeverity Severity,
    string? LinkedEntityType = null,
    Guid? LinkedEntityId = null,
    object? SuggestedAction = null,
    DateTime? ExpiresAtUtc = null);

public sealed class InsightContext(IAppDbContext db, FinanceService finance, DateTime nowUtc, TimeZoneInfo zone)
{
    public IAppDbContext Db { get; } = db;

    public FinanceService Finance { get; } = finance;

    public DateTime NowUtc { get; } = nowUtc;

    public TimeZoneInfo Zone { get; } = zone;

    public DateOnly Today => TimeZoneHelper.LocalDate(NowUtc, Zone);

    public static string Inr(long minor) => string.Create(CultureInfo.GetCultureInfo("en-IN"), $"₹{minor / 100m:N2}");
}

/// <summary>A deterministic rule. Rules only read data and propose insights; they never change user records.</summary>
public interface IInsightRule
{
    string Key { get; }

    Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext context, CancellationToken ct);
}

/// <summary>
/// Personal Intelligence Engine (rule-based). Evaluates every rule, stores new insights idempotently by dedupe
/// key, expires insights whose condition no longer holds, and never re-creates an insight the user dismissed.
/// Suggested actions are only applied by the client after explicit user approval.
/// </summary>
public sealed class IntelligenceEngine(IAppDbContext db, ICurrentUser currentUser, IClock clock, FinanceService finance, IEnumerable<IInsightRule> rules)
{
    public async Task<IReadOnlyList<Insight>> RunAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var user = await db.Users.AsNoTracking().FirstAsync(u => u.Id == userId, ct);
        var prefs = await db.UserPreferences.AsNoTracking().FirstOrDefaultAsync(p => p.UserId == userId, ct);
        var now = clock.UtcNow;
        var existing = await db.Set<Insight>().Where(i => !i.IsDeleted).ToListAsync(ct);

        if (prefs?.IntelligenceEnabled == false)
        {
            return [];
        }

        var context = new InsightContext(db, finance, now, TimeZoneHelper.Resolve(user.TimeZone));
        var fired = new HashSet<string>();
        foreach (var rule in rules)
        {
            foreach (var c in await rule.EvaluateAsync(context, ct))
            {
                var key = $"{rule.Key}:{c.DedupeKey}";
                fired.Add(key);
                var current = existing.FirstOrDefault(i => i.DedupeKey == key);
                if (current is not null)
                {
                    // Refresh the explanation of a still-open insight; leave accepted/dismissed ones alone.
                    if (current.Status == InsightStatus.New && (current.Explanation != c.Explanation || current.Title != c.Title))
                    {
                        current.Title = c.Title;
                        current.Explanation = c.Explanation;
                        current.Severity = c.Severity;
                        Touch(current, now);
                    }

                    continue;
                }

                var insight = new Insight
                {
                    UserId = userId,
                    RuleKey = rule.Key,
                    DedupeKey = key,
                    Module = c.Module,
                    Title = c.Title,
                    Explanation = c.Explanation,
                    Severity = c.Severity,
                    Status = InsightStatus.New,
                    LinkedEntityType = c.LinkedEntityType,
                    LinkedEntityId = c.LinkedEntityId,
                    SuggestedActionJson = c.SuggestedAction is null ? null : JsonSerializer.Serialize(c.SuggestedAction, JsonDefaults.Options),
                    ExpiresAtUtc = c.ExpiresAtUtc,
                    CreatedAtUtc = now,
                    UpdatedAtUtc = now,
                    Version = 1,
                };
                db.Set<Insight>().Add(insight);
                existing.Add(insight);
                AddChange(insight, now);
            }
        }

        foreach (var stale in existing.Where(i => i.Status == InsightStatus.New && (!fired.Contains(i.DedupeKey) || i.ExpiresAtUtc < now)))
        {
            stale.Status = InsightStatus.Expired;
            Touch(stale, now);
        }

        await db.SaveChangesAsync(ct);
        return existing.Where(i => i.Status == InsightStatus.New).OrderByDescending(i => i.Severity).ThenByDescending(i => i.CreatedAtUtc).ToList();
    }

    private void Touch(Insight insight, DateTime now)
    {
        insight.Version++;
        insight.UpdatedAtUtc = now;
        AddChange(insight, now);
    }

    private void AddChange(Insight insight, DateTime now) => db.SyncChanges.Add(new SyncChange
    {
        UserId = insight.UserId,
        EntityType = nameof(Insight),
        EntityId = insight.Id,
        Version = insight.Version,
        ChangedAtUtc = now,
    });
}

public sealed class BudgetRule : IInsightRule
{
    public string Key => "finance.budget";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var summary = await ctx.Finance.GetMonthSummaryAsync(ctx.Today.Year, ctx.Today.Month, ct);
        var month = $"{ctx.Today:yyyy-MM}";
        var list = new List<InsightCandidate>();
        foreach (var b in summary.Budgets.Where(b => b.AlertReached))
        {
            var contributors = b.CategoryId is null
                ? summary.ExpenseByCategory.Take(3).Select(c => $"{c.Name} {InsightContext.Inr(c.AmountMinor)}")
                : [];
            var why = $"You have spent {InsightContext.Inr(b.SpentMinor)} of your {InsightContext.Inr(b.LimitMinor)} '{b.Name}' budget ({b.UsedPercent:0.#}%).";
            if (contributors.Any())
            {
                why += " Largest contributors: " + string.Join(", ", contributors) + ".";
            }

            list.Add(new InsightCandidate($"{b.BudgetId}:{month}:{(b.Exceeded ? "over" : "alert")}", "finance",
                b.Exceeded ? $"Budget exceeded: {b.Name}" : $"Budget nearly used: {b.Name}", why,
                b.Exceeded ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(Budget), b.BudgetId));
        }

        return list;
    }
}

public sealed class SalaryAllocationRule : IInsightRule
{
    public string Key => "finance.salary_allocation";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var (from, to) = await ctx.Finance.MonthRangeUtcAsync(ctx.Today.Year, ctx.Today.Month, ct);
        var salaryIds = await ctx.Db.Set<FinancialCategory>().AsNoTracking().Where(c => !c.IsDeleted && c.Kind == CategoryKind.Income && c.Name == "Salary").Select(c => c.Id).ToListAsync(ct);
        var salary = await ctx.Db.Set<Transaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.TransactionType == TransactionType.Income && t.OccurredAtUtc >= from && t.OccurredAtUtc < to
                && ((t.CategoryId != null && salaryIds.Contains(t.CategoryId.Value)) || t.SourceType == nameof(SalaryRecord)))
            .OrderByDescending(t => t.OccurredAtUtc).FirstOrDefaultAsync(ct);
        if (salary is null)
        {
            return [];
        }

        var summary = await ctx.Finance.GetMonthSummaryAsync(ctx.Today.Year, ctx.Today.Month, ct);
        var committed = summary.Budgets.Where(b => b.CategoryId != null).Sum(b => Math.Max(b.LimitMinor, b.SpentMinor));
        var overall = summary.Budgets.FirstOrDefault(b => b.CategoryId == null);
        var planned = overall?.LimitMinor ?? committed;
        var available = Math.Max(0, summary.IncomeMinor - planned);
        var goals = await ctx.Db.Set<SavingsGoal>().AsNoTracking().Where(g => !g.IsDeleted && g.Status == SavingsGoalStatus.Active).OrderBy(g => g.TargetDate).Take(3).ToListAsync(ct);
        var suggestion = available > 0 ? available : summary.IncomeMinor / 5;
        var why = $"Salary of {InsightContext.Inr(salary.AmountMinor)} was recorded this month. Income so far is {InsightContext.Inr(summary.IncomeMinor)}"
            + (planned > 0 ? $" against planned spending of {InsightContext.Inr(planned)}" : " and no budgets are set (20% savings rule applied)")
            + $". Consider moving {InsightContext.Inr(suggestion)} to savings"
            + (goals.Count > 0 ? $" (e.g. '{goals[0].Name}')." : ".");
        return [new InsightCandidate($"{ctx.Today:yyyy-MM}", "finance", "Allocate this month's salary", why, InsightSeverity.Suggestion,
            nameof(Transaction), salary.Id,
            goals.Count > 0 ? new { type = "createSavingsContribution", savingsGoalId = goals[0].Id, amountMinor = suggestion } : null)];
    }
}

public sealed class SubscriptionRenewalRule : IInsightRule
{
    public string Key => "finance.subscription_renewal";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var horizon = ctx.Today.AddDays(60);
        var subs = await ctx.Db.Set<Subscription>().AsNoTracking()
            .Where(s => !s.IsDeleted && s.Status == SubscriptionStatus.Active && s.NextRenewalDate >= ctx.Today && s.NextRenewalDate <= horizon).ToListAsync(ct);
        var dueSoon = subs.Where(s => s.NextRenewalDate.DayNumber - ctx.Today.DayNumber <= s.ReminderDaysBefore).ToList();
        var next30 = subs.Where(s => s.NextRenewalDate <= ctx.Today.AddDays(30)).Sum(s => s.AmountMinor);
        return dueSoon.Select(s => new InsightCandidate($"{s.Id}:{s.NextRenewalDate:yyyy-MM-dd}", "finance",
            $"{s.Name} renews on {s.NextRenewalDate:dd MMM}",
            $"{s.Name} will charge {InsightContext.Inr(s.AmountMinor)} in {s.NextRenewalDate.DayNumber - ctx.Today.DayNumber} day(s). Subscriptions renewing in the next 30 days total {InsightContext.Inr(next30)}.",
            InsightSeverity.Info, nameof(Subscription), s.Id));
    }
}

public sealed class CertificationExpiryRule : IInsightRule
{
    public string Key => "career.certification_expiry";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var certs = await ctx.Db.Set<Certification>().AsNoTracking().Where(c => !c.IsDeleted && c.ExpiresOn != null && c.ExpiresOn >= ctx.Today.AddDays(-30)).ToListAsync(ct);
        return certs.Where(c => c.ExpiresOn!.Value.DayNumber - ctx.Today.DayNumber <= c.ReminderDaysBefore).Select(c =>
        {
            var days = c.ExpiresOn!.Value.DayNumber - ctx.Today.DayNumber;
            return new InsightCandidate($"{c.Id}:{c.ExpiresOn:yyyy-MM-dd}", "career",
                days < 0 ? $"{c.Name} has expired" : $"Renew {c.Name}",
                days < 0 ? $"Your {c.IssuingOrganization} certification expired on {c.ExpiresOn:dd MMM yyyy}." : $"Your {c.IssuingOrganization} certification expires in {days} day(s) on {c.ExpiresOn:dd MMM yyyy}.",
                days < 0 ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(Certification), c.Id,
                new { type = "createReminder", title = $"Renew {c.Name}", linkedEntityType = nameof(Certification), linkedEntityId = c.Id });
        });
    }
}

public sealed class InterviewPreparationRule : IInsightRule
{
    public string Key => "career.interview_prep";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var soon = ctx.NowUtc.AddDays(3);
        var interviews = await ctx.Db.Set<Interview>().AsNoTracking()
            .Where(i => !i.IsDeleted && i.Outcome == InterviewOutcome.Pending && i.ScheduledAtUtc > ctx.NowUtc && i.ScheduledAtUtc <= soon).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var i in interviews)
        {
            var openPrep = await ctx.Db.Set<TaskItem>().AsNoTracking().CountAsync(t => !t.IsDeleted && t.InterviewId == i.Id && t.Status != TaskItemStatus.Done, ct);
            var studyMinutes = await ctx.Db.Set<StudySession>().AsNoTracking().Where(s => !s.IsDeleted && s.StartUtc >= ctx.NowUtc.AddDays(-7)).SumAsync(s => s.DurationMinutes, ct);
            var freeSlots = await FreeEveningsAsync(ctx, i.ScheduledAtUtc, ct);
            if (openPrep == 0 && studyMinutes > 0)
            {
                continue;
            }

            var local = TimeZoneHelper.UtcToLocal(i.ScheduledAtUtc, ctx.Zone);
            list.Add(new InsightCandidate($"{i.Id}", "career", $"Prepare for {i.RoundName} on {local:ddd dd MMM, HH:mm}",
                $"{openPrep} preparation task(s) are still open and you logged {studyMinutes} study minutes in the last 7 days. "
                + (freeSlots.Count > 0 ? $"You have no shift on: {string.Join(", ", freeSlots.Select(d => d.ToString("ddd dd MMM")))}." : "Your upcoming days are fully scheduled; consider a short session before the interview."),
                InsightSeverity.Warning, nameof(Interview), i.Id,
                new { type = "createStudySession", interviewId = i.Id, durationMinutes = 60 }, i.ScheduledAtUtc));
        }

        return list;
    }

    private static async Task<List<DateOnly>> FreeEveningsAsync(InsightContext ctx, DateTime untilUtc, CancellationToken ct)
    {
        var shifts = await ctx.Db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.Status == ShiftStatus.Scheduled && s.StartUtc < untilUtc && s.EndUtc > ctx.NowUtc)
            .Select(s => s.ShiftDate).ToListAsync(ct);
        var until = TimeZoneHelper.LocalDate(untilUtc, ctx.Zone);
        var days = new List<DateOnly>();
        for (var d = ctx.Today; d < until; d = d.AddDays(1))
        {
            if (!shifts.Contains(d))
            {
                days.Add(d);
            }
        }

        return days;
    }
}

public sealed class ProjectDeadlineRule : IInsightRule
{
    public string Key => "career.project_deadline";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var horizon = ctx.Today.AddDays(7);
        var projects = await ctx.Db.Set<Project>().AsNoTracking()
            .Where(p => !p.IsDeleted && (p.Status == ProjectStatus.Active || p.Status == ProjectStatus.Planning) && p.TargetDate != null && p.TargetDate <= horizon).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var p in projects)
        {
            var open = await ctx.Db.Set<TaskItem>().AsNoTracking().CountAsync(t => !t.IsDeleted && t.ProjectId == p.Id && t.Status != TaskItemStatus.Done && t.Status != TaskItemStatus.Archived, ct);
            if (open == 0)
            {
                continue;
            }

            var days = p.TargetDate!.Value.DayNumber - ctx.Today.DayNumber;
            list.Add(new InsightCandidate($"{p.Id}:{p.TargetDate:yyyy-MM-dd}", "career",
                days < 0 ? $"{p.Name} is past its target date" : $"{p.Name} is due in {days} day(s)",
                $"{open} task(s) are still open for this project with target date {p.TargetDate:dd MMM yyyy}.",
                days < 0 ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(Project), p.Id));
        }

        return list;
    }
}

public sealed class LearningDelayRule : IInsightRule
{
    public string Key => "career.learning_delay";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var overdue = await ctx.Db.Set<RoadmapTopic>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.Status != ProgressStatus.Completed && t.DueDate != null && t.DueDate < ctx.Today)
            .GroupBy(t => t.RoadmapId).Select(g => new { RoadmapId = g.Key, Count = g.Count(), Hours = g.Sum(t => t.EstimatedHours) }).ToListAsync(ct);
        var roadmaps = await ctx.Db.Set<LearningRoadmap>().AsNoTracking().Where(r => !r.IsDeleted).ToDictionaryAsync(r => r.Id, ct);
        return overdue.Where(o => roadmaps.ContainsKey(o.RoadmapId)).Select(o =>
        {
            var r = roadmaps[o.RoadmapId];
            var perWeek = Math.Ceiling(o.Hours / 2);
            return new InsightCandidate($"{o.RoadmapId}", "career", $"'{r.Title}' is behind schedule",
                $"{o.Count} topic(s) totalling {o.Hours:0.#} hours are past their due dates. Spreading them over 2 weeks needs about {perWeek:0} hours per week.",
                InsightSeverity.Suggestion, nameof(LearningRoadmap), r.Id,
                new { type = "rescheduleTopics", roadmapId = r.Id, weeks = 2 });
        });
    }
}

public sealed class ShiftChangeRule : IInsightRule
{
    public string Key => "life.shift_change";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var tomorrow = ctx.Today.AddDays(1);
        var shifts = await ctx.Db.Set<WorkShift>().AsNoTracking()
            .Where(s => !s.IsDeleted && s.Status == ShiftStatus.Scheduled && (s.ShiftDate == ctx.Today || s.ShiftDate == tomorrow)).ToListAsync(ct);
        var today = shifts.FirstOrDefault(s => s.ShiftDate == ctx.Today);
        var next = shifts.FirstOrDefault(s => s.ShiftDate == tomorrow);
        if (next is null)
        {
            return [];
        }

        var nextStart = TimeZoneHelper.UtcToLocal(next.StartUtc, ctx.Zone);
        var todayStart = today is null ? (DateTime?)null : TimeZoneHelper.UtcToLocal(today.StartUtc, ctx.Zone);
        var changed = todayStart is null || Math.Abs((nextStart.TimeOfDay - todayStart.Value.TimeOfDay).TotalHours) >= 4;
        if (!changed && next.ShiftType != ShiftType.Night)
        {
            return [];
        }

        var sleepBy = nextStart.AddHours(-9);
        var why = $"Tomorrow's shift starts at {nextStart:HH:mm}" + (todayStart is null ? "." : $" (today's started at {todayStart:HH:mm}).")
            + $" To get 7-8 hours of sleep and time to commute, aim to sleep by {sleepBy:HH:mm} and move study sessions outside {nextStart.AddHours(-2):HH:mm}-{TimeZoneHelper.UtcToLocal(next.EndUtc, ctx.Zone):HH:mm}.";
        return [new InsightCandidate($"{next.Id}:{next.StartUtc:yyyyMMddHHmm}", "life",
            next.ShiftType == ShiftType.Night ? "Night shift tomorrow: adjust your routine" : "Your shift timing changes tomorrow",
            why, InsightSeverity.Suggestion, nameof(WorkShift), next.Id, null, next.StartUtc)];
    }
}

public sealed class GoalDeadlineRule : IInsightRule
{
    public string Key => "life.goal_deadline";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var horizon = ctx.Today.AddDays(14);
        var goals = await ctx.Db.Set<Goal>().AsNoTracking()
            .Where(g => !g.IsDeleted && (g.Status == GoalStatus.InProgress || g.Status == GoalStatus.NotStarted) && g.TargetDate != null && g.TargetDate <= horizon).ToListAsync(ct);
        var list = new List<InsightCandidate>();
        foreach (var g in goals)
        {
            var milestones = await ctx.Db.Set<GoalMilestone>().AsNoTracking().Where(m => !m.IsDeleted && m.GoalId == g.Id).ToListAsync(ct);
            var done = milestones.Count(m => m.IsCompleted);
            var days = g.TargetDate!.Value.DayNumber - ctx.Today.DayNumber;
            list.Add(new InsightCandidate($"{g.Id}:{g.TargetDate:yyyy-MM-dd}", "life",
                days < 0 ? $"Goal overdue: {g.Title}" : $"Goal due in {days} day(s): {g.Title}",
                milestones.Count == 0 ? "This goal has no milestones yet. Breaking it into steps makes progress measurable." : $"{done} of {milestones.Count} milestones are complete.",
                days < 0 ? InsightSeverity.Warning : InsightSeverity.Info, nameof(Goal), g.Id));
        }

        return list;
    }
}

public sealed class CareerSalaryGoalRule : IInsightRule
{
    public string Key => "career.salary_goal";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var goals = await ctx.Db.Set<Goal>().AsNoTracking()
            .Where(g => !g.IsDeleted && g.Area == LifeArea.Career && g.TargetAmountMinor != null && g.Status != GoalStatus.Completed && g.Status != GoalStatus.Abandoned).ToListAsync(ct);
        if (goals.Count == 0)
        {
            return [];
        }

        var gaps = await ctx.Db.Set<Skill>().AsNoTracking().Where(s => !s.IsDeleted && s.TargetProficiency > s.Proficiency)
            .OrderByDescending(s => s.TargetProficiency - s.Proficiency).Take(3).Select(s => s.Name).ToListAsync(ct);
        var roadmaps = await ctx.Db.Set<LearningRoadmap>().AsNoTracking().CountAsync(r => !r.IsDeleted && r.Status == ProgressStatus.InProgress, ct);
        var matching = new List<InsightCandidate>();
        foreach (var g in goals)
        {
            var target = g.TargetAmountMinor!.Value;
            var apps = await ctx.Db.Set<JobApplication>().AsNoTracking().CountAsync(a => !a.IsDeleted && a.ExpectedSalaryMinor >= target
                && a.Stage != ApplicationStage.Rejected && a.Stage != ApplicationStage.Withdrawn, ct);
            matching.Add(new InsightCandidate($"{g.Id}", "career", $"Path to {InsightContext.Inr(target)}: {g.Title}",
                $"{apps} active application(s) meet this salary target and {roadmaps} learning roadmap(s) are in progress."
                + (gaps.Count > 0 ? $" Biggest skill gaps: {string.Join(", ", gaps)}." : " No skill gaps recorded — add target proficiencies to your skills."),
                InsightSeverity.Info, nameof(Goal), g.Id));
        }

        return matching;
    }
}
