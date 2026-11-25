using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <summary>A planned routine block for adherence purposes (generated planner block).</summary>
public sealed record AdherenceBlock(Guid Id, DateOnly Date, RoutineItemKind Kind, int PlannedMinutes);

/// <param name="CompletedPercent">Done = 1, partly done = ½, rounded half up; null when nothing was planned.</param>
public sealed record AdherenceSummary(
    int PlannedItems,
    int? CompletedPercent,
    int Done,
    int Partial,
    int Skipped,
    int StudyPlannedMinutes,
    int StudyActualMinutes,
    int MealsPlanned,
    int MealsCompleted,
    int Days,
    int DaysWithSpending,
    int CloseOutStreak,
    int SpendingStreak);

/// <summary>Plan adherence. Mirrors <c>mobile/lib/core/domain/adherence.dart</c> – integer maths only, same test vectors.</summary>
public static class AdherenceCalculator
{
    public static AdherenceSummary Summarize(
        IEnumerable<AdherenceBlock> blocks,
        IEnumerable<RoutineLog> logs,
        IEnumerable<DateOnly> expenseDates,
        IEnumerable<DateOnly> closeOutDates,
        DateOnly from,
        DateOnly to)
    {
        var planned = blocks.Where(b => b.Date >= from && b.Date <= to).ToList();
        var ids = planned.ToDictionary(b => b.Id);
        var byBlock = logs.Where(l => !l.IsDeleted && l.CalendarEventId is { } id && ids.ContainsKey(id))
            .GroupBy(l => l.CalendarEventId!.Value).ToDictionary(g => g.Key, g => g.OrderByDescending(l => l.UpdatedAtUtc).First());

        int done = 0, partial = 0, skipped = 0, studyActual = 0, mealsDone = 0;
        foreach (var (id, log) in byBlock)
        {
            var block = ids[id];
            switch (log.Status)
            {
                case RoutineLogStatus.Done: done++; break;
                case RoutineLogStatus.Partial: partial++; break;
                default: skipped++; break;
            }

            if (block.Kind == RoutineItemKind.Study)
            {
                studyActual += log.ActualMinutes ?? log.Status switch
                {
                    RoutineLogStatus.Done => block.PlannedMinutes,
                    RoutineLogStatus.Partial => block.PlannedMinutes / 2,
                    _ => 0,
                };
            }

            if (block.Kind == RoutineItemKind.Meal && log.Status != RoutineLogStatus.Skipped)
            {
                mealsDone++;
            }
        }

        var halfPoints = (done * 2) + partial;
        int? percent = planned.Count == 0 ? null : ((halfPoints * 100) + planned.Count) / (2 * planned.Count);
        var spending = expenseDates.Where(d => d >= from && d <= to).ToHashSet();

        return new AdherenceSummary(
            planned.Count,
            percent,
            done,
            partial,
            skipped,
            planned.Where(b => b.Kind == RoutineItemKind.Study).Sum(b => b.PlannedMinutes),
            studyActual,
            planned.Count(b => b.Kind == RoutineItemKind.Meal),
            mealsDone,
            to.DayNumber - from.DayNumber + 1,
            spending.Count,
            Streak(closeOutDates.ToHashSet(), to),
            Streak(expenseDates.ToHashSet(), to));
    }

    /// <summary>Consecutive days ending at <paramref name="today"/> (or yesterday, if today is not done yet).</summary>
    public static int Streak(IReadOnlySet<DateOnly> days, DateOnly today)
    {
        var d = days.Contains(today) ? today : today.AddDays(-1);
        var n = 0;
        while (days.Contains(d))
        {
            n++;
            d = d.AddDays(-1);
        }

        return n;
    }
}
