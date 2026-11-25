using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/time_tracking_test.dart.</summary>
public class TimeTrackingTests
{
    private static readonly DateTime T0 = new(2026, 3, 10, 18, 0, 0, DateTimeKind.Utc); // 23:30 IST
    private static readonly Guid P = Guid.Parse("00000000-0000-0000-0000-0000000000a1");
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");

    [Fact]
    public void Start_pause_resume_stop()
    {
        var e = TimeTracking.Start(P, null, T0);
        Assert.Equal((TimerState.Running, 0L), (e.State, e.AccumulatedSeconds));
        Assert.Equal(90, TimeTracking.ElapsedSeconds(e, T0.AddSeconds(90.7)));
        TimeTracking.Pause(e, T0.AddMinutes(10));
        Assert.Equal((TimerState.Paused, 600L, (DateTime?)null), (e.State, e.AccumulatedSeconds, e.LastResumedAtUtc));
        Assert.Equal(600, TimeTracking.ElapsedSeconds(e, T0.AddHours(3))); // paused time does not count
        TimeTracking.Pause(e, T0.AddMinutes(11)); // no-op
        TimeTracking.Resume(e, T0.AddMinutes(15));
        Assert.Equal(900, TimeTracking.ElapsedSeconds(e, T0.AddMinutes(20)));
        TimeTracking.Stop(e, T0.AddMinutes(25));
        Assert.Equal((TimerState.Stopped, 1200L, T0.AddMinutes(25)), (e.State, e.AccumulatedSeconds, e.StoppedAtUtc!.Value));
        TimeTracking.Resume(e, T0.AddMinutes(30)); // stopped stays stopped
        Assert.Equal((TimerState.Stopped, 20), (e.State, TimeTracking.Minutes(e, T0.AddHours(5))));
        Assert.Empty(TimeTracking.Validate(e, T0.AddHours(1)));
    }

    [Fact]
    public void Validation_vectors()
    {
        var manual = TimeTracking.Manual(P, null, T0, 45);
        Assert.Equal((2700L, T0.AddMinutes(45), true), (manual.AccumulatedSeconds, manual.StoppedAtUtc!.Value, manual.IsManual));
        Assert.Empty(TimeTracking.Validate(manual, T0.AddHours(1)));
        manual.AccumulatedSeconds = 2701;
        Assert.Equal(["AccumulatedSeconds"], TimeTracking.Validate(manual, T0.AddHours(1)).Select(x => x.Field));
        Assert.Equal(["StartedAtUtc"], TimeTracking.Validate(TimeTracking.Manual(P, null, T0.AddHours(2), 10), T0).Select(x => x.Field));
        Assert.Equal(["LastResumedAtUtc"], TimeTracking.Validate(new DevTimeEntry { State = TimerState.Running, StartedAtUtc = T0 }, T0).Select(x => x.Field));
        Assert.Equal(["StoppedAtUtc"], TimeTracking.Validate(new DevTimeEntry { State = TimerState.Stopped, StartedAtUtc = T0, StoppedAtUtc = T0.AddMinutes(-1) }, T0).Select(x => x.Field));
        Assert.Equal(["AccumulatedSeconds"], TimeTracking.Validate(new DevTimeEntry { State = TimerState.Paused, StartedAtUtc = T0, AccumulatedSeconds = TimeTracking.MaxEntrySeconds + 1 }, T0).Select(x => x.Field));
    }

    [Fact]
    public void Summary_by_local_start_day_project_and_task_and_task_actuals()
    {
        var p2 = Guid.Parse("00000000-0000-0000-0000-0000000000a2");
        var task = new TaskItem { Id = Guid.Parse("00000000-0000-0000-0000-0000000000b1"), ActualMinutes = 999 };
        var running = TimeTracking.Start(P, task.Id, T0.AddHours(1)); // 00:30 IST on the 11th
        var entries = new[]
        {
            TimeTracking.Manual(P, task.Id, T0, 45), // 23:30 IST on the 10th, runs past midnight but counts on the 10th
            TimeTracking.Manual(p2, null, T0.AddHours(-10), 90),
            running,
            new DevTimeEntry { ProjectId = P, State = TimerState.Stopped, StartedAtUtc = T0, StoppedAtUtc = T0.AddMinutes(5), AccumulatedSeconds = 300, IsDeleted = true },
            new DevTimeEntry { ProjectId = P, State = TimerState.Stopped, StartedAtUtc = T0, StoppedAtUtc = T0.AddSeconds(119), AccumulatedSeconds = 119 },
        };
        var now = T0.AddHours(1).AddMinutes(30);
        var s = TimeTracking.Summarize(entries, now, Ist);
        Assert.Equal((45 + 90 + 30 + 1, 4), (s.TotalMinutes, s.Entries));
        Assert.Equal([(new DateOnly(2026, 3, 10), 136), (new DateOnly(2026, 3, 11), 30)], s.ByDay.Select(k => (k.Key, k.Value)));
        Assert.Equal((76, 90), (s.ByProject[P], s.ByProject[p2]));
        Assert.Equal(75, s.ByTask[task.Id]);
        Assert.Equal(75, TimeTracking.TaskActualMinutes(task, entries, now));
        Assert.Equal(999, TimeTracking.TaskActualMinutes(task, [], now));
        Assert.Null(TimeTracking.TaskActualMinutes(new TaskItem(), [], now));
    }
}
