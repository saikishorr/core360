using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Intelligence;

/// <summary>
/// Shift-worker rules. Each needs a minimum number of data points, explains its data, and only proposes an action
/// (<c>{ type: "create", entityType, record }</c>) that the client applies after approval.
/// Mirrors <c>mobile/lib/core/domain/shift_insights.dart</c>; the maths is shared through <see cref="InsightMath"/>.
/// </summary>
internal static class ShiftWork
{
    public static string Week(DateOnly d) => $"{d.Year}-w{((d.DayOfYear - 1) / 7) + 1}";

    public static string Avg(int tenths) => (tenths / 10m).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture);

    public static string Duration(int minutes) => minutes < 60 ? $"{minutes}m" : minutes % 60 == 0 ? $"{minutes / 60}h" : $"{minutes / 60}h {minutes % 60}m";

    public static object Create(string entityType, object record) => new { type = "create", entityType, record };

    public static object Reminder(string title, DateTime atUtc, NotificationCategory category, DateTime nowUtc) =>
        Create(nameof(Domain.LifeOS.Reminder), new { title, remindAtUtc = atUtc < nowUtc ? nowUtc.AddHours(1) : atUtc, category, isCompleted = false });

    public static async Task<DateTime> WindDownAtAsync(InsightContext ctx, CancellationToken ct)
    {
        var next = await ctx.Db.Set<CalendarEvent>().AsNoTracking()
            .Where(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Sleep && e.StartUtc > ctx.NowUtc).OrderBy(e => e.StartUtc).FirstOrDefaultAsync(ct);
        return next?.StartUtc.AddMinutes(-30) ?? TimeZoneHelper.LocalToUtc(ctx.Today.AddDays(1), new TimeOnly(22, 0), ctx.Zone);
    }

    public static async Task<List<EnergyCheckIn>> CheckInsAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.NowUtc.AddDays(-28);
        return await ctx.Db.Set<EnergyCheckIn>().AsNoTracking().Where(c => !c.IsDeleted && c.AtUtc > from).ToListAsync(ct);
    }
}

public sealed class EnergyAfterShortSleepRule : IInsightRule
{
    public string Key => "life.energy_sleep";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var checkIns = await ShiftWork.CheckInsAsync(ctx, ct);
        if (checkIns.Count < 2 * EnergyComparison.MinPerGroup)
        {
            return [];
        }

        var from = ctx.Today.AddDays(-29);
        var sleep = (await ctx.Db.Set<HealthRecord>().AsNoTracking().Where(r => !r.IsDeleted && r.Metric == HealthMetric.Sleep && r.Date >= from).ToListAsync(ct))
            .GroupBy(r => r.Date).ToDictionary(g => g.Key, g => (int)g.OrderByDescending(r => r.UpdatedAtUtc).First().Value);
        var c = InsightMath.CompareEnergy(checkIns
            .Select(x => (x, date: TimeZoneHelper.LocalDate(x.AtUtc, ctx.Zone)))
            .Where(p => sleep.ContainsKey(p.date))
            .Select(p => (sleep[p.date] < 360, p.x.Level)));
        if (!c.Fires)
        {
            return [];
        }

        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "life", "Lower energy after short sleep",
            $"Last 4 weeks: after less than 6 h of sleep your energy averaged {ShiftWork.Avg(c.ConditionAvgTenths)}/5 ({c.ConditionCount} check-ins), after longer sleep {ShiftWork.Avg(c.OtherAvgTenths)}/5 ({c.OtherCount} check-ins).",
            InsightSeverity.Suggestion, SuggestedAction: ShiftWork.Reminder("Wind down – protect your sleep", await ShiftWork.WindDownAtAsync(ctx, ct), NotificationCategory.Routine, ctx.NowUtc))];
    }
}

public sealed class EnergyShiftChangeRule : IInsightRule
{
    public string Key => "life.energy_shift_change";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var checkIns = (await ShiftWork.CheckInsAsync(ctx, ct)).Where(c => c.WorkShiftId != null).ToList();
        if (checkIns.Count < 2 * EnergyComparison.MinPerGroup)
        {
            return [];
        }

        var from = ctx.NowUtc.AddDays(-35);
        var shifts = (await ctx.Db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.StartUtc > from).ToListAsync(ct))
            .Where(RoutinePlanner.IsActiveShift).OrderBy(s => s.StartUtc).ToList();
        var templates = await ctx.Db.Set<RoutineTemplate>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        var changed = new Dictionary<Guid, bool>();
        for (var i = 1; i < shifts.Count; i++)
        {
            var prev = shifts[i - 1];
            var next = shifts[i];
            var gap = (int)(next.StartUtc - prev.EndUtc).TotalMinutes;
            var t = RoutinePlanner.Resolve(templates, next);
            var shortGap = gap < 24 * 60 && t is not null && gap - t.RecoveryBufferMinutes < t.MinSleepMinutes;
            var a = TimeZoneHelper.UtcToLocal(prev.StartUtc, ctx.Zone);
            var b = TimeZoneHelper.UtcToLocal(next.StartUtc, ctx.Zone);
            var diff = Math.Abs(((a.Hour * 60) + a.Minute) - ((b.Hour * 60) + b.Minute));
            changed[next.Id] = shortGap || Math.Min(diff, 1440 - diff) >= 240;
        }

        var c = InsightMath.CompareEnergy(checkIns.Where(x => changed.ContainsKey(x.WorkShiftId!.Value)).Select(x => (changed[x.WorkShiftId!.Value], x.Level)));
        if (!c.Fires)
        {
            return [];
        }

        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "life", "Shift changes are draining your energy",
            $"On shifts after a short recovery gap or a start-time change of 4 h or more your energy averaged {ShiftWork.Avg(c.ConditionAvgTenths)}/5 ({c.ConditionCount} check-ins) vs {ShiftWork.Avg(c.OtherAvgTenths)}/5 on other shifts ({c.OtherCount}).",
            InsightSeverity.Suggestion, SuggestedAction: ShiftWork.Reminder("Wind down – shift change ahead", await ShiftWork.WindDownAtAsync(ctx, ct), NotificationCategory.Routine, ctx.NowUtc))];
    }
}

public sealed class LateNightScreenEnergyRule : IInsightRule
{
    public string Key => "life.late_screen_energy";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var checkIns = await ShiftWork.CheckInsAsync(ctx, ct);
        var from = ctx.Today.AddDays(-29);
        var late = await ctx.Db.Set<SignalDay>().AsNoTracking().Where(d => !d.IsDeleted && d.Date >= from && d.LateNightScreenMinutes != null)
            .ToDictionaryAsync(d => d.Date, d => d.LateNightScreenMinutes!.Value, ct);
        var c = InsightMath.CompareEnergy(checkIns.Select(x => (x, date: TimeZoneHelper.LocalDate(x.AtUtc, ctx.Zone)))
            .Where(p => late.ContainsKey(p.date)).Select(p => (late[p.date] >= 30, p.x.Level)));
        if (!c.Fires)
        {
            return [];
        }

        var at = (await ShiftWork.WindDownAtAsync(ctx, ct)).AddMinutes(-30);
        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "life", "Late-night screen time, lower energy next day",
            $"After 30+ minutes on your phone in the hour before planned sleep your energy averaged {ShiftWork.Avg(c.ConditionAvgTenths)}/5 ({c.ConditionCount} check-ins), otherwise {ShiftWork.Avg(c.OtherAvgTenths)}/5 ({c.OtherCount}).",
            InsightSeverity.Suggestion, SuggestedAction: ShiftWork.Reminder("Phone down – sleep in an hour", at, NotificationCategory.Routine, ctx.NowUtc))];
    }
}

public sealed class RoutineDriftRule : IInsightRule
{
    public string Key => "life.routine_drift";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.NowUtc.AddDays(-7);
        var actual = await ctx.Db.Set<HealthRecord>().AsNoTracking()
            .Where(r => !r.IsDeleted && r.Metric == HealthMetric.Sleep && r.StartUtc != null && r.EndUtc != null && r.EndUtc > from).ToListAsync(ct);
        if (actual.Count < 4)
        {
            return [];
        }

        var planned = await ctx.Db.Set<CalendarEvent>().AsNoTracking()
            .Where(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Sleep && e.StartUtc > from.AddDays(-1)).ToListAsync(ct);
        var pairs = new List<(DateTime, DateTime, DateTime, DateTime)>();
        foreach (var r in actual)
        {
            var best = planned.Select(p => (p, score: Math.Abs((p.StartUtc - r.StartUtc!.Value).TotalMinutes)))
                .Where(x => x.score <= 360).OrderBy(x => x.score).Select(x => x.p).FirstOrDefault();
            if (best is not null)
            {
                pairs.Add((best.StartUtc, best.EndUtc, r.StartUtc!.Value, r.EndUtc!.Value));
            }
        }

        var drift = InsightMath.SleepDrift(pairs);
        if (!drift.Fires)
        {
            return [];
        }

        static string Rel(int m) => m == 0 ? "on time" : $"{ShiftWork.Duration(Math.Abs(m))} {(m > 0 ? "later" : "earlier")}";
        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "life", "Your sleep is drifting from your plan",
            $"Over {drift.Pairs} nights this week you fell asleep {Rel(drift.AvgStartDeltaMinutes)} and woke {Rel(drift.AvgWakeDeltaMinutes)} than planned on average.",
            InsightSeverity.Suggestion, SuggestedAction: ShiftWork.Reminder("Start winding down", await ShiftWork.WindDownAtAsync(ctx, ct), NotificationCategory.Routine, ctx.NowUtc))];
    }
}

public sealed class StudyDistractionRule : IInsightRule
{
    public string Key => "career.study_distraction";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.Today.AddDays(-6);
        var days = await ctx.Db.Set<SignalDay>().AsNoTracking().Where(d => !d.IsDeleted && d.Date >= from && d.DistractionDuringStudyMinutes != null).ToListAsync(ct);
        var minutes = days.Sum(d => d.DistractionDuringStudyMinutes!.Value);
        if (days.Count < 3 || minutes < 60)
        {
            return [];
        }

        var doom = days.Sum(d => d.DoomscrollSessions ?? 0);
        var next = await ctx.Db.Set<CalendarEvent>().AsNoTracking()
            .Where(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Study && e.StartUtc > ctx.NowUtc).OrderBy(e => e.StartUtc).FirstOrDefaultAsync(ct);
        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "career", "Distraction apps during study blocks",
            $"{ShiftWork.Duration(minutes)} in your distraction apps during study blocks over {days.Count} days" + (doom > 0 ? $", including {doom} unbroken session(s) of 30+ minutes." : "."),
            InsightSeverity.Suggestion,
            SuggestedAction: next is null ? null : ShiftWork.Reminder("Study block – put distraction apps away", next.StartUtc.AddMinutes(-5), NotificationCategory.Study, ctx.NowUtc))];
    }
}

public sealed class StudyBelowPlanRule : IInsightRule
{
    public string Key => "career.study_below_plan";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.Today.AddDays(-6);
        var blocks = (await ctx.Db.Set<CalendarEvent>().AsNoTracking()
                .Where(e => !e.IsDeleted && e.RoutineItemId != null && e.RoutineDate >= from && e.RoutineDate <= ctx.Today).ToListAsync(ct))
            .Select(e => new AdherenceBlock(e.Id, e.RoutineDate!.Value, e.RoutineKind ?? RoutineItemKind.Custom, (int)(e.EndUtc - e.StartUtc).TotalMinutes)).ToList();
        var logs = await ctx.Db.Set<RoutineLog>().AsNoTracking().Where(l => !l.IsDeleted && l.Date >= from && l.Date <= ctx.Today).ToListAsync(ct);
        var a = AdherenceCalculator.Summarize(blocks, logs, [], [], from, ctx.Today);
        var studyLogs = logs.Count(l => l.Kind == RoutineItemKind.Study);
        if (a.StudyPlannedMinutes < 120 || studyLogs < 2 || a.StudyActualMinutes * 10 >= a.StudyPlannedMinutes * 7)
        {
            return [];
        }

        var shiftDays = await ctx.Db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.ShiftDate > ctx.Today && s.ShiftDate <= ctx.Today.AddDays(7))
            .Select(s => s.ShiftDate).ToListAsync(ct);
        var offDay = Enumerable.Range(1, 7).Select(i => ctx.Today.AddDays(i)).FirstOrDefault(d => !shiftDays.Contains(d), ctx.Today.AddDays(1));
        var start = TimeZoneHelper.LocalToUtc(offDay, new TimeOnly(10, 0), ctx.Zone);
        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "career", "Study time is below your plan",
            $"Last 7 days: {ShiftWork.Duration(a.StudyActualMinutes)} studied of {ShiftWork.Duration(a.StudyPlannedMinutes)} planned ({studyLogs} study items logged).",
            InsightSeverity.Suggestion,
            SuggestedAction: ShiftWork.Create(nameof(CalendarEvent), new { title = "Catch-up study", eventType = EventType.Study, startUtc = start, endUtc = start.AddHours(1), allDay = false, reminderMinutesBefore = 15 }))];
    }
}

public sealed class WeightFlatRule : IInsightRule
{
    public string Key => "life.weight_flat";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var goal = await ctx.Db.Set<Goal>().AsNoTracking()
            .FirstOrDefaultAsync(g => !g.IsDeleted && g.TargetMetric == HealthMetric.Weight && g.TargetValue != null && g.Status != GoalStatus.Completed && g.Status != GoalStatus.Abandoned, ct);
        if (goal is null)
        {
            return [];
        }

        var from = ctx.Today.AddDays(-(WeightTrend.WindowDays - 1));
        var readings = (await ctx.Db.Set<HealthRecord>().AsNoTracking().Where(r => !r.IsDeleted && r.Metric == HealthMetric.Weight && r.Date >= from).ToListAsync(ct))
            .GroupBy(r => r.Date).Select(g => (g.Key, g.OrderByDescending(r => r.UpdatedAtUtc).First().Value)).ToList();
        var t = WeightTrend.Compute(readings, ctx.Today, goal.TargetValue);
        if (t is null || t.Reached || t.SpanDays < 21 || readings.Count < 3 || Math.Abs(t.RatePerWeek) >= 0.1m)
        {
            return [];
        }

        return [new InsightCandidate($"{goal.Id}:{ShiftWork.Week(ctx.Today)}", "life", $"Weight has been flat for {t.SpanDays / 7} weeks",
            $"{readings.Count} readings over {t.SpanDays} days: {t.Current:0.0} kg now, {t.RatePerWeek:0.00} kg/week, target {goal.TargetValue:0.0} kg.",
            InsightSeverity.Info, nameof(Goal), goal.Id,
            ShiftWork.Create(nameof(TaskItem), new { title = $"Review meals and activity for \"{goal.Title}\"", status = TaskItemStatus.Todo, priority = Priority.Medium, category = "Health", goalId = goal.Id, dueAtUtc = TimeZoneHelper.LocalToUtc(ctx.Today.AddDays(1), new TimeOnly(19, 0), ctx.Zone) }))];
    }
}

public sealed class FoodPaceRule : IInsightRule
{
    public string Key => "finance.food_pace";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        if (ctx.Today.Day < 5)
        {
            return [];
        }

        var food = await ctx.Db.Set<FinancialCategory>().AsNoTracking().FirstOrDefaultAsync(c => !c.IsDeleted && c.Kind == CategoryKind.Expense && c.Name == "Food & Dining", ct);
        if (food is null)
        {
            return [];
        }

        var summary = await ctx.Finance.GetMonthSummaryAsync(ctx.Today.Year, ctx.Today.Month, ct);
        var budget = summary.Budgets.FirstOrDefault(b => b.CategoryId == food.Id);
        if (budget is null || budget.SpentMinor <= 0 || budget.SpentMinor > budget.LimitMinor)
        {
            return [];
        }

        var pace = InsightMath.FoodPace(budget.SpentMinor, budget.LimitMinor, ctx.Today.Day, DateTime.DaysInMonth(ctx.Today.Year, ctx.Today.Month));
        if (!pace.WillExceed)
        {
            return [];
        }

        return [new InsightCandidate($"{ctx.Today:yyyy-MM}", "finance", "Food spending is on pace to pass your budget",
            $"{InsightContext.Inr(budget.SpentMinor)} spent on food in {ctx.Today.Day} days; at this pace about {InsightContext.Inr(pace.ProjectedMinor)} by month end against a {InsightContext.Inr(budget.LimitMinor)} budget. "
            + $"To stay within it: {InsightContext.Inr(pace.RemainingPerDayMinor)}/day for {pace.DaysLeft} days.",
            InsightSeverity.Warning, nameof(Budget), budget.BudgetId,
            ShiftWork.Reminder($"Food budget: {InsightContext.Inr(pace.RemainingPerDayMinor)}/day left", TimeZoneHelper.LocalToUtc(ctx.Today.AddDays(1), new TimeOnly(12, 0), ctx.Zone), NotificationCategory.Budget, ctx.NowUtc))];
    }
}

public sealed class InterruptionPeakRule : IInsightRule
{
    public string Key => "life.interruption_peaks";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.Today.AddDays(-6);
        var days = await ctx.Db.Set<SignalDay>().AsNoTracking().Where(d => !d.IsDeleted && d.Date >= from && d.NotificationsByHour != null).ToListAsync(ct);
        if (days.Count < 3)
        {
            return [];
        }

        var blocks = await ctx.Db.Set<CalendarEvent>().AsNoTracking()
            .Where(e => !e.IsDeleted && (e.RoutineKind == RoutineItemKind.Study || e.RoutineKind == RoutineItemKind.Sleep) && e.EndUtc > ctx.NowUtc.AddDays(-8)).ToListAsync(ct);
        var anySleep = await ctx.Db.Set<CalendarEvent>().AsNoTracking().AnyAsync(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Sleep, ct);
        var input = new List<(int[], IReadOnlySet<int>)>();
        foreach (var d in days)
        {
            var counts = d.NotificationsByHour!.Split(',').Select(int.Parse).ToArray();
            var hours = new HashSet<int>();
            foreach (var b in blocks)
            {
                for (var t = b.StartUtc; t < b.EndUtc; t = t.AddHours(1))
                {
                    var local = TimeZoneHelper.UtcToLocal(t, ctx.Zone);
                    if (DateOnly.FromDateTime(local) == d.Date)
                    {
                        hours.Add(local.Hour);
                    }
                }
            }

            if (!anySleep)
            {
                hours.UnionWith([0, 1, 2, 3, 4, 5, 6]);
            }

            input.Add((counts, hours));
        }

        var p = InsightMath.InterruptionPeaks(input);
        if (!p.Fires)
        {
            return [];
        }

        return [new InsightCandidate(ShiftWork.Week(ctx.Today), "life", "Notifications peak during your study and sleep time",
            $"Over {p.Days} days: {ShiftWork.Avg(p.ProtectedAvgTenths)} notifications per hour during study/sleep windows vs {ShiftWork.Avg(p.OtherAvgTenths)} the rest of the day; busiest at {p.PeakHour:00}:00.",
            InsightSeverity.Suggestion)];
    }
}

public sealed class SubscriptionCandidateRule : IInsightRule
{
    public string Key => "finance.subscription_candidate";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.NowUtc.AddDays(-120);
        var txs = await ctx.Db.Set<Transaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.TransactionType == TransactionType.Expense && t.Merchant != null && t.OccurredAtUtc > from).ToListAsync(ct);
        var subs = (await ctx.Db.Set<Subscription>().AsNoTracking().Where(s => !s.IsDeleted).Select(s => s.Name).ToListAsync(ct)).Select(InsightMath.MerchantKey).ToHashSet();
        var keyed = txs.Select(t => (t, key: InsightMath.MerchantKey(t.Merchant))).Where(x => x.key is not null).ToList();
        var candidates = InsightMath.RecurringPayments(keyed.Select(x => (x.key!, TimeZoneHelper.LocalDate(x.t.OccurredAtUtc, ctx.Zone), x.t.AmountMinor)));
        var list = new List<InsightCandidate>();
        foreach (var c in candidates.Where(c => !subs.Contains(c.MerchantKey)))
        {
            var last = keyed.Where(x => x.key == c.MerchantKey).OrderByDescending(x => x.t.OccurredAtUtc).First().t;
            list.Add(new InsightCandidate(c.MerchantKey, "finance", $"Looks like a subscription: {last.Merchant}",
                $"{c.Occurrences} payments of about {InsightContext.Inr(c.AmountMinor)} roughly a month apart, last on {c.LastDate:d MMM yyyy}.",
                InsightSeverity.Suggestion, nameof(Transaction), last.Id,
                ShiftWork.Create(nameof(Subscription), new
                {
                    name = last.Merchant, amountMinor = c.AmountMinor, currency = last.Currency, billingCycle = BillingCycle.Monthly, status = SubscriptionStatus.Active,
                    nextRenewalDate = c.NextDate, reminderDaysBefore = 3, accountId = last.AccountId, categoryId = last.CategoryId,
                })));
        }

        return list;
    }
}
