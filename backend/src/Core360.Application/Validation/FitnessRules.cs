using System.Text.Json;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

// Home fitness and weight-gain diet rules. The device mirrors them in features/forms/entity_forms.dart (editor) and
// core/domain/fitness.dart (shared maths and the planner), so offline edits are checked the same way.

public sealed class EquipmentItemValidator : IEntityValidator<EquipmentItem>
{
    public Task ValidateAsync(EquipmentItem e, EquipmentItem? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Quantity is < 1 or > 50, nameof(e.Quantity), "Quantity must be between 1 and 50.");
        ctx.Errors.When(e.LoadGrams is < 1 or > 200_000, nameof(e.LoadGrams), "Load must be between 1 g and 200 kg.");
        ctx.Errors.When(e.Type is EquipmentType.Dumbbell or EquipmentType.Kettlebell && e.LoadGrams is null, nameof(e.LoadGrams), "Enter the weight of one item.");
        return Task.CompletedTask;
    }
}

public sealed class ExerciseDefinitionValidator : IEntityValidator<ExerciseDefinition>
{
    private static readonly HashSet<string> EquipmentNames = new(Enum.GetNames<EquipmentType>().Select(n => char.ToLowerInvariant(n[0]) + n[1..]), StringComparer.Ordinal);

    public Task ValidateAsync(ExerciseDefinition e, ExerciseDefinition? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.Met is < 1m or > 20m, nameof(e.Met), "MET must be between 1 and 20.");
        err.When(e.Kind == ExerciseKind.Timed && e.DefaultDurationSeconds is not > 0, nameof(e.DefaultDurationSeconds), "Duration must be greater than 0.");
        err.When(e.DefaultDurationSeconds is > 3600, nameof(e.DefaultDurationSeconds), "Duration must be at most 1 hour.");
        err.When(e.Kind == ExerciseKind.Reps && e.RepMin is not > 0, nameof(e.RepMin), "Enter the lowest reps of the range.");
        err.When(e.RepMin is > 200 || e.RepMax is < 1 or > 200 || (e.RepMin is { } lo && e.RepMax is { } hi && lo > hi), nameof(e.RepMax), "Rep range must be between 1 and 200, low to high.");
        err.When((e.Cues ?? string.Empty).Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Length > 5, nameof(e.Cues), "Use at most 5 cue lines.");
        var unknown = (e.RequiredEquipment ?? string.Empty).Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(n => !EquipmentNames.Contains(n)).ToList();
        err.When(unknown.Count > 0, nameof(e.RequiredEquipment), $"Unknown equipment: {string.Join(", ", unknown)}.");
        LoadRules.Check(e.DefaultLoadCount, e.DefaultLoadGrams, nameof(e.DefaultLoadCount), err);
        err.When(e.HarderVariationId == e.Id, nameof(e.HarderVariationId), "An exercise cannot be its own harder variation.");
        return Task.CompletedTask;
    }
}

internal static class LoadRules
{
    public static void Check(int? count, int? grams, string field, ValidationErrors err)
    {
        err.When((count is null) != (grams is null), field, "Enter both the number of items and the weight of each, or neither.");
        err.When(count is < 1 or > 10, field, "Use 1 to 10 items.");
        err.When(grams is < 1 or > 200_000, field, "Load must be between 1 g and 200 kg.");
    }

    public static void Rest(int? seconds, string field, ValidationErrors err) =>
        err.When(seconds is < 0 or > 600, field, "Rest must be between 0 and 600 seconds.");
}

/// <summary>Rests 0–600 s, 1–10 rounds. Built-in routines are read-only except through approved progression of their steps.</summary>
public sealed class WorkoutRoutineValidator : IEntityValidator<WorkoutRoutine>
{
    public Task ValidateAsync(WorkoutRoutine e, WorkoutRoutine? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        LoadRules.Rest(e.RestBetweenExercisesSeconds, nameof(e.RestBetweenExercisesSeconds), err);
        LoadRules.Rest(e.RestBetweenSetsSeconds, nameof(e.RestBetweenSetsSeconds), err);
        err.When(e.GetReadySeconds is < 0 or > 600, nameof(e.GetReadySeconds), "Get-ready time must be between 0 and 600 seconds.");
        err.When(e.Rounds is < 1 or > 10, nameof(e.Rounds), "Rounds must be between 1 and 10.");
        if (previous is { IsBuiltIn: true } && !e.IsDeleted)
        {
            var changed = previous.Name != e.Name || previous.Goal != e.Goal || previous.GetReadySeconds != e.GetReadySeconds || previous.Rounds != e.Rounds
                || previous.RestBetweenExercisesSeconds != e.RestBetweenExercisesSeconds || previous.RestBetweenSetsSeconds != e.RestBetweenSetsSeconds || !e.IsBuiltIn;
            err.When(changed, "id", "Built-in routines are read-only – duplicate it to make an editable copy.");
        }

        err.When(previous is { IsBuiltIn: false } && e.IsBuiltIn, nameof(e.IsBuiltIn), "A routine cannot become built-in.");
        return Task.CompletedTask;
    }
}

/// <summary>Sets 1–10, duration &gt; 0 for timed exercises, a rep range for rep exercises, rest 0–600 s.</summary>
public sealed class RoutineStepValidator : IEntityValidator<RoutineStep>
{
    public async Task ValidateAsync(RoutineStep e, RoutineStep? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.Sets is < 1 or > 10, nameof(e.Sets), "Sets must be between 1 and 10.");
        err.When(e.DurationSeconds is <= 0 or > 3600, nameof(e.DurationSeconds), "Duration must be greater than 0 and at most 1 hour.");
        err.When(e.RepMin is < 1 or > 200 || e.RepMax is < 1 or > 200 || (e.RepMin is { } lo && e.RepMax is { } hi && lo > hi), nameof(e.RepMax), "Rep range must be between 1 and 200, low to high.");
        LoadRules.Rest(e.RestSecondsOverride, nameof(e.RestSecondsOverride), err);
        LoadRules.Check(e.LoadCount, e.LoadGrams, nameof(e.LoadCount), err);
        var exercise = await ctx.Db.Set<ExerciseDefinition>().AsNoTracking().FirstOrDefaultAsync(x => x.Id == e.ExerciseId, ct);
        err.When(exercise?.Kind == ExerciseKind.Timed && e.DurationSeconds is null, nameof(e.DurationSeconds), "Timed exercises need a duration.");
        err.When(exercise?.Kind == ExerciseKind.Reps && e.RepMin is null, nameof(e.RepMin), "Rep exercises need a target rep range.");
    }
}

public sealed class WorkoutSessionValidator : IEntityValidator<WorkoutSession>
{
    public Task ValidateAsync(WorkoutSession e, WorkoutSession? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.EndedAtUtc < e.StartedAtUtc, nameof(e.EndedAtUtc), "The end must be after the start.");
        err.When(e.EndedAtUtc - e.StartedAtUtc > TimeSpan.FromHours(6), nameof(e.EndedAtUtc), "A session can last at most 6 hours.");
        err.When(e.Rpe is < 1 or > 10, nameof(e.Rpe), "RPE must be between 1 and 10.");
        err.When(e.ActiveSeconds < 0 || e.ActiveSeconds > 6 * 3600, nameof(e.ActiveSeconds), "Active time is out of range.");
        err.When(e.EstimatedKcal is < 0 or > 5000, nameof(e.EstimatedKcal), "Calorie estimate is out of range.");
        err.When(e.BodyWeightKg is < 20m or > 400m, nameof(e.BodyWeightKg), "Body weight is out of range.");
        err.When(!ValidResults(e.Results), nameof(e.Results), "Results must be a JSON list of step results.");
        return Task.CompletedTask;
    }

    private static bool ValidResults(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.ValueKind != JsonValueKind.Array || doc.RootElement.GetArrayLength() > 200)
            {
                return false;
            }

            foreach (var item in doc.RootElement.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object)
                {
                    return false;
                }

                if (item.TryGetProperty("actualSeconds", out var secs) && (secs.ValueKind != JsonValueKind.Number || secs.GetInt32() < 0))
                {
                    return false;
                }

                if (item.TryGetProperty("reps", out var reps) && (reps.ValueKind != JsonValueKind.Array || reps.EnumerateArray().Any(r => r.ValueKind != JsonValueKind.Number || r.GetInt32() is < 0 or > 500)))
                {
                    return false;
                }
            }

            return true;
        }
        catch (Exception ex) when (ex is JsonException or FormatException or InvalidOperationException)
        {
            return false;
        }
    }
}

/// <summary>Weekly template: routines for strength/conditioning, A/B parity, and conditioning at most twice a week (weight gain).</summary>
public sealed class WorkoutScheduleSlotValidator : IEntityValidator<WorkoutScheduleSlot>
{
    public const int MaxConditioningPerWeek = 2;

    public async Task ValidateAsync(WorkoutScheduleSlot e, WorkoutScheduleSlot? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.WeekParity is < 0 or > 2, nameof(e.WeekParity), "Week must be every week (0), week A (1) or week B (2).");
        err.When(e.Kind != TrainingSlotKind.Walk && e.WorkoutRoutineId is null, nameof(e.WorkoutRoutineId), "Choose the routine for this day.");
        err.When(e.DurationMinutes is < 5 or > 240, nameof(e.DurationMinutes), "Duration must be between 5 and 240 minutes.");
        if (e.Kind != TrainingSlotKind.Conditioning || !e.IsActive || e.IsDeleted)
        {
            return;
        }

        var others = await ctx.Db.Set<WorkoutScheduleSlot>().AsNoTracking()
            .Where(x => x.Id != e.Id && !x.IsDeleted && x.IsActive && x.Kind == TrainingSlotKind.Conditioning).Select(x => x.WeekParity).ToListAsync(ct);
        others.Add(e.WeekParity);
        var weekA = others.Count(p => p is 0 or 1);
        var weekB = others.Count(p => p is 0 or 2);
        err.When(Math.Max(weekA, weekB) > MaxConditioningPerWeek, nameof(e.Kind), "Conditioning is limited to twice a week while gaining weight.");
    }
}

public sealed class FoodItemValidator : IEntityValidator<FoodItem>
{
    public Task ValidateAsync(FoodItem e, FoodItem? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.ServingSize is <= 0m or > 5000m, nameof(e.ServingSize), "Serving size must be between 0 and 5000.");
        err.When(e.ServingUnit is not ("g" or "ml"), nameof(e.ServingUnit), "Serving unit must be g or ml.");
        err.When(e.Kcal is < 0m or > 5000m, nameof(e.Kcal), "Calories must be between 0 and 5000 per serving.");
        foreach (var (name, v) in new[] { (nameof(e.ProteinG), e.ProteinG), (nameof(e.CarbsG), e.CarbsG), (nameof(e.FatG), e.FatG) })
        {
            err.When(v is < 0m or > 500m, name, "Grams must be between 0 and 500 per serving.");
        }

        return Task.CompletedTask;
    }
}

/// <summary>One day per weekday in a plan; a day's existing items must respect that weekday's diet rules.</summary>
public sealed class MealPlanDayValidator : IEntityValidator<MealPlanDay>
{
    public async Task ValidateAsync(MealPlanDay e, MealPlanDay? previous, WriteContext ctx, CancellationToken ct)
    {
        if (e.IsDeleted)
        {
            return;
        }

        var duplicate = await ctx.Db.Set<MealPlanDay>().AsNoTracking().AnyAsync(x => x.Id != e.Id && !x.IsDeleted && x.MealPlanId == e.MealPlanId && x.DayOfWeek == e.DayOfWeek, ct);
        ctx.Errors.When(duplicate, nameof(e.DayOfWeek), "This plan already has that weekday.");
        var slotIds = await ctx.Db.Set<MealSlot>().AsNoTracking().Where(s => s.MealPlanDayId == e.Id && !s.IsDeleted).Select(s => s.Id).ToListAsync(ct);
        var foodIds = await ctx.Db.Set<MealSlotItem>().AsNoTracking().Where(i => slotIds.Contains(i.MealSlotId) && !i.IsDeleted).Select(i => i.FoodItemId).ToListAsync(ct);
        var bad = await DietRuleCheck.ForbiddenFoodsAsync(ctx, e.DayOfWeek, foodIds, ct);
        ctx.Errors.When(bad.Count > 0, nameof(e.DayOfWeek), $"{e.DayOfWeek} does not allow: {string.Join(", ", bad)}.");
    }
}

public sealed class MealSlotValidator : IEntityValidator<MealSlot>
{
    public Task ValidateAsync(MealSlot e, MealSlot? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.OffsetMinutes is < -1440 or > 1440, nameof(e.OffsetMinutes), "Offset must be within 24 hours of the anchor.");
        ctx.Errors.When(e.DurationMinutes is < 5 or > 240, nameof(e.DurationMinutes), "Duration must be between 5 and 240 minutes.");
        return Task.CompletedTask;
    }
}

/// <summary>Servings 0.25–20, and the food must be allowed on the slot's weekday (Saturday → no non-veg).</summary>
public sealed class MealSlotItemValidator : IEntityValidator<MealSlotItem>
{
    public async Task ValidateAsync(MealSlotItem e, MealSlotItem? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Servings is < 0.25m or > 20m, nameof(e.Servings), "Servings must be between 0.25 and 20.");
        if (e.IsDeleted)
        {
            return;
        }

        var dayId = await ctx.Db.Set<MealSlot>().AsNoTracking().Where(s => s.Id == e.MealSlotId).Select(s => (Guid?)s.MealPlanDayId).FirstOrDefaultAsync(ct);
        var day = dayId is null ? null : await ctx.Db.Set<MealPlanDay>().AsNoTracking().FirstOrDefaultAsync(d => d.Id == dayId, ct);
        if (day is null)
        {
            return;
        }

        var bad = await DietRuleCheck.ForbiddenFoodsAsync(ctx, day.DayOfWeek, [e.FoodItemId], ct);
        ctx.Errors.When(bad.Count > 0, nameof(e.FoodItemId), $"{bad.FirstOrDefault()} is not allowed on {day.DayOfWeek}.");
    }
}

internal static class DietRuleCheck
{
    public static async Task<List<string>> ForbiddenFoodsAsync(WriteContext ctx, Weekday day, IReadOnlyCollection<Guid> foodIds, CancellationToken ct)
    {
        if (foodIds.Count == 0)
        {
            return [];
        }

        var rules = await ctx.Db.Set<DietRule>().AsNoTracking().Where(r => !r.IsDeleted && r.IsActive && r.DayOfWeek == day).ToListAsync(ct);
        if (rules.Count == 0)
        {
            return [];
        }

        var foods = await ctx.Db.Set<FoodItem>().AsNoTracking().Where(f => foodIds.Contains(f.Id)).ToListAsync(ct);
        return foods.Where(f => DietRules.IsForbidden(f.DietClass, day, rules)).Select(f => f.Name).Distinct().ToList();
    }
}

public sealed class DietRuleValidator : IEntityValidator<DietRule>
{
    public async Task ValidateAsync(DietRule e, DietRule? previous, WriteContext ctx, CancellationToken ct)
    {
        var names = e.ForbiddenClasses.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        ctx.Errors.When(names.Length == 0, nameof(e.ForbiddenClasses), "Choose at least one food class to avoid.");
        ctx.Errors.When(names.Any(n => n is not ("veg" or "egg" or "nonVeg")), nameof(e.ForbiddenClasses), "Food classes are veg, egg or nonVeg.");
        var duplicate = !e.IsDeleted && e.IsActive && await ctx.Db.Set<DietRule>().AsNoTracking().AnyAsync(x => x.Id != e.Id && !x.IsDeleted && x.IsActive && x.DayOfWeek == e.DayOfWeek, ct);
        ctx.Errors.When(duplicate, nameof(e.DayOfWeek), "There is already an active rule for this weekday – edit it instead.");
    }
}

/// <summary>Diet setup ranges on the planning profile.</summary>
public sealed class DietProfileValidator : IEntityValidator<PlanningProfile>
{
    public Task ValidateAsync(PlanningProfile e, PlanningProfile? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.CalorieSurplusKcal is < 250 or > 500, nameof(e.CalorieSurplusKcal), "The surplus must be between +250 and +500 kcal.");
        err.When(e.CalorieAdjustmentKcal is < -500 or > 500, nameof(e.CalorieAdjustmentKcal), "Adjustments must stay within ±500 kcal.");
        err.When(e.ProteinPerKg is < 1.6m or > 2.2m, nameof(e.ProteinPerKg), "Protein must be between 1.6 and 2.2 g per kg.");
        err.When(e.FatPercent is < 25 or > 30, nameof(e.FatPercent), "Fat must be 25–30 % of calories.");
        err.When(e.HeightCm is < 120 or > 230, nameof(e.HeightCm), "Height must be between 120 and 230 cm.");
        err.When(e.BirthYear is { } y && (y < 1920 || y > ctx.NowUtc.Year - 13), nameof(e.BirthYear), "Enter a valid birth year (13 or older).");
        err.When(e.GainRateMinGramsPerWeek < 0 || e.GainRateMaxGramsPerWeek > 1500 || e.GainRateMinGramsPerWeek >= e.GainRateMaxGramsPerWeek, nameof(e.GainRateMaxGramsPerWeek),
            "The weekly gain range must be low to high, up to 1.5 kg.");
        return Task.CompletedTask;
    }
}

/// <summary>
/// Workout and meal planner blocks. Regenerated when a shift moves (called by <see cref="RoutineShiftHook"/> after the routine blocks so
/// the new sleep blocks are known) and when the weekly template or meal plan changes. User-edited blocks are never touched.
/// Mirrors <c>mobile/lib/core/domain/fitness.dart</c> (reconcileFitnessDays).
/// </summary>
public static class FitnessPlanSync
{
    public static async Task ReplanAsync(WriteContext ctx, IReadOnlyCollection<DateOnly> dates, WorkShift? pending, CancellationToken ct, WorkoutScheduleSlot? pendingSlot = null, MealSlot? pendingMeal = null)
    {
        var slots = (await ctx.Db.Set<WorkoutScheduleSlot>().AsNoTracking().Where(s => !s.IsDeleted && s.IsActive).ToListAsync(ct))
            .Where(s => s.Id != pendingSlot?.Id).ToList();
        if (pendingSlot is { IsDeleted: false, IsActive: true })
        {
            slots.Add(pendingSlot);
        }

        var plan = (await ctx.Db.Set<MealPlan>().AsNoTracking().Where(p => !p.IsDeleted && p.IsActive).ToListAsync(ct)).OrderBy(p => p.Id.ToString(), StringComparer.Ordinal).FirstOrDefault();
        var existing = await ctx.Db.Set<CalendarEvent>().IgnoreQueryFilters()
            .Where(e => e.UserId == ctx.UserId && e.RoutineDate != null && dates.Contains(e.RoutineDate.Value) && e.RoutineItemId != null && e.RoutineShiftId == null && e.LinkedEntityType != null)
            .ToListAsync(ct);
        if (slots.Count == 0 && plan is null && existing.Count == 0)
        {
            return;
        }

        var user = await ctx.Db.Users.AsNoTracking().FirstAsync(u => u.Id == ctx.UserId, ct);
        var zone = TimeZoneHelper.Resolve(user.TimeZone);
        var workouts = await ScheduledAsync(ctx, slots, ct);
        var days = plan is null ? [] : await ctx.Db.Set<MealPlanDay>().AsNoTracking().Where(d => d.MealPlanId == plan.Id && !d.IsDeleted).ToListAsync(ct);
        var dayIds = days.Select(d => d.Id).ToList();
        var mealSlots = (await ctx.Db.Set<MealSlot>().AsNoTracking().Where(s => dayIds.Contains(s.MealPlanDayId) && !s.IsDeleted).ToListAsync(ct))
            .Where(s => s.Id != pendingMeal?.Id).ToList();
        if (pendingMeal is { IsDeleted: false } && dayIds.Contains(pendingMeal.MealPlanDayId))
        {
            mealSlots.Add(pendingMeal);
        }

        var from = dates.Min().AddDays(-1);
        var to = dates.Max().AddDays(1);
        var shifts = (await ctx.Db.Set<WorkShift>().Where(s => s.ShiftDate >= from && s.ShiftDate <= to && !s.IsDeleted).ToListAsync(ct))
            .Where(s => pending is null || s.Id != pending.Id).ToList();
        if (pending is not null)
        {
            shifts.Add(pending);
        }

        var windowStart = TimeZoneHelper.LocalToUtc(from, TimeOnly.MinValue, zone);
        var windowEnd = TimeZoneHelper.LocalToUtc(to.AddDays(1), TimeOnly.MinValue, zone);
        // Tracked query: picks up sleep blocks the routine hook just moved; new ones are still in SideEffects.
        var sleep = (await ctx.Db.Set<CalendarEvent>().Where(e => e.RoutineKind == RoutineItemKind.Sleep && e.StartUtc < windowEnd && e.EndUtc > windowStart).ToListAsync(ct))
            .Concat(ctx.SideEffects.OfType<CalendarEvent>().Where(e => e.RoutineKind == RoutineItemKind.Sleep))
            .Where(e => !e.IsDeleted).DistinctBy(e => e.Id).Select(e => new TimeSpanUtc(e.StartUtc, e.EndUtc)).ToList();
        var active = shifts.Where(RoutinePlanner.IsActiveShift).Select(s => (Shift: s, Blocks: ShiftSyncCalculator.Protected(s))).ToList();
        var shiftSpans = active.Select(a => new TimeSpanUtc(a.Shift.StartUtc, a.Shift.EndUtc.AddMinutes(a.Shift.OvertimeMinutes))).ToList();
        // Cab preparation and travel are never overlapped; shifts without a planned sleep block get an estimated recovery window.
        var travel = active.SelectMany(a => a.Blocks).Where(b => b.Id != "shift").Select(b => new TimeSpanUtc(b.StartUtc, b.EndUtc)).ToList();
        var sleepTarget = await ctx.Db.Set<PlanningProfile>().AsNoTracking().Where(p => !p.IsDeleted).Select(p => (int?)p.SleepTargetMinutes).FirstOrDefaultAsync(ct) ?? 480;
        sleep = FitnessPlanner.WithShiftSleep(sleep, active.Select(a => (a.Shift.StartUtc, a.Blocks.Min(b => b.StartUtc), a.Blocks.Max(b => b.EndUtc))), sleepTarget, zone);

        // Blocks the user (or a make-up session) moved: kept in place, and never re-created on their original date.
        var candidateIds = dates.SelectMany(d => slots.Select(s => FitnessPlanner.WorkoutBlockId(d, s.Id)).Concat(mealSlots.Select(m => FitnessPlanner.MealBlockId(d, m.Id)))).ToHashSet();
        var elsewhere = (await ctx.Db.Set<CalendarEvent>().IgnoreQueryFilters().AsNoTracking()
            .Where(e => e.UserId == ctx.UserId && candidateIds.Contains(e.Id) && (e.RoutineDate == null || !dates.Contains(e.RoutineDate.Value))).Select(e => e.Id).ToListAsync(ct)).ToHashSet();

        var protectedIds = (await ctx.Db.Set<RoutineLog>().AsNoTracking()
            .Where(l => !l.IsDeleted && l.CalendarEventId != null && l.Status != RoutineLogStatus.Skipped)
            .Select(l => l.CalendarEventId!.Value).ToListAsync(ct)).ToHashSet();
        var completedSessions = await ctx.Db.Set<WorkoutSession>().AsNoTracking()
            .Where(w => !w.IsDeleted && dates.Contains(w.Date) && w.Status != WorkoutSessionStatus.Abandoned).ToListAsync(ct);
        foreach (var e in existing.Where(e => e.LinkedEntityType == nameof(WorkoutRoutine)))
        {
            if (completedSessions.Any(w => w.Date == e.RoutineDate && w.WorkoutRoutineId == e.LinkedEntityId)) protectedIds.Add(e.Id);
        }
        foreach (var date in dates)
        {
            var dayRow = days.FirstOrDefault(d => d.DayOfWeek == DietRules.WeekdayOf(date));
            var meals = dayRow is null ? [] : mealSlots.Where(s => s.MealPlanDayId == dayRow.Id)
                .Select(s => new PlannedMealSlot(s.Id, s.Name, s.Anchor, s.OffsetMinutes, s.DurationMinutes, s.ReminderEnabled, s.SortOrder)).ToList();
            var pinned = existing.Where(e => e.RoutineDate == date && e.IsUserEdited && !e.IsDeleted).ToDictionary(e => e.Id, e => new TimeSpanUtc(e.StartUtc, e.EndUtc));
            var ownIds = workouts.Select(w => FitnessPlanner.WorkoutBlockId(date, w.SlotId)).ToHashSet();
            var otherWorkouts = existing.Where(e => pinned.ContainsKey(e.Id) && e.RoutineKind == RoutineItemKind.Workout && !ownIds.Contains(e.Id))
                .OrderBy(e => e.StartUtc).Select(e => new TimeSpanUtc(e.StartUtc, e.EndUtc)).ToList();
            var movedAway = existing.Where(e => e.RoutineDate != date).Select(e => e.Id).Concat(elsewhere).ToHashSet();
            var desired = FitnessPlanner.PlanDay(date, workouts, meals, shiftSpans, sleep, zone, travel, pinned, movedAway, otherWorkouts);
            Apply(existing.Where(e => e.RoutineDate == date).ToList(), desired, date, ctx, protectedIds);
        }
    }

    public static async Task<List<ScheduledWorkout>> ScheduledAsync(WriteContext ctx, IReadOnlyCollection<WorkoutScheduleSlot> slots, CancellationToken ct)
    {
        var routineIds = slots.Where(s => s.WorkoutRoutineId != null).Select(s => s.WorkoutRoutineId!.Value).Distinct().ToList();
        var routines = await ctx.Db.Set<WorkoutRoutine>().AsNoTracking().Where(r => routineIds.Contains(r.Id) && !r.IsDeleted).ToListAsync(ct);
        var steps = await ctx.Db.Set<RoutineStep>().AsNoTracking().Where(s => routineIds.Contains(s.WorkoutRoutineId) && !s.IsDeleted).ToListAsync(ct);
        var exerciseIds = steps.Select(s => s.ExerciseId).Distinct().ToList();
        var exercises = await ctx.Db.Set<ExerciseDefinition>().AsNoTracking().Where(x => exerciseIds.Contains(x.Id)).ToDictionaryAsync(x => x.Id, ct);
        var list = new List<ScheduledWorkout>();
        foreach (var slot in slots)
        {
            var routine = routines.FirstOrDefault(r => r.Id == slot.WorkoutRoutineId);
            if (slot.Kind != TrainingSlotKind.Walk && routine is null)
            {
                continue;
            }

            var minutes = slot.DurationMinutes ?? 30;
            var title = "Light walk";
            if (routine is not null)
            {
                var plans = StepPlans(steps.Where(s => s.WorkoutRoutineId == routine.Id), exercises);
                var timeline = WorkoutMath.Timeline(plans, routine.GetReadySeconds, routine.RestBetweenExercisesSeconds, routine.RestBetweenSetsSeconds, routine.Rounds);
                minutes = WorkoutMath.BlockMinutes(timeline, plans, routine.GetReadySeconds);
                title = $"{(slot.Kind == TrainingSlotKind.Conditioning ? "Conditioning" : "Workout")}: {routine.Name}";
            }

            list.Add(new ScheduledWorkout(slot.Id, slot.DayOfWeek, slot.WeekParity, slot.Kind, routine?.Id, slot.IsOptional ? $"{title} (optional)" : title, minutes, slot.IsOptional, slot.SortOrder));
        }

        return list;
    }

    public static List<StepPlan> StepPlans(IEnumerable<RoutineStep> steps, IReadOnlyDictionary<Guid, ExerciseDefinition> exercises) =>
        steps.OrderBy(s => s.SortOrder).ThenBy(s => s.Id.ToString(), StringComparer.Ordinal)
            .Select(s =>
            {
                var x = exercises.GetValueOrDefault(s.ExerciseId);
                return new StepPlan(x?.Kind ?? ExerciseKind.Reps, s.Sets, s.DurationSeconds, s.RepMax, s.RestSecondsOverride, s.IsPerSide, s.SlowTempo, x?.Met ?? 3.5m);
            })
            .ToList();

    private static void Apply(List<CalendarEvent> existing, IReadOnlyList<FitnessBlock> desired, DateOnly date, WriteContext ctx, HashSet<Guid> protectedIds)
    {
        var wanted = desired.Select(d => d.Id).ToHashSet();
        foreach (var e in existing.Where(e => !e.IsDeleted && !e.IsUserEdited && !protectedIds.Contains(e.Id) && !wanted.Contains(e.Id)))
        {
            e.IsDeleted = true;
            e.DeletedAtUtc = ctx.NowUtc;
            Touch(e, ctx);
        }

        foreach (var block in desired)
        {
            var e = existing.FirstOrDefault(x => x.Id == block.Id);
            if (e is null)
            {
                var created = new CalendarEvent { Id = block.Id };
                Fill(created, block, date);
                ctx.SideEffects.Add(created);
                continue;
            }

            if (e.IsUserEdited || protectedIds.Contains(e.Id))
            {
                continue;
            }

            var changed = e.IsDeleted || e.Title != block.Title || e.StartUtc != block.StartUtc || e.EndUtc != block.EndUtc || e.ReminderMinutesBefore != block.ReminderMinutesBefore;
            if (!changed)
            {
                continue;
            }

            e.IsDeleted = false;
            e.DeletedAtUtc = null;
            Fill(e, block, date);
            Touch(e, ctx);
        }
    }

    private static void Fill(CalendarEvent e, FitnessBlock block, DateOnly date)
    {
        e.Title = block.Title;
        e.EventType = EventType.TimeBlock;
        e.StartUtc = block.StartUtc;
        e.EndUtc = block.EndUtc;
        e.ReminderMinutesBefore = block.ReminderMinutesBefore;
        e.RoutineItemId = block.SourceId;
        e.RoutineShiftId = null;
        e.RoutineDate = date;
        e.RoutineKind = block.Kind;
        e.LinkedEntityType = block.RoutineId is null ? block.SourceType : nameof(WorkoutRoutine);
        e.LinkedEntityId = block.RoutineId ?? block.SourceId;
        e.Description = block.Kind == RoutineItemKind.Workout ? "From your training plan" : "From your meal plan";
    }

    private static void Touch(CalendarEvent e, WriteContext ctx)
    {
        e.Version++;
        e.UpdatedAtUtc = ctx.NowUtc;
        ctx.Db.SyncChanges.Add(new SyncChange
        {
            UserId = ctx.UserId,
            EntityType = nameof(CalendarEvent),
            EntityId = e.Id,
            Version = e.Version,
            IsDeleted = e.IsDeleted,
            ChangedAtUtc = ctx.NowUtc,
        });
    }

    /// <summary>Today and the next 6 days in the user's zone (template and plan edits re-plan the coming week).</summary>
    public static async Task<List<DateOnly>> NextWeekAsync(WriteContext ctx, CancellationToken ct)
    {
        var user = await ctx.Db.Users.AsNoTracking().FirstAsync(u => u.Id == ctx.UserId, ct);
        var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(ctx.NowUtc, TimeZoneHelper.Resolve(user.TimeZone)));
        return Enumerable.Range(0, 7).Select(today.AddDays).ToList();
    }
}

public sealed class WorkoutSlotPlanHook : IEntityWriteHook<WorkoutScheduleSlot>
{
    public async Task OnWritingAsync(WorkoutScheduleSlot e, WorkoutScheduleSlot? previous, WriteContext ctx, CancellationToken ct) =>
        await FitnessPlanSync.ReplanAsync(ctx, await FitnessPlanSync.NextWeekAsync(ctx, ct), null, ct, pendingSlot: e);
}

public sealed class MealSlotPlanHook : IEntityWriteHook<MealSlot>
{
    public async Task OnWritingAsync(MealSlot e, MealSlot? previous, WriteContext ctx, CancellationToken ct) =>
        await FitnessPlanSync.ReplanAsync(ctx, await FitnessPlanSync.NextWeekAsync(ctx, ct), null, ct, pendingMeal: e);
}

/// <summary>A new session writes the workout log (HealthRecord, minutes) so health history and reviews include it (device: local hook).</summary>
public sealed class WorkoutSessionLogHook : IEntityWriteHook<WorkoutSession>
{
    public async Task OnWritingAsync(WorkoutSession e, WorkoutSession? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is not null || e.HealthRecordId is not null || e.IsDeleted)
        {
            return;
        }

        var id = FitnessIds.SessionLog(e.Id);
        e.HealthRecordId = id;
        if (await ctx.Db.Set<HealthRecord>().IgnoreQueryFilters().AnyAsync(r => r.Id == id && r.UserId == ctx.UserId, ct))
        {
            return;
        }

        ctx.SideEffects.Add(new HealthRecord
        {
            Id = id,
            Date = e.Date,
            Metric = HealthMetric.Workout,
            Value = Math.Max(1, (int)Math.Round((e.EndedAtUtc - e.StartedAtUtc).TotalMinutes)),
            Unit = "min",
            StartUtc = e.StartedAtUtc,
            EndUtc = e.EndedAtUtc,
            Source = HealthRecordSource.Manual,
            Notes = $"{e.RoutineName} · ≈ {e.EstimatedKcal} kcal (estimate)",
        });
    }
}
