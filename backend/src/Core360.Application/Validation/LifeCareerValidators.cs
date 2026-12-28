using Core360.Domain.Common;
using Core360.Domain.CareerOS;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class TaskItemValidator : IEntityValidator<TaskItem>
{
    public async Task ValidateAsync(TaskItem e, TaskItem? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.StartAtUtc is { } s && e.DueAtUtc is { } d && d < s, nameof(e.DueAtUtc), "Due date must be after the start date.");
        err.When(e.EstimatedMinutes is < 0 or > 100_000, nameof(e.EstimatedMinutes), "Estimate must be a positive number of minutes.");
        err.When(e.RecurrenceRule is not null && !RecurrenceRules.IsValid(e.RecurrenceRule), nameof(e.RecurrenceRule), "Unsupported recurrence rule.");
        err.When(e.ActualMinutes is < 0 or > 1_000_000, nameof(e.ActualMinutes), "Actual time must be a positive number of minutes.");

        // DevDesk: the workflow stage and the generic status stay consistent (mirrors devdesk.dart).
        (e.DevStage, e.Status) = DevWorkflow.Normalize(previous?.DevStage, previous?.Status, e.DevStage, e.Status);
        if (e.ReleaseId is { } releaseId)
        {
            var releaseProject = await ctx.Db.Set<ProjectRelease>().AsNoTracking().Where(r => r.Id == releaseId).Select(r => (Guid?)r.ProjectId).FirstOrDefaultAsync(ct);
            err.When(releaseProject is not null && releaseProject != e.ProjectId, nameof(e.ReleaseId), "The release belongs to a different project.");
        }

        // Keep completion timestamps consistent with status.
        if (e.Status == TaskItemStatus.Done)
        {
            e.CompletedAtUtc ??= ctx.NowUtc;
        }
        else if (e.Status != TaskItemStatus.Archived)
        {
            e.CompletedAtUtc = null;
        }

        // Prevent parent cycles (A -> B -> A).
        var parentId = e.ParentTaskId;
        var depth = 0;
        while (parentId is { } pid && depth++ < 20)
        {
            if (pid == e.Id)
            {
                err.Add(nameof(e.ParentTaskId), "A task cannot be its own ancestor.");
                break;
            }

            parentId = await ctx.Db.Set<TaskItem>().AsNoTracking().Where(t => t.Id == pid).Select(t => t.ParentTaskId).FirstOrDefaultAsync(ct);
        }
    }
}

public sealed class TaskDependencyValidator : IEntityValidator<TaskDependency>
{
    public async Task ValidateAsync(TaskDependency e, TaskDependency? previous, WriteContext ctx, CancellationToken ct)
    {
        if (e.TaskId == e.DependsOnTaskId)
        {
            ctx.Errors.Add(nameof(e.DependsOnTaskId), "A task cannot depend on itself.");
            return;
        }

        var edges = await ctx.Db.Set<TaskDependency>().AsNoTracking().Where(d => !d.IsDeleted && d.Id != e.Id)
            .Select(d => new { d.TaskId, d.DependsOnTaskId }).ToListAsync(ct);
        var graph = edges.GroupBy(x => x.TaskId).ToDictionary(g => g.Key, g => g.Select(x => x.DependsOnTaskId).ToList());

        // Adding TaskId -> DependsOn creates a cycle if DependsOn can already reach TaskId.
        var stack = new Stack<Guid>([e.DependsOnTaskId]);
        var seen = new HashSet<Guid>();
        while (stack.Count > 0)
        {
            var node = stack.Pop();
            if (node == e.TaskId)
            {
                ctx.Errors.Add(nameof(e.DependsOnTaskId), "This dependency would create a cycle.");
                return;
            }

            if (seen.Add(node) && graph.TryGetValue(node, out var next))
            {
                next.ForEach(stack.Push);
            }
        }
    }
}

public sealed class CalendarEventValidator : IEntityValidator<CalendarEvent>
{
    public Task ValidateAsync(CalendarEvent e, CalendarEvent? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EndUtc < e.StartUtc, nameof(e.EndUtc), "End must be after start.");
        ctx.Errors.When(e.ReminderMinutesBefore is < 0 or > 40320, nameof(e.ReminderMinutesBefore), "Reminder must be within 4 weeks of the event.");
        ctx.Errors.When(e.RecurrenceRule is not null && !RecurrenceRules.IsValid(e.RecurrenceRule), nameof(e.RecurrenceRule), "Unsupported recurrence rule.");
        return Task.CompletedTask;
    }
}

public sealed class ShiftTemplateValidator : IEntityValidator<ShiftTemplate>
{
    public Task ValidateAsync(ShiftTemplate e, ShiftTemplate? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.PreparationMinutes is < 0 or > 480, nameof(e.PreparationMinutes), "Preparation must be 0-480 minutes.");
        ctx.Errors.When(e.TravelMinutes is < 0 or > 480, nameof(e.TravelMinutes), "Travel must be 0-480 minutes.");
        ctx.Errors.When(e.CabReminderMinutes is < 0 or > 1440, nameof(e.CabReminderMinutes), "Reminder must be 0-1440 minutes.");
        var minutes = (e.EndTime - e.StartTime).TotalMinutes; // TimeOnly subtraction wraps across midnight
        ctx.Errors.When(e.StartTime == e.EndTime, nameof(e.EndTime), "Shift start and end cannot be the same.");
        ctx.Errors.When(e.BreakMinutes < 0 || e.BreakMinutes >= minutes, nameof(e.BreakMinutes), "Break must be shorter than the shift.");
        return Task.CompletedTask;
    }
}

public sealed class WorkShiftValidator : IEntityValidator<WorkShift>
{
    public Task ValidateAsync(WorkShift e, WorkShift? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        ctx.Errors.When(e.PreparationMinutes is < 0 or > 480, nameof(e.PreparationMinutes), "Preparation must be 0-480 minutes.");
        ctx.Errors.When(e.TravelMinutes is < 0 or > 480, nameof(e.TravelMinutes), "Travel must be 0-480 minutes.");
        ctx.Errors.When(e.CabReminderMinutes is < 0 or > 1440, nameof(e.CabReminderMinutes), "Reminder must be 0-1440 minutes.");
        var duration = (e.EndUtc - e.StartUtc).TotalMinutes;
        err.When(duration <= 0, nameof(e.EndUtc), "Shift must end after it starts.");
        err.When(duration > 24 * 60, nameof(e.EndUtc), "A shift cannot be longer than 24 hours.");
        err.When(e.BreakMinutes < 0 || (duration > 0 && e.BreakMinutes >= duration), nameof(e.BreakMinutes), "Break must be shorter than the shift.");
        err.When(e.OvertimeMinutes is < 0 or > 16 * 60, nameof(e.OvertimeMinutes), "Overtime must be between 0 and 16 hours.");
        return Task.CompletedTask;
    }
}

public sealed class LeaveRecordValidator : IEntityValidator<LeaveRecord>
{
    public Task ValidateAsync(LeaveRecord e, LeaveRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EndDate < e.StartDate, nameof(e.EndDate), "End date must be on or after the start date.");
        ctx.Errors.When(e.HalfDay && e.EndDate != e.StartDate, nameof(e.HalfDay), "Half-day leave must be a single day.");
        return Task.CompletedTask;
    }
}

public sealed class HabitValidator : IEntityValidator<Habit>
{
    public Task ValidateAsync(Habit e, Habit? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AutoCompleteMinMinutes is < 1 or > 360, nameof(e.AutoCompleteMinMinutes), "Minimum must be between 1 and 360 minutes.");
        ctx.Errors.When(e.TargetCount is < 1 or > 100, nameof(e.TargetCount), "Target must be between 1 and 100.");
        ctx.Errors.When(e.DaysOfWeekMask is < 0 or > 127, nameof(e.DaysOfWeekMask), "Invalid days of week.");
        return Task.CompletedTask;
    }
}

public sealed class HabitLogValidator : IEntityValidator<HabitLog>
{
    public async Task ValidateAsync(HabitLog e, HabitLog? previous, WriteContext ctx, CancellationToken ct)
    {
        if (!ctx.ClientRunsHooks) e.AutoWorkoutSources = null;
        ctx.Errors.When(e.Count is < 0 or > 1000, nameof(e.Count), "Count must be between 0 and 1000.");
        var duplicate = await ctx.Db.Set<HabitLog>().AsNoTracking().AnyAsync(l => l.Id != e.Id && l.HabitId == e.HabitId && l.Date == e.Date && !l.IsDeleted, ct);
        ctx.Errors.When(duplicate, nameof(e.Date), "This habit already has a log for that date.");
    }
}

public sealed class HealthRecordValidator : IEntityValidator<HealthRecord>
{
    public Task ValidateAsync(HealthRecord e, HealthRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Value < 0, nameof(e.Value), "Value cannot be negative.");
        ctx.Errors.When(e.StartUtc is { } s && e.EndUtc is { } en && en < s, nameof(e.EndUtc), "End must be after start.");
        ctx.Errors.When(e.Interruptions is < 0 or > 1000, nameof(e.Interruptions), "Interruptions must be between 0 and 1000.");
        ctx.Errors.When(e.Interruptions is not null && e.Metric != HealthMetric.Sleep, nameof(e.Interruptions), "Interruptions apply to sleep only.");
        return Task.CompletedTask;
    }
}

public sealed class EnergyCheckInValidator : IEntityValidator<EnergyCheckIn>
{
    public Task ValidateAsync(EnergyCheckIn e, EnergyCheckIn? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Level is < 1 or > 5, nameof(e.Level), "Energy level must be between 1 and 5.");
        ctx.Errors.When(e.AtUtc > ctx.NowUtc.AddHours(1), nameof(e.AtUtc), "A check-in cannot be in the future.");
        return Task.CompletedTask;
    }
}

public sealed class GoalTargetValidator : IEntityValidator<Goal>
{
    public Task ValidateAsync(Goal e, Goal? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.TargetMetric is not null && e.TargetValue is not > 0, nameof(e.TargetValue), "A health target needs a positive target value.");
        ctx.Errors.When(e.TargetMetric is not null and not HealthMetric.Weight, nameof(e.TargetMetric), "Only weight targets are supported.");
        return Task.CompletedTask;
    }
}

public sealed class GoalValidator : IEntityValidator<Goal>
{
    public Task ValidateAsync(Goal e, Goal? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.TargetAmountMinor is <= 0, nameof(e.TargetAmountMinor), "Target amount must be greater than zero.");
        if (e.Status == GoalStatus.Completed)
        {
            e.CompletedAtUtc ??= ctx.NowUtc;
        }
        else
        {
            e.CompletedAtUtc = null;
        }

        return Task.CompletedTask;
    }
}

public sealed class GoalMilestoneValidator : IEntityValidator<GoalMilestone>, IEntityValidator<ProjectMilestone>
{
    public Task ValidateAsync(GoalMilestone e, GoalMilestone? previous, WriteContext ctx, CancellationToken ct)
    {
        e.CompletedAtUtc = e.IsCompleted ? e.CompletedAtUtc ?? ctx.NowUtc : null;
        return Task.CompletedTask;
    }

    public Task ValidateAsync(ProjectMilestone e, ProjectMilestone? previous, WriteContext ctx, CancellationToken ct)
    {
        e.CompletedAtUtc = e.IsCompleted ? e.CompletedAtUtc ?? ctx.NowUtc : null;
        return Task.CompletedTask;
    }
}

public sealed class NoteValidator : IEntityValidator<Note>
{
    public Task ValidateAsync(Note e, Note? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Mood is < 1 or > 5, nameof(e.Mood), "Mood must be between 1 and 5.");
        ctx.Errors.When(e.Kind == NoteKind.Note && string.IsNullOrWhiteSpace(e.Title) && string.IsNullOrWhiteSpace(e.Content), nameof(e.Content), "A note needs a title or content.");
        return Task.CompletedTask;
    }
}

public sealed class SkillValidator : IEntityValidator<Skill>, IEntityValidator<SkillProgressLog>
{
    public Task ValidateAsync(Skill e, Skill? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Proficiency is < 0 or > 5, nameof(e.Proficiency), "Proficiency must be between 0 and 5.");
        ctx.Errors.When(e.TargetProficiency is < 0 or > 5, nameof(e.TargetProficiency), "Target proficiency must be between 0 and 5.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(SkillProgressLog e, SkillProgressLog? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Proficiency is < 0 or > 5, nameof(e.Proficiency), "Proficiency must be between 0 and 5.");
        return Task.CompletedTask;
    }
}

public sealed class CareerValidators :
    IEntityValidator<JobApplication>, IEntityValidator<Interview>, IEntityValidator<RoadmapTopic>,
    IEntityValidator<StudySession>, IEntityValidator<Employment>, IEntityValidator<SalaryRecord>, IEntityValidator<Certification>
{
    public Task ValidateAsync(JobApplication e, JobApplication? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ExpectedSalaryMinor is < 0, nameof(e.ExpectedSalaryMinor), "Expected salary cannot be negative.");
        ctx.Errors.When(e.RecruiterEmail is not null && !e.RecruiterEmail.Contains('@'), nameof(e.RecruiterEmail), "Recruiter email is not valid.");
        if (e.Stage != ApplicationStage.Saved && e.AppliedOn is null)
        {
            e.AppliedOn = DateOnly.FromDateTime(ctx.NowUtc);
        }

        return Task.CompletedTask;
    }

    public Task ValidateAsync(Interview e, Interview? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.DurationMinutes is < 5 or > 600, nameof(e.DurationMinutes), "Duration must be between 5 and 600 minutes.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(RoadmapTopic e, RoadmapTopic? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EstimatedHours is < 0 or > 10000, nameof(e.EstimatedHours), "Estimated hours must be between 0 and 10000.");
        ctx.Errors.When(e.AssessmentScore is < 0 or > 100, nameof(e.AssessmentScore), "Assessment score must be between 0 and 100.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(StudySession e, StudySession? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.DurationMinutes is < 1 or > 24 * 60, nameof(e.DurationMinutes), "Duration must be between 1 minute and 24 hours.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(Employment e, Employment? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EndDate is { } end && end < e.StartDate, nameof(e.EndDate), "End date must be after the start date.");
        ctx.Errors.When(e.IsCurrent && e.EndDate is not null, nameof(e.EndDate), "A current employment cannot have an end date.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(SalaryRecord e, SalaryRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AnnualCtcMinor is < 0 || e.MonthlyNetMinor is < 0 || e.AmountMinor is < 0, nameof(e.AmountMinor), "Amounts cannot be negative.");
        ctx.Errors.When(e.Kind is SalaryRecordKind.Bonus or SalaryRecordKind.Incentive or SalaryRecordKind.Payout && e.AmountMinor is null,
            nameof(e.AmountMinor), "Amount is required for bonuses, incentives and payouts.");
        return Task.CompletedTask;
    }

    public Task ValidateAsync(Certification e, Certification? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ExpiresOn is { } exp && e.IssuedOn is { } iss && exp < iss, nameof(e.ExpiresOn), "Expiry must be after the issue date.");
        ctx.Errors.When(e.ReminderDaysBefore is < 0 or > 365, nameof(e.ReminderDaysBefore), "Reminder must be 0-365 days before expiry.");
        return Task.CompletedTask;
    }
}

/// <summary>Supported subset of RFC 5545 RRULE: FREQ, INTERVAL, BYDAY, BYMONTHDAY, COUNT, UNTIL.</summary>
public static class RecurrenceRules
{
    private static readonly HashSet<string> Keys = ["FREQ", "INTERVAL", "BYDAY", "BYMONTHDAY", "COUNT", "UNTIL"];
    private static readonly HashSet<string> Frequencies = ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"];
    private static readonly HashSet<string> Days = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];

    private static readonly string[] DayCodes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];

    /// <summary>Next due time on the user's own calendar: weekdays, month ends and the time of day are local, not UTC.</summary>
    public static DateTime? NextUtc(string rule, DateTime dueUtc, TimeZoneInfo zone) =>
        Next(rule, TimeZoneHelper.UtcToLocal(dueUtc, zone)) is { } next ? TimeZoneHelper.LocalToUtc(next, zone) : null;

    /// <summary>Next occurrence after <paramref name="from"/> (wall clock), or null when the rule has ended or is unsupported.</summary>
    public static DateTime? Next(string rule, DateTime from)
    {
        var parts = rule.Split(';', StringSplitOptions.RemoveEmptyEntries)
            .Select(p => p.Split('=', 2)).Where(p => p.Length == 2).ToDictionary(p => p[0], p => p[1]);
        var interval = parts.TryGetValue("INTERVAL", out var iv) && int.TryParse(iv, out var n) ? n : 1;
        DateTime next;
        switch (parts.GetValueOrDefault("FREQ"))
        {
            case "DAILY":
                next = from.AddDays(interval);
                break;
            case "WEEKLY":
                var byDay = parts.TryGetValue("BYDAY", out var bd)
                    ? bd.Split(',').Select(d => Array.IndexOf(DayCodes, d)).Where(i => i >= 0).ToHashSet()
                    : [];
                if (byDay.Count == 0)
                {
                    next = from.AddDays(7 * interval);
                    break;
                }

                next = from.AddDays(1);
                while (!byDay.Contains(((int)next.DayOfWeek + 6) % 7))
                {
                    next = next.AddDays(1);
                }

                break;
            case "MONTHLY":
                next = from.AddMonths(interval);
                break;
            case "YEARLY":
                next = from.AddYears(interval);
                break;
            default:
                return null;
        }

        if (parts.TryGetValue("UNTIL", out var until) && until.Length >= 8
            && DateTime.TryParseExact(until[..8], "yyyyMMdd", null, System.Globalization.DateTimeStyles.AssumeUniversal | System.Globalization.DateTimeStyles.AdjustToUniversal, out var limit)
            && next > limit.AddDays(1))
        {
            return null;
        }

        return next;
    }

    public static bool IsValid(string rule)
    {
        var parts = rule.Split(';', StringSplitOptions.RemoveEmptyEntries);
        var hasFreq = false;
        foreach (var part in parts)
        {
            var kv = part.Split('=', 2);
            if (kv.Length != 2 || !Keys.Contains(kv[0]))
            {
                return false;
            }

            var ok = kv[0] switch
            {
                "FREQ" => hasFreq = Frequencies.Contains(kv[1]),
                "INTERVAL" or "COUNT" => int.TryParse(kv[1], out var n) && n is > 0 and <= 1000,
                "BYDAY" => kv[1].Split(',').All(Days.Contains),
                "BYMONTHDAY" => kv[1].Split(',').All(d => int.TryParse(d, out var md) && md is >= 1 and <= 31),
                "UNTIL" => kv[1].Length >= 8,
                _ => false,
            };
            if (!ok)
            {
                return false;
            }
        }

        return hasFreq;
    }
}
