using Core360.Domain.Common;
using Core360.Domain.LifeOS;
namespace Core360.UnitTests;
public sealed class ShiftSyncTests
{
    private static DateTime At(int h, int m = 0) => new(2026, 12, 14, h, m, 0, DateTimeKind.Utc);
    [Theory]
    [InlineData(null, null, 480, 480, 3)]
    [InlineData(4, 240, 480, 660, 2)]
    [InlineData(1, 120, 480, 720, 1)]
    [InlineData(5, 480, 480, 480, 5)]
    public void Energy_accounts_for_sleep_and_workload(int? energy, int? sleep, int target, int work, int expected) =>
        Assert.Equal(expected, ShiftSyncCalculator.PlanningEnergy(energy, sleep, target, work));

    [Fact]
    public void Return_default_advances_calendar_date_across_fall_back()
    {
        var zone = TimeZoneHelper.Resolve("America/New_York");
        var defaults = ShiftSyncCalculator.CabTimes(new ShiftTemplate { CabReturnTime = TimeOnly.MinValue }, new DateOnly(2026,11,1), new DateTime(2026,11,1,4,30,0,DateTimeKind.Utc), zone);
        Assert.Equal(new DateTime(2026,11,2,5,0,0,DateTimeKind.Utc), defaults.ReturnUtc);
    }
    [Fact]
    public void Capacity_score_is_incomplete_without_inputs()
    {
        Assert.Null(ShiftSyncCalculator.CapacityScore(null,480,4,240,480));
        Assert.Equal(92,ShiftSyncCalculator.CapacityScore(480,480,4,240,480));
        Assert.Equal(46,ShiftSyncCalculator.CapacityScore(240,480,2,180,630));
    }
    [Fact]
    public void Cab_example_and_countdown_boundaries()
    {
        // 16:00 IST = 10:30 UTC; 17:30-03:30 IST = 12:00-22:00 UTC.
        var s = new WorkShift { StartUtc = At(12), EndUtc = At(22), CabPickupUtc = At(10,30), PreparationMinutes = 45 };
        Assert.Equal(At(10), ShiftSyncCalculator.Reminder(s.CabPickupUtc.Value, 30));
        Assert.Equal(At(9,45), ShiftSyncCalculator.Protected(s).Single(b => b.Id == "preparation").StartUtc);
        Assert.Equal(1800, ShiftSyncCalculator.CountdownSeconds(At(10,30), At(10)));
        Assert.Equal(0, ShiftSyncCalculator.CountdownSeconds(At(10,30), At(11)));
        Assert.Equal(0, ShiftSyncCalculator.CountdownSeconds(At(10,30), At(10,30)));
        Assert.Equal(At(10,15), ShiftSyncCalculator.Reminder(At(10,45), 30));
        s.CabPickupUtc = At(23);
        Assert.Single(ShiftSyncCalculator.CabConflicts(s));
        s.CabCancelled = true;
        Assert.Empty(ShiftSyncCalculator.CabConflicts(s));
        Assert.Single(ShiftSyncCalculator.Protected(s));
        s.Status = ShiftStatus.Off;
        Assert.Empty(ShiftSyncCalculator.Protected(s));
    }
    [Fact]
    public void Capacity_protects_sleep_and_fixed_blocks_and_reports_conflicts()
    {
        var blocks = new[] { new ScheduleBlock("sleep", "Sleep", At(0), At(8)), new ScheduleBlock("work", "Work", At(9), At(17)), new ScheduleBlock("interview", "Interview", At(16), At(18)) };
        var plan = ShiftSyncCalculator.Plan(At(0), At(23), blocks, [new("a", "Study", 30, 4, At(9)), new("b", "Too long", 600, 1)]);
        Assert.Single(plan.Conflicts);
        Assert.Equal(new[] { "b" }, plan.Unscheduled);
        Assert.Equal(At(8,10), plan.Blocks.Single(b => b.Id == "a").StartUtc);
        Assert.Equal(At(8), plan.Blocks.Single(b => b.Id == "sleep").EndUtc);
        Assert.Equal(new[] { "a" }, ShiftSyncCalculator.Plan(At(0), At(23), blocks, [new("a", "Study", 30, 4, null, 5)], energy: 2).Unscheduled);
    }
}
