using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

public static class TimeZoneHelper
{
    public const string DefaultTimeZone = "Asia/Kolkata";

    /// <summary>Resolves IANA ids on every platform (.NET 6+ handles IANA/Windows conversion via ICU).</summary>
    public static TimeZoneInfo Resolve(string? timeZoneId)
    {
        try
        {
            return TimeZoneInfo.FindSystemTimeZoneById(string.IsNullOrWhiteSpace(timeZoneId) ? DefaultTimeZone : timeZoneId);
        }
        catch (TimeZoneNotFoundException)
        {
            return TimeZoneInfo.FindSystemTimeZoneById(DefaultTimeZone);
        }
    }

    public static DateTime LocalToUtc(DateOnly date, TimeOnly time, TimeZoneInfo zone) =>
        TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(date.ToDateTime(time), DateTimeKind.Unspecified), zone);

    /// <summary>A wall-clock time that is skipped when the clocks go forward becomes the same time after the change (02:30 to 03:30).</summary>
    public static DateTime LocalToUtc(DateTime local, TimeZoneInfo zone)
    {
        local = DateTime.SpecifyKind(local, DateTimeKind.Unspecified);
        return TimeZoneInfo.ConvertTimeToUtc(zone.IsInvalidTime(local) ? local.AddHours(1) : local, zone);
    }

    public static DateTime UtcToLocal(DateTime utc, TimeZoneInfo zone) =>
        TimeZoneInfo.ConvertTimeFromUtc(DateTime.SpecifyKind(utc, DateTimeKind.Utc), zone);

    public static DateOnly LocalDate(DateTime utc, TimeZoneInfo zone) => DateOnly.FromDateTime(UtcToLocal(utc, zone));
}

public static class ShiftCalculator
{
    /// <summary>
    /// Builds the UTC interval for a shift that starts on <paramref name="shiftDate"/> (local). When the end time is
    /// not after the start time the shift ends on the following local date (overnight shift).
    /// </summary>
    public static (DateTime StartUtc, DateTime EndUtc) ToUtcInterval(DateOnly shiftDate, TimeOnly start, TimeOnly end, TimeZoneInfo zone)
    {
        var endDate = end <= start ? shiftDate.AddDays(1) : shiftDate;
        return (TimeZoneHelper.LocalToUtc(shiftDate, start, zone), TimeZoneHelper.LocalToUtc(endDate, end, zone));
    }

    /// <summary>Net worked minutes excluding breaks, including overtime.</summary>
    public static int WorkedMinutes(WorkShift shift)
    {
        if (shift.Status is ShiftStatus.Leave or ShiftStatus.Holiday or ShiftStatus.Off or ShiftStatus.Cancelled)
        {
            return 0;
        }

        var minutes = (int)(shift.EndUtc - shift.StartUtc).TotalMinutes - shift.BreakMinutes + shift.OvertimeMinutes;
        return Math.Max(0, minutes);
    }

    /// <summary>Minutes of the shift that fall inside a given local date, for splitting overnight shifts across days.</summary>
    public static int MinutesOnLocalDate(WorkShift shift, DateOnly localDate, TimeZoneInfo zone)
    {
        var dayStart = TimeZoneHelper.LocalToUtc(localDate, TimeOnly.MinValue, zone);
        var dayEnd = TimeZoneHelper.LocalToUtc(localDate.AddDays(1), TimeOnly.MinValue, zone);
        var start = shift.StartUtc > dayStart ? shift.StartUtc : dayStart;
        var end = shift.EndUtc < dayEnd ? shift.EndUtc : dayEnd;
        return end > start ? (int)(end - start).TotalMinutes : 0;
    }
}

public static class BalanceCalculator
{
    /// <summary>
    /// Signed effect of a transaction on <paramref name="accountId"/>. Transfers debit the source and credit the
    /// destination so they net to zero across the user's accounts and never count as income or expense.
    /// </summary>
    public static long EffectOn(Transaction tx, Guid accountId)
    {
        if (tx.IsDeleted)
        {
            return 0;
        }

        return tx.TransactionType switch
        {
            TransactionType.Income when tx.AccountId == accountId => tx.AmountMinor,
            TransactionType.Expense when tx.AccountId == accountId => -tx.AmountMinor,
            TransactionType.Adjustment or TransactionType.Investment when tx.AccountId == accountId => tx.AmountMinor,
            TransactionType.Transfer when tx.AccountId == accountId => -tx.AmountMinor,
            TransactionType.Transfer when tx.ToAccountId == accountId => tx.AmountMinor,
            _ => 0,
        };
    }

    public static long Balance(FinancialAccount account, IEnumerable<Transaction> transactions) =>
        account.OpeningBalanceMinor + transactions.Where(t => t.Status != TransactionStatus.Expected).Sum(t => EffectOn(t, account.Id));
}

public sealed record EmiInstallment(int Number, DateOnly DueDate, long EmiMinor, long PrincipalMinor, long InterestMinor, long ClosingBalanceMinor);

public static class EmiCalculator
{
    /// <summary>Standard reducing-balance EMI, computed in decimal and rounded to minor units.</summary>
    public static long MonthlyEmi(long principalMinor, int annualRateBps, int tenureMonths)
    {
        if (tenureMonths <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(tenureMonths));
        }

        if (annualRateBps == 0)
        {
            return (long)Math.Ceiling(principalMinor / (decimal)tenureMonths);
        }

        var r = annualRateBps / 10000m / 12m;
        var pow = 1m;
        for (var i = 0; i < tenureMonths; i++)
        {
            pow *= 1 + r;
        }

        var emi = principalMinor * r * pow / (pow - 1);
        return (long)decimal.Round(emi, 0, MidpointRounding.AwayFromZero);
    }

    public static IReadOnlyList<EmiInstallment> Schedule(long principalMinor, int annualRateBps, int tenureMonths, DateOnly firstDueDate)
    {
        var emi = MonthlyEmi(principalMinor, annualRateBps, tenureMonths);
        var r = annualRateBps / 10000m / 12m;
        var balance = principalMinor;
        var list = new List<EmiInstallment>(tenureMonths);
        for (var n = 1; n <= tenureMonths && balance > 0; n++)
        {
            var interest = (long)decimal.Round(balance * r, 0, MidpointRounding.AwayFromZero);
            var principal = n == tenureMonths ? balance : Math.Min(balance, emi - interest);
            var payment = principal + interest;
            balance -= principal;
            list.Add(new EmiInstallment(n, firstDueDate.AddMonths(n - 1), payment, principal, interest, balance));
        }

        return list;
    }
}

public static class HabitCalculator
{
    /// <summary>Consecutive scheduled days (ending today or yesterday) on which the daily target was met.</summary>
    public static int CurrentDailyStreak(Habit habit, IEnumerable<HabitLog> logs, DateOnly today)
    {
        var counts = logs.Where(l => !l.IsDeleted).GroupBy(l => l.Date).ToDictionary(g => g.Key, g => g.Sum(l => l.Count));
        var streak = 0;
        var day = today;

        // Today not yet completed does not break the streak.
        if (!Met(day))
        {
            day = day.AddDays(-1);
        }

        while (day >= habit.StartDate)
        {
            if (!IsScheduled(habit, day))
            {
                day = day.AddDays(-1);
                continue;
            }

            if (!Met(day))
            {
                break;
            }

            streak++;
            day = day.AddDays(-1);
        }

        return streak;

        bool Met(DateOnly d) => counts.TryGetValue(d, out var c) && c >= habit.TargetCount;
    }

    public static bool IsScheduled(Habit habit, DateOnly day)
    {
        if (habit.DaysOfWeekMask == 0)
        {
            return true;
        }

        var isoIndex = ((int)day.DayOfWeek + 6) % 7; // Monday = 0
        return (habit.DaysOfWeekMask & (1 << isoIndex)) != 0;
    }
}

public static class RecurrenceCalculator
{
    public static DateOnly Next(DateOnly from, RecurrenceFrequency frequency, int interval)
    {
        interval = Math.Max(1, interval);
        return frequency switch
        {
            RecurrenceFrequency.Daily => from.AddDays(interval),
            RecurrenceFrequency.Weekly => from.AddDays(7 * interval),
            RecurrenceFrequency.Monthly => from.AddMonths(interval),
            RecurrenceFrequency.Quarterly => from.AddMonths(3 * interval),
            RecurrenceFrequency.Yearly => from.AddYears(interval),
            _ => throw new ArgumentOutOfRangeException(nameof(frequency)),
        };
    }

    /// <summary>Normalised monthly cost of a subscription in minor units.</summary>
    public static long MonthlyCost(long amountMinor, BillingCycle cycle) => cycle switch
    {
        BillingCycle.Weekly => (long)decimal.Round(amountMinor * 52m / 12m, 0, MidpointRounding.AwayFromZero),
        BillingCycle.Monthly => amountMinor,
        BillingCycle.Quarterly => (long)decimal.Round(amountMinor / 3m, 0, MidpointRounding.AwayFromZero),
        BillingCycle.HalfYearly => (long)decimal.Round(amountMinor / 6m, 0, MidpointRounding.AwayFromZero),
        BillingCycle.Yearly => (long)decimal.Round(amountMinor / 12m, 0, MidpointRounding.AwayFromZero),
        _ => amountMinor,
    };

    public static DateOnly NextRenewal(DateOnly current, BillingCycle cycle) => cycle switch
    {
        BillingCycle.Weekly => current.AddDays(7),
        BillingCycle.Monthly => current.AddMonths(1),
        BillingCycle.Quarterly => current.AddMonths(3),
        BillingCycle.HalfYearly => current.AddMonths(6),
        BillingCycle.Yearly => current.AddYears(1),
        _ => current.AddMonths(1),
    };
}

/// <summary>How much must be put aside to reach a savings target before a date (the target date itself is excluded).</summary>
public sealed record SavingsPace(int DaysLeft, long PerDayMinor, long PerWeekMinor, long PerMonthMinor);

public static class SavingsPlanCalculator
{
    /// <summary>Null when nothing remains to be saved or no days are left. Amounts are rounded up so the target is never missed.</summary>
    public static SavingsPace? Pace(long remainingMinor, DateOnly today, DateOnly targetDate)
    {
        var days = targetDate.DayNumber - today.DayNumber;
        if (remainingMinor <= 0 || days <= 0) return null;
        static long CeilDiv(long a, long b) => (a + b - 1) / b;
        return new SavingsPace(
            days,
            CeilDiv(remainingMinor, days),
            Math.Min(remainingMinor, CeilDiv(remainingMinor * 7, days)),
            Math.Min(remainingMinor, CeilDiv(remainingMinor * 365, days * 12L)));
    }
}

/// <summary>Shared with mobile calculators.dart. Weekly/monthly habits can progress on any allowed weekday.</summary>
public static class WorkoutHabitRules
{
    public static Guid LogId(Guid habitId, DateOnly date) => DeterministicId.Create($"core360:habit-log:{habitId}:{date:yyyy-MM-dd}");
    public static bool Eligible(Habit habit, DateOnly day, decimal minutes) =>
        !habit.IsDeleted && !habit.IsArchived && habit.AutoCompleteSource == HabitAutoCompleteSource.Workout
        && day >= habit.StartDate && HabitCalculator.IsScheduled(habit, day) && minutes >= habit.AutoCompleteMinMinutes;
}


/// <summary>Deterministic ShiftSync maths, mirrored in mobile calculators.dart. All intervals are half-open UTC.</summary>
public static class ShiftSyncCalculator
{
    public static int PlanningEnergy(int? energy, int? sleepMinutes, int sleepTarget, int workMinutes)
    {
        var level = energy ?? 3;
        if (sleepMinutes is { } sleep && sleep < sleepTarget - 120) level--;
        if (workMinutes > 600) level--;
        return Math.Clamp(level, 1, 5);
    }

    public static (DateTime? PickupUtc, DateTime? ReturnUtc) CabTimes(ShiftTemplate template, DateOnly date, DateTime shiftEnd, TimeZoneInfo zone)
    {
        DateTime? pickup = template.CabPickupTime is { } p ? TimeZoneHelper.LocalToUtc(date, p, zone) : null;
        var endDate = TimeZoneHelper.LocalDate(shiftEnd, zone);
        DateTime? home = template.CabReturnTime is { } r ? TimeZoneHelper.LocalToUtc(endDate, r, zone) : null;
        if (home < shiftEnd) home = TimeZoneHelper.LocalToUtc(endDate.AddDays(1), template.CabReturnTime!.Value, zone);
        return (pickup, home);
    }

    // Planning heuristic, not a health assessment. Unknown inputs yield an incomplete score.
    public static int? CapacityScore(int? sleepMinutes, int sleepTarget, int? energy, int freeMinutes, int workMinutes) =>
        sleepMinutes is null || energy is null || sleepTarget <= 0 ? null :
        Math.Clamp(Math.Min(40, sleepMinutes.Value * 40 / sleepTarget) + energy.Value * 8 + Math.Min(20, Math.Max(0, freeMinutes) / 12) - Math.Max(0, workMinutes - 480) / 30, 0, 100);
    public static DateTime Reminder(DateTime pickup, int lead) => pickup.AddMinutes(-lead);
    public static int CountdownSeconds(DateTime pickup, DateTime now) => Math.Max(0, (int)Math.Ceiling((pickup - now).TotalSeconds));
    public static bool Overlaps(DateTime a, DateTime b, DateTime c, DateTime d) => a < d && c < b;

    public static IReadOnlyList<string> CabConflicts(WorkShift s)
    {
        if (!RoutinePlanner.IsActiveShift(s) || s.CabCancelled) return [];
        var warnings = new List<string>();
        if (s.CabPickupUtc is { } pickup && pickup.AddMinutes(s.TravelMinutes) > s.StartUtc)
            warnings.Add("Scheduled cab travel arrives after the shift starts");
        if (s.CabReturnUtc is { } home && home.AddMinutes(-s.TravelMinutes) < s.EndUtc.AddMinutes(s.OvertimeMinutes))
            warnings.Add("Return travel starts before work and overtime finish");
        return warnings;
    }
    public static IReadOnlyList<ScheduleBlock> Protected(WorkShift s)
    {
        if (!RoutinePlanner.IsActiveShift(s)) return [];
        var blocks = new List<ScheduleBlock> { new("shift", "Work shift", s.StartUtc, s.EndUtc.AddMinutes(s.OvertimeMinutes)) };
        if (!s.CabCancelled && s.CabPickupUtc is { } pickup)
        {
            if (s.PreparationMinutes > 0) blocks.Add(new("preparation", "Preparation", pickup.AddMinutes(-s.PreparationMinutes), pickup));
            blocks.Add(new("outbound", "Scheduled cab / travel", pickup, pickup.AddMinutes(Math.Max(1, s.TravelMinutes))));
        }
        if (!s.CabCancelled && s.CabReturnUtc is { } home)
            blocks.Add(new("return", "Return travel", home.AddMinutes(-Math.Max(1, s.TravelMinutes)), home));
        return blocks;
    }

    public static ScheduleResult Plan(DateTime start, DateTime end, IEnumerable<ScheduleBlock> protectedBlocks,
        IEnumerable<ScheduleRequest> requests, int bufferMinutes = 10, int? energy = null)
    {
        var blocks = protectedBlocks.OrderBy(b => b.StartUtc).ThenBy(b => b.Id, StringComparer.Ordinal).ToList();
        var conflicts = new List<string>();
        for (var i = 0; i < blocks.Count; i++)
            for (var j = i + 1; j < blocks.Count && blocks[j].StartUtc < blocks[i].EndUtc; j++)
                if (Overlaps(blocks[i].StartUtc, blocks[i].EndUtc, blocks[j].StartUtc, blocks[j].EndUtc))
                    conflicts.Add($"{blocks[i].Title} overlaps {blocks[j].Title}");
        var unscheduled = new List<string>();
        foreach (var r in requests.OrderByDescending(r => r.Priority).ThenBy(r => r.DeadlineUtc ?? DateTime.MaxValue).ThenBy(r => r.Id, StringComparer.Ordinal))
        {
            var at = start;
            var limit = r.DeadlineUtc is { } due && due < end ? due : end;
            if (r.MinEnergy > (energy ?? 3) || r.DurationMinutes <= 0) { unscheduled.Add(r.Id); continue; }
            foreach (var b in blocks.OrderBy(b => b.StartUtc))
            {
                if (b.EndUtc <= at) continue;
                if (at.AddMinutes(r.DurationMinutes + bufferMinutes) <= b.StartUtc) break;
                at = b.EndUtc.AddMinutes(bufferMinutes);
            }
            if (at.AddMinutes(r.DurationMinutes) > limit) { unscheduled.Add(r.Id); continue; }
            blocks.Add(new(r.Id, r.Title, at, at.AddMinutes(r.DurationMinutes)));
        }
        return new(blocks.OrderBy(b => b.StartUtc).ThenBy(b => b.Id, StringComparer.Ordinal).ToList(), conflicts, unscheduled);
    }
}
public sealed record ScheduleBlock(string Id, string Title, DateTime StartUtc, DateTime EndUtc);
public sealed record ScheduleRequest(string Id, string Title, int DurationMinutes, int Priority, DateTime? DeadlineUtc = null, int MinEnergy = 1);
public sealed record ScheduleResult(IReadOnlyList<ScheduleBlock> Blocks, IReadOnlyList<string> Conflicts, IReadOnlyList<string> Unscheduled);
