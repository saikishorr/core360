using Core360.Domain.Common;

namespace Core360.Domain.LifeOS;

/// <summary>A decision written down before its outcome is known, so it can be reviewed fairly later.</summary>
public sealed class DecisionEntry : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public DateOnly DecidedOn { get; set; }

    /// <summary>The situation and constraints at the time.</summary>
    public string? Context { get; set; }

    /// <summary>Alternatives considered, one per line.</summary>
    public string? Options { get; set; }

    public string Choice { get; set; } = string.Empty;

    public string? Reasoning { get; set; }

    public string? ExpectedOutcome { get; set; }

    /// <summary>1 (a guess) to 5 (certain).</summary>
    public int? Confidence { get; set; }

    public DateOnly? ReviewOn { get; set; }

    public DateOnly? ReviewedOn { get; set; }

    public string? ActualOutcome { get; set; }

    /// <summary>1 (much worse than expected) to 5 (much better).</summary>
    public int? OutcomeRating { get; set; }

    public Guid? GoalId { get; set; }

    public Guid? ProjectId { get; set; }

    public string? Tags { get; set; }
}

public enum LifeEventKind { Achievement, Milestone, ImportantDate, Work, Education, Family, Travel, Home, Other }

/// <summary>An entry of the life timeline: something that happened or an important date.</summary>
public sealed class LifeEvent : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public LifeEventKind Kind { get; set; }

    public DateOnly EventDate { get; set; }

    /// <summary>Birthdays and anniversaries.</summary>
    public bool RepeatsYearly { get; set; }

    public string? Description { get; set; }

    public Guid? GoalId { get; set; }

    public string? Tags { get; set; }
}

public enum ReviewPeriodKind { Week, Month, Quarter, Year }

/// <summary>The user's own answers for a period. Figures are recomputed from records and never stored as opinions.</summary>
public sealed class PeriodReview : UserOwnedEntity
{
    public ReviewPeriodKind Kind { get; set; }

    public DateOnly StartDate { get; set; }

    public DateOnly EndDate { get; set; }

    public string? WentWell { get; set; }

    public string? DidNotWork { get; set; }

    public string? Improved { get; set; }

    public string? Unfinished { get; set; }

    public string? TimeWasted { get; set; }

    public string? NextChanges { get; set; }

    /// <summary>1–5, the user's own judgement.</summary>
    public int? Rating { get; set; }
}

public enum LibraryItemKind { Book, Article, Video, Course, Paper, Documentation, Other }

public enum LibraryItemStatus { Later, InProgress, Finished, Dropped }

/// <summary>Books, articles and other references: read-later list and reading log.</summary>
public sealed class LibraryItem : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public string? Author { get; set; }

    public LibraryItemKind Kind { get; set; }

    public LibraryItemStatus Status { get; set; }

    public string? Url { get; set; }

    /// <summary>Pages, chapters or lessons.</summary>
    public int? TotalUnits { get; set; }

    public int? CurrentUnit { get; set; }

    public DateOnly? StartedOn { get; set; }

    public DateOnly? FinishedOn { get; set; }

    public int? Rating { get; set; }

    public string? Notes { get; set; }

    public string? Tags { get; set; }

    public Guid? SkillId { get; set; }
}

/// <summary>
/// A link between any two records (note ↔ project, learning topic ↔ task…). The ends are loose references: deleting a
/// record leaves the link unresolved instead of blocking the delete.
/// </summary>
public sealed class RecordLink : UserOwnedEntity
{
    public string FromType { get; set; } = string.Empty;

    public Guid FromId { get; set; }

    public string ToType { get; set; } = string.Empty;

    public Guid ToId { get; set; }

    public string? Label { get; set; }
}
