using Core360.Application.Common;
using Core360.Application.Finance;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Dashboard;

public sealed record TaskSummaryDto(int DueToday, int CompletedToday, int Overdue, IReadOnlyList<TaskItem> Priorities);

public sealed record ShiftSummaryDto(WorkShift? Current, WorkShift? Next, int WorkedMinutesThisWeek);

public sealed record CareerSummaryDto(int ActiveApplications, int Interviewing, int Offers, IReadOnlyList<Interview> UpcomingInterviews, int ActiveProjects, double LearningProgress);

public sealed record HabitSummaryDto(int Scheduled, int Completed);

public sealed record DashboardDto(
    string Greeting,
    string DisplayName,
    DateOnly Today,
    TaskSummaryDto Tasks,
    IReadOnlyList<CalendarEvent> UpcomingEvents,
    ShiftSummaryDto Shift,
    MonthSummaryDto Finance,
    NetWorthDto NetWorth,
    IReadOnlyList<SavingsGoal> ActiveSavingsGoals,
    CareerSummaryDto Career,
    HabitSummaryDto Habits);

/// <summary>Server-side dashboard aggregate. The mobile app builds the same view from its local database when offline.</summary>
public sealed class DashboardService(IAppDbContext db, ICurrentUser currentUser, IClock clock, FinanceService finance)
{
    public async Task<DashboardDto> GetAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var user = await db.Users.AsNoTracking().FirstAsync(u => u.Id == userId, ct);
        var zone = TimeZoneHelper.Resolve(user.TimeZone);
        var nowUtc = clock.UtcNow;
        var local = TimeZoneHelper.UtcToLocal(nowUtc, zone);
        var today = DateOnly.FromDateTime(local);
        var dayStart = TimeZoneHelper.LocalToUtc(today, TimeOnly.MinValue, zone);
        var dayEnd = TimeZoneHelper.LocalToUtc(today.AddDays(1), TimeOnly.MinValue, zone);

        var tasks = db.Set<TaskItem>().AsNoTracking().Where(t => !t.IsDeleted);
        var open = tasks.Where(t => t.Status != TaskItemStatus.Done && t.Status != TaskItemStatus.Archived);
        var taskSummary = new TaskSummaryDto(
            await open.CountAsync(t => t.DueAtUtc >= dayStart && t.DueAtUtc < dayEnd, ct),
            await tasks.CountAsync(t => t.CompletedAtUtc >= dayStart && t.CompletedAtUtc < dayEnd, ct),
            await open.CountAsync(t => t.DueAtUtc < dayStart, ct),
            // Enums are stored as strings, so priority ordering happens in memory on a bounded candidate set.
            (await open.Where(t => t.DueAtUtc < dayEnd || t.Priority == Priority.High || t.Priority == Priority.Urgent)
                .OrderBy(t => t.DueAtUtc).Take(50).ToListAsync(ct))
                .OrderByDescending(t => t.Priority).ThenBy(t => t.DueAtUtc ?? DateTime.MaxValue).Take(5).ToList());

        var events = await db.Set<CalendarEvent>().AsNoTracking()
            .Where(e => !e.IsDeleted && e.EndUtc >= nowUtc && e.StartUtc < nowUtc.AddDays(7))
            .OrderBy(e => e.StartUtc).Take(5).ToListAsync(ct);

        var shifts = db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.Status != ShiftStatus.Cancelled);
        var current = await shifts.FirstOrDefaultAsync(s => s.StartUtc <= nowUtc && s.EndUtc > nowUtc, ct);
        var next = await shifts.Where(s => s.StartUtc > nowUtc).OrderBy(s => s.StartUtc).FirstOrDefaultAsync(ct);
        var weekStart = TimeZoneHelper.LocalToUtc(today.AddDays(-(((int)today.DayOfWeek + 6) % 7)), TimeOnly.MinValue, zone);
        var weekShifts = await shifts.Where(s => s.StartUtc >= weekStart && s.StartUtc < dayEnd).ToListAsync(ct);

        var applications = db.Set<JobApplication>().AsNoTracking().Where(a => !a.IsDeleted);
        var terminal = new[] { ApplicationStage.Accepted, ApplicationStage.Rejected, ApplicationStage.Withdrawn };
        var roadmapTopics = await db.Set<RoadmapTopic>().AsNoTracking().Where(t => !t.IsDeleted)
            .Select(t => new { t.Status, t.EstimatedHours }).ToListAsync(ct);
        var totalHours = roadmapTopics.Sum(t => t.EstimatedHours);
        var doneHours = roadmapTopics.Where(t => t.Status == ProgressStatus.Completed).Sum(t => t.EstimatedHours);

        var career = new CareerSummaryDto(
            await applications.CountAsync(a => !terminal.Contains(a.Stage) && a.Stage != ApplicationStage.Saved, ct),
            await applications.CountAsync(a => a.Stage == ApplicationStage.InterviewScheduled || a.Stage == ApplicationStage.InterviewCompleted, ct),
            await applications.CountAsync(a => a.Stage == ApplicationStage.OfferReceived, ct),
            await db.Set<Interview>().AsNoTracking().Where(i => !i.IsDeleted && i.ScheduledAtUtc >= nowUtc && i.Outcome == InterviewOutcome.Pending)
                .OrderBy(i => i.ScheduledAtUtc).Take(3).ToListAsync(ct),
            await db.Set<Project>().AsNoTracking().CountAsync(p => !p.IsDeleted && p.Status == ProjectStatus.Active, ct),
            totalHours == 0 ? 0 : Math.Round((double)(doneHours / totalHours), 3));

        var habits = await db.Set<Habit>().AsNoTracking().Where(h => !h.IsDeleted && !h.IsArchived && h.Frequency == HabitFrequency.Daily && h.StartDate <= today).ToListAsync(ct);
        var scheduled = habits.Where(h => HabitCalculator.IsScheduled(h, today)).ToList();
        var ids = scheduled.Select(h => h.Id).ToList();
        var logs = await db.Set<HabitLog>().AsNoTracking().Where(l => !l.IsDeleted && l.Date == today && ids.Contains(l.HabitId)).ToListAsync(ct);
        var completed = scheduled.Count(h => logs.Where(l => l.HabitId == h.Id).Sum(l => l.Count) >= h.TargetCount);

        return new DashboardDto(
            Greeting(local.Hour),
            user.DisplayName,
            today,
            taskSummary,
            events,
            new ShiftSummaryDto(current, next, weekShifts.Sum(ShiftCalculator.WorkedMinutes)),
            await finance.GetMonthSummaryAsync(today.Year, today.Month, ct),
            await finance.GetNetWorthAsync(ct),
            await db.Set<SavingsGoal>().AsNoTracking().Where(g => !g.IsDeleted && g.Status == SavingsGoalStatus.Active).OrderBy(g => g.TargetDate).ThenBy(g => g.Name).Take(5).ToListAsync(ct),
            career,
            new HabitSummaryDto(scheduled.Count, completed));
    }

    public static string Greeting(int hour) => hour switch
    {
        < 5 => "Good night",
        < 12 => "Good morning",
        < 17 => "Good afternoon",
        < 21 => "Good evening",
        _ => "Good night",
    };
}
