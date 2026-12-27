using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

// Home workout player, weight-gain program and diet maths. Mirrors mobile/lib/core/domain/fitness.dart – same test vectors
// (tests/Core360.UnitTests/FitnessTests.cs ⇔ mobile/test/fitness_test.dart). Calorie and nutrition figures are estimates.

/// <summary>Half-up (away from zero) integer division used by every fitness/diet figure, identical on server and device.</summary>
internal static class FitRound
{
    public static long Div(long n, long d) => n >= 0 ? (n + d / 2) / d : -((-n + d / 2) / d);
}

public static class FitnessIds
{
    /// <summary>Id of the workout log (HealthRecord) a session writes – the same on the device, so it is never written twice.</summary>
    public static Guid SessionLog(Guid sessionId) => DeterministicId.Create($"core360:fitness:session-log:{sessionId}");
}

public enum SegmentKind { GetReady, Work, Rest }

/// <summary>One timed (or open, for rep sets) segment of a workout. <see cref="Seconds"/> null = ends when the user taps "Done set".</summary>
public sealed record WorkoutSegment(SegmentKind Kind, int StepIndex, int Set, int Round, int? Seconds);

/// <summary>What the timeline needs to know about a routine step.</summary>
public sealed record StepPlan(ExerciseKind Kind, int Sets, int? DurationSeconds, int? RepMax, int? RestSecondsOverride, bool IsPerSide, bool SlowTempo, decimal Met);

public static class WorkoutMath
{
    /// <summary>Estimated seconds per rep for planning rep sets (5 s with the slow 3-1-1 tempo).</summary>
    public const int RepSeconds = 3;

    public const int SlowTempoRepSeconds = 5;

    /// <summary>Reps assumed for "max reps" sets when estimating time.</summary>
    public const int OpenSetReps = 12;

    /// <summary>
    /// The exact play order: get ready, then for every round, step and set a work segment followed by a rest. Between sets of a
    /// step the rest is the step override or the routine's rest between sets; between exercises it is the rest between exercises;
    /// there is no rest after the last set of the last step. <paramref name="setsDelta"/> = −1 during a deload week (min 1 set).
    /// </summary>
    public static IReadOnlyList<WorkoutSegment> Timeline(IReadOnlyList<StepPlan> steps, int getReadySeconds, int restBetweenExercises, int restBetweenSets, int rounds, int setsDelta = 0)
    {
        var list = new List<WorkoutSegment>();
        if (steps.Count == 0)
        {
            return list;
        }

        if (getReadySeconds > 0)
        {
            list.Add(new WorkoutSegment(SegmentKind.GetReady, 0, 0, 0, getReadySeconds));
        }

        var totalRounds = Math.Max(1, rounds);
        for (var r = 0; r < totalRounds; r++)
        {
            for (var i = 0; i < steps.Count; i++)
            {
                var step = steps[i];
                var sets = Math.Max(1, step.Sets + setsDelta);
                for (var set = 1; set <= sets; set++)
                {
                    list.Add(new WorkoutSegment(SegmentKind.Work, i, set, r, step.Kind == ExerciseKind.Timed ? step.DurationSeconds : null));
                    var lastStep = r == totalRounds - 1 && i == steps.Count - 1;
                    var rest = set < sets ? step.RestSecondsOverride ?? restBetweenSets : lastStep ? 0 : restBetweenExercises;
                    if (rest > 0)
                    {
                        list.Add(new WorkoutSegment(SegmentKind.Rest, i, set, r, rest));
                    }
                }
            }
        }

        return list;
    }

    /// <summary>Planned length of a work segment; rep sets are estimated from the top of the range (per side doubles it).</summary>
    public static int PlannedSeconds(WorkoutSegment segment, StepPlan step)
    {
        if (segment.Seconds is { } s)
        {
            return s;
        }

        var reps = step.RepMax ?? OpenSetReps;
        return reps * (step.SlowTempo ? SlowTempoRepSeconds : RepSeconds) * (step.IsPerSide ? 2 : 1);
    }

    /// <summary>Total planned time excluding the get-ready countdown (shown separately).</summary>
    public static int DurationSeconds(IReadOnlyList<WorkoutSegment> timeline, IReadOnlyList<StepPlan> steps) =>
        timeline.Where(s => s.Kind != SegmentKind.GetReady).Sum(s => s.Kind == SegmentKind.Work ? PlannedSeconds(s, steps[s.StepIndex]) : s.Seconds ?? 0);

    /// <summary>Exercise kcal estimate: MET × body kg × active seconds / 3600, rounded half up. Rest is not counted.</summary>
    public static int Kcal(decimal met, decimal bodyKg, int activeSeconds) =>
        activeSeconds <= 0 || bodyKg <= 0 ? 0 : (int)decimal.Round(met * bodyKg * activeSeconds / 3600m, 0, MidpointRounding.AwayFromZero);

    /// <summary>Planned kcal of a routine: per-step MET over planned work time, summed and rounded once.</summary>
    public static int PlannedKcal(IReadOnlyList<WorkoutSegment> timeline, IReadOnlyList<StepPlan> steps, decimal bodyKg)
    {
        if (bodyKg <= 0)
        {
            return 0;
        }

        var sum = timeline.Where(s => s.Kind == SegmentKind.Work).Sum(s => steps[s.StepIndex].Met * bodyKg * PlannedSeconds(s, steps[s.StepIndex]));
        return (int)decimal.Round(sum / 3600m, 0, MidpointRounding.AwayFromZero);
    }

    /// <summary>Planner block length in whole minutes (get ready included), rounded up.</summary>
    public static int BlockMinutes(IReadOnlyList<WorkoutSegment> timeline, IReadOnlyList<StepPlan> steps, int getReadySeconds) =>
        Math.Max(5, (int)Math.Ceiling((DurationSeconds(timeline, steps) + getReadySeconds) / 60.0));
}

/// <summary>
/// Wall-clock player state: the target end of the running segment is stored instead of counting ticks, so the timer is correct
/// after backgrounding, a locked screen or a process restart. Open (rep) segments have no end and wait for "Done set".
/// While paused, <see cref="PausedRemainingMs"/> holds the time left (null for an open segment).
/// </summary>
public sealed record PlayerState(int Index, DateTime SegmentStartUtc, DateTime? TargetEndUtc, bool Paused, long? PausedRemainingMs, bool Done);

public static class PlayerClock
{
    public static PlayerState Start(IReadOnlyList<WorkoutSegment> timeline, DateTime nowUtc) => Enter(timeline, 0, nowUtc, false);

    private static PlayerState Enter(IReadOnlyList<WorkoutSegment> timeline, int index, DateTime startUtc, bool paused)
    {
        if (index >= timeline.Count)
        {
            return new PlayerState(timeline.Count, startUtc, null, false, null, true);
        }

        var seconds = timeline[index].Seconds;
        return paused
            ? new PlayerState(index, startUtc, null, true, seconds * 1000L, false)
            : new PlayerState(index, startUtc, seconds is { } s ? startUtc.AddSeconds(s) : null, false, null, false);
    }

    /// <summary>Catches up on segments whose end has passed (each next one starts at the previous target end).</summary>
    public static PlayerState Advance(PlayerState state, IReadOnlyList<WorkoutSegment> timeline, DateTime nowUtc)
    {
        var s = state;
        while (!s.Done && !s.Paused && s.TargetEndUtc is { } end && nowUtc >= end)
        {
            s = Enter(timeline, s.Index + 1, end, false);
        }

        return s;
    }

    public static PlayerState Pause(PlayerState state, IReadOnlyList<WorkoutSegment> timeline, DateTime nowUtc)
    {
        var s = Advance(state, timeline, nowUtc);
        if (s.Done || s.Paused)
        {
            return s;
        }

        long? remaining = s.TargetEndUtc is { } end ? Math.Max(0, (long)(end - nowUtc).TotalMilliseconds) : null;
        return s with { Paused = true, PausedRemainingMs = remaining, TargetEndUtc = null };
    }

    public static PlayerState Resume(PlayerState state, DateTime nowUtc) =>
        !state.Paused ? state : state with { Paused = false, PausedRemainingMs = null, TargetEndUtc = state.PausedRemainingMs is { } ms ? nowUtc.AddMilliseconds(ms) : null };

    /// <summary>Ends the current segment now ("Skip", or "Done set" on a rep set). A paused player stays paused.</summary>
    public static PlayerState Next(PlayerState state, IReadOnlyList<WorkoutSegment> timeline, DateTime nowUtc) =>
        state.Done ? state : Enter(timeline, state.Index + 1, nowUtc, state.Paused);

    /// <summary>Restarts the previous work segment (or the current one when there is none before it).</summary>
    public static PlayerState Previous(PlayerState state, IReadOnlyList<WorkoutSegment> timeline, DateTime nowUtc)
    {
        var i = Math.Min(state.Index, timeline.Count - 1);
        var target = timeline[i].Kind == SegmentKind.Work ? i : -1;
        for (var j = i - 1; j >= 0; j--)
        {
            if (timeline[j].Kind == SegmentKind.Work && j != i)
            {
                target = j;
                break;
            }
        }

        return Enter(timeline, Math.Max(0, target), nowUtc, state.Paused);
    }

    /// <summary>"+10 s rest": extends the running (or paused) rest segment.</summary>
    public static PlayerState AddRest(PlayerState state, IReadOnlyList<WorkoutSegment> timeline, int seconds)
    {
        if (state.Done || timeline[state.Index].Kind != SegmentKind.Rest)
        {
            return state;
        }

        return state.Paused
            ? state with { PausedRemainingMs = (state.PausedRemainingMs ?? 0) + seconds * 1000L }
            : state with { TargetEndUtc = state.TargetEndUtc?.AddSeconds(seconds) };
    }

    /// <summary>Whole seconds left in the current segment (rounded up); null for an open rep set.</summary>
    public static int? RemainingSeconds(PlayerState state, DateTime nowUtc)
    {
        if (state.Done)
        {
            return 0;
        }

        if (state.Paused)
        {
            return state.PausedRemainingMs is { } ms ? (int)Math.Ceiling(ms / 1000.0) : null;
        }

        return state.TargetEndUtc is { } end ? Math.Max(0, (int)Math.Ceiling((end - nowUtc).TotalMilliseconds / 1000.0)) : null;
    }
}

public sealed record DietTarget(decimal Bmr, decimal ActivityFactor, int Maintenance, int SurplusKcal, int AdjustmentKcal, int ConditioningKcal, int TargetKcal, int ProteinG, int FatG, int CarbsG, decimal ProteinPerKg, int FatPercent);

public static class DietMath
{
    public static int FactorMilli(ActivityLevel level) => level switch
    {
        ActivityLevel.Sedentary => 1200,
        ActivityLevel.Light => 1375,
        ActivityLevel.Active => 1725,
        _ => 1550,
    };

    /// <summary>
    /// Mifflin–St Jeor BMR (male +5, female −161) × activity factor = maintenance (rounded half up); target = maintenance + surplus
    /// + approved adjustment + kcal of conditioning logged that day. Protein = g/kg × kg; fat = fat % of kcal / 9; carbs = the rest / 4.
    /// Integer arithmetic (grams, milli-units) so server and device round identically.
    /// </summary>
    public static DietTarget Compute(BiologicalSex sex, decimal weightKg, int heightCm, int age, ActivityLevel activity, int surplusKcal = 400, int adjustmentKcal = 0, decimal proteinPerKg = 1.8m, int fatPercent = 25, int conditioningKcal = 0, FitnessGoal goal = FitnessGoal.Gain)
    {
        var grams = (long)decimal.Round(weightKg * 1000m, 0, MidpointRounding.AwayFromZero);
        var bmrMilli = 10 * grams + 6250L * heightCm - 5000L * age + (sex == BiologicalSex.Male ? 5000 : -161_000);
        var factor = FactorMilli(activity);
        var maintenance = (int)FitRound.Div(bmrMilli * factor, 1_000_000);
        if (goal == FitnessGoal.Lose) { surplusKcal = -500; proteinPerKg = 2.0m; conditioningKcal = 0; }
        var target = Math.Max((int)decimal.Ceiling(bmrMilli / 1000m), maintenance + surplusKcal + adjustmentKcal + conditioningKcal);
        var tenths = (long)decimal.Round(proteinPerKg * 10m, 0, MidpointRounding.AwayFromZero);
        var protein = (int)FitRound.Div(tenths * grams, 10_000);
        var fat = (int)FitRound.Div((long)target * fatPercent, 900);
        var carbs = (int)Math.Max(0, FitRound.Div(target - protein * 4L - fat * 9L, 4));
        return new DietTarget(bmrMilli / 1000m, factor / 1000m, maintenance, surplusKcal, adjustmentKcal, conditioningKcal, target, protein, fat, carbs, tenths / 10m, fatPercent);
    }

    /// <summary>
    /// Portion scale for scalable foods (roti, rice, milk, peanuts) so the day meets the target: (target − fixed kcal) / scalable kcal,
    /// clamped to 0.5–2 and rounded to 0.05.
    /// </summary>
    public static decimal ScaleFactor(decimal planKcal, decimal scalableKcal, int targetKcal)
    {
        if (scalableKcal <= 0 || planKcal <= 0)
        {
            return 1m;
        }

        var f = (targetKcal - (planKcal - scalableKcal)) / scalableKcal;
        f = Math.Clamp(f, 0.5m, 2m);
        return decimal.Round(f * 20m, 0, MidpointRounding.AwayFromZero) / 20m;
    }

    /// <summary>Scaled servings rounded to the nearest half serving (at least half a serving).</summary>
    public static decimal ScaleServings(decimal servings, decimal factor) =>
        Math.Max(0.5m, decimal.Round(servings * factor * 2m, 0, MidpointRounding.AwayFromZero) / 2m);
}

public static class DietRules
{
    public static Weekday WeekdayOf(DateOnly date) => (Weekday)(((int)date.DayOfWeek + 6) % 7);

    public static string ClassName(DietClass c) => c switch { DietClass.Veg => "veg", DietClass.Egg => "egg", _ => "nonVeg" };

    /// <summary>A food class is forbidden when listed; eggs also when non-veg is listed and the rule treats eggs as non-veg.</summary>
    public static bool IsForbidden(DietClass c, string? forbiddenClasses, bool treatEggAsNonVeg)
    {
        var list = (forbiddenClasses ?? string.Empty).Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        var name = ClassName(c);
        if (list.Contains(name, StringComparer.OrdinalIgnoreCase))
        {
            return true;
        }

        return c == DietClass.Egg && treatEggAsNonVeg && list.Contains("nonVeg", StringComparer.OrdinalIgnoreCase);
    }

    public static bool IsForbidden(DietClass c, Weekday day, IEnumerable<DietRule> rules) =>
        rules.Any(r => r.IsActive && !r.IsDeleted && r.DayOfWeek == day && IsForbidden(c, r.ForbiddenClasses, r.TreatEggAsNonVeg));
}

public enum ProgressionRung { None, AddSet, SlowTempo, HarderVariation }

/// <summary>Double progression with fixed weights (approval only).</summary>
public static class Progression
{
    public const int MaxSets = 4;

    public const int DeloadAfterDays = 42;

    public const int DeloadRpe = 9;

    /// <summary>Every planned set reached the top of the rep range and nothing was skipped.</summary>
    public static bool HitTop(IReadOnlyList<int> reps, int plannedSets, int repMax) => reps.Count > 0 && reps.Count >= plannedSets && reps.All(r => r >= repMax);

    /// <summary>Fires when the two most recent sessions of the step both hit the top of the range on every set.</summary>
    public static bool ShouldProgress(IReadOnlyList<IReadOnlyList<int>> newestFirst, int plannedSets, int? repMax) =>
        repMax is { } max && newestFirst.Count >= 2 && HitTop(newestFirst[0], plannedSets, max) && HitTop(newestFirst[1], plannedSets, max);

    /// <summary>One more set (up to 4) → slow tempo (3 s down, 1 s pause) → the harder variation.</summary>
    public static ProgressionRung Next(int sets, bool slowTempo, bool hasHarderVariation) =>
        sets < MaxSets ? ProgressionRung.AddSet : !slowTempo ? ProgressionRung.SlowTempo : hasHarderVariation ? ProgressionRung.HarderVariation : ProgressionRung.None;

    /// <summary>Deload after 6 weeks of training since the last deload, or when RPE averages 9+ over the last 3 rated sessions.</summary>
    public static string? DeloadReason(IEnumerable<(DateOnly Date, int? Rpe)> sessions, DateOnly today, DateOnly? lastDeloadEnd)
    {
        var since = sessions.Where(s => lastDeloadEnd is not { } d || s.Date > d).OrderBy(s => s.Date).ToList();
        if (since.Count > 0 && today.DayNumber - since[0].Date.DayNumber >= DeloadAfterDays)
        {
            return $"{(today.DayNumber - since[0].Date.DayNumber) / 7} weeks of training since {since[0].Date:d MMM}";
        }

        var rated = since.Where(s => s.Rpe is not null).OrderByDescending(s => s.Date).Take(3).ToList();
        if (rated.Count == 3 && rated.Average(s => s.Rpe!.Value) >= DeloadRpe)
        {
            return $"RPE averaged {rated.Average(s => s.Rpe!.Value):0.#} over your last 3 sessions";
        }

        return null;
    }
}

public enum GainAdvice { None, WeighIn, IncreaseKcal, DecreaseKcal }

/// <param name="RatePerWeek">(7-day average now − 7-day average 14 days ago) / 2, kg/week rounded to 0.01.</param>
public sealed record GainCheck(decimal? MovingAverage, decimal? RatePerWeek, decimal? PreviousRatePerWeek, int WeighIns14, GainAdvice Advice, int KcalChange);

/// <summary>Weight-gain feedback loop (approval only).</summary>
public static class GainFeedback
{
    public const int IncreaseKcal = 150;

    public const int DecreaseKcal = 100;

    public const int MinWeighIns = 4;

    public static decimal? MovingAverage(IEnumerable<(DateOnly Date, decimal Kg)> readings, DateOnly end)
    {
        var window = readings.Where(r => r.Date <= end && r.Date.DayNumber > end.DayNumber - 7).Select(r => r.Kg).ToList();
        return window.Count == 0 ? null : decimal.Round(window.Average(), 2, MidpointRounding.AwayFromZero);
    }

    public static decimal? WeeklyRate(IReadOnlyCollection<(DateOnly Date, decimal Kg)> readings, DateOnly asOf)
    {
        var now = MovingAverage(readings, asOf);
        var then = MovingAverage(readings, asOf.AddDays(-14));
        return now is null || then is null ? null : decimal.Round((now.Value - then.Value) / 2m, 2, MidpointRounding.AwayFromZero);
    }

    /// <summary>Too slow on two weekly checks in a row → +150 kcal; too fast → −100 kcal; otherwise nothing.</summary>
    public static GainAdvice Decide(decimal rate, decimal? previousRate, decimal minKgPerWeek, decimal maxKgPerWeek) =>
        rate > maxKgPerWeek ? GainAdvice.DecreaseKcal
        : rate < minKgPerWeek && previousRate is { } p && p < minKgPerWeek ? GainAdvice.IncreaseKcal
        : GainAdvice.None;

    public static GainCheck Evaluate(IReadOnlyCollection<(DateOnly Date, decimal Kg)> readings, DateOnly today, decimal minKgPerWeek = 0.25m, decimal maxKgPerWeek = 0.5m)
    {
        var weighIns = readings.Where(r => r.Date <= today && r.Date.DayNumber > today.DayNumber - 14).Select(r => r.Date).Distinct().Count();
        var avg = MovingAverage(readings, today);
        var rate = WeeklyRate(readings, today);
        var prev = WeeklyRate(readings, today.AddDays(-7));
        if (weighIns < MinWeighIns || rate is null)
        {
            return new GainCheck(avg, rate, prev, weighIns, GainAdvice.WeighIn, 0);
        }

        var advice = Decide(rate.Value, prev, minKgPerWeek, maxKgPerWeek);
        return new GainCheck(avg, rate, prev, weighIns, advice, advice switch { GainAdvice.IncreaseKcal => IncreaseKcal, GainAdvice.DecreaseKcal => -DecreaseKcal, _ => 0 });
    }
}

/// <summary>A/B week alternation for the weekly template: weeks counted from Monday 2024-01-01 (week A).</summary>
public static class TrainingWeek
{
    private static readonly DateOnly Epoch = new(2024, 1, 1);

    public static int Parity(DateOnly date)
    {
        var weeks = (int)Math.Floor((date.DayNumber - Epoch.DayNumber) / 7.0);
        return ((weeks % 2) + 2) % 2 == 0 ? 1 : 2;
    }

    public static bool Applies(int slotParity, DateOnly date) => slotParity == 0 || slotParity == Parity(date);
}

public sealed record TimeSpanUtc(DateTime StartUtc, DateTime EndUtc);

/// <summary>A workout or meal block planned for one day (same ids on every device and on the server).</summary>
public sealed record FitnessBlock(Guid Id, Guid SourceId, string SourceType, Guid? RoutineId, RoutineItemKind Kind, string Title, DateTime StartUtc, DateTime EndUtc, int? ReminderMinutesBefore);

/// <summary>A weekly-template slot with its resolved routine name and block length.</summary>
public sealed record ScheduledWorkout(Guid SlotId, Weekday Day, int WeekParity, TrainingSlotKind Kind, Guid? RoutineId, string Title, int Minutes, bool IsOptional, double SortOrder);

public sealed record PlannedMealSlot(Guid SlotId, string Name, MealAnchor Anchor, int OffsetMinutes, int DurationMinutes, bool ReminderEnabled, double SortOrder);

/// <summary>
/// Places workouts in shift-free windows (never inside a shift ± 30 min, never within 60 min of a planned sleep block) and anchors meal
/// slots to waking, sleep, the workout and the shift. Shared by the server hook and the device (same ids, same times).
/// </summary>
public static class FitnessPlanner
{
    public const int SleepBufferMinutes = 60;

    public const int ShiftBufferMinutes = 30;

    public const int WorkoutReminderMinutes = 15;

    public const string WorkoutSource = "WorkoutScheduleSlot";

    public const string MealSource = "MealSlot";

    public static Guid WorkoutBlockId(DateOnly date, Guid slotId) => DeterministicId.Create($"core360:fitness:workout:{date:yyyy-MM-dd}:{slotId}");

    public static Guid MealBlockId(DateOnly date, Guid mealSlotId) => DeterministicId.Create($"core360:fitness:meal:{date:yyyy-MM-dd}:{mealSlotId}");

    /// <summary>Wake = end of the latest sleep block ending on the date (default 07:00); sleep = next sleep block start (default wake + 16 h, or 23:00).</summary>
    public static (DateTime WakeUtc, DateTime SleepStartUtc) DayFrame(DateOnly date, IEnumerable<TimeSpanUtc> sleepBlocks, TimeZoneInfo zone)
    {
        var dayStart = TimeZoneHelper.LocalToUtc(date, TimeOnly.MinValue, zone);
        var dayEnd = TimeZoneHelper.LocalToUtc(date.AddDays(1), TimeOnly.MinValue, zone);
        var blocks = sleepBlocks.OrderBy(b => b.StartUtc).ToList();
        var wakeBlock = blocks.Where(b => b.EndUtc >= dayStart && b.EndUtc < dayEnd).OrderByDescending(b => b.EndUtc).FirstOrDefault();
        var wake = wakeBlock?.EndUtc ?? dayStart.AddHours(7);
        var next = blocks.FirstOrDefault(b => b.StartUtc > wake && b.StartUtc < wake.AddHours(24));
        var sleep = next?.StartUtc ?? (wakeBlock is null ? dayStart.AddHours(23) : wake.AddHours(16));
        return (wake, sleep);
    }

    /// <summary>Earliest workout start after waking (leaves room for breakfast and a pre-workout snack).</summary>
    public const int EarliestAfterWakeMinutes = 120;

    /// <summary>Preferred start after waking (after lunch, matching the meal-slot order).</summary>
    public const int PreferredAfterWakeMinutes = 420;

    /// <summary>
    /// The 15-minute-aligned start nearest to wake + 7 h (ties: earlier) in [wake + 2 h, sleep − 60 min − length] that avoids shifts
    /// (± 30 min), sleep blocks (± 60 min) and blocks already placed; null when nothing fits.
    /// </summary>
    public static DateTime? PlaceWorkout(int minutes, DateTime wakeUtc, DateTime sleepStartUtc, IEnumerable<TimeSpanUtc> shifts, IEnumerable<TimeSpanUtc> sleepBlocks, IEnumerable<TimeSpanUtc> taken)
    {
        var busy = shifts.Select(s => new TimeSpanUtc(s.StartUtc.AddMinutes(-ShiftBufferMinutes), s.EndUtc.AddMinutes(ShiftBufferMinutes)))
            .Concat(sleepBlocks.Select(s => new TimeSpanUtc(s.StartUtc.AddMinutes(-SleepBufferMinutes), s.EndUtc.AddMinutes(SleepBufferMinutes))))
            .Concat(taken)
            .ToList();
        var latest = sleepStartUtc.AddMinutes(-SleepBufferMinutes - minutes);
        var preferred = wakeUtc.AddMinutes(PreferredAfterWakeMinutes);
        DateTime? best = null;
        for (var c = Align(wakeUtc.AddMinutes(EarliestAfterWakeMinutes)); c <= latest; c = c.AddMinutes(15))
        {
            var end = c.AddMinutes(minutes);
            if (busy.Any(b => c < b.EndUtc && end > b.StartUtc))
            {
                continue;
            }

            if (best is null || Math.Abs((c - preferred).Ticks) < Math.Abs((best.Value - preferred).Ticks))
            {
                best = c;
            }
        }

        return best;
    }

    private static DateTime Align(DateTime utc)
    {
        var ticks = TimeSpan.FromMinutes(15).Ticks;
        var rem = utc.Ticks % ticks;
        return rem == 0 ? utc : new DateTime(utc.Ticks - rem + ticks, DateTimeKind.Utc);
    }

    private static bool Free(DateTime start, int minutes, IEnumerable<TimeSpanUtc> busy)
    {
        var end = start.AddMinutes(minutes);
        return !busy.Any(b => start < b.EndUtc && end > b.StartUtc);
    }

    public const int MealMaxMoveMinutes = 90;

    /// <summary>
    /// Keeps a meal at its anchored time unless something is in the way. It then moves in 5-minute steps (nearest first, ties earlier,
    /// at most 90 min, inside the waking day) clear of <paramref name="hard"/> (cab, travel, sleep, workout) and <paramref name="soft"/>
    /// (the shift, other meals). When only the shift cannot be avoided the meal is eaten at work; otherwise the anchored time is kept.
    /// </summary>
    public static DateTime PlaceMeal(DateTime start, int minutes, DateTime wakeUtc, DateTime sleepStartUtc, IReadOnlyCollection<TimeSpanUtc> hard, IReadOnlyCollection<TimeSpanUtc> soft)
    {
        var all = hard.Concat(soft).ToList();
        foreach (var busy in new[] { all, hard })
        {
            if (Free(start, minutes, busy))
            {
                return start;
            }

            for (var d = 5; d <= MealMaxMoveMinutes; d += 5)
            {
                foreach (var c in new[] { start.AddMinutes(-d), start.AddMinutes(d) })
                {
                    if (c >= wakeUtc && c.AddMinutes(minutes) <= sleepStartUtc && Free(c, minutes, busy))
                    {
                        return c;
                    }
                }
            }
        }

        return start;
    }

    public const int WindDownMinutes = 60;

    /// <summary>
    /// Adds an estimated sleep window for late, night and early shifts that have no planned sleep block. Late/night: from an hour after
    /// getting home. Early start (leaving before 08:00): ending 30 min before preparation.
    /// </summary>
    public static List<TimeSpanUtc> WithShiftSleep(IReadOnlyCollection<TimeSpanUtc> sleepBlocks, IEnumerable<(DateTime Start, DateTime First, DateTime Home)> shifts, int sleepMinutes, TimeZoneInfo zone)
    {
        var list = sleepBlocks.ToList();
        foreach (var (start, first, home) in shifts)
        {
            var local = TimeZoneHelper.UtcToLocal(start, zone);
            var dayStart = TimeZoneHelper.LocalToUtc(DateOnly.FromDateTime(local), TimeOnly.MinValue, zone);
            if (home >= dayStart.AddHours(22) || local.Hour < 4)
            {
                if (sleepBlocks.Any(b => b.StartUtc >= home.AddHours(-1) && b.StartUtc < home.AddHours(8)))
                {
                    continue;
                }

                var s = home.AddMinutes(WindDownMinutes);
                list.Add(new TimeSpanUtc(s, s.AddMinutes(sleepMinutes)));
            }
            else if (TimeZoneHelper.UtcToLocal(first, zone).Hour < 8)
            {
                if (sleepBlocks.Any(b => b.EndUtc > first.AddHours(-6) && b.EndUtc <= first.AddHours(1)))
                {
                    continue;
                }

                var e = first.AddMinutes(-30);
                list.Add(new TimeSpanUtc(e.AddMinutes(-sleepMinutes), e));
            }
        }

        return list;
    }

    /// <summary>
    /// Workout and meal blocks for one day. <paramref name="mealSlots"/> are the active plan's slots for the weekday.
    /// <paramref name="travel"/>: cab preparation and travel. <paramref name="pinned"/>: blocks the user moved, kept and planned around.
    /// <paramref name="movedAway"/>: blocks moved to another date. <paramref name="otherWorkouts"/>: workouts moved onto this date.
    /// </summary>
    public static IReadOnlyList<FitnessBlock> PlanDay(DateOnly date, IEnumerable<ScheduledWorkout> workouts, IEnumerable<PlannedMealSlot> mealSlots, IReadOnlyCollection<TimeSpanUtc> shifts, IReadOnlyCollection<TimeSpanUtc> sleepBlocks, TimeZoneInfo zone,
        IReadOnlyCollection<TimeSpanUtc>? travel = null, IReadOnlyDictionary<Guid, TimeSpanUtc>? pinned = null, IReadOnlySet<Guid>? movedAway = null, IReadOnlyList<TimeSpanUtc>? otherWorkouts = null)
    {
        otherWorkouts ??= [];
        TimeSpanUtc? Pinned(Guid id) => pinned?.GetValueOrDefault(id);
        var (wake, sleep) = DayFrame(date, sleepBlocks, zone);
        var day = DietRules.WeekdayOf(date);
        var list = new List<FitnessBlock>();
        var taken = new List<TimeSpanUtc>([.. otherWorkouts, .. travel ?? []]);
        var todays = workouts.Where(w => w.Day == day && TrainingWeek.Applies(w.WeekParity, date)).OrderBy(w => w.SortOrder).ThenBy(w => w.SlotId.ToString(), StringComparer.Ordinal).ToList();
        taken.AddRange(todays.Select(w => Pinned(WorkoutBlockId(date, w.SlotId))).OfType<TimeSpanUtc>());
        foreach (var w in todays)
        {
            var id = WorkoutBlockId(date, w.SlotId);
            if (movedAway?.Contains(id) == true)
            {
                continue;
            }

            var fixedTime = Pinned(id);
            if ((fixedTime?.StartUtc ?? PlaceWorkout(w.Minutes, wake, sleep, shifts, sleepBlocks, taken)) is not { } start)
            {
                continue;
            }

            var end = fixedTime?.EndUtc ?? start.AddMinutes(w.Minutes);
            if (fixedTime is null)
            {
                taken.Add(new TimeSpanUtc(start, end));
            }

            list.Add(new FitnessBlock(id, w.SlotId, WorkoutSource, w.RoutineId, RoutineItemKind.Workout, w.Title, start, end, WorkoutReminderMinutes));
        }

        var workout = list.FirstOrDefault(b => b.Kind == RoutineItemKind.Workout && b.RoutineId is not null) ?? list.FirstOrDefault();
        var dayStart = TimeZoneHelper.LocalToUtc(date, TimeOnly.MinValue, zone);
        var shift = shifts.Where(s => s.StartUtc >= dayStart && s.StartUtc < dayStart.AddDays(1)).OrderBy(s => s.StartUtc).FirstOrDefault();
        var meals = mealSlots.OrderBy(m => m.SortOrder).ThenBy(m => m.SlotId.ToString(), StringComparer.Ordinal).ToList();
        var hard = taken.Concat(sleepBlocks).ToList();
        var soft = shifts.Concat(meals.Select(m => Pinned(MealBlockId(date, m.SlotId))).OfType<TimeSpanUtc>()).ToList();
        var moved = otherWorkouts.Count > 0 ? otherWorkouts[0] : null;
        foreach (var m in meals)
        {
            var id = MealBlockId(date, m.SlotId);
            if (movedAway?.Contains(id) == true)
            {
                continue;
            }

            var workoutStart = workout?.StartUtc ?? moved?.StartUtc ?? wake.AddHours(9);
            var anchor = m.Anchor switch
            {
                MealAnchor.Wake => wake,
                MealAnchor.SleepStart => sleep,
                MealAnchor.WorkoutStart => workoutStart,
                MealAnchor.WorkoutEnd => workout?.EndUtc ?? moved?.EndUtc ?? workoutStart.AddMinutes(45),
                MealAnchor.ShiftStart => shift?.StartUtc ?? wake.AddHours(4),
                MealAnchor.ShiftEnd => shift?.EndUtc ?? wake.AddHours(13),
                _ => dayStart,
            };
            var fixedTime = Pinned(id);
            var start = fixedTime?.StartUtc ?? PlaceMeal(anchor.AddMinutes(m.OffsetMinutes), m.DurationMinutes, wake, sleep, hard, soft);
            var end = fixedTime?.EndUtc ?? start.AddMinutes(m.DurationMinutes);
            if (fixedTime is null)
            {
                soft.Add(new TimeSpanUtc(start, end));
            }

            list.Add(new FitnessBlock(id, m.SlotId, MealSource, null, RoutineItemKind.Meal, m.Name, start, end, m.ReminderEnabled ? 0 : null));
        }

        return list;
    }
}

/// <summary>Goal-aware feedback with inclusive product-vector boundaries; approval is required.</summary>
public static class FitnessFeedback
{
    /// <summary>The user's weekly gain range replaces the 0.18 / 0.60 defaults when given; rates inside the range change nothing.</summary>
    public static int Adjustment(FitnessGoal goal, decimal rate, decimal? minKg = null, decimal? maxKg = null) => goal != FitnessGoal.Lose && minKg is { } min && maxKg is { } max
        ? (rate < min ? 150 : rate > max ? -100 : 0)
        : goal == FitnessGoal.Lose
        ? (-rate >= 1m ? 150 : -rate <= 0.25m ? -100 : 0)
        : (rate <= 0.18m ? 150 : rate >= 0.6m ? -100 : 0);

    public static GainCheck Evaluate(IReadOnlyCollection<(DateOnly Date, decimal Kg)> readings, DateOnly today, FitnessGoal goal, decimal? minKg = null, decimal? maxKg = null)
    {
        var check = GainFeedback.Evaluate(readings, today);
        if (check.Advice == GainAdvice.WeighIn) return check;
        var change = Adjustment(goal, check.RatePerWeek!.Value, minKg, maxKg);
        return check with { KcalChange = change, Advice = change > 0 ? GainAdvice.IncreaseKcal : change < 0 ? GainAdvice.DecreaseKcal : GainAdvice.None };
    }
}

/// <param name="ExpectedKgPerWeek">Estimate from the calorie surplus.</param>
public sealed record GainTimeline(decimal ExpectedKgPerWeek, int? ExpectedWeeks, int? FastestWeeks, int? SlowestWeeks);

public sealed record IntakeCheck(int Days, int AvgKcal, int AvgProteinG, bool LowKcal, bool LowProtein);

/// <summary>Target-weight timeline, progress and adherence checks (estimates). Mirrors the device's GainPlanMath – same test vectors.</summary>
public static class GainPlanMath
{
    /// <summary>Conventional energy equivalent of 1 kg of body weight; actual weigh-ins replace it as soon as they exist.</summary>
    public const int KcalPerKg = 7700;

    public const int MinLoggedDays = 3;

    public const int IntakePercent = 90;

    public const int ConsistencyPercent = 75;

    public const int MinPlannedSessions = 4;

    public static decimal ExpectedKgPerWeek(int surplusKcal) => FitRound.Div(surplusKcal * 7L * 100, KcalPerKg) / 100m;

    public static int? WeeksTo(decimal remainingKg, decimal kgPerWeek)
    {
        var remaining = Grams(remainingKg);
        var rate = Grams(kgPerWeek);
        return remaining <= 0 ? 0 : rate <= 0 ? null : (int)((remaining + rate - 1) / rate);
    }

    public static GainTimeline Timeline(decimal currentKg, decimal targetKg, int surplusKcal, int minGramsPerWeek, int maxGramsPerWeek)
    {
        var left = targetKg - currentKg;
        var expected = ExpectedKgPerWeek(surplusKcal);
        return new GainTimeline(expected, WeeksTo(left, expected), WeeksTo(left, maxGramsPerWeek / 1000m), WeeksTo(left, minGramsPerWeek / 1000m));
    }

    public static DateOnly? ProjectedDate(decimal currentKg, decimal targetKg, decimal kgPerWeek, DateOnly today)
    {
        var remaining = Grams(targetKg - currentKg);
        var rate = Grams(kgPerWeek);
        return remaining <= 0 ? today : rate <= 0 ? null : today.AddDays((int)((remaining * 7 + rate - 1) / rate));
    }

    public static decimal Progress(decimal startKg, decimal currentKg, decimal targetKg) =>
        targetKg <= startKg ? (currentKg >= targetKg ? 1m : 0m) : Math.Clamp((currentKg - startKg) / (targetKg - startKg), 0m, 1m);

    /// <summary>Finished days with at least one logged meal; null with fewer than 3.</summary>
    public static IntakeCheck? Intake(IReadOnlyCollection<(decimal Kcal, decimal ProteinG)> days, int targetKcal, int targetProteinG)
    {
        if (days.Count < MinLoggedDays)
        {
            return null;
        }

        var kcal = (int)decimal.Round(days.Average(d => d.Kcal), 0, MidpointRounding.AwayFromZero);
        var protein = (int)decimal.Round(days.Average(d => d.ProteinG), 0, MidpointRounding.AwayFromZero);
        return new IntakeCheck(days.Count, kcal, protein, kcal * 100 < targetKcal * IntakePercent, protein * 100 < targetProteinG * IntakePercent);
    }

    public static bool IsInconsistent(int planned, int done) => planned >= MinPlannedSessions && done * 100 < planned * ConsistencyPercent;

    private static long Grams(decimal kg) => (long)decimal.Round(kg * 1000m, 0, MidpointRounding.AwayFromZero);
}
