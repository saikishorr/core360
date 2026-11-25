using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/forecast_test.dart.</summary>
public class ForecastTests
{
    private static readonly (DateOnly, int)[] Sleeps =
    [
        (new(2026, 3, 10), 450), // 23:30 → 07:00: crosses midnight, counted once on the wake-up date
        (new(2026, 3, 11), 300),
        (new(2026, 3, 11), 60), // nap on the same wake-up date adds up
        (new(2026, 3, 12), 540),
        (new(2026, 3, 5), 100), // outside the 7-day window
    ];

    [Fact]
    public void Sleep_debt_sums_by_wake_date_and_lets_oversleep_repay()
    {
        var r = SleepDebt.Compute(Sleeps, new DateOnly(2026, 3, 12), 480);
        Assert.Equal(90, r.DebtMinutes); // 30 + 120 − 60
        Assert.Equal(3, r.LoggedDays);
        Assert.Equal(1350, r.SleptMinutes);
    }

    [Fact]
    public void Sleep_debt_treats_missing_days_as_unknown()
    {
        var later = SleepDebt.Compute(Sleeps, new DateOnly(2026, 3, 16), 480);
        Assert.Equal((90, 3), (later.DebtMinutes, later.LoggedDays));
        var edge = SleepDebt.Compute(Sleeps, new DateOnly(2026, 3, 17), 480);
        Assert.Equal((60, 2), (edge.DebtMinutes, edge.LoggedDays)); // 10 March dropped out of the window
        Assert.Equal(0, SleepDebt.Compute([(new DateOnly(2026, 3, 12), 600)], new DateOnly(2026, 3, 12), 480).DebtMinutes);
        Assert.Equal(0, SleepDebt.Compute([], new DateOnly(2026, 3, 12), 480).LoggedDays);
    }

    public static TheoryData<int?, int, int, int?, int?, int, int?, ForecastLevel, int, string> Rules => new()
    {
        // last, debt, logged, awake, gap, similarCount, similarAvg → level, score, points per reason
        { 470, 30, 7, 600, 900, 4, 38, ForecastLevel.High, 3, "lastSleep:1,sleepDebt:1,awake:0,recovery:0,history:1" },
        { 280, 320, 7, 1140, 420, 3, 22, ForecastLevel.Low, -9, "lastSleep:-2,sleepDebt:-2,awake:-2,recovery:-2,history:-1" },
        { 430, 90, 5, 800, 600, 2, 30, ForecastLevel.Medium, -1, "lastSleep:0,sleepDebt:0,awake:0,recovery:-1,history:0" },
        { null, 0, 1, null, null, 0, null, ForecastLevel.Medium, 0, "lastSleep:0,sleepDebt:0" },
        { 450, 60, 7, 840, 660, 3, 36, ForecastLevel.High, 2, "lastSleep:1,sleepDebt:0,awake:0,recovery:0,history:1" },
        { 419, 120, 4, null, null, 0, null, ForecastLevel.Low, -2, "lastSleep:-1,sleepDebt:-1" },
    };

    [Theory]
    [MemberData(nameof(Rules))]
    public void Forecast_rule_vectors(int? last, int debt, int logged, int? awake, int? gap, int count, int? avg, ForecastLevel level, int score, string points)
    {
        var r = EnergyForecast.Evaluate(new ForecastInput(480, last, debt, logged, awake, gap, count, avg));
        Assert.Equal(level, r.Level);
        Assert.Equal(score, r.Score);
        Assert.Equal(points, string.Join(",", r.Reasons.Select(x => $"{x.Key}:{x.Points}")));
    }

    [Fact]
    public void Forecast_reasons_show_the_numbers()
    {
        var r = EnergyForecast.Evaluate(new ForecastInput(480, 470, 30, 7, 600, 900, 4, 38));
        Assert.Equal(
            [
                "Last sleep 7h 50m vs your 8h target", "7-day sleep debt 30m (7 of 7 days logged)", "About 10h awake by the end of the shift",
                "15h since your previous shift ended", "Your 4 check-ins after similar sleep averaged 3.8/5",
            ],
            r.Reasons.Select(x => x.Text));
        Assert.Equal("Sleep logged on only 1 of the last 7 days", EnergyForecast.Evaluate(new ForecastInput(480, null, 0, 1, null, null, 0, null)).Reasons[1].Text);
    }

    [Fact]
    public void Similar_history_uses_the_sleep_band_and_integer_average()
    {
        Assert.Equal((3, 20), EnergyForecast.Similar([(280, 2), (290, 1), (450, 4), (200, 3)], 250));
        Assert.Equal((3, 37), EnergyForecast.Similar([(480, 4), (500, 3), (430, 4)], 470));
        Assert.Equal((0, (int?)null), EnergyForecast.Similar([(480, 4)], null));
        Assert.Equal((0, (int?)null), EnergyForecast.Similar([(480, 4)], 200));
    }

    [Fact]
    public void Forecast_for_an_overnight_shift_after_day_sleep()
    {
        static DateTime U(string s) => DateTime.Parse(s, null, System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal);
        static HealthRecord Sleep(string date, string start, string end) => new()
        {
            Date = DateOnly.Parse(date), Metric = HealthMetric.Sleep, Value = (decimal)(U(end) - U(start)).TotalMinutes, StartUtc = U(start), EndUtc = U(end),
        };

        // 21:00–05:00 IST shifts on 11 and 12 March.
        var previous = new WorkShift { Id = Guid.NewGuid(), ShiftDate = new(2026, 3, 11), StartUtc = U("2026-03-11T15:30:00Z"), EndUtc = U("2026-03-11T23:30:00Z") };
        var shift = new WorkShift { Id = Guid.NewGuid(), ShiftDate = new(2026, 3, 12), StartUtc = U("2026-03-12T15:30:00Z"), EndUtc = U("2026-03-12T23:30:00Z") };
        var cancelled = new WorkShift { Id = Guid.NewGuid(), Status = ShiftStatus.Cancelled, StartUtc = U("2026-03-12T05:00:00Z"), EndUtc = U("2026-03-12T09:00:00Z") };
        HealthRecord[] health =
        [
            Sleep("2026-03-10", "2026-03-10T00:00:00Z", "2026-03-10T08:00:00Z"), // 480
            Sleep("2026-03-11", "2026-03-11T01:00:00Z", "2026-03-11T07:40:00Z"), // 400
            Sleep("2026-03-12", "2026-03-12T01:30:00Z", "2026-03-12T08:30:00Z"), // 420 – day sleep before the shift
            new() { Date = new(2026, 3, 12), Metric = HealthMetric.Weight, Value = 70 },
        ];
        EnergyCheckIn[] checkIns =
        [
            new() { AtUtc = U("2026-03-10T18:00:00Z"), Level = 4 },
            new() { AtUtc = U("2026-03-10T22:00:00Z"), Level = 3 },
            new() { AtUtc = U("2026-03-11T20:00:00Z"), Level = 2 }, // after 400 min – different band
            new() { AtUtc = U("2026-03-12T12:00:00Z"), Level = 4 },
            new() { AtUtc = U("2026-03-12T16:00:00Z"), Level = 1 }, // during the shift – not history
        ];

        var r = EnergyForecast.ForShift(shift, [previous, shift, cancelled], health, checkIns, 480, new DateOnly(2026, 3, 12));
        Assert.Equal("lastSleep:0,sleepDebt:-1,awake:-1,recovery:0,history:1", string.Join(",", r.Reasons.Select(x => $"{x.Key}:{x.Points}")));
        Assert.Equal(ForecastLevel.Medium, r.Level);
        Assert.Equal("7-day sleep debt 2h 20m (3 of 7 days logged)", r.Reasons[1].Text);
        Assert.Equal("16h since your previous shift ended", r.Reasons[3].Text);
    }
}
