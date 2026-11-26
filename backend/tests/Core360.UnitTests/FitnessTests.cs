using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared test vectors with mobile/test/fitness_test.dart – keep both in sync.</summary>
public class FitnessTests
{
    [Fact]
    public void Loss_target_and_floor_match_device()
    {
        var target = DietMath.Compute(BiologicalSex.Male, 60m, 170, 25, ActivityLevel.Moderate, goal: FitnessGoal.Lose);
        Assert.Equal(1542.5m, target.Bmr); Assert.Equal(1891, target.TargetKcal); Assert.Equal(120, target.ProteinG);
        var floor = DietMath.Compute(BiologicalSex.Male, 60m, 170, 25, ActivityLevel.Sedentary, adjustmentKcal: -500, conditioningKcal: 100, goal: FitnessGoal.Lose);
        Assert.Equal(1543, floor.TargetKcal);
        Assert.Equal(150, FitnessFeedback.Adjustment(FitnessGoal.Gain, 0.18m));
        Assert.Equal(-100, FitnessFeedback.Adjustment(FitnessGoal.Gain, 0.6m));
        Assert.Equal(-100, FitnessFeedback.Adjustment(FitnessGoal.Lose, -0.25m));
        Assert.Equal(150, FitnessFeedback.Adjustment(FitnessGoal.Lose, -1m));
        Assert.Equal(0, FitnessFeedback.Adjustment(FitnessGoal.Lose, -0.5m));
    }

    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");

    private static readonly StepPlan Timed30 = new(ExerciseKind.Timed, 1, 30, null, null, false, false, 8.0m);

    private static IReadOnlyList<WorkoutSegment> Burn100() => WorkoutMath.Timeline(Enumerable.Repeat(Timed30, 14).ToList(), 10, 15, 75, 1);

    private static DateTime Utc(int day, int h, int m = 0, int s = 0) => new(2026, 11, day, h, m, s, DateTimeKind.Utc);

    // 1. Routine duration: 14 × 30 s with 15 s rest, no rest after the last step → 615 s (10:15), + 10 s get ready.
    [Fact]
    public void Routine_duration_is_615_seconds()
    {
        var steps = Enumerable.Repeat(Timed30, 14).ToList();
        var timeline = Burn100();
        Assert.Equal(615, WorkoutMath.DurationSeconds(timeline, steps));
        Assert.Equal(1 + 14 + 13, timeline.Count);
        Assert.Equal(SegmentKind.GetReady, timeline[0].Kind);
        Assert.Equal(SegmentKind.Work, timeline[^1].Kind);
        Assert.Equal(11, WorkoutMath.BlockMinutes(timeline, steps, 10));
    }

    [Fact]
    public void Strength_sets_rest_between_sets_then_between_exercises()
    {
        var squat = new StepPlan(ExerciseKind.Reps, 3, null, 15, null, false, false, 5m);
        var plank = new StepPlan(ExerciseKind.Timed, 3, 30, null, 45, false, false, 3m);
        var t = WorkoutMath.Timeline([squat, plank], 10, 15, 75, 1);
        Assert.Equal([10, null, 75, null, 75, null, 15, 30, 45, 30, 45, 30], t.Select(x => x.Seconds).ToArray());
        Assert.Equal(3 * 45 + 2 * 75 + 15 + 3 * 30 + 2 * 45, WorkoutMath.DurationSeconds(t, [squat, plank])); // get ready excluded
        Assert.Equal(2, WorkoutMath.Timeline([squat with { Sets = 3 }], 0, 15, 75, 1, setsDelta: -1).Count(x => x.Kind == SegmentKind.Work));
    }

    // 2. Exercise kcal: MET × kg × active s / 3600 – MET 8.0, 60 kg, 420 s → 56 (rest not counted).
    [Fact]
    public void Exercise_kcal_estimate()
    {
        Assert.Equal(56, WorkoutMath.Kcal(8.0m, 60m, 420));
        Assert.Equal(56, WorkoutMath.PlannedKcal(Burn100(), Enumerable.Repeat(Timed30, 14).ToList(), 60m)); // 14 × 30 s = 420 s of work
        Assert.Equal(0, WorkoutMath.Kcal(8m, 0m, 420));
    }

    // 3. Diet target: male, 60 kg, 170 cm, 25 → BMR 1542.5 → × 1.55 = 2390.875 → 2391 → + 400 = 2791 kcal; protein 108 g.
    [Fact]
    public void Diet_target_from_inputs()
    {
        var t = DietMath.Compute(BiologicalSex.Male, 60m, 170, 25, ActivityLevel.Moderate);
        Assert.Equal(1542.5m, t.Bmr);
        Assert.Equal(2391, t.Maintenance);
        Assert.Equal(2791, t.TargetKcal);
        Assert.Equal(108, t.ProteinG);
        Assert.Equal(78, t.FatG);
        Assert.Equal(414, t.CarbsG);
        var female = DietMath.Compute(BiologicalSex.Female, 60m, 170, 25, ActivityLevel.Moderate, surplusKcal: 250, conditioningKcal: 56);
        Assert.Equal(1376.5m, female.Bmr);
        Assert.Equal(2134 + 250 + 56, female.TargetKcal);
    }

    [Fact]
    public void Portions_scale_to_target()
    {
        var f = DietMath.ScaleFactor(2800m, 1400m, 2950);
        Assert.Equal(1.10m, f);
        Assert.Equal(3.5m, DietMath.ScaleServings(3m, f));
        Assert.Equal(2.0m, DietMath.ScaleServings(2m, f));
        Assert.Equal(2m, DietMath.ScaleFactor(1000m, 100m, 5000));
        Assert.Equal(1m, DietMath.ScaleFactor(1000m, 0m, 5000));
    }

    // 4. Double progression: [12,12,12] twice with range 10–12 → next rung; [12,11,12] → nothing.
    [Fact]
    public void Double_progression()
    {
        Assert.True(Progression.ShouldProgress([[12, 12, 12], [12, 12, 12]], 3, 12));
        Assert.False(Progression.ShouldProgress([[12, 11, 12], [12, 12, 12]], 3, 12));
        Assert.False(Progression.ShouldProgress([[12, 12, 12]], 3, 12));
        Assert.False(Progression.ShouldProgress([[12, 12], [12, 12, 12]], 3, 12));
        Assert.Equal(ProgressionRung.AddSet, Progression.Next(3, false, true));
        Assert.Equal(ProgressionRung.SlowTempo, Progression.Next(4, false, true));
        Assert.Equal(ProgressionRung.HarderVariation, Progression.Next(4, true, true));
        Assert.Equal(ProgressionRung.None, Progression.Next(4, true, false));
    }

    [Fact]
    public void Deload_after_six_weeks_or_high_rpe()
    {
        var today = new DateOnly(2026, 11, 30);
        Assert.NotNull(Progression.DeloadReason([(today.AddDays(-43), 7), (today.AddDays(-2), 7)], today, null));
        Assert.Null(Progression.DeloadReason([(today.AddDays(-43), 7), (today.AddDays(-2), 7)], today, today.AddDays(-30)));
        Assert.NotNull(Progression.DeloadReason([(today.AddDays(-5), 9), (today.AddDays(-3), 9), (today.AddDays(-1), 10)], today, null));
        Assert.Null(Progression.DeloadReason([(today.AddDays(-5), 8), (today.AddDays(-3), 9), (today.AddDays(-1), 9)], today, null));
    }

    // 5. Weight trend: 0.18 kg/week on two checks → +150 kcal; 0.6 kg/week → −100 kcal.
    [Fact]
    public void Weight_gain_feedback()
    {
        Assert.Equal(GainAdvice.IncreaseKcal, GainFeedback.Decide(0.18m, 0.18m, 0.25m, 0.5m));
        Assert.Equal(GainAdvice.None, GainFeedback.Decide(0.18m, 0.30m, 0.25m, 0.5m));
        Assert.Equal(GainAdvice.DecreaseKcal, GainFeedback.Decide(0.6m, null, 0.25m, 0.5m));
        Assert.Equal(GainAdvice.None, GainFeedback.Decide(0.4m, 0.4m, 0.25m, 0.5m));

        var today = new DateOnly(2026, 11, 30);
        List<(DateOnly, decimal)> Series(decimal perDay) => Enumerable.Range(0, 28).Select(i => (today.AddDays(i - 27), 60m + i * perDay)).ToList();
        var slow = GainFeedback.Evaluate(Series(0.026m), today);
        Assert.Equal(60.62m, slow.MovingAverage);
        Assert.Equal(0.18m, slow.RatePerWeek);
        Assert.Equal(0.18m, slow.PreviousRatePerWeek);
        Assert.Equal(GainAdvice.IncreaseKcal, slow.Advice);
        Assert.Equal(150, slow.KcalChange);
        var fast = GainFeedback.Evaluate(Series(0.09m), today);
        Assert.Equal(0.63m, fast.RatePerWeek);
        Assert.Equal(-100, fast.KcalChange);
        var sparse = GainFeedback.Evaluate([(today, 61m), (today.AddDays(-5), 60.8m), (today.AddDays(-12), 60.5m), (today.AddDays(-20), 60m)], today);
        Assert.Equal(GainAdvice.WeighIn, sparse.Advice);
        Assert.Equal(0, sparse.KcalChange);
    }

    // 6. Saturday rule: non-veg rejected; egg rejected only when "treat eggs as non-veg" is on.
    [Fact]
    public void Saturday_rule()
    {
        Assert.True(DietRules.IsForbidden(DietClass.NonVeg, "nonVeg", false));
        Assert.True(DietRules.IsForbidden(DietClass.Egg, "nonVeg", true));
        Assert.False(DietRules.IsForbidden(DietClass.Egg, "nonVeg", false));
        Assert.False(DietRules.IsForbidden(DietClass.Veg, "nonVeg", true));
        var rules = new[] { new DietRule { DayOfWeek = Weekday.Saturday, ForbiddenClasses = "nonVeg", TreatEggAsNonVeg = true } };
        Assert.Equal(Weekday.Saturday, DietRules.WeekdayOf(new DateOnly(2026, 11, 28)));
        Assert.True(DietRules.IsForbidden(DietClass.Egg, Weekday.Saturday, rules));
        Assert.False(DietRules.IsForbidden(DietClass.NonVeg, Weekday.Friday, rules));
    }

    // 7. Player timing: start, pause in the first rest, resume, simulated restart → Mountain Climber with 10 s left.
    [Fact]
    public void Player_survives_pause_and_restart()
    {
        var t = Burn100();
        var t0 = Utc(30, 4, 30);
        var s = PlayerClock.Start(t, t0);
        Assert.Equal(10, PlayerClock.RemainingSeconds(s, t0));
        s = PlayerClock.Pause(s, t, t0.AddSeconds(50)); // get ready 0–10, High Stepping 10–40, rest 40–55
        Assert.Equal(2, s.Index);
        Assert.Equal(5, PlayerClock.RemainingSeconds(s, t0.AddSeconds(500)));
        s = PlayerClock.Resume(s, t0.AddSeconds(120)); // rest now ends at 125
        var restored = new PlayerState(s.Index, s.SegmentStartUtc, s.TargetEndUtc, s.Paused, s.PausedRemainingMs, s.Done); // process restart
        var now = t0.AddSeconds(190);
        var after = PlayerClock.Advance(restored, t, now); // Jumping Jacks 125–155, rest 155–170, Mountain Climber 170–200
        Assert.Equal(5, after.Index);
        Assert.Equal(SegmentKind.Work, t[after.Index].Kind);
        Assert.Equal(2, t[after.Index].StepIndex);
        Assert.Equal(10, PlayerClock.RemainingSeconds(after, now));

        var skipped = PlayerClock.Next(after, t, now);
        Assert.Equal(SegmentKind.Rest, t[skipped.Index].Kind);
        Assert.Equal(25, PlayerClock.RemainingSeconds(PlayerClock.AddRest(skipped, t, 10), now));
        Assert.Equal(5, PlayerClock.Previous(skipped, t, now).Index);
        Assert.True(PlayerClock.Advance(PlayerClock.Start(t, t0), t, t0.AddSeconds(700)).Done);
    }

    [Fact]
    public void Rep_sets_wait_for_done_set()
    {
        var t = WorkoutMath.Timeline([new StepPlan(ExerciseKind.Reps, 2, null, 12, null, false, false, 5m)], 0, 15, 75, 1);
        var s = PlayerClock.Start(t, Utc(30, 4));
        Assert.Null(PlayerClock.RemainingSeconds(s, Utc(30, 5)));
        Assert.Equal(0, PlayerClock.Advance(s, t, Utc(30, 5)).Index);
        s = PlayerClock.Next(s, t, Utc(30, 4, 1));
        Assert.Equal(75, PlayerClock.RemainingSeconds(s, Utc(30, 4, 1)));
    }

    [Fact]
    public void Session_log_id_matches_the_device() =>
        Assert.Equal(Guid.Parse("c29fdd11-90c7-5170-a5a7-0d33498d933d"), FitnessIds.SessionLog(Guid.Parse("00000000-0000-0000-0000-000000000001")));

    [Fact]
    public void Workouts_count_towards_the_fitness_commitment()
    {
        var fitness = new Commitment { Name = "Fitness", Kind = CommitmentKind.Fitness, WeeklyMinutes = 150, IsActive = true };
        var monday = new DateOnly(2030, 12, 2);
        var session = new WorkoutSession { Date = monday, StartedAtUtc = new DateTime(2030, 12, 2, 13, 0, 0, DateTimeKind.Utc), EndedAtUtc = new DateTime(2030, 12, 2, 13, 36, 0, DateTimeKind.Utc) };
        var week = CapacityCalculator.Actuals([fitness], [], [], [], [], monday, Ist, [session]);
        Assert.Equal(36, week.Single().ActualMinutes);
    }

    [Fact]
    public void Week_parity_alternates()
    {
        Assert.Equal(1, TrainingWeek.Parity(new DateOnly(2024, 1, 1)));
        Assert.Equal(2, TrainingWeek.Parity(new DateOnly(2024, 1, 8)));
        Assert.Equal(TrainingWeek.Parity(new DateOnly(2026, 11, 30)) == 1 ? 2 : 1, TrainingWeek.Parity(new DateOnly(2026, 12, 7)));
        Assert.Equal(TrainingWeek.Parity(new DateOnly(2026, 11, 30)), TrainingWeek.Parity(new DateOnly(2026, 12, 6)));
    }

    // Planner: workouts avoid shifts (± 30 min) and sleep (± 60 min); meals anchor to waking, the workout and sleep.
    [Fact]
    public void Workout_placed_in_shift_free_window_and_meals_follow()
    {
        var date = new DateOnly(2026, 11, 30);
        var slotId = Guid.Parse("00000000-0000-0000-0000-0000000000a1");
        var mealId = Guid.Parse("00000000-0000-0000-0000-0000000000b1");
        var dayShift = new TimeSpanUtc(Utc(30, 8, 30), Utc(30, 16, 30)); // 14:00–22:00 IST
        var sleep = new[] { new TimeSpanUtc(Utc(29, 18), Utc(30, 1, 30)), new TimeSpanUtc(Utc(30, 18), Utc(30, 18).AddHours(7.5)) };
        var workouts = new[] { new ScheduledWorkout(slotId, Weekday.Monday, 0, TrainingSlotKind.Strength, Guid.Empty, "Workout: Full Body A", 45, false, 0) };
        var meals = new[]
        {
            new PlannedMealSlot(mealId, "Breakfast", MealAnchor.Wake, 30, 20, true, 0),
            new PlannedMealSlot(Guid.Parse("00000000-0000-0000-0000-0000000000b2"), "Pre-workout", MealAnchor.WorkoutStart, -75, 15, false, 1),
            new PlannedMealSlot(Guid.Parse("00000000-0000-0000-0000-0000000000b3"), "Bedtime milk", MealAnchor.SleepStart, -40, 15, false, 2),
        };
        var blocks = FitnessPlanner.PlanDay(date, workouts, meals, [dayShift], sleep, Ist);
        var w = blocks[0];
        Assert.Equal(Guid.Parse("50af48ef-5ced-59d9-99ef-0fd3d0024e3d"), w.Id);
        Assert.Equal(Utc(30, 7, 15), w.StartUtc); // 12:45 IST: nearest to wake + 7 h that ends 30 min before the shift
        Assert.Equal(15, w.ReminderMinutesBefore);
        Assert.Equal(Guid.Parse("2fd0e785-8a97-58ab-9034-e550cce498ad"), blocks[1].Id);
        Assert.Equal(Utc(30, 2), blocks[1].StartUtc); // 07:30 IST
        Assert.Equal(0, blocks[1].ReminderMinutesBefore);
        Assert.Equal(Utc(30, 6), blocks[2].StartUtc); // 75 min before the workout
        Assert.Equal(Utc(30, 17, 20), blocks[3].StartUtc); // 40 min before the 23:30 IST sleep block
        Assert.Null(blocks[3].ReminderMinutesBefore);

        // Night shift 22:00 IST; slept 07:30–14:30 IST after the previous night → workout 20:45 IST.
        var nightSleep = new[] { new TimeSpanUtc(Utc(30, 2), Utc(30, 9)) };
        var night = new TimeSpanUtc(Utc(30, 16, 30), Utc(30, 16, 30).AddHours(8));
        Assert.Equal(Utc(30, 15, 15), FitnessPlanner.PlanDay(date, workouts, [], [night], nightSleep, Ist)[0].StartUtc);

        // Off day (no sleep blocks): wake 07:00, preferred 14:00 IST.
        Assert.Equal(Utc(30, 8, 30), FitnessPlanner.PlanDay(date, workouts, [], [], [], Ist)[0].StartUtc);
        // Nothing fits → no block.
        Assert.Empty(FitnessPlanner.PlanDay(date, [workouts[0] with { Minutes = 900 }], [], [dayShift], sleep, Ist));
        // Wrong weekday or week → no block.
        Assert.Empty(FitnessPlanner.PlanDay(date, [workouts[0] with { Day = Weekday.Tuesday }], [], [], [], Ist));
    }
}
