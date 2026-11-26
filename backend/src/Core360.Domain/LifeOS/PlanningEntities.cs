using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

/// <summary>
/// Per-user planning settings that drive shared maths (sleep debt, energy forecast, weekly capacity, safe-to-spend).
/// One live row per user (validated). Synced like every other record so server and device compute the same numbers.
/// </summary>
public enum FitnessGoal { Gain, Lose }

public sealed class PlanningProfile : UserOwnedEntity
{
    /// <summary>Sleep the user aims for per day (minutes). Drives sleep debt, the energy forecast and weekly capacity.</summary>
    public int SleepTargetMinutes { get; set; } = 480;

    /// <summary>Manual round-trip commute per shift day (minutes). Used by the weekly capacity planner.</summary>
    public int? CommuteMinutes { get; set; }

    /// <summary>Day of the month salary arrives (1–31, clamped to the month's last day). Drives safe-to-spend.</summary>
    public int? PaydayDayOfMonth { get; set; }

    // Weight-gain diet setup (all optional until the user runs the fitness setup). Targets: Common/FitnessServices.cs (DietMath).

    public FitnessGoal? FitnessGoal { get; set; }

    public BiologicalSex? Sex { get; set; }

    /// <summary>Age for the BMR is the current year minus this (approximate by under a year).</summary>
    public int? BirthYear { get; set; }

    public int? HeightCm { get; set; }

    public ActivityLevel? ActivityLevel { get; set; }

    /// <summary>Calories above maintenance, +250 to +500 (default +400).</summary>
    public int CalorieSurplusKcal { get; set; } = 400;

    /// <summary>Approved weight-trend feedback adjustments (−500 to +500), added on top of the surplus.</summary>
    public int CalorieAdjustmentKcal { get; set; }

    /// <summary>Protein per kg of body weight, 1.6–2.2 g (default 1.8).</summary>
    public decimal ProteinPerKg { get; set; } = 1.8m;

    /// <summary>Share of calories from fat, 25–30 % (default 25).</summary>
    public int FatPercent { get; set; } = 25;

    /// <summary>Target gain range per week in grams (default 250–500).</summary>
    public int GainRateMinGramsPerWeek { get; set; } = 250;

    public int GainRateMaxGramsPerWeek { get; set; } = 500;

    /// <summary>Approved deload week: one fewer set per exercise up to and including this date.</summary>
    public DateOnly? DeloadUntil { get; set; }

    /// <summary>When the one-time safety note ("Stop if you feel pain…") was acknowledged.</summary>
    public DateTime? FitnessSafetyAcknowledgedAtUtc { get; set; }

    public string? Notes { get; set; }
}

public enum CommitmentKind { ExamPrep, JobPrep, Fitness, Project, Learning, Other }

/// <summary>
/// Something the user gives weekly hours to (exam prep, job prep, fitness, a project). Actual hours come from study
/// sessions, close-out routine logs and completed tasks linked by <c>CommitmentId</c> – or, when a session/task has no
/// commitment, from the roadmap, skill or project this commitment points at (plain ids, validated).
/// </summary>
public sealed class Commitment : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public CommitmentKind Kind { get; set; }

    /// <summary>Hours allocated per week, in minutes.</summary>
    public int WeeklyMinutes { get; set; }

    public bool IsActive { get; set; } = true;

    public Guid? GoalId { get; set; }

    public Guid? RoadmapId { get; set; }

    public Guid? SkillId { get; set; }

    public Guid? ProjectId { get; set; }

    public string? ColorHex { get; set; }

    public double SortOrder { get; set; }

    public string? Notes { get; set; }
}
