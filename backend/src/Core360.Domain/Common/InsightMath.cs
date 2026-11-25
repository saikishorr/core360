namespace Core360.Domain.Common;

/// <summary>Average energy of two groups in tenths of a point (rounded half up), e.g. 32 = 3.2.</summary>
public sealed record EnergyComparison(int ConditionAvgTenths, int ConditionCount, int OtherAvgTenths, int OtherCount)
{
    public const int MinPerGroup = 3;

    /// <summary>Fires with at least 3 data points per group and a gap of at least 0.5 points.</summary>
    public bool Fires => ConditionCount >= MinPerGroup && OtherCount >= MinPerGroup && OtherAvgTenths - ConditionAvgTenths >= 5;
}

public sealed record FoodPaceResult(long ProjectedMinor, bool WillExceed, long RemainingPerDayMinor, int DaysLeft);

public sealed record RecurringCandidate(string MerchantKey, long AmountMinor, int Occurrences, DateOnly LastDate, DateOnly NextDate);

public sealed record SleepDriftResult(int Pairs, int AvgStartDeltaMinutes, int AvgWakeDeltaMinutes)
{
    public bool Fires => Pairs >= 4 && (Math.Abs(AvgStartDeltaMinutes) >= 60 || Math.Abs(AvgWakeDeltaMinutes) >= 60);
}

public sealed record InterruptionPeakResult(int Days, int ProtectedHours, int ProtectedAvgTenths, int OtherAvgTenths, int PeakHour)
{
    /// <summary>At least 3 days and 3 protected hours, ≥ 4 notifications/hour there and ≥ 1.5× the rest of the waking day.</summary>
    public bool Fires => Days >= 3 && ProtectedHours >= 3 && ProtectedAvgTenths >= 40 && ProtectedAvgTenths * 2 >= OtherAvgTenths * 3;
}

/// <summary>
/// Integer maths behind the shift-worker insights. Mirrors <c>mobile/lib/core/domain/insight_math.dart</c> with identical test vectors.
/// </summary>
public static class InsightMath
{
    public static int AvgTenths(IReadOnlyCollection<int> values) =>
        values.Count == 0 ? 0 : (int)(((values.Sum(v => (long)v) * 10) + (values.Count / 2)) / values.Count);

    /// <param name="points">(condition holds, energy level 1–5) per check-in.</param>
    public static EnergyComparison CompareEnergy(IEnumerable<(bool Condition, int Level)> points)
    {
        var list = points.ToList();
        var a = list.Where(p => p.Condition).Select(p => p.Level).ToList();
        var b = list.Where(p => !p.Condition).Select(p => p.Level).ToList();
        return new EnergyComparison(AvgTenths(a), a.Count, AvgTenths(b), b.Count);
    }

    /// <summary>Month-end projection of category spending at the current pace.</summary>
    public static FoodPaceResult FoodPace(long spentMinor, long limitMinor, int dayOfMonth, int daysInMonth)
    {
        var projected = spentMinor * daysInMonth / Math.Max(1, dayOfMonth);
        var daysLeft = daysInMonth - dayOfMonth + 1;
        return new FoodPaceResult(projected, projected > limitMinor, Math.Max(0, limitMinor - spentMinor) / daysLeft, daysLeft);
    }

    /// <summary>
    /// Merchants paid at least 3 times in a row about monthly (25–35 days apart) with amounts within 5 % of the latest.
    /// </summary>
    public static IReadOnlyList<RecurringCandidate> RecurringPayments(IEnumerable<(string MerchantKey, DateOnly Date, long AmountMinor)> payments)
    {
        var list = new List<RecurringCandidate>();
        foreach (var g in payments.GroupBy(p => p.MerchantKey).OrderBy(g => g.Key, StringComparer.Ordinal))
        {
            var items = g.OrderBy(p => p.Date).ToList();
            var last = items[^1];
            var run = 1;
            for (var i = items.Count - 2; i >= 0; i--)
            {
                var gap = items[i + 1].Date.DayNumber - items[i].Date.DayNumber;
                if (gap is < 25 or > 35 || Math.Abs(items[i].AmountMinor - last.AmountMinor) * 20 > last.AmountMinor)
                {
                    break;
                }

                run++;
            }

            if (run >= 3)
            {
                list.Add(new RecurringCandidate(g.Key, last.AmountMinor, run, last.Date, last.Date.AddMonths(1)));
            }
        }

        return list;
    }

    /// <summary>Average signed difference (actual − planned) of sleep start and wake-up, in minutes (rounded toward zero).</summary>
    public static SleepDriftResult SleepDrift(IEnumerable<(DateTime PlannedStart, DateTime PlannedEnd, DateTime ActualStart, DateTime ActualEnd)> pairs)
    {
        var list = pairs.ToList();
        if (list.Count == 0)
        {
            return new SleepDriftResult(0, 0, 0);
        }

        var start = list.Sum(p => (long)(p.ActualStart - p.PlannedStart).TotalMinutes);
        var wake = list.Sum(p => (long)(p.ActualEnd - p.PlannedEnd).TotalMinutes);
        return new SleepDriftResult(list.Count, (int)(start / list.Count), (int)(wake / list.Count));
    }

    /// <param name="days">Per day: 24 notification counts and the local hours that are protected (study or sleep).</param>
    public static InterruptionPeakResult InterruptionPeaks(IEnumerable<(int[] Counts, IReadOnlySet<int> ProtectedHours)> days)
    {
        long protectedSum = 0, otherSum = 0;
        int protectedHours = 0, otherHours = 0, n = 0;
        var perHour = new long[24];
        foreach (var (counts, hours) in days)
        {
            n++;
            for (var h = 0; h < 24; h++)
            {
                if (hours.Contains(h))
                {
                    protectedSum += counts[h];
                    protectedHours++;
                    perHour[h] += counts[h];
                }
                else if (h is >= 7 and < 23)
                {
                    otherSum += counts[h];
                    otherHours++;
                }
            }
        }

        static int Tenths(long sum, int count) => count == 0 ? 0 : (int)(((sum * 10) + (count / 2)) / count);
        var peak = 0;
        for (var h = 1; h < 24; h++)
        {
            if (perHour[h] > perHour[peak])
            {
                peak = h;
            }
        }

        return new InterruptionPeakResult(n, protectedHours, Tenths(protectedSum, protectedHours), Tenths(otherSum, otherHours), peak);
    }

    /// <summary>Merchant key shared with payment drafts: lower-case, VPA domain removed, first word of 2+ characters.</summary>
    public static string? MerchantKey(string? merchant)
    {
        if (string.IsNullOrWhiteSpace(merchant))
        {
            return null;
        }

        var baseName = merchant.ToLowerInvariant().Split('@')[0];
        var cleaned = new string(baseName.Select(ch => char.IsAsciiLetterOrDigit(ch) || ch == ' ' ? ch : ' ').ToArray()).Trim();
        return cleaned.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault(w => w.Length >= 2);
    }
}
