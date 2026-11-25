using Core360.Domain.Common;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared test vectors with mobile/test/routine_test.dart – keep both in sync.</summary>
public class RoutineTests
{
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");
    private static readonly Guid ShiftId = Guid.Parse("11111111-1111-1111-1111-111111111111");
    private static readonly Guid TemplateId = Guid.Parse("bbbbbbbb-0000-0000-0000-000000000001");

    private static RoutineItem Item(int n, RoutineItemKind kind, RoutineAnchor anchor, int offset, int duration, int? reminder = null) => new()
    {
        Id = Guid.Parse($"aaaaaaaa-0000-0000-0000-00000000000{n}"),
        RoutineTemplateId = TemplateId,
        Title = kind.ToString(),
        Kind = kind,
        Anchor = anchor,
        OffsetMinutes = offset,
        DurationMinutes = duration,
        ReminderMinutesBefore = reminder,
        SortOrder = n,
    };

    private static readonly RoutineItem[] NightItems =
    [
        Item(1, RoutineItemKind.Meal, RoutineAnchor.ShiftStart, -90, 30),
        Item(2, RoutineItemKind.Meal, RoutineAnchor.ShiftStart, 240, 30),
        Item(3, RoutineItemKind.Sleep, RoutineAnchor.ShiftEnd, 60, 420, 15),
        Item(4, RoutineItemKind.Study, RoutineAnchor.ShiftEnd, 540, 60),
    ];

    private static WorkShift NightShift(DateOnly date)
    {
        var (s, e) = ShiftCalculator.ToUtcInterval(date, new TimeOnly(21, 0), new TimeOnly(5, 0), Ist);
        return new WorkShift { Id = ShiftId, ShiftDate = date, StartUtc = s, EndUtc = e, Status = ShiftStatus.Scheduled };
    }

    [Fact]
    public void Deterministic_ids_match_rfc4122_v5()
    {
        Assert.Equal(Guid.Parse("32443340-d394-5b91-8c05-ec2a4975d465"), DeterministicId.Create("core360:routine:test"));
        Assert.Equal(Guid.Parse("93381fe3-67ed-546f-914d-f7fd8b4da863"), DeterministicId.RoutineBlock(ShiftId, NightItems[0].Id));
        Assert.Equal(Guid.Parse("7b77d54e-4e62-533a-b2bb-4f070f6d5285"),
            DeterministicId.OffDayBlock(new DateOnly(2026, 3, 12), Guid.Parse("aaaaaaaa-0000-0000-0000-000000000005")));
    }

    [Fact]
    public void Overnight_shift_produces_blocks_on_both_dates()
    {
        var template = new RoutineTemplate { Id = TemplateId, Name = "Night", AppliesTo = RoutineAppliesTo.ShiftDay };
        var blocks = RoutinePlanner.Generate(template, NightItems, NightShift(new DateOnly(2026, 3, 10)), new DateOnly(2026, 3, 10), Ist);

        Assert.Equal(4, blocks.Count);
        // 19:30 IST on 10 Mar (before the 21:00 start)
        Assert.Equal(new DateTime(2026, 3, 10, 14, 0, 0, DateTimeKind.Utc), blocks[0].StartUtc);
        // mid-shift meal at 01:00 IST on 11 Mar
        Assert.Equal(new DateTime(2026, 3, 10, 19, 30, 0, DateTimeKind.Utc), blocks[1].StartUtc);
        Assert.Equal(new DateOnly(2026, 3, 11), TimeZoneHelper.LocalDate(blocks[1].StartUtc, Ist));
        // sleep 06:00–13:00 IST on 11 Mar
        Assert.Equal(new DateTime(2026, 3, 11, 0, 30, 0, DateTimeKind.Utc), blocks[2].StartUtc);
        Assert.Equal(new DateTime(2026, 3, 11, 7, 30, 0, DateTimeKind.Utc), blocks[2].EndUtc);
        Assert.Equal(15, blocks[2].ReminderMinutesBefore);
        // study 14:00 IST on 11 Mar
        Assert.Equal(new DateTime(2026, 3, 11, 8, 30, 0, DateTimeKind.Utc), blocks[3].StartUtc);
        Assert.Equal(Guid.Parse("03929566-733d-550c-bb11-0079baecdfa3"), blocks[3].Id);
    }

    [Fact]
    public void Moving_a_shift_moves_blocks_but_keeps_ids()
    {
        var template = new RoutineTemplate { Id = TemplateId, AppliesTo = RoutineAppliesTo.ShiftDay };
        var a = RoutinePlanner.Generate(template, NightItems, NightShift(new DateOnly(2026, 3, 10)), new DateOnly(2026, 3, 10), Ist);
        var b = RoutinePlanner.Generate(template, NightItems, NightShift(new DateOnly(2026, 3, 12)), new DateOnly(2026, 3, 12), Ist);

        Assert.Equal(a.Select(x => x.Id), b.Select(x => x.Id));
        Assert.All(a.Zip(b), p => Assert.Equal(TimeSpan.FromDays(2), p.Second.StartUtc - p.First.StartUtc));
    }

    [Fact]
    public void Off_day_template_anchors_to_local_midnight_and_skips_shift_anchors()
    {
        var off = new RoutineTemplate { Id = TemplateId, AppliesTo = RoutineAppliesTo.OffDay };
        var items = new[]
        {
            Item(5, RoutineItemKind.Workout, RoutineAnchor.DayStart, 7 * 60, 45),
            Item(6, RoutineItemKind.Meal, RoutineAnchor.ShiftStart, 0, 30),
        };
        var blocks = RoutinePlanner.Generate(off, items, null, new DateOnly(2026, 3, 12), Ist);

        var block = Assert.Single(blocks);
        Assert.Equal(new DateTime(2026, 3, 12, 1, 30, 0, DateTimeKind.Utc), block.StartUtc);
        Assert.Equal(Guid.Parse("7b77d54e-4e62-533a-b2bb-4f070f6d5285"), block.Id);
    }

    [Fact]
    public void Resolve_prefers_shift_template_specific_routine()
    {
        var shiftTemplate = Guid.NewGuid();
        var general = new RoutineTemplate { Id = Guid.Parse("00000000-0000-0000-0000-000000000002"), AppliesTo = RoutineAppliesTo.ShiftDay };
        var night = new RoutineTemplate { Id = Guid.Parse("00000000-0000-0000-0000-000000000003"), AppliesTo = RoutineAppliesTo.ShiftDay, ShiftTemplateId = shiftTemplate };
        var off = new RoutineTemplate { Id = Guid.Parse("00000000-0000-0000-0000-000000000001"), AppliesTo = RoutineAppliesTo.OffDay };
        RoutineTemplate[] all = [general, night, off];

        Assert.Same(night, RoutinePlanner.Resolve(all, new WorkShift { ShiftTemplateId = shiftTemplate }));
        Assert.Same(general, RoutinePlanner.Resolve(all, new WorkShift()));
        Assert.Same(off, RoutinePlanner.Resolve(all, null));
        Assert.Null(RoutinePlanner.Resolve([off], new WorkShift()));
    }

    [Fact]
    public void Short_recovery_gap_is_flagged()
    {
        // Night shift ends 05:00 IST 11 Mar; next shift starts 13:00 IST the same day: 8 h gap - 2 h buffer = 6 h < 7 h.
        var first = NightShift(new DateOnly(2026, 3, 10));
        var (s, e) = ShiftCalculator.ToUtcInterval(new DateOnly(2026, 3, 11), new TimeOnly(13, 0), new TimeOnly(21, 0), Ist);
        var second = new WorkShift { Id = Guid.NewGuid(), ShiftDate = new DateOnly(2026, 3, 11), StartUtc = s, EndUtc = e, Status = ShiftStatus.Scheduled };
        var (s3, e3) = ShiftCalculator.ToUtcInterval(new DateOnly(2026, 3, 13), new TimeOnly(9, 0), new TimeOnly(17, 0), Ist);
        var third = new WorkShift { Id = Guid.NewGuid(), ShiftDate = new DateOnly(2026, 3, 13), StartUtc = s3, EndUtc = e3, Status = ShiftStatus.Scheduled };
        var template = new RoutineTemplate { AppliesTo = RoutineAppliesTo.ShiftDay, MinSleepMinutes = 420, RecoveryBufferMinutes = 120 };

        var gap = Assert.Single(RecoveryCalculator.Gaps([third, second, first], [template]));
        Assert.Equal(480, gap.GapMinutes);
        Assert.Equal(360, gap.SleepOpportunityMinutes);
        Assert.True(gap.IsShort);

        Assert.Empty(RecoveryCalculator.Gaps([first, second], []));
    }
}

/// <summary>Shared vectors with mobile/test/wellbeing_test.dart.</summary>
public class WeightTrendTests
{
    private static readonly DateOnly Start = new(2026, 3, 1);

    private static (DateOnly, decimal)[] Readings() =>
        [(Start, 80.0m), (Start.AddDays(7), 79.6m), (Start.AddDays(14), 79.1m), (Start.AddDays(21), 78.9m), (Start.AddDays(27), 78.5m)];

    [Fact]
    public void Four_week_rate_and_projected_date()
    {
        var today = Start.AddDays(27);
        var r = WeightTrend.Compute(Readings(), today, 75m)!;
        Assert.Equal(78.5m, r.Current);
        Assert.Equal(-0.38m, r.RatePerWeek);
        Assert.Equal(27, r.SpanDays);
        Assert.False(r.Reached);
        Assert.Equal(new DateOnly(2026, 6, 1), r.ProjectedDate);
    }

    [Fact]
    public void Moving_away_from_target_has_no_projection_and_too_few_readings_return_null()
    {
        var today = Start.AddDays(27);
        Assert.Null(WeightTrend.Compute(Readings(), today, 85m)!.ProjectedDate);
        Assert.True(WeightTrend.Compute(Readings(), today, 79m)!.Reached);
        Assert.Null(WeightTrend.Compute([(Start, 80m), (Start.AddDays(3), 79m)], Start.AddDays(3), 75m));
    }
}
