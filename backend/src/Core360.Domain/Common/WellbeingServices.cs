namespace Core360.Domain.Common;

/// <param name="RatePerWeek">Least-squares slope over the window in kg/week, rounded to 0.01 (negative = losing).</param>
/// <param name="ProjectedDate">Date the target is reached at the current rate; null when moving away from it or flat.</param>
public sealed record WeightTrendResult(decimal Current, decimal RatePerWeek, int SpanDays, decimal? Target, bool Reached, DateOnly? ProjectedDate);

/// <summary>Weight goal maths. Mirrors <c>mobile/lib/core/domain/wellbeing.dart</c> (WeightTrend) – same test vectors.</summary>
public static class WeightTrend
{
    public const int WindowDays = 28;

    /// <summary>Null when fewer than two readings at least 7 days apart exist in the last 4 weeks.</summary>
    public static WeightTrendResult? Compute(IEnumerable<(DateOnly Date, decimal Kg)> readings, DateOnly today, decimal? target)
    {
        var from = today.AddDays(-(WindowDays - 1));
        var points = readings.Where(r => r.Date >= from && r.Date <= today).OrderBy(r => r.Date).ToList();
        if (points.Count < 2 || points[^1].Date.DayNumber - points[0].Date.DayNumber < 7)
        {
            return null;
        }

        var xs = points.Select(p => (decimal)(p.Date.DayNumber - from.DayNumber)).ToList();
        var mx = xs.Average();
        var my = points.Average(p => p.Kg);
        var num = 0m;
        var den = 0m;
        for (var i = 0; i < points.Count; i++)
        {
            num += (xs[i] - mx) * (points[i].Kg - my);
            den += (xs[i] - mx) * (xs[i] - mx);
        }

        var rate = decimal.Round(num / den * 7m, 2, MidpointRounding.AwayFromZero);
        var current = points[^1].Kg;
        var span = points[^1].Date.DayNumber - points[0].Date.DayNumber;
        if (target is not { } t)
        {
            return new WeightTrendResult(current, rate, span, null, false, null);
        }

        // Goal direction comes from the first reading in the window: a target below it means losing weight.
        var losing = t < points[0].Kg;
        var reached = losing ? current <= t : current >= t;
        DateOnly? projected = null;
        if (!reached && (losing ? rate < 0 : rate > 0))
        {
            projected = today.AddDays((int)Math.Ceiling(Math.Abs(t - current) * 7m / Math.Abs(rate)));
        }

        return new WeightTrendResult(current, rate, span, target, reached, projected);
    }
}
