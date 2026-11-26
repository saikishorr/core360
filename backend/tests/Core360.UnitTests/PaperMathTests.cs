using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>
/// Paper portfolio maths. Shared vectors with mobile/test/invest_paper_test.dart (hand-worked): ₹10,000 notional cash; buy 10 X at ₹100 + ₹20 charges,
/// buy 5 Y at ₹200, sell 4 X at ₹120 − ₹5 charges; X later recorded at ₹130, Y never priced.
/// </summary>
public class PaperMathTests
{
    private static readonly Guid Pf = Guid.Parse("00000000-0000-0000-0000-0000000000c1");
    private static readonly Guid X = Guid.Parse("00000000-0000-0000-0000-0000000000b1");
    private static readonly Guid Y = Guid.Parse("00000000-0000-0000-0000-0000000000b2");
    private static int _seq;

    private static PaperTrade T(PaperTradeSide side, Guid instrument, string date, long qty, long price, long charges = 0) => new()
    {
        Id = Guid.Parse($"00000000-0000-0000-0001-{Interlocked.Increment(ref _seq):x12}"), PaperPortfolioId = Pf, InstrumentId = instrument, Side = side,
        TradeDate = DateOnly.Parse(date), QuantityE4 = qty, PriceE4 = price, ChargesMinor = charges,
    };

    private static readonly PaperPortfolio Portfolio = new() { Id = Pf, Name = "Ideas", StartingCashMinor = 1_000_000, StartDate = new DateOnly(2026, 3, 1) };

    private static List<PaperTrade> Trades() =>
    [
        T(PaperTradeSide.Buy, X, "2026-03-02", 100_000, 1_000_000, 2_000),
        T(PaperTradeSide.Buy, Y, "2026-03-03", 50_000, 2_000_000),
        T(PaperTradeSide.Sell, X, "2026-03-10", 40_000, 1_200_000, 500),
    ];

    [Fact]
    public void Evaluates_cash_value_gain_and_flags_unpriced_positions()
    {
        var prices = new[] { new PricePoint { Id = Guid.NewGuid(), InstrumentId = X, PriceDate = new DateOnly(2026, 3, 20), PriceE4 = 1_300_000, Basis = PriceBasis.Manual, Source = "manual" } };
        var r = PaperMath.Evaluate(Portfolio, Trades(), prices, new DateOnly(2026, 3, 21));
        Assert.Equal((845_500L, 178_000L, 1_023_500L, 23_500L, 235L, 2, 1), (r.CashMinor, r.HoldingsValueMinor, r.TotalMinor, r.GainMinor, r.ReturnBps!.Value, r.OpenPositions, r.UnpricedPositions));
        Assert.Equal(6_700, r.Holdings.Single(h => h.InstrumentId == X).Position.RealizedMinor); // 47,500 proceeds − 4/10 of 102,000 cost
        Assert.Empty(r.Issues);
    }

    [Fact]
    public void Spending_more_notional_cash_than_available_or_overselling_is_reported()
    {
        var small = new PaperPortfolio { Id = Pf, StartingCashMinor = 150_000, StartDate = new DateOnly(2026, 3, 1) };
        Assert.Equal(["The purchase on 2026-03-03 needs more notional cash than is available."], PaperMath.CashIssues(small.StartingCashMinor, Trades()));
        var oversold = Trades();
        oversold.Add(T(PaperTradeSide.Sell, Y, "2026-03-11", 60_000, 2_000_000));
        Assert.Contains(PaperMath.Evaluate(Portfolio, oversold, [], new DateOnly(2026, 3, 21)).Issues, i => i.Contains("exceeds the units held", StringComparison.Ordinal));
    }
}
