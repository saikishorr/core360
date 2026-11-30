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
