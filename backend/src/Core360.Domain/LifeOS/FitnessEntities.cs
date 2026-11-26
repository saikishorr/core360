using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

// Home fitness and weight-gain nutrition. Body weight stays in HealthRecord (Metric = Weight, kg); workouts and meals
// eaten are still logged as HealthRecord rows (Workout = minutes, Meal = kcal) so health history and reviews keep working.
// Equipment loads are integer grams (never floating point).

/// <summary>Calendar weekday, stored by name ("Saturday"). Own enum so it is converted like every other domain enum.</summary>
public enum Weekday { Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday }

public enum EquipmentType { Dumbbell, Kettlebell, Band, Mat, Bench, PullUpBar, Other }

/// <summary>Equipment the user owns. A mat and body weight are always available and need no row.</summary>
public sealed class EquipmentItem : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public EquipmentType Type { get; set; }

    /// <summary>Load of one item in grams (e.g. 10 000 for a 10 kg dumbbell); null for unloaded equipment.</summary>
    public int? LoadGrams { get; set; }

    public int Quantity { get; set; } = 1;

    public bool IsBuiltIn { get; set; }

    public string? Notes { get; set; }
}

public enum ExerciseKind { Timed, Reps }

public sealed class ExerciseDefinition : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public ExerciseKind Kind { get; set; }

    /// <summary>Comma-separated muscle groups, e.g. "quads,glutes".</summary>
    public string? MuscleGroups { get; set; }

    /// <summary>Comma-separated <see cref="EquipmentType"/> names in camelCase ("dumbbell"); empty = body weight / mat only.</summary>
    public string? RequiredEquipment { get; set; }

    public int? DefaultDurationSeconds { get; set; }

    public int? RepMin { get; set; }

    public int? RepMax { get; set; }

    /// <summary>Metabolic equivalent used for the calorie estimate (estimate only).</summary>
    public decimal Met { get; set; } = 3.5m;

    /// <summary>3–5 coaching cues, one per line.</summary>
    public string? Cues { get; set; }

    public bool IsPerSide { get; set; }

    /// <summary>Key of the bundled illustration (original art or a neutral muscle-group icon); replaceable later.</summary>
    public string? IllustrationKey { get; set; }

    /// <summary>Load the exercise is normally done with: <see cref="DefaultLoadCount"/> items of <see cref="DefaultLoadGrams"/> each.</summary>
    public int? DefaultLoadCount { get; set; }

    public int? DefaultLoadGrams { get; set; }

    /// <summary>Next rung of the variation ladder used by progressive overload with fixed weights.</summary>
    public Guid? HarderVariationId { get; set; }

    public bool IsBuiltIn { get; set; }

    public string? Notes { get; set; }
}

public enum WorkoutGoal { Conditioning, Strength, Hypertrophy, Mobility }

public sealed class WorkoutRoutine : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public WorkoutGoal Goal { get; set; }

    public int GetReadySeconds { get; set; } = 10;

    public int RestBetweenExercisesSeconds { get; set; } = 15;

    public int RestBetweenSetsSeconds { get; set; } = 75;

    public int Rounds { get; set; } = 1;

    public string? Tags { get; set; }

    /// <summary>Built-in routines are read-only; "Duplicate" makes an editable copy.</summary>
    public bool IsBuiltIn { get; set; }

    public string? Notes { get; set; }
}

/// <summary>One exercise in a routine, in <see cref="SortOrder"/>.</summary>
public sealed class RoutineStep : UserOwnedEntity
{
    public Guid WorkoutRoutineId { get; set; }

    public Guid ExerciseId { get; set; }

    public double SortOrder { get; set; }

    public int Sets { get; set; } = 1;

    /// <summary>Timed steps: seconds per set (whole set; per-side steps switch sides at half time).</summary>
    public int? DurationSeconds { get; set; }

    /// <summary>Rep steps: target range per set (per side for per-side steps). RepMax null = "max, 1–2 in reserve".</summary>
    public int? RepMin { get; set; }

    public int? RepMax { get; set; }

    /// <summary>Load: <see cref="LoadCount"/> items of <see cref="LoadGrams"/> each (e.g. 2 × 5 000 g). Null = body weight.</summary>
    public int? LoadCount { get; set; }

    public int? LoadGrams { get; set; }

    /// <summary>Overrides the routine's rest between sets for this step.</summary>
    public int? RestSecondsOverride { get; set; }

    public bool IsPerSide { get; set; }

    /// <summary>3 s down, 1 s pause (a progression rung).</summary>
    public bool SlowTempo { get; set; }

    public string? Notes { get; set; }
}

public enum WorkoutSessionStatus { Completed, Partial, Abandoned }

public sealed class WorkoutSession : UserOwnedEntity
{
    public Guid? WorkoutRoutineId { get; set; }

    public string RoutineName { get; set; } = string.Empty;

    /// <summary>Local date the session belongs to (start).</summary>
    public DateOnly Date { get; set; }

    public DateTime StartedAtUtc { get; set; }

    public DateTime EndedAtUtc { get; set; }

    public WorkoutSessionStatus Status { get; set; }

    /// <summary>Time spent in work segments (rest excluded) – drives the calorie estimate.</summary>
    public int ActiveSeconds { get; set; }

    public int? Rpe { get; set; }

    public int EstimatedKcal { get; set; }

    /// <summary>Body weight used for the estimate (latest weight log at the time).</summary>
    public decimal? BodyWeightKg { get; set; }

    /// <summary>
    /// Per-step results as a JSON array: <c>[{"stepId","exerciseId","name","actualSeconds","reps":[12,12,12],"loadCount","loadGrams","skipped"}]</c>.
    /// </summary>
    public string Results { get; set; } = "[]";

    /// <summary>
    /// The HealthRecord (Metric = Workout) written for this session so health history and reviews include it. Not a foreign key: the
    /// log gets the deterministic id <c>FitnessIds.SessionLog(session id)</c> and may reach the server after the session.
    /// </summary>
    public Guid? HealthRecordId { get; set; }

    public string? Notes { get; set; }
}

public enum TrainingSlotKind { Strength, Conditioning, Walk }

/// <summary>
/// Editable weekly training template. <see cref="WeekParity"/> 0 = every week, 1 = week A, 2 = week B (A/B alternation,
/// see <c>TrainingWeek.Parity</c>). Each slot is placed in a shift-free window and appears as a planner block.
/// </summary>
public sealed class WorkoutScheduleSlot : UserOwnedEntity
{
    public Weekday DayOfWeek { get; set; }

    public int WeekParity { get; set; }

    public TrainingSlotKind Kind { get; set; }

    public Guid? WorkoutRoutineId { get; set; }

    /// <summary>Optional sessions (conditioning, walks) are planned but not counted as "missed".</summary>
    public bool IsOptional { get; set; }

    /// <summary>Block length for walks (routines use their own duration).</summary>
    public int? DurationMinutes { get; set; }

    public bool IsActive { get; set; } = true;

    public double SortOrder { get; set; }

    public string? Notes { get; set; }
}

public enum DietClass { Veg, Egg, NonVeg }

public sealed class FoodItem : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    /// <summary>Human description of one serving, e.g. "1 roti (40 g atta)".</summary>
    public string? ServingDescription { get; set; }

    public decimal ServingSize { get; set; }

    /// <summary>"g" or "ml".</summary>
    public string ServingUnit { get; set; } = "g";

    public decimal Kcal { get; set; }

    public decimal ProteinG { get; set; }

    public decimal CarbsG { get; set; }

    public decimal FatG { get; set; }

    public DietClass DietClass { get; set; }

    /// <summary>Portions of scalable foods (roti, rice, milk, peanuts) move with the calorie target.</summary>
    public bool IsScalable { get; set; }

    /// <summary>Grocery-list section, e.g. "Dairy".</summary>
    public string? Category { get; set; }

    public bool IsBuiltIn { get; set; }

    public string? Notes { get; set; }
}

public sealed class MealPlan : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public bool IsActive { get; set; } = true;

    public bool IsBuiltIn { get; set; }

    public string? Notes { get; set; }
}

public sealed class MealPlanDay : UserOwnedEntity
{
    public Guid MealPlanId { get; set; }

    public Weekday DayOfWeek { get; set; }

    public string? Notes { get; set; }
}

public enum MealSlotKind { Breakfast, MidMorning, Lunch, PreWorkout, PostWorkout, Dinner, Bedtime, Snack }

/// <summary>What a meal slot's time is measured from. Wake/SleepStart come from the day's sleep block.</summary>
public enum MealAnchor { Wake, SleepStart, WorkoutStart, WorkoutEnd, ShiftStart, ShiftEnd, DayStart }

public sealed class MealSlot : UserOwnedEntity
{
    public Guid MealPlanDayId { get; set; }

    public string Name { get; set; } = string.Empty;

    public MealSlotKind Kind { get; set; }

    public MealAnchor Anchor { get; set; }

    /// <summary>Signed minutes from the anchor (negative = before).</summary>
    public int OffsetMinutes { get; set; }

    public int DurationMinutes { get; set; } = 20;

    public double SortOrder { get; set; }

    /// <summary>Remind at the slot's start (meal-slot reminders are opt-in per slot).</summary>
    public bool ReminderEnabled { get; set; }
}

public sealed class MealSlotItem : UserOwnedEntity
{
    public Guid MealSlotId { get; set; }

    public Guid FoodItemId { get; set; }

    public decimal Servings { get; set; } = 1m;

    public double SortOrder { get; set; }

    public string? Notes { get; set; }
}

/// <summary>Weekday diet restriction, e.g. Saturday → no non-veg.</summary>
public sealed class DietRule : UserOwnedEntity
{
    public Weekday DayOfWeek { get; set; }

    /// <summary>Comma-separated <see cref="DietClass"/> names in camelCase ("nonVeg").</summary>
    public string ForbiddenClasses { get; set; } = string.Empty;

    /// <summary>When non-veg is forbidden, eggs are too ("Treat eggs as non-veg on Saturday", default on).</summary>
    public bool TreatEggAsNonVeg { get; set; } = true;

    public bool IsActive { get; set; } = true;

    public string? Notes { get; set; }
}

public enum BiologicalSex { Male, Female }

/// <summary>Activity factor for maintenance calories: 1.2 / 1.375 / 1.55 / 1.725.</summary>
public enum ActivityLevel { Sedentary, Light, Moderate, Active }

public enum DietAdherence { Yes, Mostly, No }
