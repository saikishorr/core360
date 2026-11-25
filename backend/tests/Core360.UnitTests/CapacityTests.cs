using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/capacity_test.dart.</summary>
public class CapacityTests
{
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");
    private static readonly DateOnly Monday = new(2026, 3, 9);

    private static DateTime U(string s) => DateTime.Parse(s, null, System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal);

    private static CapacityResult Week(int allocated)
    {
        // 21:00–05:00 IST shifts: Sunday before (spills 5 h into Monday), Monday–Friday, and Sunday (3 h before the week ends).
        var shifts = new List<(DateTime, DateTime, DateOnly)> { (U("2026-03-08T15:30:00Z"), U("2026-03-08T23:30:00Z"), new(2026, 3, 8)) };
        for (var d = 0; d < 5; d++)
        {
            shifts.Add((U("2026-03-09T15:30:00Z").AddDays(d), U("2026-03-09T23:30:00Z").AddDays(d), Monday.AddDays(d)));
        }

        shifts.Add((U("2026-03-15T15:30:00Z"), U("2026-03-15T23:30:00Z"), new(2026, 3, 15)));
        (DateTime, DateTime)[] meals =
        [
            (U("2026-03-10T06:00:00Z"), U("2026-03-10T06:30:00Z")), (U("2026-03-11T06:00:00Z"), U("2026-03-11T06:30:00Z")),
            (U("2026-03-15T18:15:00Z"), U("2026-03-15T18:45:00Z")), // straddles the end of the week: 15 min inside
        ];
        return CapacityCalculator.Compute(Monday, U("2026-03-08T18:30:00Z"), U("2026-03-15T18:30:00Z"), shifts, meals, 420, 60, allocated);
    }

    [Fact]
    public void Capacity_counts_only_the_part_of_overnight_shifts_inside_the_week()
    {
        var r = Week(0);
        Assert.Equal(10080, r.TotalMinutes);
        Assert.Equal(2880, r.ShiftMinutes); // 300 + 5 × 480 + 180
        Assert.Equal(6, r.ShiftDays); // the Sunday-before shift belongs to last week
        Assert.Equal(2940, r.SleepMinutes);
        Assert.Equal(75, r.MealMinutes);
        Assert.Equal(360, r.CommuteMinutes);
        Assert.Equal(3825, r.FreeMinutes);
        Assert.Equal(CapacityStatus.Ok, r.Status);
    }

    [Theory]
    [InlineData(3442, CapacityStatus.Ok)]
    [InlineData(3443, CapacityStatus.Tight)]
    [InlineData(3825, CapacityStatus.Tight)]
    [InlineData(3826, CapacityStatus.Overcommitted)]
    public void Overcommit_threshold(int allocated, CapacityStatus status) => Assert.Equal(status, Week(allocated).Status);

    [Fact]
    public void Status_edge_cases_and_week_start()
    {
        Assert.Equal(CapacityStatus.Ok, CapacityCalculator.StatusOf(0, 0));
        Assert.Equal(CapacityStatus.Overcommitted, CapacityCalculator.StatusOf(1, 0));
        Assert.Equal(Monday, CapacityCalculator.WeekStart(new DateOnly(2026, 3, 15)));
        Assert.Equal(Monday, CapacityCalculator.WeekStart(Monday));
        Assert.Equal(3360, CapacityCalculator.Compute(Monday, U("2026-03-08T18:30:00Z"), U("2026-03-15T18:30:00Z"), [], [], 960, null, 0).FreeMinutes);
    }

    private static Guid G(int n) => Guid.Parse($"dddddddd-0000-0000-0000-{n:D12}");

    [Fact]
    public void Actuals_attribute_sessions_close_out_and_tasks_without_double_counting()
    {
        Guid a = G(1), b = G(2), c = G(3), d = G(4), r1 = G(10), s1 = G(11), p1 = G(12), i1 = G(20), i2 = G(21);
        Commitment[] commitments =
        [
            new() { Id = a, Name = "Exam prep", RoadmapId = r1, WeeklyMinutes = 600, SortOrder = 0 },
            new() { Id = b, Name = "DSA", SkillId = s1, WeeklyMinutes = 300, SortOrder = 1 },
            new() { Id = c, Name = "Paused", IsActive = false, WeeklyMinutes = 100, SortOrder = 0 },
            new() { Id = d, Name = "Side project", ProjectId = p1, WeeklyMinutes = 240, SortOrder = 2 },
        ];
        StudySession[] sessions =
        [
            new() { RoadmapId = r1, StartUtc = U("2026-03-09T04:30:00Z"), DurationMinutes = 60 },
            new() { CommitmentId = b, RoadmapId = r1, StartUtc = U("2026-03-09T06:00:00Z"), DurationMinutes = 60 }, // explicit wins
            new() { SkillId = s1, StartUtc = U("2026-03-10T04:30:00Z"), DurationMinutes = 45 },
            new() { RoadmapId = r1, StartUtc = U("2026-03-08T18:00:00Z"), DurationMinutes = 90 }, // 23:30 IST Sunday – last week
            new() { CommitmentId = c, RoadmapId = r1, StartUtc = U("2026-03-10T08:00:00Z"), DurationMinutes = 30 }, // inactive – ignored
        ];
        RoutineItem[] items = [new() { Id = i1, CommitmentId = a, Kind = RoutineItemKind.Study }, new() { Id = i2, Kind = RoutineItemKind.Study }];
        RoutineLog[] logs =
        [
            new() { RoutineItemId = i1, Date = Monday, Status = RoutineLogStatus.Done, PlannedMinutes = 90 },
            new() { RoutineItemId = i1, Date = Monday.AddDays(1), Status = RoutineLogStatus.Partial, PlannedMinutes = 90, ActualMinutes = 30 },
            new() { RoutineItemId = i1, Date = Monday.AddDays(2), Status = RoutineLogStatus.Skipped, PlannedMinutes = 90 },
            new() { RoutineItemId = i2, Date = Monday, Status = RoutineLogStatus.Done, PlannedMinutes = 60 },
        ];
        TaskItem[] tasks =
        [
            new() { ProjectId = p1, Status = TaskItemStatus.Done, CompletedAtUtc = U("2026-03-11T10:00:00Z"), EstimatedMinutes = 120 },
            new() { CommitmentId = a, Status = TaskItemStatus.Done, CompletedAtUtc = U("2026-03-12T10:00:00Z"), EstimatedMinutes = 30 },
            new() { CommitmentId = a, Status = TaskItemStatus.Todo, EstimatedMinutes = 300 },
            new() { CommitmentId = a, Status = TaskItemStatus.Done, CompletedAtUtc = U("2026-03-15T19:00:00Z"), EstimatedMinutes = 300 }, // next Monday IST
        ];

        var r = CapacityCalculator.Actuals(commitments, sessions, logs, items, tasks, Monday, Ist);
        Assert.Equal(["Exam prep", "DSA", "Side project"], r.Select(x => x.Name));
        Assert.Equal((150, 60, 120, 30), (r[0].ActualMinutes, r[0].StudyMinutes, r[0].RoutineMinutes, r[0].TaskMinutes)); // Mon max(60, 90) + Tue 30 + task 30
        Assert.Equal((105, 105, 0, 0), (r[1].ActualMinutes, r[1].StudyMinutes, r[1].RoutineMinutes, r[1].TaskMinutes));
        Assert.Equal((120, 0, 0, 120), (r[2].ActualMinutes, r[2].StudyMinutes, r[2].RoutineMinutes, r[2].TaskMinutes));
        Assert.Equal(600, r[0].AllocatedMinutes);
    }
}
