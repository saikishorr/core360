using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>
/// Value history and drawdown. Shared vectors with mobile/test/invest_history_test.dart; expected values are hand-worked:
/// 10 units bought at ₹100 on 10 Jan, 5 more at ₹100 on 15 Feb, a ₹20 dividend on 20 Mar; prices ₹110 (31 Jan), ₹90 (27 Feb), ₹99 (31 Mar), ₹120 (15 Apr).
/// </summary>
public class PortfolioHistoryTests
{
    private static readonly Guid Acc = Guid.Parse("00000000-0000-0000-0000-0000000000a1");
    private static readonly Guid X = Guid.Parse("00000000-0000-0000-0000-0000000000b1");
    private static readonly Guid Y = Guid.Parse("00000000-0000-0000-0000-0000000000b2");
    private static readonly DateOnly Today = new(2026, 4, 20);

    private static InvestmentTransaction Tx(InvestmentTxType type, string date, long qty, long amount, Guid? instrument = null) =>
        new() { Id = Guid.NewGuid(), InvestmentAccountId = Acc, InstrumentId = instrument ?? X, TxType = type, TradeDate = DateOnly.Parse(date), QuantityE4 = qty, AmountMinor = amount };

    private static PricePoint Price(string date, long e4) =>
        new() { Id = Guid.NewGuid(), InstrumentId = X, PriceDate = DateOnly.Parse(date), PriceE4 = e4, Basis = PriceBasis.Manual, Source = "manual", RetrievedAtUtc = DateTime.Parse(date).ToUniversalTime() };

    public static List<InvestmentTransaction> Trades() =>
    [
        Tx(InvestmentTxType.Buy, "2026-01-10", 100_000, 100_000),
        Tx(InvestmentTxType.Buy, "2026-02-15", 50_000, 50_000),
        Tx(InvestmentTxType.Dividend, "2026-03-20", 0, 2_000),
    ];

    public static List<PricePoint> Prices() => [Price("2026-01-31", 1_100_000), Price("2026-02-27", 900_000), Price("2026-03-31", 990_000), Price("2026-04-15", 1_200_000)];

    [Fact]
    public void Month_ends_are_the_previous_months_then_today()
    {
        Assert.Equal(["2025-12-31", "2026-01-31", "2026-02-28", "2026-03-31", "2026-04-20"], PortfolioHistory.MonthEnds(Today, 4).Select(d => d.ToString("yyyy-MM-dd")));
        Assert.Equal(["2024-02-29", "2024-03-05"], PortfolioHistory.MonthEnds(new DateOnly(2024, 3, 5), 1).Select(d => d.ToString("yyyy-MM-dd")));
    }

    [Fact]
    public void Values_returns_and_drawdown_match_the_hand_worked_vector()
    {
        var r = PortfolioHistory.Build(Trades(), Prices(), PortfolioHistory.MonthEnds(Today, 4));
        Assert.Equal([0L, 110_000, 135_000, 148_500, 180_000], r.Points.Select(p => p.ValueMinor));
        Assert.Equal(1, r.Points[^1].StaleHoldings); // the 15 Apr price is 5 days old on 20 Apr
        Assert.Equal([100_000L, 50_000, -2_000, 0], r.Periods.Select(p => p.NetFlowMinor));
        Assert.Equal([10_000L, -25_000, 15_500, 31_500], r.Periods.Select(p => p.GainMinor!.Value));
        Assert.Equal([2_000L, -1_852, 1_157, 2_121], r.Periods.Select(p => p.ReturnBps!.Value));
        Assert.Equal((-1_852L, new DateOnly(2026, 1, 31), new DateOnly(2026, 2, 28), 4, 0), (r.MaxDrawdownBps!.Value, r.PeakDate!.Value, r.TroughDate!.Value, r.PeriodsMeasured, r.PeriodsExcluded));
    }

    [Fact]
    public void A_holding_without_a_price_is_shown_at_cost_and_its_periods_are_excluded()
    {
        var txs = Trades();
        txs.Add(Tx(InvestmentTxType.Buy, "2026-03-05", 10_000, 30_000, Y)); // Y has no recorded price
        var r = PortfolioHistory.Build(txs, Prices(), PortfolioHistory.MonthEnds(Today, 4));
        Assert.Equal(178_500, r.Points[3].ValueMinor); // 148,500 + Y at cost 30,000
        Assert.Equal(1, r.Points[3].UnpricedHoldings);
        Assert.Null(r.Periods[2].GainMinor);
        Assert.Null(r.Periods[3].ReturnBps);
        Assert.Equal((-1_852L, 2, 2), (r.MaxDrawdownBps!.Value, r.PeriodsMeasured, r.PeriodsExcluded));
    }

    [Fact]
    public void No_history_without_trades()
    {
        var r = PortfolioHistory.Build([], [], PortfolioHistory.MonthEnds(Today, 2));
        Assert.All(r.Points, p => Assert.Equal(0, p.ValueMinor));
        Assert.Null(r.MaxDrawdownBps);
        Assert.Equal((0, 0), (r.PeriodsMeasured, r.PeriodsExcluded));
    }
}
