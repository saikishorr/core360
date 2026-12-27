using Core360.Application.Intelligence;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/gain_program_test.dart – keep both in sync.</summary>
public class GainPlanTests
{
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");

    private static DateTime Utc(int month, int day, int h, int m = 0) => new(2026, month, day, h, m, 0, DateTimeKind.Utc);

    [Fact]
    public void Targets_timeline_projection_and_progress()
    {
        var t = DietMath.Compute(BiologicalSex.Male, 52m, 165, 25, ActivityLevel.Sedentary);
        Assert.Equal((1431.25m, 1718, 2118, 94, 59, 303), (t.Bmr, t.Maintenance, t.TargetKcal, t.ProteinG, t.FatG, t.CarbsG));
        Assert.Equal(new GainTimeline(0.36m, 23, 16, 32), GainPlanMath.Timeline(52m, 60m, 400, 250, 500));
        Assert.Null(GainPlanMath.WeeksTo(8m, 0m));
        Assert.Equal(0, GainPlanMath.WeeksTo(-1m, 0.3m));
        Assert.Equal(new DateOnly(2027, 4, 19), GainPlanMath.ProjectedDate(53m, 60m, 0.35m, new DateOnly(2026, 11, 30)));
        Assert.Null(GainPlanMath.ProjectedDate(53m, 60m, -0.1m, new DateOnly(2026, 11, 30)));
        Assert.Equal(0.25m, GainPlanMath.Progress(52m, 54m, 60m));
        Assert.Equal(0m, GainPlanMath.Progress(52m, 51m, 60m));
        Assert.Equal(1m, GainPlanMath.Progress(52m, 61m, 60m));
    }

    [Fact]
    public void Intake_consistency_and_gain_range()
    {
        Assert.Null(GainPlanMath.Intake([(1500m, 60m), (1600m, 70m)], 2100, 94));
        Assert.Equal(new IntakeCheck(3, 1600, 70, true, true), GainPlanMath.Intake([(1500m, 60m), (1600m, 70m), (1700m, 80m)], 2100, 94));
        Assert.Equal(new IntakeCheck(3, 1890, 85, false, false), GainPlanMath.Intake([(1890m, 85m), (1890m, 85m), (1890m, 85m)], 2100, 94));
        Assert.True(GainPlanMath.IsInconsistent(8, 5));
        Assert.False(GainPlanMath.IsInconsistent(8, 6));
        Assert.False(GainPlanMath.IsInconsistent(3, 0));
        Assert.Equal(150, FitnessFeedback.Adjustment(FitnessGoal.Gain, 0.2m, 0.25m, 0.5m));
        Assert.Equal(0, FitnessFeedback.Adjustment(FitnessGoal.Gain, 0.25m, 0.25m, 0.5m));
        Assert.Equal(-100, FitnessFeedback.Adjustment(FitnessGoal.Gain, 0.51m, 0.25m, 0.5m));
        Assert.Equal(12.6m, GainIntakeRule.Protein("Lunch: Dal × 2 · 12.6 g protein (estimate)"));
        Assert.Equal(0m, GainIntakeRule.Protein(null));
    }

    private static readonly Guid WorkoutSlot = Guid.Parse("00000000-0000-0000-0000-0000000000a1");
    private static readonly DateOnly Monday = new(2026, 11, 30);
    private static readonly ScheduledWorkout Workout = new(WorkoutSlot, Weekday.Monday, 0, TrainingSlotKind.Strength, Guid.Empty, "Workout: Upper Body A", 45, false, 0);
    private static readonly PlannedMealSlot Lunch = new(Guid.Parse("00000000-0000-0000-0000-0000000000c1"), "Lunch", MealAnchor.Wake, 300, 30, true, 1);
    private static readonly PlannedMealSlot Dinner = new(Guid.Parse("00000000-0000-0000-0000-0000000000c2"), "Dinner", MealAnchor.SleepStart, -150, 30, true, 2);
    private static readonly TimeSpanUtc[] Shift = [new(Utc(11, 30, 8, 30), Utc(11, 30, 17, 30))];
    private static readonly TimeSpanUtc[] Travel = [new(Utc(11, 30, 6, 30), Utc(11, 30, 7, 15)), new(Utc(11, 30, 7, 15), Utc(11, 30, 8, 15)), new(Utc(11, 30, 18), Utc(11, 30, 19))];

    [Fact]
    public void Late_shift_with_cabs_keeps_workout_meals_and_sleep_clear_of_travel()
    {
        var sleep = FitnessPlanner.WithShiftSleep([], [(Shift[0].StartUtc, Travel[0].StartUtc, Travel[2].EndUtc)], 480, Ist);
        Assert.Equal([new TimeSpanUtc(Utc(11, 30, 20), Utc(12, 1, 4))], sleep);
        var b = FitnessPlanner.PlanDay(Monday, [Workout], [Lunch, Dinner], Shift, sleep, Ist, Travel);
        Assert.Equal([Utc(11, 30, 5, 45), Utc(11, 30, 5, 15), Utc(11, 30, 17, 30)], b.Select(x => x.StartUtc));
        TimeSpanUtc[] own = [new(Utc(11, 30, 19, 30), Utc(12, 1, 3))];
        Assert.Equal(own, FitnessPlanner.WithShiftSleep(own, [(Shift[0].StartUtc, Travel[0].StartUtc, Travel[2].EndUtc)], 480, Ist));
    }

    [Fact]
    public void Early_shift_sleep_ends_before_preparation_and_breakfast_fits()
    {
        var sleep = FitnessPlanner.WithShiftSleep([], [(Utc(12, 1, 0, 30), Utc(11, 30, 22, 45), Utc(12, 1, 9, 30))], 480, Ist);
        Assert.Equal([new TimeSpanUtc(Utc(11, 30, 14, 15), Utc(11, 30, 22, 15))], sleep);
        var b = FitnessPlanner.PlanDay(new DateOnly(2026, 12, 1), [], [Lunch with { Name = "Breakfast", OffsetMinutes = 30, DurationMinutes = 20 }],
            [new(Utc(12, 1, 0, 30), Utc(12, 1, 8, 30))], sleep, Ist, [new(Utc(11, 30, 22, 45), Utc(11, 30, 23, 15)), new(Utc(11, 30, 23, 15), Utc(12, 1, 0, 15))]);
        Assert.Equal(Utc(11, 30, 22, 25), Assert.Single(b).StartUtc);
    }

    [Fact]
    public void Moved_blocks_are_kept_and_planned_around()
    {
        var id = FitnessPlanner.WorkoutBlockId(Monday, WorkoutSlot);
        TimeSpanUtc[] sleep = [new(Utc(11, 30, 20), Utc(12, 1, 4))];
        var pinned = FitnessPlanner.PlanDay(Monday, [Workout], [Lunch], Shift, sleep, Ist, Travel, new Dictionary<Guid, TimeSpanUtc> { [id] = new(Utc(11, 30, 4, 30), Utc(11, 30, 5, 15)) });
        Assert.Equal([Utc(11, 30, 4, 30), Utc(11, 30, 6)], pinned.Select(x => x.StartUtc));
        Assert.Equal("Lunch", Assert.Single(FitnessPlanner.PlanDay(Monday, [Workout], [Lunch], Shift, sleep, Ist, Travel, movedAway: new HashSet<Guid> { id })).Title);
    }
}
