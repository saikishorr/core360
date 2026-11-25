using Core360.Application.Common;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.DevDesk;

public sealed record ProjectCountsDto(int Total, int Active, int Paused, int Completed, int Archived, int Ideas);

public sealed record ProjectProgressDto(Guid ProjectId, string Name, ProjectStatus Status, int? ProgressPercent, int OpenTasks, int OpenBugs, DateOnly? TargetDate);

public sealed record ReleaseDto(Guid Id, Guid ProjectId, string VersionName, DateOnly ReleasedOn);

public sealed record KnowledgeNoteDto(Guid Id, string Title, KnowledgeType? KnowledgeType, Guid? ProjectId, DateTime UpdatedAtUtc);

/// <param name="TasksByStage">Open development tasks (with a workflow stage) per stage.</param>
public sealed record DevDeskSummaryDto(
    DateOnly Today,
    Guid? ProjectId,
    ProjectCountsDto Projects,
    int PendingTasks,
    int OverdueTasks,
    IReadOnlyDictionary<DevStage, int> TasksByStage,
    BugStatsResult Bugs,
    IReadOnlyList<DeadlineItem> Deadlines,
    IReadOnlyList<ReleaseDto> UpcomingReleases,
    IReadOnlyList<ReleaseDto> RecentReleases,
    IReadOnlyList<KnowledgeNoteDto> RecentNotes,
    int Snippets,
    IReadOnlyList<ProjectProgressDto> ProjectProgress);

/// <summary>DevDesk dashboard read model. The device computes the same figures offline (<c>devdesk.dart</c>).</summary>
public sealed class DevDeskService(IAppDbContext db, ICurrentUser currentUser, IClock clock)
{
    public async Task<DevDeskSummaryDto> GetSummaryAsync(Guid? projectId, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tzName = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct);
        var tz = TimeZoneHelper.Resolve(tzName);
        var now = clock.UtcNow;
        var today = TimeZoneHelper.LocalDate(now, tz);

        var projects = await db.Set<Project>().AsNoTracking().Where(p => !p.IsDeleted && (projectId == null || p.Id == projectId)).ToListAsync(ct);
        if (projectId is not null && projects.Count == 0)
        {
            throw new NotFoundException();
        }

        var ids = projects.Select(p => p.Id).ToList();
        var tasks = await db.Set<TaskItem>().AsNoTracking().Where(t => !t.IsDeleted && t.ProjectId != null && ids.Contains(t.ProjectId.Value)).ToListAsync(ct);
        var issues = await db.Set<DevIssue>().AsNoTracking().Where(i => !i.IsDeleted && ids.Contains(i.ProjectId)).ToListAsync(ct);
        var milestones = await db.Set<ProjectMilestone>().AsNoTracking().Where(m => !m.IsDeleted && !m.IsCompleted && ids.Contains(m.ProjectId)).ToListAsync(ct);
        var releases = await db.Set<ProjectRelease>().AsNoTracking().Where(r => !r.IsDeleted && ids.Contains(r.ProjectId)).ToListAsync(ct);
        var notes = await db.Set<Note>().AsNoTracking()
            .Where(n => !n.IsDeleted && n.Kind == NoteKind.Knowledge && (projectId == null || n.ProjectId == projectId))
            .OrderByDescending(n => n.UpdatedAtUtc).Take(5)
            .Select(n => new KnowledgeNoteDto(n.Id, n.Title, n.KnowledgeType, n.ProjectId, n.UpdatedAtUtc)).ToListAsync(ct);
        var snippets = await db.Set<CodeSnippet>().AsNoTracking().CountAsync(s => !s.IsDeleted && (projectId == null || s.ProjectId == projectId), ct);

        static bool Open(TaskItem t) => t.Status is not (TaskItemStatus.Done or TaskItemStatus.Archived);
        var open = tasks.Where(Open).ToList();
        var startOfToday = TimeZoneHelper.LocalToUtc(today, TimeOnly.MinValue, tz);

        var deadlineInputs = new List<DeadlineItem>();
        deadlineInputs.AddRange(projects.Where(p => p.TargetDate is not null && p.Status is not (ProjectStatus.Completed or ProjectStatus.Archived))
            .Select(p => new DeadlineItem("project", p.Id, p.Name, p.Id, p.TargetDate!.Value)));
        deadlineInputs.AddRange(milestones.Where(m => m.DueDate is not null).Select(m => new DeadlineItem("milestone", m.Id, m.Title, m.ProjectId, m.DueDate!.Value)));
        deadlineInputs.AddRange(open.Where(t => t.DueAtUtc is not null)
            .Select(t => new DeadlineItem("task", t.Id, t.Title, t.ProjectId, TimeZoneHelper.LocalDate(t.DueAtUtc!.Value, tz))));

        static ReleaseDto R(ProjectRelease r) => new(r.Id, r.ProjectId, r.VersionName, r.ReleasedOn);

        return new DevDeskSummaryDto(
            today,
            projectId,
            new ProjectCountsDto(
                projects.Count,
                projects.Count(p => p.Status is ProjectStatus.Active or ProjectStatus.Planning),
                projects.Count(p => p.Status == ProjectStatus.OnHold),
                projects.Count(p => p.Status == ProjectStatus.Completed),
                projects.Count(p => p.Status == ProjectStatus.Archived),
                projects.Count(p => p.Status == ProjectStatus.Idea)),
            open.Count,
            open.Count(t => t.DueAtUtc < startOfToday),
            Enum.GetValues<DevStage>().Where(s => s != DevStage.Completed).ToDictionary(s => s, s => open.Count(t => t.DevStage == s)),
            BugStats.Compute(issues, now),
            DevDeskMath.Deadlines(deadlineInputs, today),
            releases.Where(r => r.ReleasedOn > today).OrderBy(r => r.ReleasedOn).Take(5).Select(R).ToList(),
            releases.Where(r => r.ReleasedOn <= today).OrderByDescending(r => r.ReleasedOn).Take(5).Select(R).ToList(),
            notes,
            snippets,
            projects.Where(p => p.Status is not ProjectStatus.Archived)
                .Select(p => new ProjectProgressDto(
                    p.Id, p.Name, p.Status,
                    DevDeskMath.ProgressPercent(tasks.Where(t => t.ProjectId == p.Id)),
                    open.Count(t => t.ProjectId == p.Id),
                    issues.Count(i => i.ProjectId == p.Id && IssueRules.IsOpen(i.Status)),
                    p.TargetDate))
                .OrderBy(p => p.Name, StringComparer.Ordinal).ToList());
    }
}
