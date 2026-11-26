using Core360.Domain.CareerOS;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

public enum CapacityStatus { Ok, Tight, Overcommitted }

/// <param name="FreeMinutes">max(0, total − shifts − sleep target × 7 − routine meals − commute × shift days).</param>
public sealed record CapacityResult(
    DateOnly WeekStart,
    int TotalMinutes,
    int ShiftMinutes,
    int ShiftDays,
    int SleepMinutes,
    int MealMinutes,
    int CommuteMinutes,
    int FreeMinutes,
    int AllocatedMinutes,
    CapacityStatus Status);

/// <param name="ActualMinutes">Per day the larger of study sessions and close-out actuals (the same time is often logged both ways), plus completed tasks.</param>
public sealed record CommitmentWeek(Guid CommitmentId, string Name, int AllocatedMinutes, int ActualMinutes, int StudyMinutes, int RoutineMinutes, int TaskMinutes);

/// <summary>Weekly capacity planner maths. Mirrors <c>mobile/lib/core/domain/capacity.dart</c> – same test vectors.</summary>
public static class CapacityCalculator
{
    /// <summary>Weeks start on Monday (ISO), the same on every device.</summary>
    public static DateOnly WeekStart(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

    /// <summary>Overcommitted when allocated is more than free; tight from 90 % of free.</summary>
    public static CapacityStatus StatusOf(int allocated, int free) =>
        allocated > free ? CapacityStatus.Overcommitted : allocated > 0 && allocated * 10 >= free * 9 ? CapacityStatus.Tight : CapacityStatus.Ok;

    private static int Overlap(DateTime start, DateTime end, DateTime from, DateTime to)
    {
        var s = start > from ? start : from;
        var e = end < to ? end : to;
        return e > s ? (int)(e - s).TotalMinutes : 0;
    }

    /// <param name="shifts">Scheduled/worked shifts: true UTC interval and local shift date (overnight shifts cross into the next day).</param>
    /// <param name="meals">Routine meal blocks.</param>
    public static CapacityResult Compute(
        DateOnly weekStart,
        DateTime weekStartUtc,
        DateTime weekEndUtc,
        IEnumerable<(DateTime StartUtc, DateTime EndUtc, DateOnly ShiftDate)> shifts,
        IEnumerable<(DateTime StartUtc, DateTime EndUtc)> meals,
        int sleepTargetMinutes,
        int? commuteMinutes,
        int allocatedMinutes)
    {
        var total = (int)(weekEndUtc - weekStartUtc).TotalMinutes;
        var shiftList = shifts.ToList();
        var shiftMinutes = shiftList.Sum(s => Overlap(s.StartUtc, s.EndUtc, weekStartUtc, weekEndUtc));
        var weekEnd = weekStart.AddDays(7);
        var shiftDays = shiftList.Where(s => s.ShiftDate >= weekStart && s.ShiftDate < weekEnd).Select(s => s.ShiftDate).Distinct().Count();
        var meal = meals.Sum(m => Overlap(m.StartUtc, m.EndUtc, weekStartUtc, weekEndUtc));
        var sleep = sleepTargetMinutes * 7;
        var commute = (commuteMinutes ?? 0) * shiftDays;
        var free = Math.Max(0, total - shiftMinutes - sleep - meal - commute);
        return new CapacityResult(weekStart, total, shiftMinutes, shiftDays, sleep, meal, commute, free, allocatedMinutes, StatusOf(allocatedMinutes, free));
    }

    /// <summary>Allocated vs actual per active commitment for the week starting <paramref name="weekStart"/> (local dates).</summary>
    public static IReadOnlyList<CommitmentWeek> Actuals(
        IEnumerable<Commitment> commitments,
        IEnumerable<StudySession> sessions,
        IEnumerable<RoutineLog> logs,
        IEnumerable<RoutineItem> items,
        IEnumerable<TaskItem> tasks,
        DateOnly weekStart,
        TimeZoneInfo zone,
        IEnumerable<WorkoutSession>? workouts = null)
    {
        var active = commitments.Where(c => c.IsActive && !c.IsDeleted)
            .OrderBy(c => c.SortOrder).ThenBy(c => c.Name, StringComparer.Ordinal).ToList();
        var ids = active.Select(c => c.Id).ToHashSet();
        var weekEnd = weekStart.AddDays(7);
        bool InWeek(DateOnly d) => d >= weekStart && d < weekEnd;

        Guid? Resolve(Guid? explicitId, Func<Commitment, bool> fallback) =>
            explicitId is { } id ? (ids.Contains(id) ? id : null) : active.FirstOrDefault(fallback)?.Id;

        var study = new Dictionary<(Guid, DateOnly), int>();
        var routine = new Dictionary<(Guid, DateOnly), int>();
        var taskMinutes = new Dictionary<Guid, int>();

        foreach (var s in sessions.Where(s => !s.IsDeleted))
        {
            var day = TimeZoneHelper.LocalDate(s.StartUtc, zone);
            // Explicit commitment first; otherwise the first commitment on the same roadmap, then the same skill.
            var c = !InWeek(day) ? null
                : s.CommitmentId is not null ? Resolve(s.CommitmentId, _ => false)
                : Resolve(null, c => c.RoadmapId is not null && c.RoadmapId == s.RoadmapId) ?? Resolve(null, c => c.SkillId is not null && c.SkillId == s.SkillId);
            if (c is { } id)
            {
                study[(id, day)] = study.GetValueOrDefault((id, day)) + Math.Max(0, s.DurationMinutes);
            }
        }

        // Workout sessions count towards the first active Fitness commitment (session time, like study sessions).
        if (active.FirstOrDefault(c => c.Kind == CommitmentKind.Fitness) is { } fitness)
        {
            foreach (var w in (workouts ?? []).Where(w => !w.IsDeleted && InWeek(w.Date)))
            {
                study[(fitness.Id, w.Date)] = study.GetValueOrDefault((fitness.Id, w.Date)) + Math.Max(0, (int)(w.EndedAtUtc - w.StartedAtUtc).TotalMinutes);
            }
        }

        var itemCommitment = items.Where(i => i.CommitmentId is not null).ToDictionary(i => i.Id, i => i.CommitmentId!.Value);
        foreach (var l in logs.Where(l => !l.IsDeleted && InWeek(l.Date) && l.Status != RoutineLogStatus.Skipped))
        {
            if (l.RoutineItemId is { } itemId && itemCommitment.TryGetValue(itemId, out var id) && ids.Contains(id))
            {
                var minutes = l.ActualMinutes ?? (l.Status == RoutineLogStatus.Done ? l.PlannedMinutes : 0);
                routine[(id, l.Date)] = routine.GetValueOrDefault((id, l.Date)) + Math.Max(0, minutes);
            }
        }

        foreach (var t in tasks.Where(t => !t.IsDeleted && t.Status == TaskItemStatus.Done && t.CompletedAtUtc is not null))
        {
            if (!InWeek(TimeZoneHelper.LocalDate(t.CompletedAtUtc!.Value, zone)))
            {
                continue;
            }

            if (Resolve(t.CommitmentId, c => c.ProjectId is not null && c.ProjectId == t.ProjectId) is { } id)
            {
                taskMinutes[id] = taskMinutes.GetValueOrDefault(id) + Math.Max(0, t.EstimatedMinutes ?? 0);
            }
        }

        return active.Select(c =>
        {
            var days = Enumerable.Range(0, 7).Select(i => weekStart.AddDays(i)).ToList();
            var s = days.Sum(d => study.GetValueOrDefault((c.Id, d)));
            var r = days.Sum(d => routine.GetValueOrDefault((c.Id, d)));
            var both = days.Sum(d => Math.Max(study.GetValueOrDefault((c.Id, d)), routine.GetValueOrDefault((c.Id, d))));
            var t = taskMinutes.GetValueOrDefault(c.Id);
            return new CommitmentWeek(c.Id, c.Name, c.WeeklyMinutes, both + t, s, r, t);
        }).ToList();
    }
}
