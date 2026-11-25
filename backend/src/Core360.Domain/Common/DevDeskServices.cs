using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <summary>
/// Keeps a development task's workflow stage and its generic status consistent.
/// Mirrors <c>mobile/lib/core/domain/devdesk.dart</c> (DevWorkflow) – keep the test vectors identical.
/// </summary>
public static class DevWorkflow
{
    public static TaskItemStatus StatusFor(DevStage stage) => stage switch
    {
        DevStage.Backlog or DevStage.Planned => TaskItemStatus.Todo,
        DevStage.Completed => TaskItemStatus.Done,
        _ => TaskItemStatus.InProgress,
    };

    /// <summary>Stage after the status changed elsewhere (e.g. a task ticked in the planner).</summary>
    public static DevStage StageFor(TaskItemStatus status, DevStage current) => status switch
    {
        TaskItemStatus.Done => DevStage.Completed,
        TaskItemStatus.Todo => current is DevStage.Backlog or DevStage.Planned ? current : DevStage.Planned,
        TaskItemStatus.InProgress => current is DevStage.InProgress or DevStage.CodeReview or DevStage.Testing ? current : DevStage.InProgress,
        _ => current,
    };

    /// <summary>
    /// A changed (or new) stage decides the status; otherwise a changed status moves the stage. Blocked and archived
    /// tasks keep their status. Returns the consistent pair.
    /// </summary>
    public static (DevStage? Stage, TaskItemStatus Status) Normalize(DevStage? previousStage, TaskItemStatus? previousStatus, DevStage? stage, TaskItemStatus status)
    {
        if (stage is not { } s || status is TaskItemStatus.Archived)
        {
            return (stage, status);
        }

        var stageChanged = previousStatus is null || previousStage != s;
        if (stageChanged)
        {
            return status == TaskItemStatus.Blocked && s != DevStage.Completed ? (s, status) : (s, StatusFor(s));
        }

        if (status != previousStatus)
        {
            return (StageFor(status, s), status);
        }

        return status == TaskItemStatus.Blocked ? (s, status) : (s, StatusFor(s));
    }
}

/// <summary>Bug lifecycle rules and statistics. Mirrors <c>devdesk.dart</c> (IssueRules / BugStats).</summary>
public static class IssueRules
{
    public static bool IsOpen(IssueStatus s) => s is IssueStatus.Open or IssueStatus.Investigating or IssueStatus.InProgress or IssueStatus.Reopened;

    /// <summary>Stamps resolved/closed times when an issue reaches those states and clears them when it is reopened.</summary>
    public static void Normalize(DevIssue e, DateTime nowUtc)
    {
        if (e.ReportedAtUtc == default)
        {
            e.ReportedAtUtc = nowUtc;
        }

        if (IsOpen(e.Status))
        {
            e.ResolvedAtUtc = null;
            e.ClosedAtUtc = null;
            return;
        }

        e.ResolvedAtUtc ??= nowUtc;
        if (e.Status == IssueStatus.Closed)
        {
            e.ClosedAtUtc ??= nowUtc;
        }
        else
        {
            e.ClosedAtUtc = null;
        }
    }
}

public sealed record BugStatsResult(
    int Total,
    int Open,
    int CriticalOpen,
    IReadOnlyDictionary<IssueSeverity, int> OpenBySeverity,
    int ResolvedInWindow,
    int? AverageResolutionMinutes,
    int Reopened);

public static class BugStats
{
    /// <summary>
    /// Open counts by severity, resolutions in the last <paramref name="windowDays"/> days and the mean time from report to
    /// resolution (integer minutes, rounded down; null when nothing has been resolved – "no data", not zero).
    /// </summary>
    public static BugStatsResult Compute(IEnumerable<DevIssue> issues, DateTime nowUtc, int windowDays = 30)
    {
        var list = issues.Where(i => !i.IsDeleted).ToList();
        var open = list.Where(i => IssueRules.IsOpen(i.Status)).ToList();
        var bySeverity = Enum.GetValues<IssueSeverity>().ToDictionary(s => s, s => open.Count(i => i.Severity == s));
        var since = nowUtc.AddDays(-windowDays);
        var resolved = list.Where(i => !IssueRules.IsOpen(i.Status) && i.ResolvedAtUtc is not null).ToList();
        long totalMinutes = 0;
        foreach (var i in resolved)
        {
            totalMinutes += Math.Max(0L, (long)Math.Floor((i.ResolvedAtUtc!.Value - i.ReportedAtUtc).TotalMinutes));
        }

        return new BugStatsResult(
            list.Count,
            open.Count,
            bySeverity[IssueSeverity.Critical],
            bySeverity,
            resolved.Count(i => i.ResolvedAtUtc >= since),
            resolved.Count == 0 ? null : (int)(totalMinutes / resolved.Count),
            list.Count(i => i.Status == IssueStatus.Reopened));
    }
}

public sealed record DeadlineItem(string Kind, Guid Id, string Title, Guid? ProjectId, DateOnly Date);

public static class DevDeskMath
{
    /// <summary>Completed share of a project's tasks (epics excluded, archived ignored), 0-100 rounded down; null without tasks.</summary>
    public static int? ProgressPercent(IEnumerable<TaskItem> tasks)
    {
        var relevant = tasks.Where(t => !t.IsDeleted && t.Status != TaskItemStatus.Archived && t.Kind != TaskKind.Epic).ToList();
        return relevant.Count == 0 ? null : relevant.Count(t => t.Status == TaskItemStatus.Done) * 100 / relevant.Count;
    }

    /// <summary>Overdue items and items due within <paramref name="horizonDays"/>, soonest first (ties by title, then kind).</summary>
    public static IReadOnlyList<DeadlineItem> Deadlines(IEnumerable<DeadlineItem> items, DateOnly today, int horizonDays = 14, int limit = 10) =>
        items.Where(i => i.Date <= today.AddDays(horizonDays))
            .OrderBy(i => i.Date).ThenBy(i => i.Title, StringComparer.Ordinal).ThenBy(i => i.Kind, StringComparer.Ordinal)
            .Take(limit).ToList();
}
