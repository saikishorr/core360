using Core360.Domain.DevDesk;

namespace Core360.Domain.Common;

public enum RenewalState { Ok, DueSoon, Overdue }

/// <summary>Renewal and backup maths. Mirrors <c>mobile/lib/core/domain/infra.dart</c> – keep the vectors identical.</summary>
public static class InfraMath
{
    /// <summary>Days until renewal/expiry; due soon within the reminder window (inclusive), overdue once the date has passed.</summary>
    public static (int DaysLeft, RenewalState State) Renewal(DateOnly renewalDate, int reminderDaysBefore, DateOnly today)
    {
        var days = renewalDate.DayNumber - today.DayNumber;
        return (days, days < 0 ? RenewalState.Overdue : days <= Math.Max(0, reminderDaysBefore) ? RenewalState.DueSoon : RenewalState.Ok);
    }

    /// <summary>Next backup due date after the last success (month-end clamped for monthly); null when none ran yet.</summary>
    public static DateOnly? NextBackupDue(DateOnly? lastSucceeded, BackupFrequency frequency) => lastSucceeded switch
    {
        null => null,
        { } d => frequency switch
        {
            BackupFrequency.Daily => d.AddDays(1),
            BackupFrequency.Weekly => d.AddDays(7),
            _ => d.AddMonths(1),
        },
    };

    /// <summary>A backup is overdue when it never ran or its next due date is before today (one day of grace).</summary>
    public static bool BackupOverdue(DateOnly? lastSucceeded, BackupFrequency frequency, DateOnly today) =>
        NextBackupDue(lastSucceeded, frequency) is not { } due || due < today;

    /// <summary>The next renewal after <paramref name="date"/> for a cycle (null for one-time items).</summary>
    public static DateOnly? NextRenewal(DateOnly date, RenewalCycle cycle) => cycle switch
    {
        RenewalCycle.Monthly => date.AddMonths(1),
        RenewalCycle.Quarterly => date.AddMonths(3),
        RenewalCycle.Yearly => date.AddYears(1),
        RenewalCycle.TwoYears => date.AddYears(2),
        RenewalCycle.ThreeYears => date.AddYears(3),
        _ => null,
    };

    /// <summary>Cost per month in minor units for comparisons (rounded down); null without a cost or for one-time items.</summary>
    public static long? MonthlyCostMinor(long? costMinor, RenewalCycle? cycle) => (costMinor, cycle) switch
    {
        (null, _) or (_, null) or (_, RenewalCycle.OneTime) => null,
        ({ } c, RenewalCycle.Monthly) => c,
        ({ } c, RenewalCycle.Quarterly) => c / 3,
        ({ } c, RenewalCycle.Yearly) => c / 12,
        ({ } c, RenewalCycle.TwoYears) => c / 24,
        ({ } c, _) => c / 36,
    };
}
