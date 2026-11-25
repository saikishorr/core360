using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.Domain.DevDesk;

/// <summary>Kind of software project. Stored as a string, so new values never break existing rows.</summary>
public enum ProjectType { Other, Website, MobileApp, Api, Saas, Desktop, OpenSource, Freelance, Library }

/// <summary>Development workflow stage of a task: Backlog → Planned → In progress → Code review → Testing → Completed.</summary>
public enum DevStage { Backlog, Planned, InProgress, CodeReview, Testing, Completed }

public enum ReleaseStatus { Planned, InProgress, Released, Cancelled }

public enum ReleaseType { Major, Minor, Patch, PreRelease, Hotfix }

public enum EnvironmentKind { Development, Testing, Staging, Production }

/// <summary>A named deployment environment of a project (URL, branch). Never holds credentials.</summary>
public sealed class ProjectEnvironment : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public string Name { get; set; } = string.Empty;

    public EnvironmentKind Kind { get; set; }

    public string? Url { get; set; }

    public string? Branch { get; set; }

    public string? Notes { get; set; }

    public double SortOrder { get; set; }
}

public enum DeploymentStatus { Planned, InProgress, Succeeded, Failed, RolledBack, Cancelled }

/// <summary>
/// A deployment of a project version to an environment. Tracking only – Core360 never runs deployments. Checklists are
/// Markdown task lists ("- [ ] item" / "- [x] item").
/// </summary>
public sealed class Deployment : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public Guid? ReleaseId { get; set; }

    public Guid? EnvironmentId { get; set; }

    public EnvironmentKind EnvironmentKind { get; set; } = EnvironmentKind.Production;

    public string VersionName { get; set; } = string.Empty;

    public string? Branch { get; set; }

    public string? CommitRef { get; set; }

    public DeploymentStatus Status { get; set; }

    public DateTime? ScheduledAtUtc { get; set; }

    /// <summary>When the deployment started (stamped when it leaves Planned).</summary>
    public DateTime? DeployedAtUtc { get; set; }

    /// <summary>When it finished (succeeded, failed or rolled back).</summary>
    public DateTime? FinishedAtUtc { get; set; }

    public string? ReleaseNotes { get; set; }

    public string? MigrationChecklist { get; set; }

    public string? PreDeployChecklist { get; set; }

    public string? PostDeployChecklist { get; set; }

    public string? RollbackInstructions { get; set; }

    public string? Notes { get; set; }
}

public enum TimerState { Running, Paused, Stopped }

/// <summary>
/// A development session: a live timer (running/paused, one at a time) or a finished/manual entry. Duration is
/// <see cref="AccumulatedSeconds"/> plus the current run when running.
/// </summary>
public sealed class DevTimeEntry : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public Guid? TaskItemId { get; set; }

    public string? Description { get; set; }

    public TimerState State { get; set; }

    public DateTime StartedAtUtc { get; set; }

    /// <summary>Start of the current run while running; null when paused or stopped.</summary>
    public DateTime? LastResumedAtUtc { get; set; }

    public DateTime? StoppedAtUtc { get; set; }

    /// <summary>Seconds of finished runs (all of the entry once stopped).</summary>
    public long AccumulatedSeconds { get; set; }

    public bool IsManual { get; set; }

    /// <summary>Billable to a client (freelance phase).</summary>
    public bool IsBillable { get; set; }
}

public enum ApiAuthType { None, Bearer, Basic, ApiKey }

/// <summary>A collection of saved API requests (API workspace). Requests are sent from the device only, never by the server.</summary>
public sealed class ApiCollection : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public Guid? ProjectId { get; set; }

    /// <summary>Default auth for requests: values are variable references such as <c>{{token}}</c>, never literal secrets.</summary>
    public ApiAuthType AuthType { get; set; }

    public string? AuthKeyName { get; set; }

    public string? AuthValue { get; set; }

    public double SortOrder { get; set; }
}

/// <summary>
/// Variables for a collection in one environment. <see cref="Variables"/> holds non-secret "name=value" lines;
/// <see cref="SecretNames"/> lists variables whose values live only in the device's secure storage.
/// </summary>
public sealed class ApiEnvironment : UserOwnedEntity
{
    public Guid CollectionId { get; set; }

    public string Name { get; set; } = string.Empty;

    public EnvironmentKind Kind { get; set; } = EnvironmentKind.Development;

    public string? Variables { get; set; }

    public string? SecretNames { get; set; }
}

public sealed class ApiRequest : UserOwnedEntity
{
    public Guid CollectionId { get; set; }

    public string Name { get; set; } = string.Empty;

    /// <summary>GET, POST, PUT, PATCH, DELETE, HEAD or OPTIONS.</summary>
    public string Method { get; set; } = "GET";

    /// <summary>URL template, may contain <c>{{variables}}</c> (not validated as a plain URL).</summary>
    public string Endpoint { get; set; } = string.Empty;

    /// <summary>One "Header: value" per line.</summary>
    public string? Headers { get; set; }

    /// <summary>One "key=value" per line.</summary>
    public string? QueryParams { get; set; }

    public string? Body { get; set; }

    /// <summary>none, json, text or form.</summary>
    public string BodyType { get; set; } = "none";

    /// <summary>Null = use the collection's auth.</summary>
    public ApiAuthType? AuthType { get; set; }

    public string? AuthKeyName { get; set; }

    public string? AuthValue { get; set; }

    public string? Folder { get; set; }

    public string? Notes { get; set; }

    public double SortOrder { get; set; }
}

public enum DatabaseEngine { PostgreSql, MySql, MariaDb, SqlServer, Sqlite, Oracle, MongoDb, Redis, Other }

/// <summary>A documented database. Documentation only – Core360 never connects to it; no credentials are stored.</summary>
public sealed class DatabaseInstance : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public Guid? ProjectId { get; set; }

    public DatabaseEngine Engine { get; set; }

    public string? EngineVersion { get; set; }

    public EnvironmentKind EnvironmentKind { get; set; } = EnvironmentKind.Development;

    /// <summary>Host / server name for reference (never a connection string with credentials).</summary>
    public string? Host { get; set; }

    public string? Description { get; set; }

    public string? Notes { get; set; }
}

public sealed class DbTable : UserOwnedEntity
{
    public Guid DatabaseId { get; set; }

    public string? SchemaName { get; set; }

    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public double SortOrder { get; set; }
}

public sealed class DbColumn : UserOwnedEntity
{
    public Guid TableId { get; set; }

    public string Name { get; set; } = string.Empty;

    public string DataType { get; set; } = string.Empty;

    public bool IsNullable { get; set; } = true;

    public bool IsPrimaryKey { get; set; }

    public bool IsUnique { get; set; }

    public string? DefaultValue { get; set; }

    /// <summary>Foreign key target (a table of the same database) and column name.</summary>
    public Guid? ReferencesTableId { get; set; }

    public string? ReferencesColumn { get; set; }

    public string? Description { get; set; }

    public double SortOrder { get; set; }
}

public enum SavedQueryKind { Query, View, Procedure, Function, Trigger, Migration, Script }

/// <summary>Saved SQL – stored text only. Core360 never executes it.</summary>
public sealed class SavedQuery : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public Guid? DatabaseId { get; set; }

    public Guid? ProjectId { get; set; }

    public SavedQueryKind Kind { get; set; }

    public string Sql { get; set; } = string.Empty;

    public string? Description { get; set; }

    public string? Tags { get; set; }

    public bool IsFavorite { get; set; }
}

public enum DbChangeKind { Migration, Backup, Restore }

public enum DbChangeStatus { Planned, Succeeded, Failed }

/// <summary>Migration history and backup/restore records of a database.</summary>
public sealed class DbChangeRecord : UserOwnedEntity
{
    public Guid DatabaseId { get; set; }

    public DbChangeKind Kind { get; set; }

    public string Name { get; set; } = string.Empty;

    public DbChangeStatus Status { get; set; } = DbChangeStatus.Succeeded;

    public DateTime OccurredAtUtc { get; set; }

    /// <summary>Where a backup is kept (path or bucket – never credentials).</summary>
    public string? Location { get; set; }

    public long? SizeBytes { get; set; }

    public string? Notes { get; set; }
}

public enum IssueSeverity { Low, Medium, High, Critical }

public enum IssueStatus { Open, Investigating, InProgress, Resolved, Verified, Reopened, Closed }

/// <summary>A bug or issue of a project. Screenshots and log files are <c>Document</c>s linked to it.</summary>
public sealed class DevIssue : UserOwnedEntity
{
    public Guid ProjectId { get; set; }

    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    public IssueSeverity Severity { get; set; } = IssueSeverity.Medium;

    public Priority Priority { get; set; } = Priority.Medium;

    public IssueStatus Status { get; set; }

    /// <summary>Optional environment of the project the issue was seen in.</summary>
    public Guid? EnvironmentId { get; set; }

    /// <summary>Free text when no environment record exists, e.g. "Android 14, Pixel 7".</summary>
    public string? EnvironmentText { get; set; }

    public string? AffectedVersion { get; set; }

    public string? FixedVersion { get; set; }

    /// <summary>Release that shipped the fix.</summary>
    public Guid? FixedInReleaseId { get; set; }

    public string? StepsToReproduce { get; set; }

    public string? ExpectedBehavior { get; set; }

    public string? ActualBehavior { get; set; }

    public string? ErrorLog { get; set; }

    public string? RootCause { get; set; }

    public string? Resolution { get; set; }

    /// <summary>Related commits or pull requests (one reference per line).</summary>
    public string? RelatedRefs { get; set; }

    public string? Tags { get; set; }

    /// <summary>Planner task that works on this issue (single source of truth for scheduling).</summary>
    public Guid? TaskItemId { get; set; }

    public DateTime ReportedAtUtc { get; set; }

    public DateTime? ResolvedAtUtc { get; set; }

    public DateTime? ClosedAtUtc { get; set; }
}

/// <summary>A reusable code snippet. Snippets are stored text only and are never executed.</summary>
public sealed class CodeSnippet : UserOwnedEntity
{
    public string Title { get; set; } = string.Empty;

    public string? Description { get; set; }

    /// <summary>Main language key, e.g. "csharp", "dart", "sql".</summary>
    public string Language { get; set; } = "text";

    public string? Category { get; set; }

    public string? Tags { get; set; }

    public bool IsFavorite { get; set; }

    public string? UsageExample { get; set; }

    public Guid? ProjectId { get; set; }
}

public sealed class SnippetFile : UserOwnedEntity
{
    public Guid SnippetId { get; set; }

    public string FileName { get; set; } = string.Empty;

    /// <summary>Language of this file when it differs from the snippet's.</summary>
    public string? Language { get; set; }

    public string Content { get; set; } = string.Empty;

    public double SortOrder { get; set; }
}

/// <summary>Previous content of a snippet file, captured automatically whenever the content changes.</summary>
public sealed class SnippetRevision : UserOwnedEntity
{
    public Guid SnippetId { get; set; }

    public Guid SnippetFileId { get; set; }

    public string FileName { get; set; } = string.Empty;

    public string Content { get; set; } = string.Empty;

    public DateTime CapturedAtUtc { get; set; }
}

/// <summary>Kind of knowledge-base entry (a <c>Note</c> with <c>Kind = Knowledge</c>).</summary>
public enum KnowledgeType { Concept, Troubleshooting, ErrorSolution, SqlQuery, Command, Installation, ServerConfig, ApiDoc, ArchitectureDecision, BestPractice, Resource }
