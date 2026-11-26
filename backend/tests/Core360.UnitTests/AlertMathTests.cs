using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>Price alert crossing rules. Shared vectors with mobile/test/invest_alerts_test.dart.</summary>
public class AlertMathTests
{
    private static readonly DateTime Created = new(2026, 11, 20, 6, 0, 0, DateTimeKind.Utc);

    private static PriceAlert A(PriceAlertKind kind, long? t = null, long? lo = null, long? hi = null, int? move = null, bool active = true) =>
        new() { Id = Guid.Parse("00000000-0000-0000-0000-0000000000aa"), Kind = kind, ThresholdE4 = t, RangeLowE4 = lo, RangeHighE4 = hi, MoveBps = move, IsActive = active, CreatedAtUtc = Created };

    private static PricePoint P(long e4, int day = 25, int hoursAfterCreation = 24) =>
        new() { PriceE4 = e4, PriceDate = new DateOnly(2026, 11, day), Source = "amfi", RetrievedAtUtc = Created.AddHours(hoursAfterCreation) };

    [Theory]
    [InlineData(PriceAlertKind.AtOrAbove, 1_010_000, 990_000, true, true)]
    [InlineData(PriceAlertKind.AtOrAbove, 1_000_000, 990_000, true, true)] // exactly at the threshold
    [InlineData(PriceAlertKind.AtOrAbove, 1_010_000, 1_005_000, true, false)] // already above – no second notification
    [InlineData(PriceAlertKind.AtOrAbove, 990_000, 1_010_000, false, false)]
    [InlineData(PriceAlertKind.AtOrBelow, 990_000, 1_010_000, true, true)]
    [InlineData(PriceAlertKind.AtOrBelow, 980_000, 990_000, true, false)]
    public void Threshold_crossings(PriceAlertKind kind, long latest, long previous, bool met, bool fired)
    {
        var e = AlertMath.Evaluate(A(kind, t: 1_000_000), P(latest), P(previous, day: 24));
        Assert.Equal((met, fired), (e.ConditionMet, e.Fired));
    }

    [Fact]
    public void Ranges_moves_freshness_and_state()
    {
        var range = A(PriceAlertKind.EntersRange, lo: 900_000, hi: 950_000);
        Assert.True(AlertMath.Evaluate(range, P(920_000), P(1_000_000, 24)).Fired);
        Assert.False(AlertMath.Evaluate(range, P(920_000), P(930_000, 24)).Fired); // already inside
        Assert.True(AlertMath.Evaluate(range, P(950_000), null).Fired); // first price ever, inside the range (inclusive)
        Assert.False(AlertMath.Evaluate(range, P(950_001), null).ConditionMet);

        var move = A(PriceAlertKind.MovesBy, move: 500);
        Assert.True(AlertMath.Evaluate(move, P(1_050_000), P(1_000_000, 24)).Fired); // exactly 5 %
        Assert.False(AlertMath.Evaluate(move, P(1_049_999), P(1_000_000, 24)).Fired);
        Assert.True(AlertMath.Evaluate(move, P(950_000), P(1_000_000, 24)).Fired); // falls count too
        Assert.False(AlertMath.Evaluate(move, P(950_000), null).ConditionMet); // a move needs two prices

        var above = A(PriceAlertKind.AtOrAbove, t: 1_000_000);
        var before = AlertMath.Evaluate(above, P(1_010_000, hoursAfterCreation: -1), P(990_000, 24, -30));
        Assert.Equal((true, false), (before.ConditionMet, before.Fired)); // recorded before the alert existed: reported, not fired
        Assert.False(AlertMath.Evaluate(A(PriceAlertKind.AtOrAbove, t: 1_000_000, active: false), P(1_010_000), P(990_000, 24)).Fired);
        Assert.Equal((false, false), (AlertMath.Evaluate(above, null, null).ConditionMet, AlertMath.Evaluate(above, null, null).Fired));
        Assert.False(AlertMath.Evaluate(A(PriceAlertKind.AtOrAbove), P(1_010_000), null).ConditionMet); // no threshold

        Assert.Equal("invest-alert-00000000-0000-0000-0000-0000000000aa-2026-11-25-amfi", AlertMath.EventKey(above.Id, P(1)));
    }
}
