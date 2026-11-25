using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/devdesk_test.dart.</summary>
public class DevDeskTests
{
    private static DateTime U(string iso) => DateTime.Parse(iso, null, System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal);

    public static TheoryData<DevStage?, TaskItemStatus?, DevStage?, TaskItemStatus, DevStage?, TaskItemStatus> WorkflowVectors => new()
    {
        { null, null, DevStage.Testing, TaskItemStatus.Todo, DevStage.Testing, TaskItemStatus.InProgress },
        { DevStage.Planned, TaskItemStatus.Todo, DevStage.Planned, TaskItemStatus.Done, DevStage.Completed, TaskItemStatus.Done },
        { DevStage.Completed, TaskItemStatus.Done, DevStage.Completed, TaskItemStatus.Todo, DevStage.Planned, TaskItemStatus.Todo },
        { DevStage.CodeReview, TaskItemStatus.InProgress, DevStage.CodeReview, TaskItemStatus.Todo, DevStage.Planned, TaskItemStatus.Todo },
        { DevStage.Backlog, TaskItemStatus.Todo, DevStage.Backlog, TaskItemStatus.InProgress, DevStage.InProgress, TaskItemStatus.InProgress },
        { DevStage.Testing, TaskItemStatus.InProgress, DevStage.Testing, TaskItemStatus.Blocked, DevStage.Testing, TaskItemStatus.Blocked },
        { DevStage.Testing, TaskItemStatus.Blocked, DevStage.Completed, TaskItemStatus.Blocked, DevStage.Completed, TaskItemStatus.Done },
        { DevStage.Testing, TaskItemStatus.Blocked, DevStage.CodeReview, TaskItemStatus.Blocked, DevStage.CodeReview, TaskItemStatus.Blocked },
        { null, null, null, TaskItemStatus.Todo, null, TaskItemStatus.Todo },
        { DevStage.Planned, TaskItemStatus.Todo, DevStage.Completed, TaskItemStatus.Archived, DevStage.Completed, TaskItemStatus.Archived },
        { DevStage.Planned, TaskItemStatus.Done, DevStage.Planned, TaskItemStatus.Done, DevStage.Planned, TaskItemStatus.Todo },
        { null, TaskItemStatus.Todo, DevStage.Backlog, TaskItemStatus.Todo, DevStage.Backlog, TaskItemStatus.Todo },
    };

    [Theory]
    [MemberData(nameof(WorkflowVectors))]
    public void Workflow_keeps_stage_and_status_consistent(DevStage? prevStage, TaskItemStatus? prevStatus, DevStage? stage, TaskItemStatus status, DevStage? expStage, TaskItemStatus expStatus)
    {
        Assert.Equal((expStage, expStatus), DevWorkflow.Normalize(prevStage, prevStatus, stage, status));
    }

    [Fact]
    public void Issue_timestamps_follow_status()
    {
        var now = U("2026-03-11T10:00:00Z");
        var e = new DevIssue { Status = IssueStatus.Resolved };
        IssueRules.Normalize(e, now);
        Assert.Equal((now, now, (DateTime?)null), (e.ReportedAtUtc, e.ResolvedAtUtc!.Value, e.ClosedAtUtc));
        e.Status = IssueStatus.Closed;
        IssueRules.Normalize(e, now.AddHours(1));
        Assert.Equal((now, now.AddHours(1)), (e.ResolvedAtUtc!.Value, e.ClosedAtUtc!.Value));
        e.Status = IssueStatus.Reopened;
        IssueRules.Normalize(e, now.AddHours(2));
        Assert.Equal(((DateTime?)null, (DateTime?)null), (e.ResolvedAtUtc, e.ClosedAtUtc));
        e.Status = IssueStatus.Verified;
        IssueRules.Normalize(e, now.AddHours(3));
        Assert.Equal((now.AddHours(3), (DateTime?)null), (e.ResolvedAtUtc!.Value, e.ClosedAtUtc));
    }

    [Fact]
    public void Bug_statistics()
    {
        var issues = new[]
        {
            new DevIssue { Severity = IssueSeverity.Critical, Status = IssueStatus.Open, ReportedAtUtc = U("2026-03-01T00:00:00Z") },
            new DevIssue { Severity = IssueSeverity.High, Status = IssueStatus.InProgress, ReportedAtUtc = U("2026-03-02T00:00:00Z") },
            new DevIssue { Severity = IssueSeverity.Medium, Status = IssueStatus.Resolved, ReportedAtUtc = U("2026-03-10T10:00:00Z"), ResolvedAtUtc = U("2026-03-11T10:31:00Z") },
            new DevIssue { Severity = IssueSeverity.Low, Status = IssueStatus.Closed, ReportedAtUtc = U("2026-02-01T00:00:00Z"), ResolvedAtUtc = U("2026-02-02T00:00:00Z"), ClosedAtUtc = U("2026-02-03T00:00:00Z") },
            new DevIssue { Severity = IssueSeverity.Critical, Status = IssueStatus.Reopened, ReportedAtUtc = U("2026-03-05T00:00:00Z") },
            new DevIssue { Severity = IssueSeverity.Critical, Status = IssueStatus.Open, ReportedAtUtc = U("2026-03-05T00:00:00Z"), IsDeleted = true },
        };
        var r = BugStats.Compute(issues, U("2026-03-31T00:00:00Z"));
        Assert.Equal((5, 3, 2, 1, 1455, 1), (r.Total, r.Open, r.CriticalOpen, r.ResolvedInWindow, r.AverageResolutionMinutes!.Value, r.Reopened));
        Assert.Equal([0, 0, 1, 2], r.OpenBySeverity.OrderBy(k => k.Key).Select(k => k.Value));
        Assert.Null(BugStats.Compute([issues[0]], U("2026-03-31T00:00:00Z")).AverageResolutionMinutes);
    }

    [Fact]
    public void Progress_excludes_epics_and_archived_and_is_null_without_tasks()
    {
        var tasks = new[]
        {
            new TaskItem { Kind = TaskKind.Feature, Status = TaskItemStatus.Done },
            new TaskItem { Kind = TaskKind.Task, Status = TaskItemStatus.Todo },
            new TaskItem { Kind = TaskKind.Task, Status = TaskItemStatus.Archived },
            new TaskItem { Kind = TaskKind.Epic, Status = TaskItemStatus.Todo },
            new TaskItem { Kind = TaskKind.Bug, Status = TaskItemStatus.InProgress },
        };
        Assert.Equal(33, DevDeskMath.ProgressPercent(tasks));
        Assert.Null(DevDeskMath.ProgressPercent([]));
    }

    [Fact]
    public void Deadlines_include_overdue_and_sort_by_date_then_title()
    {
        var today = new DateOnly(2026, 3, 10);
        var items = new[]
        {
            new DeadlineItem("task", Guid.NewGuid(), "B", null, new DateOnly(2026, 3, 12)),
            new DeadlineItem("milestone", Guid.NewGuid(), "A", null, new DateOnly(2026, 3, 12)),
            new DeadlineItem("project", Guid.NewGuid(), "Z", null, new DateOnly(2026, 3, 5)),
            new DeadlineItem("task", Guid.NewGuid(), "Far", null, new DateOnly(2026, 3, 30)),
            new DeadlineItem("task", Guid.NewGuid(), "Edge", null, new DateOnly(2026, 3, 24)),
        };
        Assert.Equal(["Z", "A", "B", "Edge"], DevDeskMath.Deadlines(items, today).Select(d => d.Title));
    }
}
