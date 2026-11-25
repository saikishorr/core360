using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.Domain.CareerOS;

public sealed class Company : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Website { get; set; }

    public string? Industry { get; set; }

    public string? Location { get; set; }

    public string? Notes { get; set; }
}

public enum ApplicationStage
{
    Saved, Applied, Shortlisted, InterviewScheduled, InterviewCompleted, OfferReceived, Accepted, Rejected, Withdrawn,
}

public enum WorkMode { Onsite, Remote, Hybrid }

public sealed class JobApplication : UserOwnedEntity
{
    public Guid CompanyId { get; set; }

    public string JobTitle { get; set; } = string.Empty;

    public string? JobDescription { get; set; }

    public string? Location { get; set; }

    public WorkMode? WorkMode { get; set; }

    public string? ApplicationUrl { get; set; }

    public long? ExpectedSalaryMinor { get; set; }

    public string? RequiredSkills { get; set; }

    public DateOnly? AppliedOn { get; set; }

    public ApplicationStage Stage { get; set; }

    public string? Source { get; set; }

    public string? RecruiterName { get; set; }

    public string? RecruiterEmail { get; set; }

    public string? RecruiterPhone { get; set; }

    public Guid? ResumeDocumentId { get; set; }

    public DateTime? FollowUpAtUtc { get; set; }

    public string? Notes { get; set; }

    public double SortOrder { get; set; }
}

/// <summary>History of stage transitions, used for conversion-rate analytics.</summary>
public sealed class ApplicationStageChange : UserOwnedEntity
{
    public Guid JobApplicationId { get; set; }

    public ApplicationStage? FromStage { get; set; }

    public ApplicationStage ToStage { get; set; }

    public DateTime ChangedAtUtc { get; set; }
}

public enum InterviewRoundType { Screening, Technical, Coding, SystemDesign, Managerial, Hr, Assignment, Other }

public enum InterviewMode { Online, Onsite, Phone }

public enum InterviewOutcome { Pending, Passed, Failed, Cancelled, Rescheduled }

public sealed class Interview : UserOwnedEntity
{
    public Guid JobApplicationId { get; set; }

    public string RoundName { get; set; } = string.Empty;

    public InterviewRoundType RoundType { get; set; }

    public DateTime ScheduledAtUtc { get; set; }

    public int DurationMinutes { get; set; } = 60;

    public InterviewMode Mode { get; set; }

    public string? MeetingLink { get; set; }

    public string? Interviewers { get; set; }

    public string? PreparationNotes { get; set; }

    public string? Questions { get; set; }

    public string? Feedback { get; set; }

    public InterviewOutcome Outcome { get; set; }
}

public enum SkillCategory
{
    ProgrammingLanguage, Framework, Database, Cloud, DevOps, SystemDesign, DataStructuresAlgorithms, Communication, Professional, Other,
}

public sealed class Skill : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public SkillCategory Category { get; set; }

    /// <summary>Current proficiency 0-5.</summary>
    public int Proficiency { get; set; }

    /// <summary>Target proficiency 0-5; the gap drives skill-gap analysis.</summary>
    public int TargetProficiency { get; set; }

    public string? Resources { get; set; }

    public string? Notes { get; set; }

    public DateOnly? LastPracticedOn { get; set; }
}

public sealed class SkillProgressLog : UserOwnedEntity
{
    public Guid SkillId { get; set; }

    public DateOnly Date { get; set; }

    public int Proficiency { get; set; }

    public string? Note { get; set; }
}

public enum RoadmapKind { Technology, Examination, Certification, Other }

public enum ProgressStatus { NotStarted, InProgress, Completed, OnHold }

public sealed class LearningRoadmap : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    public RoadmapKind Kind { get; set; }

    public ProgressStatus Status { get; set; }

    public DateOnly? StartDate { get; set; }

    public DateOnly? TargetDate { get; set; }

    public Guid? SkillId { get; set; }

    public Guid? GoalId { get; set; }
}

public sealed class RoadmapTopic : UserOwnedEntity
{
    public Guid RoadmapId { get; set; }

    public Guid? ParentTopicId { get; set; }

    public string Title { get; set; } = string.Empty;

    public string? Notes { get; set; }

    /// <summary>Newline separated resource URLs or references.</summary>
    public string? Resources { get; set; }

    public decimal EstimatedHours { get; set; }

    public ProgressStatus Status { get; set; }

    public DateOnly? DueDate { get; set; }

    /// <summary>Self assessment score 0-100.</summary>
    public int? AssessmentScore { get; set; }

    public double SortOrder { get; set; }
}

public sealed class StudySession : UserOwnedEntity
{
    public Guid? RoadmapId { get; set; }

    public Guid? TopicId { get; set; }

    public Guid? SkillId { get; set; }

    public DateTime StartUtc { get; set; }

    public int DurationMinutes { get; set; }

    public string? Notes { get; set; }

    /// <summary>Weekly capacity planner: the commitment this time counts towards.</summary>
    public Guid? CommitmentId { get; set; }
}

public enum ProjectStatus { Idea, Planning, Active, OnHold, Completed, Archived }

public sealed class Project : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public string? TechStack { get; set; }

    public string? RepositoryUrl { get; set; }

    public string? DeploymentUrl { get; set; }

    public ProjectStatus Status { get; set; }

    public DateOnly? StartDate { get; set; }

    public DateOnly? TargetDate { get; set; }

    public string? Requirements { get; set; }

    public string? DevelopmentNotes { get; set; }

    /// <summary>Reserved for future GitHub integration, e.g. "owner/repo".</summary>
    public string? ExternalRepoRef { get; set; }

    // DevDesk workspace fields (all optional, so existing projects are unaffected).
    public Core360.Domain.DevDesk.ProjectType ProjectType { get; set; }

    public string? Category { get; set; }

    public Priority Priority { get; set; } = Priority.Medium;

    public string? CurrentVersion { get; set; }

    /// <summary>Accent colour of the project card, e.g. "#0D9488".</summary>
    public string? ColorHex { get; set; }

    /// <summary>Optional logo: a <c>Document</c> holding the image.</summary>
    public Guid? LogoDocumentId { get; set; }

    /// <summary>Optional personal goal this project contributes to.</summary>
    public Guid? GoalId { get; set; }

    /// <summary>Freelance client the project is for.</summary>
    public Guid? ClientId { get; set; }

    /// <summary>Planned spend for the project (minor units); compared with expenses tagged to it.</summary>
    public long? BudgetMinor { get; set; }

    /// <summary>Listed in the CareerOS portfolio.</summary>
    public bool ShowInPortfolio { get; set; }
}

public sealed class ProjectMilestone : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public string Title { get; set; } = string.Empty;

    public DateOnly? DueDate { get; set; }

    public bool IsCompleted { get; set; }

    public DateTime? CompletedAtUtc { get; set; }
}

public sealed class ProjectRelease : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public string VersionName { get; set; } = string.Empty;

    /// <summary>Planned or actual release date.</summary>
    public DateOnly ReleasedOn { get; set; }

    public string? Notes { get; set; }

    // DevDesk release management (all optional; existing releases count as released).
    public string? Title { get; set; }

    public Core360.Domain.DevDesk.ReleaseStatus Status { get; set; } = Core360.Domain.DevDesk.ReleaseStatus.Released;

    public Core360.Domain.DevDesk.ReleaseType? ReleaseType { get; set; }

    /// <summary>Published changelog (Markdown). Drafts are generated on request and only stored once the user saves them.</summary>
    public string? Changelog { get; set; }

    /// <summary>One breaking change per line.</summary>
    public string? BreakingChanges { get; set; }

    /// <summary>One known issue per line (open bugs affecting this version are added to drafts automatically).</summary>
    public string? KnownIssues { get; set; }

    public string? GitHubReleaseUrl { get; set; }

    public DateTime? PublishedAtUtc { get; set; }
}

public enum WorkJournalEntryType { Activity, IssueResolved, Assignment, Responsibility, Achievement, Learning, Feedback }

public sealed class WorkJournalEntry : UserOwnedEntity
{
    public DateOnly Date { get; set; }

    public WorkJournalEntryType EntryType { get; set; }

    public string Title { get; set; } = string.Empty;

    public string? Details { get; set; }

    public string? Impact { get; set; }

    public string? Tags { get; set; }

    public Guid? EmploymentId { get; set; }

    public Guid? ProjectId { get; set; }
}

public enum EmploymentType { FullTime, PartTime, Contract, Internship, Freelance }

public sealed class Employment : UserOwnedEntity
{
    public string CompanyName { get; set; } = string.Empty;

    public Guid? CompanyId { get; set; }

    public string Role { get; set; } = string.Empty;

    public EmploymentType EmploymentType { get; set; }

    public DateOnly StartDate { get; set; }

    public DateOnly? EndDate { get; set; }

    public bool IsCurrent { get; set; }

    public string? Location { get; set; }

    public string? Notes { get; set; }
}

public enum SalaryRecordKind { Joining, Revision, Promotion, Bonus, Incentive, Payout }

/// <summary>
/// Compensation history. A <see cref="SalaryRecordKind.Payout"/> may be linked to exactly one FinTrack income
/// transaction (Transaction.SourceType = "SalaryRecord"), which prevents duplicate income records.
/// </summary>
public sealed class SalaryRecord : UserOwnedEntity
{
    public Guid EmploymentId { get; set; }

    public SalaryRecordKind Kind { get; set; }

    public DateOnly EffectiveDate { get; set; }

    public string? Title { get; set; }

    public long? AnnualCtcMinor { get; set; }

    public long? MonthlyNetMinor { get; set; }

    /// <summary>One-off amount for bonuses, incentives and payouts.</summary>
    public long? AmountMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public string? Notes { get; set; }
}

public sealed class Certification : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string IssuingOrganization { get; set; } = string.Empty;

    public string? CredentialId { get; set; }

    public string? CredentialUrl { get; set; }

    public DateOnly? IssuedOn { get; set; }

    public DateOnly? ExpiresOn { get; set; }

    public int ReminderDaysBefore { get; set; } = 30;

    public Guid? DocumentId { get; set; }

    public Guid? SkillId { get; set; }
}
