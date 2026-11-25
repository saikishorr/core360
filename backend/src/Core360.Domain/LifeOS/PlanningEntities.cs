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

    public string? Notes { get; set; }
}
