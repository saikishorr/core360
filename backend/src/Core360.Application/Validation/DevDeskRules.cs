using System.Text.RegularExpressions;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

internal static partial class DevDeskChecks
{
    [GeneratedRegex("^#[0-9A-Fa-f]{6}$")]
    public static partial Regex Hex();

    [GeneratedRegex("^[a-z0-9+#._-]{1,32}$")]
    public static partial Regex LanguageKey();

    public static bool IsWebUrl(string? url) =>
        url is null || (Uri.TryCreate(url, UriKind.Absolute, out var u) && (u.Scheme == Uri.UriSchemeHttp || u.Scheme == Uri.UriSchemeHttps));
}

public sealed class ProjectValidator : IEntityValidator<Project>
{
    public Task ValidateAsync(Project e, Project? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A project needs a name.");
        err.When(e.BudgetMinor is < 0, nameof(e.BudgetMinor), "Budget cannot be negative.");
        err.When(e.ColorHex is not null && !DevDeskChecks.Hex().IsMatch(e.ColorHex), nameof(e.ColorHex), "Colour must look like #0D9488.");
        err.When(e.StartDate is { } s && e.TargetDate is { } t && t < s, nameof(e.TargetDate), "Target date must be on or after the start date.");
        err.When(!DevDeskChecks.IsWebUrl(e.RepositoryUrl), nameof(e.RepositoryUrl), "Repository URL must start with http:// or https://.");
        err.When(!DevDeskChecks.IsWebUrl(e.DeploymentUrl), nameof(e.DeploymentUrl), "Live URL must start with http:// or https://.");
        return Task.CompletedTask;
    }
}

public sealed class ProjectEnvironmentValidator : IEntityValidator<ProjectEnvironment>
{
    public Task ValidateAsync(ProjectEnvironment e, ProjectEnvironment? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "An environment needs a name.");
        ctx.Errors.When(!DevDeskChecks.IsWebUrl(e.Url), nameof(e.Url), "URL must start with http:// or https://.");
        return Task.CompletedTask;
    }
}

/// <summary>Bug lifecycle: timestamps follow the status; environment and fix release must belong to the same project.</summary>
public sealed class DevIssueValidator : IEntityValidator<DevIssue>
{
    public async Task ValidateAsync(DevIssue e, DevIssue? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.Title), nameof(e.Title), "A bug needs a title.");
        IssueRules.Normalize(e, ctx.NowUtc);
        err.When(e.ReportedAtUtc > ctx.NowUtc.AddHours(1), nameof(e.ReportedAtUtc), "Reported time cannot be in the future.");
        err.When(e.ResolvedAtUtc is { } r && r < e.ReportedAtUtc, nameof(e.ResolvedAtUtc), "Resolved time must be after the reported time.");
        if (e.EnvironmentId is { } envId)
        {
            var envProject = await ctx.Db.Set<ProjectEnvironment>().AsNoTracking().Where(x => x.Id == envId).Select(x => (Guid?)x.ProjectId).FirstOrDefaultAsync(ct);
            err.When(envProject is not null && envProject != e.ProjectId, nameof(e.EnvironmentId), "The environment belongs to a different project.");
        }

        if (e.FixedInReleaseId is { } relId)
        {
            var relProject = await ctx.Db.Set<ProjectRelease>().AsNoTracking().Where(x => x.Id == relId).Select(x => (Guid?)x.ProjectId).FirstOrDefaultAsync(ct);
            err.When(relProject is not null && relProject != e.ProjectId, nameof(e.FixedInReleaseId), "The release belongs to a different project.");
        }
    }
}

public sealed class DeploymentValidator : IEntityValidator<Deployment>
{
    public async Task ValidateAsync(Deployment e, Deployment? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.VersionName), nameof(e.VersionName), "A deployment needs a version.");
        err.When(e.CommitRef is { Length: > 100 }, nameof(e.CommitRef), "Commit reference is too long.");
        DeploymentRules.Normalize(e, ctx.NowUtc);
        if (e.EnvironmentId is { } envId)
        {
            var env = await ctx.Db.Set<ProjectEnvironment>().AsNoTracking().Where(x => x.Id == envId).Select(x => new { x.ProjectId, x.Kind }).FirstOrDefaultAsync(ct);
            err.When(env is not null && env.ProjectId != e.ProjectId, nameof(e.EnvironmentId), "The environment belongs to a different project.");
            if (env is not null && env.ProjectId == e.ProjectId)
            {
                e.EnvironmentKind = env.Kind;
            }
        }

        if (e.ReleaseId is { } relId)
        {
            var relProject = await ctx.Db.Set<ProjectRelease>().AsNoTracking().Where(x => x.Id == relId).Select(x => (Guid?)x.ProjectId).FirstOrDefaultAsync(ct);
            err.When(relProject is not null && relProject != e.ProjectId, nameof(e.ReleaseId), "The release belongs to a different project.");
        }
    }
}

/// <summary>Time entries: consistent timer fields and at most one running or paused timer per user.</summary>
public sealed class DevTimeEntryValidator : IEntityValidator<DevTimeEntry>
{
    public async Task ValidateAsync(DevTimeEntry e, DevTimeEntry? previous, WriteContext ctx, CancellationToken ct)
    {
        foreach (var (field, message) in TimeTracking.Validate(e, ctx.NowUtc))
        {
            ctx.Errors.Add(field, message);
        }

        if (e.TaskItemId is { } taskId)
        {
            var taskProject = await ctx.Db.Set<TaskItem>().AsNoTracking().Where(t => t.Id == taskId).Select(t => t.ProjectId).FirstOrDefaultAsync(ct);
            ctx.Errors.When(taskProject is not null && taskProject != e.ProjectId, nameof(e.TaskItemId), "The task belongs to a different project.");
        }

        if (!e.IsDeleted && e.State != TimerState.Stopped)
        {
            var other = await ctx.Db.Set<DevTimeEntry>().AsNoTracking().AnyAsync(x => x.Id != e.Id && !x.IsDeleted && x.State != TimerState.Stopped, ct);
            ctx.Errors.When(other, nameof(e.State), "Another timer is already running. Stop it first.");
        }
    }
}

/// <summary>
/// API workspace: known methods and body types, http(s) URLs once variables are ignored, and no literal secrets in auth
/// fields (they must reference a variable such as <c>{{token}}</c>, whose value stays on the device).
/// </summary>
internal static partial class ApiChecks
{
    public static readonly HashSet<string> Methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"];

    public static readonly HashSet<string> BodyTypes = ["none", "json", "text", "form"];

    [System.Text.RegularExpressions.GeneratedRegex(@"^\s*\{\{\s*[A-Za-z0-9_.-]+\s*\}\}\s*$")]
    public static partial System.Text.RegularExpressions.Regex VariableRef();

    [System.Text.RegularExpressions.GeneratedRegex(@"\{\{\s*[A-Za-z0-9_.-]+\s*\}\}")]
    public static partial System.Text.RegularExpressions.Regex AnyVariable();

    public static bool UrlOk(string url)
    {
        var u = url.Trim();
        if (u.Length == 0) return false;
        if (u.StartsWith("{{", StringComparison.Ordinal)) return true; // base URL from a variable
        return u.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || u.StartsWith("https://", StringComparison.OrdinalIgnoreCase);
    }

    public static void CheckAuth(ValidationErrors err, ApiAuthType? type, string? value)
    {
        err.When(type is ApiAuthType.Bearer or ApiAuthType.Basic or ApiAuthType.ApiKey && !string.IsNullOrWhiteSpace(value) && !VariableRef().IsMatch(value!),
            "AuthValue", "Use a variable such as {{token}} – secret values are kept only on your device.");
    }
}

public sealed class ApiCollectionValidator : IEntityValidator<ApiCollection>
{
    public Task ValidateAsync(ApiCollection e, ApiCollection? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A collection needs a name.");
        ApiChecks.CheckAuth(ctx.Errors, e.AuthType, e.AuthValue);
        return Task.CompletedTask;
    }
}

public sealed class ApiEnvironmentValidator : IEntityValidator<ApiEnvironment>
{
    public Task ValidateAsync(ApiEnvironment e, ApiEnvironment? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "An environment needs a name.");
        var secrets = (e.SecretNames ?? string.Empty).Split([',', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToHashSet(StringComparer.Ordinal);
        foreach (var line in (e.Variables ?? string.Empty).Split('\n'))
        {
            var eq = line.IndexOf('=');
            if (eq > 0 && secrets.Contains(line[..eq].Trim()) && line[(eq + 1)..].Trim().Length > 0)
            {
                ctx.Errors.Add(nameof(e.Variables), $"\"{line[..eq].Trim()}\" is a secret – its value is stored on your device only.");
            }
        }

        return Task.CompletedTask;
    }
}

public sealed class ApiRequestValidator : IEntityValidator<ApiRequest>
{
    public Task ValidateAsync(ApiRequest e, ApiRequest? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        e.Method = (e.Method ?? "GET").Trim().ToUpperInvariant();
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A request needs a name.");
        err.When(!ApiChecks.Methods.Contains(e.Method), nameof(e.Method), "Unsupported HTTP method.");
        err.When(!ApiChecks.BodyTypes.Contains(e.BodyType), nameof(e.BodyType), "Body type must be none, json, text or form.");
        err.When(!ApiChecks.UrlOk(e.Endpoint), nameof(e.Endpoint), "URL must start with http://, https:// or a {{variable}}.");
        ApiChecks.CheckAuth(err, e.AuthType, e.AuthValue);
        return Task.CompletedTask;
    }
}

public sealed class DatabaseInstanceValidator : IEntityValidator<DatabaseInstance>
{
    public Task ValidateAsync(DatabaseInstance e, DatabaseInstance? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A database needs a name.");
        ctx.Errors.When(DbChecks.HasCredentials(e.Host), nameof(e.Host), "Remove the user name / password – only the host is documented here.");
        return Task.CompletedTask;
    }
}

internal static class DbChecks
{
    /// <summary>"user:pass@host", "Password=…" or "pwd=…" style values.</summary>
    public static bool HasCredentials(string? value) =>
        value is not null && (System.Text.RegularExpressions.Regex.IsMatch(value, @"[^\s/@:]+:[^\s/@]+@") || System.Text.RegularExpressions.Regex.IsMatch(value, @"(?i)\b(password|pwd|passwd)\s*="));

    public static bool HasPrivateKey(string? value) => value?.Contains("PRIVATE KEY-----", StringComparison.Ordinal) == true;
}

public sealed class DbTableValidator : IEntityValidator<DbTable>
{
    public Task ValidateAsync(DbTable e, DbTable? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A table needs a name.");
        ctx.Errors.When(previous is not null && previous.DatabaseId != e.DatabaseId, nameof(e.DatabaseId), "A table cannot move to another database.");
        return Task.CompletedTask;
    }
}

public sealed class DbColumnValidator : IEntityValidator<DbColumn>
{
    public async Task ValidateAsync(DbColumn e, DbColumn? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A column needs a name.");
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.DataType), nameof(e.DataType), "A column needs a data type.");
        if (e.IsPrimaryKey)
        {
            e.IsNullable = false;
        }

        if (e.ReferencesTableId is { } refId)
        {
            var dbs = await ctx.Db.Set<DbTable>().AsNoTracking().Where(t => t.Id == refId || t.Id == e.TableId).Select(t => new { t.Id, t.DatabaseId }).ToListAsync(ct);
            var own = dbs.FirstOrDefault(t => t.Id == e.TableId)?.DatabaseId;
            var target = dbs.FirstOrDefault(t => t.Id == refId)?.DatabaseId;
            ctx.Errors.When(own is not null && target is not null && own != target, nameof(e.ReferencesTableId), "A foreign key must point to a table of the same database.");
        }
    }
}

public sealed class SavedQueryValidator : IEntityValidator<SavedQuery>
{
    public Task ValidateAsync(SavedQuery e, SavedQuery? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Title), nameof(e.Title), "A query needs a title.");
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Sql), nameof(e.Sql), "Write the SQL first.");
        return Task.CompletedTask;
    }
}

public sealed class DbChangeRecordValidator : IEntityValidator<DbChangeRecord>
{
    public Task ValidateAsync(DbChangeRecord e, DbChangeRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "Give the record a name.");
        ctx.Errors.When(e.OccurredAtUtc == default, nameof(e.OccurredAtUtc), "A date is required.");
        ctx.Errors.When(e.SizeBytes is < 0, nameof(e.SizeBytes), "Size cannot be negative.");
        ctx.Errors.When(DbChecks.HasCredentials(e.Location), nameof(e.Location), "Remove credentials from the location.");
        return Task.CompletedTask;
    }
}

/// <summary>Infrastructure: no credentials in text fields, sensible reminder windows, parent of the right kind.</summary>
public sealed class InfraAssetValidator : IEntityValidator<InfraAsset>
{
    public async Task ValidateAsync(InfraAsset e, InfraAsset? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "Give it a name (e.g. example.com).");
        err.When(e.ReminderDaysBefore is < 0 or > 365, nameof(e.ReminderDaysBefore), "Reminder must be 0–365 days before.");
        err.When(e.CostMinor is < 0, nameof(e.CostMinor), "Cost cannot be negative.");
        err.When(DbChecks.HasCredentials(e.Endpoint) || DbChecks.HasCredentials(e.Notes), nameof(e.Notes), "Remove passwords – keep them in a password manager.");
        err.When(DbChecks.HasPrivateKey(e.Notes), nameof(e.Notes), "Private keys must not be stored here.");
        err.When(e.ParentAssetId == e.Id, nameof(e.ParentAssetId), "An item cannot be its own parent.");
        if (e.ParentAssetId is { } parentId && e.Kind is InfraAssetKind.Subdomain)
        {
            var parentKind = await ctx.Db.Set<InfraAsset>().AsNoTracking().Where(a => a.Id == parentId).Select(a => (InfraAssetKind?)a.Kind).FirstOrDefaultAsync(ct);
            err.When(parentKind is not null && parentKind != InfraAssetKind.Domain, nameof(e.ParentAssetId), "A subdomain belongs to a domain.");
        }
    }
}

public sealed class DnsRecordValidator : IEntityValidator<DnsRecord>
{
    public async Task ValidateAsync(DnsRecord e, DnsRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Value), nameof(e.Value), "A DNS record needs a value.");
        ctx.Errors.When(e.Ttl is < 0 or > 2_147_483, nameof(e.Ttl), "TTL is out of range.");
        var kind = await ctx.Db.Set<InfraAsset>().AsNoTracking().Where(a => a.Id == e.DomainAssetId).Select(a => (InfraAssetKind?)a.Kind).FirstOrDefaultAsync(ct);
        ctx.Errors.When(kind is not null && kind is not (InfraAssetKind.Domain or InfraAssetKind.Subdomain), nameof(e.DomainAssetId), "DNS records belong to a domain or subdomain.");
    }
}

public sealed class BackupScheduleValidator : IEntityValidator<BackupSchedule>
{
    public Task ValidateAsync(BackupSchedule e, BackupSchedule? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "Give the schedule a name.");
        ctx.Errors.When(e.RetentionDays is < 1 or > 3650, nameof(e.RetentionDays), "Retention must be 1–3650 days.");
        ctx.Errors.When(DbChecks.HasCredentials(e.Location), nameof(e.Location), "Remove credentials from the location.");
        return Task.CompletedTask;
    }
}

/// <summary>Monitors: public http(s) URL only (no private/local addresses, no credentials), GET/HEAD, sane limits.</summary>
public sealed class MonitoredEndpointValidator : IEntityValidator<MonitoredEndpoint>
{
    public async Task ValidateAsync(MonitoredEndpoint e, MonitoredEndpoint? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        e.Method = (e.Method ?? "GET").Trim().ToUpperInvariant();
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A monitor needs a name.");
        err.When(!NetworkGuard.IsAllowedUrl(e.TargetUrl, out _), nameof(e.TargetUrl), "Use a public http(s) URL without credentials – private and local addresses cannot be monitored.");
        err.When(e.Method is not ("GET" or "HEAD"), nameof(e.Method), "Monitors use GET or HEAD only.");
        err.When(e.IntervalMinutes is < MonitorMath.MinIntervalMinutes or > 1440, nameof(e.IntervalMinutes), "Check every 5–1440 minutes.");
        err.When(e.FailureThreshold is < 1 or > 10, nameof(e.FailureThreshold), "Failure threshold must be 1–10.");
        err.When(e.TimeoutSeconds is < 2 or > 60, nameof(e.TimeoutSeconds), "Timeout must be 2–60 seconds.");
        err.When(e.ExpectedStatus is < 100 or > 599, nameof(e.ExpectedStatus), "Expected status must be a valid HTTP status.");
        if (e.IsEnabled && !e.IsDeleted)
        {
            var enabled = await ctx.Db.Set<MonitoredEndpoint>().AsNoTracking().CountAsync(m => m.Id != e.Id && m.IsEnabled && !m.IsDeleted, ct);
            err.When(enabled >= MonitorMath.MaxEnabledPerUser, nameof(e.IsEnabled), $"At most {MonitorMath.MaxEnabledPerUser} monitors can be enabled.");
        }
    }
}

public sealed class CodeSnippetValidator : IEntityValidator<CodeSnippet>
{
    public Task ValidateAsync(CodeSnippet e, CodeSnippet? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Title), nameof(e.Title), "A snippet needs a title.");
        ctx.Errors.When(!DevDeskChecks.LanguageKey().IsMatch(e.Language), nameof(e.Language), "Language must be a short lower-case key such as csharp or sql.");
        return Task.CompletedTask;
    }
}

public sealed class SnippetFileValidator : IEntityValidator<SnippetFile>
{
    public Task ValidateAsync(SnippetFile e, SnippetFile? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.FileName), nameof(e.FileName), "A file needs a name.");
        ctx.Errors.When(e.Language is not null && !DevDeskChecks.LanguageKey().IsMatch(e.Language), nameof(e.Language), "Language must be a short lower-case key such as csharp or sql.");
        ctx.Errors.When(previous is not null && previous.SnippetId != e.SnippetId, nameof(e.SnippetId), "A file cannot move to another snippet.");
        return Task.CompletedTask;
    }
}

/// <summary>
/// Version history: when a file's content changes, the previous content is kept as a <see cref="SnippetRevision"/>.
/// REST clients only – sync clients capture the revision locally (<c>local_hooks.dart</c>) and push it.
/// </summary>
public sealed class SnippetRevisionHook : IEntityWriteHook<SnippetFile>
{
    public Task OnWritingAsync(SnippetFile e, SnippetFile? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is not null && !e.IsDeleted && previous.Content != e.Content && previous.Content.Length > 0)
        {
            ctx.SideEffects.Add(new SnippetRevision
            {
                SnippetId = previous.SnippetId, SnippetFileId = e.Id, FileName = previous.FileName, Content = previous.Content, CapturedAtUtc = ctx.NowUtc,
            });
        }

        return Task.CompletedTask;
    }
}

/// <summary>
/// Releases: semantic version required when a release type is chosen, one live release per version and project, and the
/// published time follows the status (stamped when released, cleared otherwise). Mirrors <c>devdesk.dart</c> (ReleaseRules).
/// </summary>
public sealed class ProjectReleaseValidator : IEntityValidator<ProjectRelease>
{
    public async Task ValidateAsync(ProjectRelease e, ProjectRelease? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.VersionName), nameof(e.VersionName), "A release needs a version.");
        err.When(e.ReleaseType is not null && SemVersion.Parse(e.VersionName) is null, nameof(e.VersionName), "Use a semantic version such as 1.4.0 or 2.0.0-beta.1.");
        err.When(!DevDeskChecks.IsWebUrl(e.GitHubReleaseUrl), nameof(e.GitHubReleaseUrl), "GitHub release URL must start with http:// or https://.");
        e.PublishedAtUtc = e.Status == ReleaseStatus.Released ? e.PublishedAtUtc ?? ctx.NowUtc : null;
        var version = e.VersionName.Trim();
        var duplicate = await ctx.Db.Set<ProjectRelease>().AsNoTracking()
            .AnyAsync(r => r.ProjectId == e.ProjectId && r.Id != e.Id && !r.IsDeleted && r.VersionName == version, ct);
        err.When(duplicate, nameof(e.VersionName), "This project already has a release with this version.");
    }
}
