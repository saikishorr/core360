using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

public enum TaskItemStatus { Todo, InProgress, Blocked, Done, Archived }

public enum Priority { None, Low, Medium, High, Urgent }

public enum TaskKind { Task, Feature, Bug, Chore, Study, InterviewPrep, Epic, UserStory, Improvement, TechDebt }

/// <summary>
/// One task system shared by LifeOS and CareerOS (project tasks, bugs, interview preparation)
/// so that task business logic exists in exactly one place.
/// </summary>
public sealed class TaskItem : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    public TaskItemStatus Status { get; set; }

    public Priority Priority { get; set; }

    public TaskKind Kind { get; set; }

    public string? Category { get; set; }

    /// <summary>Comma separated, lower-case tags.</summary>
    public string? Tags { get; set; }

    public DateTime? StartAtUtc { get; set; }

    public DateTime? DueAtUtc { get; set; }

    public DateTime? ReminderAtUtc { get; set; }

    public DateTime? CompletedAtUtc { get; set; }

    public int? EstimatedMinutes { get; set; }

    /// <summary>Simplified RFC 5545 RRULE, e.g. <c>FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,WE</c>.</summary>
    public string? RecurrenceRule { get; set; }

    public double SortOrder { get; set; }

    public Guid? ParentTaskId { get; set; }

    public Guid? GoalId { get; set; }

    public Guid? ProjectId { get; set; }

    public Guid? JobApplicationId { get; set; }

    public Guid? InterviewId { get; set; }

    /// <summary>Weekly capacity planner: completed tasks count their estimate towards this commitment.</summary>
    public Guid? CommitmentId { get; set; }

    /// <summary>DevDesk workflow stage; null for personal tasks. Kept consistent with <see cref="Status"/> by DevWorkflow.Normalize.</summary>
    public Core360.Domain.DevDesk.DevStage? DevStage { get; set; }

    public string? AcceptanceCriteria { get; set; }

    /// <summary>Actual time spent, entered manually (time entries add to it in a later phase).</summary>
    public int? ActualMinutes { get; set; }

    /// <summary>Release this task ships in (a <c>ProjectRelease</c>).</summary>
    public Guid? ReleaseId { get; set; }
}

public sealed class TaskChecklistItem : UserOwnedEntity
{
    public Guid TaskId { get; set; }

    public string Text { get; set; } = string.Empty;

    public bool IsDone { get; set; }

    public double SortOrder { get; set; }
}

public sealed class TaskDependency : UserOwnedEntity
{
    public Guid TaskId { get; set; }

    public Guid DependsOnTaskId { get; set; }
}

public enum EventType { Personal, Appointment, Meeting, Interview, FinancialDeadline, TimeBlock, Study, Holiday, Other }

public sealed class CalendarEvent : UserOwnedEntity, ILinkable
{
    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    public string? Location { get; set; }

    public EventType EventType { get; set; }

    public DateTime StartUtc { get; set; }

    public DateTime EndUtc { get; set; }

    public bool AllDay { get; set; }

    public string? RecurrenceRule { get; set; }

    public int? ReminderMinutesBefore { get; set; }

    public string? ColorHex { get; set; }

    public Guid? TaskId { get; set; }

    public string? LinkedEntityType { get; set; }

    public Guid? LinkedEntityId { get; set; }

    /// <summary>Routine item this block was generated from (null for user-created events). Not a foreign key.</summary>
    public Guid? RoutineItemId { get; set; }

    /// <summary>Shift the block was generated for; null for off-day routine blocks.</summary>
    public Guid? RoutineShiftId { get; set; }

    /// <summary>Local date the generating shift (or off day) belongs to.</summary>
    public DateOnly? RoutineDate { get; set; }

    public RoutineItemKind? RoutineKind { get; set; }

    /// <summary>Set once the user edits a generated block; the routine generator never touches it again.</summary>
    public bool IsUserEdited { get; set; }
}

public sealed class Reminder : UserOwnedEntity, ILinkable
{
    public string Title { get; set; } = string.Empty;

    public string? Notes { get; set; }

    public DateTime RemindAtUtc { get; set; }

    public string? RecurrenceRule { get; set; }

    public Platform.NotificationCategory Category { get; set; } = Platform.NotificationCategory.General;

    public bool IsCompleted { get; set; }

    public DateTime? SnoozedUntilUtc { get; set; }

    public string? LinkedEntityType { get; set; }

    public Guid? LinkedEntityId { get; set; }
}

public enum ShiftType { Regular, Rotational, Night, Split, Morning, Afternoon, Evening, Flexible, Custom }

public sealed class ShiftTemplate : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public ShiftType ShiftType { get; set; }

    /// <summary>Local wall-clock start in the user's time zone.</summary>
    public TimeOnly StartTime { get; set; }

    /// <summary>Local wall-clock end. If not after <see cref="StartTime"/> the shift ends the next day.</summary>
    public TimeOnly EndTime { get; set; }

    public int BreakMinutes { get; set; }

    public string? ColorHex { get; set; }

    public bool CrossesMidnight => EndTime <= StartTime;

    public TimeOnly? CabPickupTime { get; set; }
    public TimeOnly? CabReturnTime { get; set; }
    public int PreparationMinutes { get; set; } = 45;
    public int TravelMinutes { get; set; } = 60;
    public int CabReminderMinutes { get; set; } = 30;
}

public enum ShiftStatus { Scheduled, Worked, Leave, Holiday, Off, Cancelled }

/// <summary>A concrete shift. <see cref="ShiftDate"/> is the local date on which the shift starts.</summary>
public sealed class WorkShift : UserOwnedEntity
{
    public DateTime? CabPickupUtc { get; set; }
    public DateTime? CabReturnUtc { get; set; }
    public bool CabCancelled { get; set; }
    public int PreparationMinutes { get; set; } = 45;
    public int TravelMinutes { get; set; } = 60;
    public int CabReminderMinutes { get; set; } = 30;
    public bool CabReminderEnabled { get; set; } = true;
    public bool CabQuietHoursException { get; set; }

    public DateOnly ShiftDate { get; set; }

    public Guid? ShiftTemplateId { get; set; }

    public ShiftType ShiftType { get; set; }

    public ShiftStatus Status { get; set; }

    public DateTime StartUtc { get; set; }

    public DateTime EndUtc { get; set; }

    public int BreakMinutes { get; set; }

    public int OvertimeMinutes { get; set; }

    public string? Notes { get; set; }
}

public enum LeaveType { Casual, Sick, Earned, CompOff, Unpaid, Other }

public enum LeaveStatus { Planned, Applied, Approved, Rejected, Taken, Cancelled }

public sealed class LeaveRecord : UserOwnedEntity
{
    public DateOnly StartDate { get; set; }

    public DateOnly EndDate { get; set; }

    public LeaveType LeaveType { get; set; }

    public LeaveStatus Status { get; set; }

    public bool HalfDay { get; set; }

    public string? Reason { get; set; }
}

public sealed class Holiday : UserOwnedEntity
{
    public DateOnly Date { get; set; }

    public string Name { get; set; } = string.Empty;

    public bool IsOptional { get; set; }
}

public enum HabitFrequency { Daily, Weekly, Monthly }

public enum HabitAutoCompleteSource { Workout }

public sealed class Habit : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public HabitFrequency Frequency { get; set; }

    public HabitAutoCompleteSource? AutoCompleteSource { get; set; }

    public int AutoCompleteMinMinutes { get; set; } = 10;

    /// <summary>Completions required per period.</summary>
    public int TargetCount { get; set; } = 1;

    /// <summary>Bit mask Monday=1 .. Sunday=64 for daily habits restricted to certain days. 0 = every day.</summary>
    public int DaysOfWeekMask { get; set; }

    public TimeOnly? ReminderTime { get; set; }

    public string? ColorHex { get; set; }

    public string? Icon { get; set; }

    public DateOnly StartDate { get; set; }

    public bool IsArchived { get; set; }
}

public sealed class HabitLog : UserOwnedEntity
{
    /// <summary>JSON source-id to description map; null means a manual log, never changed by automation.</summary>
    public string? AutoWorkoutSources { get; set; }

    public Guid HabitId { get; set; }

    public DateOnly Date { get; set; }

    public int Count { get; set; } = 1;

    public string? Note { get; set; }
}

public enum HealthMetric { Sleep, Water, Weight, Workout, Meal, Steps, Mood }

/// <summary>Where a health value came from. Estimated values are always confirmed by the user before they are saved.</summary>
public enum HealthRecordSource { Manual, Routine, PhoneSignals, PaymentNotification }

public sealed class HealthRecord : UserOwnedEntity
{
    public DateOnly Date { get; set; }

    public HealthMetric Metric { get; set; }

    /// <summary>Quantity in the metric's canonical unit (minutes, ml, kg, steps, kcal).</summary>
    public decimal Value { get; set; }

    public string Unit { get; set; } = string.Empty;

    public DateTime? StartUtc { get; set; }

    public DateTime? EndUtc { get; set; }

    public string? Notes { get; set; }

    public HealthRecordSource Source { get; set; }

    /// <summary>Sleep only: phone unlocks inside the confirmed sleep period.</summary>
    public int? Interruptions { get; set; }
}

public enum GoalHorizon { ShortTerm, LongTerm }

public enum LifeArea { Life, Finance, Career, Health, Learning }

public enum GoalStatus { NotStarted, InProgress, OnHold, Completed, Abandoned }

public sealed class Goal : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    public GoalHorizon Horizon { get; set; }

    public LifeArea Area { get; set; }

    public GoalStatus Status { get; set; }

    public DateOnly? TargetDate { get; set; }

    /// <summary>Optional numeric target in minor units, e.g. an expected annual CTC for a career goal.</summary>
    public long? TargetAmountMinor { get; set; }

    /// <summary>Optional health target, e.g. Weight with <see cref="TargetValue"/> = 70 (kg).</summary>
    public HealthMetric? TargetMetric { get; set; }

    public decimal? TargetValue { get; set; }

    public DateTime? CompletedAtUtc { get; set; }
}

public sealed class GoalMilestone : UserOwnedEntity
{
    public Guid GoalId { get; set; }

    public string Title { get; set; } = string.Empty;

    public DateOnly? DueDate { get; set; }

    public bool IsCompleted { get; set; }

    public DateTime? CompletedAtUtc { get; set; }

    public double SortOrder { get; set; }
}

public enum NoteKind { Note, Journal, Knowledge }

public sealed class Note : UserOwnedEntity
{
    public NoteKind Kind { get; set; }

    public string Title { get; set; } = string.Empty;

    /// <summary>Markdown content (rich text).</summary>
    public string Content { get; set; } = string.Empty;

    public string? Category { get; set; }

    public string? Tags { get; set; }

    public bool IsFavorite { get; set; }

    public bool IsPinned { get; set; }

    public DateOnly EntryDate { get; set; }

    /// <summary>Optional 1-5 mood score for journal entries.</summary>
    public int? Mood { get; set; }

    /// <summary>Knowledge-base entries (<c>Kind = Knowledge</c>): what kind of knowledge this is.</summary>
    public Core360.Domain.DevDesk.KnowledgeType? KnowledgeType { get; set; }

    /// <summary>Optional project this note documents.</summary>
    public Guid? ProjectId { get; set; }

    public string? SourceUrl { get; set; }
}
