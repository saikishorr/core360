using Core360.Domain.Common;

namespace Core360.Domain.Platform;

/// <summary>
/// Append-only change feed used for synchronisation. <see cref="Sequence"/> is a server-assigned,
/// strictly increasing cursor so clients never depend on device clocks.
/// </summary>
public sealed class SyncChange
{
    public long Sequence { get; set; }

    public Guid UserId { get; set; }

    public string EntityType { get; set; } = string.Empty;

    public Guid EntityId { get; set; }

    public long Version { get; set; }

    public bool IsDeleted { get; set; }

    /// <summary>Client-generated id of the mutation; unique per user, used for idempotent retries.</summary>
    public Guid? ClientMutationId { get; set; }

    public DateTime ChangedAtUtc { get; set; }
}

public enum NotificationCategory
{
    TaskDeadline, Meeting, Shift, BillPayment, Budget, Emi, Subscription,
    JobFollowUp, Interview, Study, GoalDeadline, Habit, Certification, General,
    Routine, Energy, CloseOut,
}

public enum NotificationStatus { Scheduled, Delivered, Read, Dismissed, Snoozed }

public sealed class Notification : UserOwnedEntity, ILinkable
{
    public string Title { get; set; } = string.Empty;

    public string? Body { get; set; }

    public NotificationCategory Category { get; set; }

    public NotificationStatus Status { get; set; }

    public DateTime ScheduledAtUtc { get; set; }

    public DateTime? SnoozedUntilUtc { get; set; }

    public DateTime? ReadAtUtc { get; set; }

    public string? LinkedEntityType { get; set; }

    public Guid? LinkedEntityId { get; set; }
}

public enum InsightSeverity { Info, Suggestion, Warning, Critical }

public enum InsightStatus { New, Accepted, Dismissed, Expired }

/// <summary>Output of the deterministic Personal Intelligence Engine. Always explainable.</summary>
public sealed class Insight : UserOwnedEntity, ILinkable
{
    public string RuleKey { get; set; } = string.Empty;

    public string Module { get; set; } = string.Empty;

    public string Title { get; set; } = string.Empty;

    /// <summary>Human readable explanation of why the rule fired.</summary>
    public string Explanation { get; set; } = string.Empty;

    public InsightSeverity Severity { get; set; }

    public InsightStatus Status { get; set; }

    /// <summary>Optional JSON describing an action the user may approve.</summary>
    public string? SuggestedActionJson { get; set; }

    /// <summary>Prevents the same rule firing repeatedly for the same subject.</summary>
    public string DedupeKey { get; set; } = string.Empty;

    public DateTime? ExpiresAtUtc { get; set; }

    public string? LinkedEntityType { get; set; }

    public Guid? LinkedEntityId { get; set; }
}

public enum DocumentCategory
{
    Resume, CoverLetter, OfferLetter, ExperienceLetter, Certificate, Receipt, Payslip, Identity, Attachment, Other,
}

/// <summary>Stored file metadata. Also used for attachments on any record via <see cref="ILinkable"/>.</summary>
public sealed class Document : UserOwnedEntity, ILinkable
{
    public string Title { get; set; } = string.Empty;

    public DocumentCategory Category { get; set; }

    public string FileName { get; set; } = string.Empty;

    public string ContentType { get; set; } = "application/octet-stream";

    public long SizeBytes { get; set; }

    /// <summary>Opaque key in the configured blob store. Null until the binary has been uploaded.</summary>
    public string? StorageKey { get; set; }

    public string? Sha256 { get; set; }

    public string? VersionLabel { get; set; }

    /// <summary>Previous version of this document, forming a version chain.</summary>
    public Guid? PreviousVersionId { get; set; }

    public string? Tags { get; set; }

    public string? Notes { get; set; }

    public string? LinkedEntityType { get; set; }

    public Guid? LinkedEntityId { get; set; }
}
