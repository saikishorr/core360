namespace Core360.Domain.Common;

/// <summary>Dates of personal events. Mirrors <c>upcomingLifeEvents</c> in mobile/lib/core/domain/timeline.dart.</summary>
public static class LifeDates
{
    /// <summary>The next occurrence on or after <paramref name="today"/>. 29 February is kept on 28 February in other years.</summary>
    public static DateOnly? Next(DateOnly first, bool repeatsYearly, DateOnly today)
    {
        if (!repeatsYearly || first >= today)
        {
            return first >= today ? first : null;
        }

        var on = In(today.Year);
        return on >= today ? on : In(today.Year + 1);

        DateOnly In(int year) => new(year, first.Month, Math.Min(first.Day, DateTime.DaysInMonth(year, first.Month)));
    }
}
