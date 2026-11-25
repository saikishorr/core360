using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <param name="DebtMinutes">max(0, Σ(target − slept)) over the logged days of the window. Oversleep repays debt.</param>
/// <param name="LoggedDays">Wake-up dates in the window with at least one confirmed sleep entry.</param>
public sealed record SleepDebtResult(int TargetMinutes, int DebtMinutes, int LoggedDays, int SleptMinutes, int WindowDays);

/// <summary>
/// Rolling 7-day sleep debt from confirmed sleep entries. Mirrors <c>mobile/lib/core/domain/forecast.dart</c>
/// (SleepDebt) – same test vectors. Entries are keyed by their wake-up date, so a sleep that crosses midnight counts
/// once, on the day you woke up; several entries on one date (naps) add up. Days without an entry are unknown, not zero.
/// </summary>
public static class SleepDebt
{
    public const int WindowDays = 7;

    public static SleepDebtResult Compute(IEnumerable<(DateOnly WakeDate, int Minutes)> sleeps, DateOnly today, int targetMinutes)
    {
        var from = today.AddDays(-(WindowDays - 1));
        var byDay = sleeps.Where(s => s.WakeDate >= from && s.WakeDate <= today && s.Minutes > 0)
            .GroupBy(s => s.WakeDate).Select(g => g.Sum(s => s.Minutes)).ToList();
        var slept = byDay.Sum();
        var balance = byDay.Sum(m => targetMinutes - m);
        return new SleepDebtResult(targetMinutes, Math.Max(0, balance), byDay.Count, slept, WindowDays);
    }
}

public enum ForecastLevel { Low, Medium, High }

/// <param name="Key">lastSleep · sleepDebt · awake · recovery · history.</param>
/// <param name="Points">Signed contribution to the score (0 = shown for transparency, no effect).</param>
public sealed record ForecastReason(string Key, int Points, string Text);

public sealed record ForecastResult(ForecastLevel Level, int Score, IReadOnlyList<ForecastReason> Reasons);

/// <param name="SimilarAverageTenths">Average past energy level ×10 (rounded half up) after similar sleep; null without history.</param>
public sealed record ForecastInput(
    int SleepTargetMinutes,
    int? LastSleepMinutes,
    int DebtMinutes,
    int LoggedDays,
    int? AwakeAtShiftEndMinutes,
    int? RecoveryGapMinutes,
    int SimilarCount,
    int? SimilarAverageTenths);

/// <summary>
/// Transparent, rule-based pre-shift energy forecast (personal tracking, not a health assessment). Every rule that is
/// evaluated is returned with its points and numbers. Mirrors <c>forecast.dart</c> (EnergyForecast) – same vectors.
/// </summary>
public static class EnergyForecast
{
    public const int MinHistory = 3;

    public static ForecastResult Evaluate(ForecastInput i)
    {
        var reasons = new List<ForecastReason>();
        var target = i.SleepTargetMinutes;

        if (i.LastSleepMinutes is { } last)
        {
            var points = last >= target - 30 ? 1 : last < target - 180 ? -2 : last < target - 60 ? -1 : 0;
            reasons.Add(new("lastSleep", points, $"Last sleep {Hm(last)} vs your {Hm(target)} target"));
        }
        else
        {
            reasons.Add(new("lastSleep", 0, "No confirmed sleep before this shift"));
        }

        if (i.LoggedDays >= 3)
        {
            var points = i.DebtMinutes < 60 ? 1 : i.DebtMinutes >= 300 ? -2 : i.DebtMinutes >= 120 ? -1 : 0;
            reasons.Add(new("sleepDebt", points, $"7-day sleep debt {Hm(i.DebtMinutes)} ({i.LoggedDays} of 7 days logged)"));
        }
        else
        {
            reasons.Add(new("sleepDebt", 0, $"Sleep logged on only {i.LoggedDays} of the last 7 days"));
        }

        if (i.AwakeAtShiftEndMinutes is { } awake)
        {
            var points = awake > 1080 ? -2 : awake > 840 ? -1 : 0;
            reasons.Add(new("awake", points, $"About {Hm(awake)} awake by the end of the shift"));
        }

        if (i.RecoveryGapMinutes is { } gap)
        {
            var points = gap < 480 ? -2 : gap < 660 ? -1 : 0;
            reasons.Add(new("recovery", points, $"{Hm(gap)} since your previous shift ended"));
        }

        if (i.SimilarCount >= MinHistory && i.SimilarAverageTenths is { } avg)
        {
            var points = avg <= 24 ? -1 : avg >= 36 ? 1 : 0;
            reasons.Add(new("history", points, $"Your {i.SimilarCount} check-ins after similar sleep averaged {avg / 10}.{avg % 10}/5"));
        }
        else if (i.SimilarCount > 0)
        {
            reasons.Add(new("history", 0, $"Only {i.SimilarCount} check-in(s) after similar sleep so far"));
        }

        var score = reasons.Sum(r => r.Points);
        var level = score >= 1 ? ForecastLevel.High : score <= -2 ? ForecastLevel.Low : ForecastLevel.Medium;
        return new ForecastResult(level, score, reasons);
    }

    /// <summary>Sleep band used to find "similar" past nights: under 5 h, 5–7 h, 7 h or more.</summary>
    public static int SleepBand(int minutes) => minutes < 300 ? 0 : minutes < 420 ? 1 : 2;

    /// <summary>Past check-ins after a night in the same band as <paramref name="lastSleepMinutes"/>: count and average ×10.</summary>
    public static (int Count, int? AverageTenths) Similar(IEnumerable<(int SleepMinutes, int Level)> history, int? lastSleepMinutes)
    {
        if (lastSleepMinutes is not { } last)
        {
            return (0, null);
        }

        var band = SleepBand(last);
        var levels = history.Where(h => SleepBand(h.SleepMinutes) == band).Select(h => h.Level).ToList();
        if (levels.Count == 0)
        {
            return (0, null);
        }

        // Average ×10 rounded half up, in integers so both platforms agree.
        return (levels.Count, (levels.Sum() * 20 + levels.Count) / (2 * levels.Count));
    }

    /// <summary>
    /// Builds the forecast for <paramref name="shift"/> from records. Last sleep = latest confirmed sleep that ended before
    /// the shift (within 30 h); previous shift = latest scheduled/worked shift that ended before it (within 48 h); history
    /// pairs each past check-in with the sleep that ended up to 20 h before it.
    /// </summary>
    public static ForecastResult ForShift(
        WorkShift shift,
        IEnumerable<WorkShift> shifts,
        IEnumerable<HealthRecord> health,
        IEnumerable<EnergyCheckIn> checkIns,
        int sleepTargetMinutes,
        DateOnly today)
    {
        var sleeps = health.Where(h => !h.IsDeleted && h.Metric == HealthMetric.Sleep).ToList();
        var debt = SleepDebt.Compute(sleeps.Select(s => (s.Date, Minutes(s))), today, sleepTargetMinutes);
        var timed = sleeps.Where(s => s.EndUtc is not null).OrderBy(s => s.EndUtc).ToList();

        HealthRecord? LastBefore(DateTime at, int maxHours) =>
            timed.LastOrDefault(s => s.EndUtc!.Value <= at && (at - s.EndUtc.Value).TotalHours <= maxHours);

        var last = LastBefore(shift.StartUtc, 30);
        int? awake = last is null ? null : (int)(shift.EndUtc - last.EndUtc!.Value).TotalMinutes;

        var previous = shifts.Where(s => !s.IsDeleted && s.Id != shift.Id && s.Status is ShiftStatus.Scheduled or ShiftStatus.Worked
                                         && s.EndUtc <= shift.StartUtc && (shift.StartUtc - s.EndUtc).TotalHours <= 48)
            .OrderBy(s => s.EndUtc).LastOrDefault();
        int? gap = previous is null ? null : (int)(shift.StartUtc - previous.EndUtc).TotalMinutes;

        var history = new List<(int, int)>();
        foreach (var c in checkIns.Where(c => !c.IsDeleted && c.AtUtc < shift.StartUtc))
        {
            if (LastBefore(c.AtUtc, 20) is { } s)
            {
                history.Add((Minutes(s), c.Level));
            }
        }

        var (count, avg) = Similar(history, last is null ? null : Minutes(last));
        return Evaluate(new ForecastInput(sleepTargetMinutes, last is null ? null : Minutes(last), debt.DebtMinutes, debt.LoggedDays, awake, gap, count, avg));
    }

    private static int Minutes(HealthRecord r) => (int)Math.Round(r.Value, MidpointRounding.AwayFromZero);

    /// <summary>"7h 30m" / "7h" / "45m" – identical on the device.</summary>
    public static string Hm(int minutes)
    {
        var h = minutes / 60;
        var m = minutes % 60;
        return h == 0 ? $"{m}m" : m == 0 ? $"{h}h" : $"{h}h {m}m";
    }
}
