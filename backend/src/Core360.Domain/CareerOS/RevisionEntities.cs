using Core360.Domain.Common;

namespace Core360.Domain.CareerOS;

public enum ExamStatus { Preparing, Completed, Dropped }

/// <summary>An exam the user prepares for: date, syllabus tree (<see cref="SyllabusTopic"/>) and mock-test log.</summary>
public sealed class Exam : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public DateOnly ExamDate { get; set; }

    public ExamStatus Status { get; set; }

    public Guid? RoadmapId { get; set; }

    public decimal? TargetScore { get; set; }

    public decimal? MaxScore { get; set; }

    public string? Notes { get; set; }
}

public enum SyllabusStatus { NotStarted, InProgress, Covered, Revised }

/// <summary>Subject → topic tree of an exam. Leaf topics carry the marks weight used for coverage and pace.</summary>
public sealed class SyllabusTopic : UserOwnedEntity
{
    public Guid ExamId { get; set; }

    public Guid? ParentTopicId { get; set; }

    public string Title { get; set; } = string.Empty;

    /// <summary>Marks (or relative weight) of the topic in the exam.</summary>
    public int MarksWeight { get; set; }

    public SyllabusStatus Status { get; set; }

    /// <summary>When the topic was first covered (drives "actual pace").</summary>
    public DateOnly? CoveredOn { get; set; }

    public double SortOrder { get; set; }

    public string? Notes { get; set; }
}

public sealed class MockTest : UserOwnedEntity
{
    public Guid ExamId { get; set; }

    public DateOnly TakenOn { get; set; }

    public decimal Score { get; set; }

    public decimal MaxScore { get; set; }

    public int? DurationMinutes { get; set; }

    /// <summary>Comma-separated topic names the user found weak.</summary>
    public string? WeakTopics { get; set; }

    public string? Notes { get; set; }
}

public enum DeckKind { General, Exam, Interview }

/// <summary>A deck of revision cards. Exam decks link to an exam; interview decks to a job application and/or skill.</summary>
public sealed class ReviewDeck : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public DeckKind Kind { get; set; }

    public Guid? ExamId { get; set; }

    public Guid? SkillId { get; set; }

    public Guid? RoadmapId { get; set; }

    public Guid? JobApplicationId { get; set; }

    public bool IsArchived { get; set; }
}

public enum CardSource { Manual, PreviousYear, Import }

/// <summary>A question/answer (or note) card with its SM-2 schedule.</summary>
public sealed class ReviewCard : UserOwnedEntity
{
    public Guid DeckId { get; set; }

    public string? Topic { get; set; }

    public string Question { get; set; } = string.Empty;

    public string? Answer { get; set; }

    public string? Tags { get; set; }

    public Guid? SyllabusTopicId { get; set; }

    public CardSource Source { get; set; }

    /// <summary>Year of a previous-year question.</summary>
    public int? Year { get; set; }

    public int Repetitions { get; set; }

    public int IntervalDays { get; set; }

    /// <summary>SM-2 ease factor ×1000 (2500 = 2.5). Integer so server and device round identically.</summary>
    public int EasePermille { get; set; } = 2500;

    public int Lapses { get; set; }

    public DateOnly DueDate { get; set; }

    public DateOnly? LastReviewedOn { get; set; }

    public bool IsSuspended { get; set; }
}

/// <summary>One review of a card (grade 0–5). Creating it updates the card's schedule (server hook / device hook).</summary>
public sealed class CardReview : UserOwnedEntity
{
    public Guid CardId { get; set; }

    public Guid? DeckId { get; set; }

    /// <summary>Copied from the card so accuracy per topic survives card edits.</summary>
    public Guid? SyllabusTopicId { get; set; }

    public DateTime ReviewedAtUtc { get; set; }

    public int Grade { get; set; }

    public int? DurationSeconds { get; set; }
}
