using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

public enum RoutineAppliesTo { ShiftDay, OffDay }

public enum RoutineItemKind { Sleep, Meal, Study, Workout, Custom }

/// <summary>What a routine item's offset is measured from. <see cref="DayStart"/> is local midnight (off-day templates).</summary>
public enum RoutineAnchor { ShiftStart, ShiftEnd, DayStart }

/// <summary>
/// A day plan anchored to the user's shift. A shift-day template with <see cref="ShiftTemplateId"/> = null is the
/// default for every shift; one with a template id applies only to shifts created from that shift template.
/// </summary>
public sealed class RoutineTemplate : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public RoutineAppliesTo AppliesTo { get; set; }

    public Guid? ShiftTemplateId { get; set; }

    public bool IsActive { get; set; } = true;

    /// <summary>Warn when the sleep opportunity between two shifts is shorter than this.</summary>
    public int MinSleepMinutes { get; set; } = 420;

    /// <summary>Time between shifts that is not available for sleep (commute, meals, winding down).</summary>
    public int RecoveryBufferMinutes { get; set; } = 120;

    public string? Notes { get; set; }
}

public sealed class RoutineItem : UserOwnedEntity
{
    public Guid RoutineTemplateId { get; set; }

    public string Title { get; set; } = string.Empty;

    public RoutineItemKind Kind { get; set; }

    public RoutineAnchor Anchor { get; set; }

    /// <summary>Signed minutes from the anchor (negative = before).</summary>
    public int OffsetMinutes { get; set; }

    public int DurationMinutes { get; set; } = 30;

    public int? ReminderMinutesBefore { get; set; }

    public double SortOrder { get; set; }

    public bool IsActive { get; set; } = true;

    /// <summary>Weekly capacity planner: close-out actuals of this item count towards the commitment.</summary>
    public Guid? CommitmentId { get; set; }
}

public enum RoutineLogStatus { Done, Partial, Skipped }

/// <summary>Planned vs actual for one routine item on one day, captured in the shift-end close-out.</summary>
public sealed class RoutineLog : UserOwnedEntity
{
    /// <summary>The block's routine date (the shift date, or the off day).</summary>
    public DateOnly Date { get; set; }

    /// <summary>The generated planner block (not a foreign key: blocks may be regenerated or removed later).</summary>
    public Guid? CalendarEventId { get; set; }

    public Guid? RoutineItemId { get; set; }

    public RoutineItemKind Kind { get; set; }

    public string Title { get; set; } = string.Empty;

    public RoutineLogStatus Status { get; set; }

    public int PlannedMinutes { get; set; }

    public int? ActualMinutes { get; set; }

    public DateTime? PlannedStartUtc { get; set; }

    public string? Notes { get; set; }
}

/// <summary>Marks a day as closed out. Created only when the user completes the close-out screen.</summary>
public sealed class DayCloseOut : UserOwnedEntity
{
    public DateOnly Date { get; set; }

    public Guid? WorkShiftId { get; set; }

    public DateTime CompletedAtUtc { get; set; }

    public int ExpensesLogged { get; set; }

    public int DraftsConfirmed { get; set; }

    /// <summary>Fitness close-out: how the day's workout went (null = no workout planned or not answered).</summary>
    public RoutineLogStatus? WorkoutStatus { get; set; }

    /// <summary>Fitness close-out: "Ate to plan" yes / mostly / no.</summary>
    public DietAdherence? AteToPlan { get; set; }

    public string? Notes { get; set; }
}

public enum EnergyContext { Manual, ShiftStart, MidShift, ShiftEnd, CloseOut }

public sealed class EnergyCheckIn : UserOwnedEntity
{
    public DateTime AtUtc { get; set; }

    /// <summary>1 (drained) – 5 (energised).</summary>
    public int Level { get; set; }

    public EnergyContext Context { get; set; }

    public Guid? WorkShiftId { get; set; }

    public string? Note { get; set; }
}
