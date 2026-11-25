using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/insights_shiftwork_test.dart.</summary>
public class InsightMathTests
{
    [Fact]
    public void Energy_groups_are_averaged_in_tenths_rounded_half_up()
    {
        var c = InsightMath.CompareEnergy([(true, 2), (true, 3), (true, 2), (false, 4), (false, 4), (false, 3), (false, 5)]);
        Assert.Equal((23, 3, 40, 4), (c.ConditionAvgTenths, c.ConditionCount, c.OtherAvgTenths, c.OtherCount));
        Assert.True(c.Fires);
        Assert.Equal(15, InsightMath.AvgTenths([1, 2]));
        Assert.False(InsightMath.CompareEnergy([(true, 1), (true, 1), (false, 5), (false, 5), (false, 5)]).Fires); // too few points
    }

    [Fact]
    public void Food_pace_projects_month_end_spending()
    {
        var r = InsightMath.FoodPace(6_000_00, 10_000_00, 12, 30);
        Assert.Equal(15_000_00, r.ProjectedMinor);
        Assert.True(r.WillExceed);
        Assert.Equal(19, r.DaysLeft);
        Assert.Equal(21_052, r.RemainingPerDayMinor);
        Assert.False(InsightMath.FoodPace(3_000_00, 10_000_00, 15, 30).WillExceed);
    }

    [Fact]
    public void Recurring_monthly_payments_become_subscription_candidates()
    {
        var c = InsightMath.RecurringPayments([
            ("netflix", new DateOnly(2026, 1, 5), 649_00), ("netflix", new DateOnly(2026, 2, 5), 649_00), ("netflix", new DateOnly(2026, 3, 5), 649_00),
            ("swiggy", new DateOnly(2026, 3, 1), 300_00), ("swiggy", new DateOnly(2026, 3, 4), 300_00), ("swiggy", new DateOnly(2026, 3, 14), 300_00),
            ("jio", new DateOnly(2025, 12, 1), 299_00), ("jio", new DateOnly(2026, 1, 1), 299_00), ("jio", new DateOnly(2026, 1, 31), 319_00),
        ]);
        var only = Assert.Single(c);
        Assert.Equal(("netflix", 649_00L, 3, new DateOnly(2026, 4, 5)), (only.MerchantKey, only.AmountMinor, only.Occurrences, only.NextDate));
    }

    [Fact]
    public void Sleep_drift_and_interruption_peaks()
    {
        DateTime T(int d, int h, int m = 0) => new(2026, 3, d, h, m, 0, DateTimeKind.Utc);
        var drift = InsightMath.SleepDrift([
            (T(1, 23), T(2, 7), T(2, 0, 30), T(2, 7, 45)),
            (T(2, 23), T(3, 7), T(3, 0), T(3, 7, 30)),
            (T(3, 23), T(4, 7), T(4, 1, 10), T(4, 8)),
            (T(4, 23), T(5, 7), T(4, 23, 30), T(5, 7, 15)),
        ]);
        Assert.Equal((4, 77, 37), (drift.Pairs, drift.AvgStartDeltaMinutes, drift.AvgWakeDeltaMinutes));
        Assert.True(drift.Fires);

        int[] Day()
        {
            var c = new int[24];
            for (var h = 7; h < 23; h++) c[h] = 2;
            c[14] = 8; c[15] = 6; c[0] = 1; c[1] = 1;
            return c;
        }

        IReadOnlySet<int> hours = new HashSet<int> { 14, 15, 0, 1 };
        var p = InsightMath.InterruptionPeaks([(Day(), hours), (Day(), hours), (Day(), hours)]);
        Assert.Equal((3, 12, 40, 20, 14), (p.Days, p.ProtectedHours, p.ProtectedAvgTenths, p.OtherAvgTenths, p.PeakHour));
        Assert.True(p.Fires);
        Assert.Equal("swiggy", InsightMath.MerchantKey("Swiggy@ICICI"));
        Assert.Equal("acme", InsightMath.MerchantKey("acme.payroll@hdfcbank"));
    }
}
