using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

/// <summary>
/// Per-user planning settings that drive shared maths (sleep debt, energy forecast, weekly capacity, safe-to-spend).
/// One live row per user (validated). Synced like every other record so server and device compute the same numbers.
/// </summary>
public sealed class PlanningProfile : UserOwnedEntity
{
    /// <summary>Sleep the user aims for per day (minutes). Drives sleep debt, the energy forecast and weekly capacity.</summary>
    public int SleepTargetMinutes { get; set; } = 480;

    /// <summary>Manual round-trip commute per shift day (minutes). Used by the weekly capacity planner.</summary>
    public int? CommuteMinutes { get; set; }

    /// <summary>Day of the month salary arrives (1–31, clamped to the month's last day). Drives safe-to-spend.</summary>
    public int? PaydayDayOfMonth { get; set; }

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
