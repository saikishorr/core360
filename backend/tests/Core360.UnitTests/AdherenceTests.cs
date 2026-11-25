using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/closeout_test.dart.</summary>
public class AdherenceTests
{
    private static Guid G(int n) => Guid.Parse($"cccccccc-0000-0000-0000-{n:D12}");

    private static readonly DateOnly D1 = new(2026, 3, 9);

    private static readonly AdherenceBlock[] Blocks =
    [
        new(G(1), D1, RoutineItemKind.Sleep, 420),
        new(G(2), D1, RoutineItemKind.Meal, 30),
        new(G(3), D1, RoutineItemKind.Study, 60),
        new(G(4), D1.AddDays(1), RoutineItemKind.Meal, 30),
        new(G(5), D1.AddDays(1), RoutineItemKind.Study, 90),
        new(G(6), D1.AddDays(1), RoutineItemKind.Workout, 45),
        new(G(7), D1.AddDays(9), RoutineItemKind.Study, 60), // outside the week
    ];

    private static RoutineLog Log(int block, RoutineLogStatus status, int? actual = null) =>
        new() { CalendarEventId = G(block), Status = status, ActualMinutes = actual };

    [Fact]
    public void Weekly_adherence_counts_planned_vs_actual()
    {
        RoutineLog[] logs =
        [
            Log(1, RoutineLogStatus.Done),
            Log(2, RoutineLogStatus.Partial),
            Log(3, RoutineLogStatus.Done, 45),
            Log(5, RoutineLogStatus.Partial),
            Log(6, RoutineLogStatus.Skipped),
        ];
        DateOnly[] spend = [D1, D1.AddDays(1), D1.AddDays(3), D1.AddDays(5), D1.AddDays(6)];
        DateOnly[] closeOuts = [D1.AddDays(4), D1.AddDays(5), D1.AddDays(6)];

        var s = AdherenceCalculator.Summarize(Blocks, logs, spend, closeOuts, D1, D1.AddDays(6));

        Assert.Equal(6, s.PlannedItems);
        Assert.Equal(2, s.Done);
        Assert.Equal(2, s.Partial);
        Assert.Equal(1, s.Skipped);
        Assert.Equal(50, s.CompletedPercent); // (2 + 2·½) / 6 = 50 %
        Assert.Equal(150, s.StudyPlannedMinutes);
        Assert.Equal(45 + 45, s.StudyActualMinutes); // 45 actual + half of 90
        Assert.Equal(2, s.MealsPlanned);
        Assert.Equal(1, s.MealsCompleted);
        Assert.Equal(7, s.Days);
        Assert.Equal(5, s.DaysWithSpending);
        Assert.Equal(3, s.CloseOutStreak);
        Assert.Equal(2, s.SpendingStreak);
    }

    [Fact]
    public void Nothing_planned_gives_no_percentage_and_rounding_is_half_up()
    {
        var empty = AdherenceCalculator.Summarize([], [], [], [], D1, D1);
        Assert.Null(empty.CompletedPercent);
        Assert.Equal(0, empty.CloseOutStreak);

        // 1 partial of 3 = 16.67 % → 17
        var s = AdherenceCalculator.Summarize(Blocks.Take(3), [Log(1, RoutineLogStatus.Partial)], [], [], D1, D1);
        Assert.Equal(17, s.CompletedPercent);
    }
}
