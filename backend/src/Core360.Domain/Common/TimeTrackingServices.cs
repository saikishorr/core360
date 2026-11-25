using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <param name="ByDay">Minutes per local start date (an entry counts on the day it started).</param>
/// <param name="ByProject">Minutes per project.</param>
/// <param name="ByTask">Minutes per task (entries without a task are not listed).</param>
public sealed record TimeSummary(int TotalMinutes, int Entries, IReadOnlyDictionary<DateOnly, int> ByDay, IReadOnlyDictionary<Guid, int> ByProject, IReadOnlyDictionary<Guid, int> ByTask);

/// <summary>
/// Development timer and time maths. Mirrors <c>mobile/lib/core/domain/time_tracking.dart</c> – keep the vectors identical.
/// Durations are whole seconds; minutes are rounded down per entry.
/// </summary>
public static class TimeTracking
{
    public const long MaxEntrySeconds = 7 * 24 * 3600;

    public static DevTimeEntry Start(Guid projectId, Guid? taskId, DateTime nowUtc, string? description = null) => new()
    {
        ProjectId = projectId, TaskItemId = taskId, Description = description, State = TimerState.Running, StartedAtUtc = nowUtc, LastResumedAtUtc = nowUtc,
    };

    private static long RunSeconds(DevTimeEntry e, DateTime nowUtc) =>
        e.State == TimerState.Running && e.LastResumedAtUtc is { } r && nowUtc > r ? (long)Math.Floor((nowUtc - r).TotalSeconds) : 0;

    public static long ElapsedSeconds(DevTimeEntry e, DateTime nowUtc) => e.AccumulatedSeconds + RunSeconds(e, nowUtc);

    public static void Pause(DevTimeEntry e, DateTime nowUtc)
    {
        if (e.State != TimerState.Running) return;
        e.AccumulatedSeconds += RunSeconds(e, nowUtc);
        e.LastResumedAtUtc = null;
        e.State = TimerState.Paused;
    }

    public static void Resume(DevTimeEntry e, DateTime nowUtc)
    {
        if (e.State != TimerState.Paused) return;
        e.LastResumedAtUtc = nowUtc;
        e.State = TimerState.Running;
    }

    public static void Stop(DevTimeEntry e, DateTime nowUtc)
    {
        if (e.State == TimerState.Stopped) return;
        e.AccumulatedSeconds += RunSeconds(e, nowUtc);
        e.LastResumedAtUtc = null;
        e.StoppedAtUtc = nowUtc;
        e.State = TimerState.Stopped;
    }

    public static DevTimeEntry Manual(Guid projectId, Guid? taskId, DateTime startUtc, int minutes, string? description = null) => new()
    {
        ProjectId = projectId, TaskItemId = taskId, Description = description, State = TimerState.Stopped, StartedAtUtc = startUtc,
        StoppedAtUtc = startUtc.AddMinutes(minutes), AccumulatedSeconds = minutes * 60L, IsManual = true,
    };

    /// <summary>Field errors for an entry (empty when consistent).</summary>
    public static IReadOnlyList<(string Field, string Message)> Validate(DevTimeEntry e, DateTime nowUtc)
    {
        var errors = new List<(string, string)>();
        if (e.StartedAtUtc == default) errors.Add((nameof(e.StartedAtUtc), "A start time is required."));
        if (e.StartedAtUtc > nowUtc.AddMinutes(5)) errors.Add((nameof(e.StartedAtUtc), "A session cannot start in the future."));
        if (e.AccumulatedSeconds is < 0 or > MaxEntrySeconds) errors.Add((nameof(e.AccumulatedSeconds), "A session must be between 0 and 7 days long."));
        switch (e.State)
        {
            case TimerState.Running when e.LastResumedAtUtc is null || e.LastResumedAtUtc < e.StartedAtUtc:
                errors.Add((nameof(e.LastResumedAtUtc), "A running timer needs a resume time after its start."));
                break;
            case TimerState.Stopped when e.StoppedAtUtc is null || e.StoppedAtUtc < e.StartedAtUtc:
                errors.Add((nameof(e.StoppedAtUtc), "A stopped session needs an end time after its start."));
                break;
            case TimerState.Stopped when e.AccumulatedSeconds > (long)Math.Ceiling((e.StoppedAtUtc!.Value - e.StartedAtUtc).TotalSeconds):
                errors.Add((nameof(e.AccumulatedSeconds), "The duration is longer than the time between start and end."));
                break;
        }

        return errors;
    }

    public static int Minutes(DevTimeEntry e, DateTime nowUtc) => (int)(ElapsedSeconds(e, nowUtc) / 60);

    public static TimeSummary Summarize(IEnumerable<DevTimeEntry> entries, DateTime nowUtc, TimeZoneInfo zone)
    {
        var list = entries.Where(e => !e.IsDeleted).ToList();
        var byDay = new SortedDictionary<DateOnly, int>();
        var byProject = new Dictionary<Guid, int>();
        var byTask = new Dictionary<Guid, int>();
        var total = 0;
        foreach (var e in list)
        {
            var m = Minutes(e, nowUtc);
            total += m;
            var day = TimeZoneHelper.LocalDate(e.StartedAtUtc, zone);
            byDay[day] = byDay.GetValueOrDefault(day) + m;
            byProject[e.ProjectId] = byProject.GetValueOrDefault(e.ProjectId) + m;
            if (e.TaskItemId is { } t) byTask[t] = byTask.GetValueOrDefault(t) + m;
        }

        return new TimeSummary(total, list.Count, byDay, byProject, byTask);
    }

    /// <summary>A task's actual minutes: tracked time when any exists, otherwise the manually entered value (null = no data).</summary>
    public static int? TaskActualMinutes(TaskItem task, IEnumerable<DevTimeEntry> entries, DateTime nowUtc)
    {
        var mine = entries.Where(e => !e.IsDeleted && e.TaskItemId == task.Id).ToList();
        return mine.Count > 0 ? mine.Sum(e => Minutes(e, nowUtc)) : task.ActualMinutes;
    }
}
