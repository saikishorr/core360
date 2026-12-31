using Core360.Domain.Common;

namespace Core360.Domain.CareerOS;

public enum LearningArea
{
    Aws, Ec2, Linux, Networking, Dns, Http, WebServers, DatabaseArchitecture, CloudArchitecture, SystemDesign,
    DeploymentArchitecture, ApplicationSecurity, CiCd, Monitoring, Programming, Other,
}

/// <summary>
/// A topic of the technical learning workspace. Progress is the five steps Understand, Visualize, Implement, Explain and
/// Revise, each with the day it was done, so it shows practical understanding rather than hours.
/// </summary>
public sealed class LearningTopic : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public LearningArea Area { get; set; }

    public string? Concept { get; set; }

    public string? HowItWorks { get; set; }

    public string? Architecture { get; set; }

    public string? Examples { get; set; }

    /// <summary>Hands-on exercises, one per line; "[x]" marks a finished one.</summary>
    public string? Exercises { get; set; }

    /// <summary>The topic explained in the user's own words.</summary>
    public string? OwnExplanation { get; set; }

    public string? Notes { get; set; }

    public DateOnly? UnderstoodOn { get; set; }

    public DateOnly? VisualizedOn { get; set; }

    public DateOnly? ImplementedOn { get; set; }

    public DateOnly? ExplainedOn { get; set; }

    public DateOnly? RevisedOn { get; set; }

    public DateOnly? NextRevisionDate { get; set; }

    /// <summary>Latest self-assessment, 0–100.</summary>
    public int? AssessmentScore { get; set; }

    public DateOnly? AssessedOn { get; set; }

    public Guid? SkillId { get; set; }

    public Guid? RoadmapId { get; set; }

    public Guid? ProjectId { get; set; }

    public int SortOrder { get; set; }
}

/// <summary>A "What I learned" entry.</summary>
public sealed class LearningEntry : UserOwnedEntity
{
    public string Topic { get; set; } = string.Empty;

    public DateOnly LearnedOn { get; set; }

    public string? Details { get; set; }

    public string? WhyItMatters { get; set; }

    public string? PracticalUse { get; set; }

    public string? Examples { get; set; }

    /// <summary>Comma separated.</summary>
    public string? RelatedConcepts { get; set; }

    /// <summary>1 (heard of it) to 5 (can teach it).</summary>
    public int? SelfAssessment { get; set; }

    public DateOnly? NextRevisionDate { get; set; }

    public DateOnly? RevisedOn { get; set; }

    public Guid? LearningTopicId { get; set; }

    public Guid? SkillId { get; set; }

    public Guid? ProjectId { get; set; }
}
