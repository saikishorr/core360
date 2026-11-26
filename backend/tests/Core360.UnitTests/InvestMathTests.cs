using Core360.Application.Invest;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>
/// Invest360 maths. Shared vectors with mobile/test/invest_test.dart. Expected values are derived independently of the code:
/// a hand-worked FIFO ledger, Excel's documented XIRR example, closed-form CAGR / annuity-due formulas and real ISINs.
/// </summary>
public class InvestMathTests
{
    private static readonly Guid Acc = Guid.Parse("00000000-0000-0000-0000-0000000000a1");
    private static readonly Guid X = Guid.Parse("00000000-0000-0000-0000-0000000000b1");
    private static readonly Guid Y = Guid.Parse("00000000-0000-0000-0000-0000000000b2");

    private static int _seq;

    private static InvestmentTransaction Tx(InvestmentTxType type, string date, long qty = 0, long amount = 0, long charges = 0, int? ratioNew = null, int? ratioOld = null, Guid? instrument = null, Guid? sip = null) => new()
    {
        Id = Guid.Parse($"00000000-0000-0000-0000-{Interlocked.Increment(ref _seq):x12}"),
        InvestmentAccountId = Acc,
        InstrumentId = instrument ?? X,
        TxType = type,
        TradeDate = DateOnly.Parse(date),
        QuantityE4 = qty,
        AmountMinor = amount,
        ChargesMinor = charges,
        RatioNew = ratioNew,
        RatioOld = ratioOld,
        SipPlanId = sip,
    };

    /// <summary>Hand-worked ledger: two buys, a 1→2 split, a sale across both lots, a 1:1 bonus and a dividend with TDS.</summary>
    public static List<InvestmentTransaction> Ledger() =>
    [
        Tx(InvestmentTxType.Dividend, "2024-09-01", amount: 5000, charges: 500),
        Tx(InvestmentTxType.Bonus, "2024-08-01", ratioNew: 1, ratioOld: 1),
        Tx(InvestmentTxType.Sell, "2024-07-01", qty: 250_000, amount: 400_000, charges: 3000),
        Tx(InvestmentTxType.Split, "2024-06-01", ratioNew: 2, ratioOld: 1),
        Tx(InvestmentTxType.Buy, "2024-03-05", qty: 50_000, amount: 60_000, charges: 1000),
        Tx(InvestmentTxType.Buy, "2024-01-10", qty: 100_000, amount: 100_000, charges: 2000),
    ];

    [Theory]
    [InlineData(100_000, 12_345_000, 1_234_500)] // 10 × ₹1,234.50
    [InlineData(123_450, 316_224, 39_038)] // 12.345 units × NAV 31.6224 = ₹390.378528
    [InlineData(5_000, 100, 1)] // 0.5 paisa → 1 (half away from zero)
    [InlineData(-5_000, 100, -1)]
    [InlineData(1, 1, 0)]
    public void Trade_values(long qty, long price, long expected) => Assert.Equal(expected, InvestMath.TradeValueMinor(qty, price));

    [Fact]
    public void Fifo_ledger_with_split_bonus_and_dividend()
    {
        var p = InvestMath.Position(Ledger());
        Assert.Equal((100_000L, 30_500L, 163_000L, 397_000L, 264_500L, 4_500L, 6_000L), (p.QuantityE4, p.CostMinor, p.InvestedMinor, p.ProceedsMinor, p.RealizedMinor, p.DividendsMinor, p.ChargesMinor));
        Assert.Equal(305_000L, p.AverageCostE4); // ₹305 for 10 units = ₹30.50
        Assert.Equal([new InvestLot(new DateOnly(2024, 3, 5), 50_000, 30_500), new InvestLot(new DateOnly(2024, 8, 1), 50_000, 0)], p.Lots);
        Assert.Empty(p.Issues);
    }

    [Fact]
    public void Partial_sales_never_lose_a_paisa()
    {
        var txs = new List<InvestmentTransaction> { Tx(InvestmentTxType.Buy, "2024-01-01", qty: 30_000, amount: 1000) };
        var costs = new List<long>();
        for (var i = 0; i < 3; i++)
        {
            var before = InvestMath.Position(txs).CostMinor;
            txs.Add(Tx(InvestmentTxType.Sell, $"2024-02-0{i + 1}", qty: 10_000, amount: 500));
            costs.Add(before - InvestMath.Position(txs).CostMinor);
        }

        Assert.Equal([333L, 334L, 333L], costs);
        var p = InvestMath.Position(txs);
        Assert.Equal((0L, 0L, 1500L - 1000L), (p.QuantityE4, p.CostMinor, p.RealizedMinor));
        Assert.Null(p.AverageCostE4);
    }

    [Fact]
    public void Same_day_corporate_actions_apply_before_trades_and_oversells_are_flagged()
    {
        var ok = new[] { Tx(InvestmentTxType.Buy, "2024-01-01", qty: 100_000, amount: 1000), Tx(InvestmentTxType.Sell, "2024-02-01", qty: 200_000, amount: 1000), Tx(InvestmentTxType.Split, "2024-02-01", ratioNew: 2, ratioOld: 1) };
        Assert.Empty(InvestMath.Position(ok).Issues);

        var buy = Tx(InvestmentTxType.Buy, "2024-01-01", qty: 10_000, amount: 1000);
        var sell = Tx(InvestmentTxType.Sell, "2024-03-01", qty: 10_000, amount: 1200);
        Assert.False(InvestMath.Oversells([buy], sell));
        Assert.True(InvestMath.Oversells([buy], Tx(InvestmentTxType.Sell, "2024-03-01", qty: 20_000, amount: 1200)));
        Assert.True(InvestMath.Oversells([buy, sell], Tx(InvestmentTxType.Sell, "2024-02-01", qty: 5_000, amount: 600))); // back-dated sale breaks the later one
        Assert.True(InvestMath.Oversells([sell], new InvestmentTransaction { Id = buy.Id, IsDeleted = true }));
        var issue = InvestMath.Position([buy, Tx(InvestmentTxType.Sell, "2024-03-01", qty: 25_000, amount: 1)]).Issues.Single();
        Assert.Contains("exceeds the units held by 1.5", issue);
        Assert.Single(InvestMath.Position([buy, Tx(InvestmentTxType.Split, "2024-02-01")]).Issues); // no ratio
    }

    [Fact]
    public void Xirr_matches_excel_reference_and_closed_form()
    {
        // Microsoft's XIRR documentation example: 0.373362535 (37.34 %).
        var excel = new[] { ("2008-01-01", -10000L), ("2008-03-01", 2750L), ("2008-10-30", 4250L), ("2009-02-15", 3250L), ("2009-04-01", 2750L) }
            .Select(f => new CashFlow(DateOnly.Parse(f.Item1), f.Item2 * 100)).ToList();
        Assert.Equal(0.373362535, InvestMath.Xirr(excel)!.Value, 6);

        // One year in a leap year: (1.1)^(365/366) − 1.
        var leap = InvestMath.Xirr([new CashFlow(new DateOnly(2020, 1, 1), -100_000), new CashFlow(new DateOnly(2021, 1, 1), 110_000)]);
        Assert.Equal(Math.Pow(1.1, 365.0 / 366) - 1, leap!.Value, 9);

        var loss = InvestMath.Xirr([new CashFlow(new DateOnly(2023, 1, 1), -100_000), new CashFlow(new DateOnly(2024, 1, 1), 80_000)]);
        Assert.Equal(-0.2, loss!.Value, 9);

        Assert.Null(InvestMath.Xirr([new CashFlow(new DateOnly(2023, 1, 1), -100), new CashFlow(new DateOnly(2024, 1, 1), -100)]));
        Assert.Null(InvestMath.Xirr([new CashFlow(new DateOnly(2023, 1, 1), -100)]));
        Assert.Null(InvestMath.Xirr([]));
    }

    [Fact]
    public void Cagr_and_returns()
    {
        Assert.Equal(Math.Pow(2, 1 / 3.0) - 1, InvestMath.Cagr(100_000, 200_000, new DateOnly(2021, 1, 1), new DateOnly(2024, 1, 1))!.Value, 12);
        Assert.Null(InvestMath.Cagr(0, 200, new DateOnly(2021, 1, 1), new DateOnly(2024, 1, 1)));
        Assert.Null(InvestMath.Cagr(100, 200, new DateOnly(2021, 1, 1), new DateOnly(2021, 1, 1)));
        Assert.Equal(3115L, InvestMath.ReturnBps(9_500, 30_500)); // 31.147… %
        Assert.Equal(-1667L, InvestMath.ReturnBps(-1, 6)); // -16.666… → half away from zero
        Assert.Null(InvestMath.ReturnBps(5, 0));
        Assert.Equal((5000L, 0L), (InvestMath.WeightBps(1, 2), InvestMath.WeightBps(1, 0)));
    }

    [Fact]
    public void Sip_projection_against_annuity_due_formula()
    {
        var p = InvestMath.ProjectSip(1_000_000, 12, 1200, 0, 0);
        var closedForm = 1_000_000 * ((Math.Pow(1.01, 12) - 1) / 0.01) * 1.01; // ₹1,28,093.28
        Assert.Equal(12_000_000L, p.InvestedMinor);
        Assert.InRange(p.ValueMinor, closedForm - 12, closedForm + 12); // at most half a paisa of rounding per month
        Assert.Equal(SharedVectors.Sip12, p.ValueMinor);
        Assert.Equal(p.ValueMinor - p.InvestedMinor, p.GainMinor);
        Assert.Equal(p.ValueMinor, p.RealValueMinor);

        var stepped = InvestMath.ProjectSip(1_000_000, 24, 0, 1000, 600);
        Assert.Equal((25_200_000L, 25_200_000L, 1_100_000L), (stepped.InvestedMinor, stepped.ValueMinor, stepped.FinalInstalmentMinor));
        Assert.Equal((long)Math.Round(25_200_000 / 1.1236, MidpointRounding.AwayFromZero), stepped.RealValueMinor); // 6 % inflation over 2 years

        Assert.Equal(new SipProjection(0, 0, 0, 0, 0), InvestMath.ProjectSip(1_000_000, 0, 1200, 0, 0));
        var negative = InvestMath.ProjectSip(1_000_000, 12, -1200, 0, 0);
        Assert.True(negative.GainMinor < 0);
        Assert.Throws<ArgumentOutOfRangeException>(() => InvestMath.ProjectSip(-1, 12, 0, 0, 0));

        Assert.Equal(1_000_000L, InvestMath.RequiredMonthlySip(p.ValueMinor, 12, 1200, 0));
        Assert.Equal(1_000_100L, InvestMath.RequiredMonthlySip(p.ValueMinor + 1, 12, 1200, 0)); // whole rupees, never below target
        Assert.Equal(0L, InvestMath.RequiredMonthlySip(0, 12, 1200, 0));
        Assert.Equal(100_000L, InvestMath.RequiredMonthlySip(1_200_000, 12, 0, 0));
    }

    [Fact]
    public void Sip_schedules_amounts_and_instalment_matching()
    {
        static List<DateOnly> D(params string[] s) => s.Select(DateOnly.Parse).ToList();
        Assert.Equal(D("2026-02-05", "2026-03-05", "2026-04-05", "2026-05-05"), InvestMath.SipDates(SipFrequency.Monthly, 5, new(2026, 1, 15), null, new(2026, 1, 1), new(2026, 5, 31)).ToList());
        Assert.Equal(5, InvestMath.SipDates(SipFrequency.Monthly, 20, new(2026, 1, 15), null, new(2026, 1, 1), new(2026, 5, 31)).Count());
        Assert.Equal(D("2026-07-10", "2026-10-10"), InvestMath.SipDates(SipFrequency.Quarterly, 10, new(2026, 1, 10), null, new(2026, 6, 1), new(2026, 12, 31)).ToList());
        Assert.Equal(D("2026-01-15", "2026-01-22", "2026-01-29"), InvestMath.SipDates(SipFrequency.Weekly, 1, new(2026, 1, 1), null, new(2026, 1, 10), new(2026, 1, 31)).ToList());
        Assert.Equal(D("2026-01-15"), InvestMath.SipDates(SipFrequency.Weekly, 1, new(2026, 1, 1), new(2026, 1, 20), new(2026, 1, 10), new(2026, 1, 31)).ToList());
        Assert.Empty(InvestMath.SipDates(SipFrequency.Monthly, 5, new(2027, 1, 1), null, new(2026, 1, 1), new(2026, 12, 31)));

        var plan = new SipPlan { Id = Guid.NewGuid(), AmountMinor = 1_000_000, Frequency = SipFrequency.Monthly, DayOfMonth = 15, StartDate = new(2026, 1, 15), StepUpBps = 1000, Status = SipStatus.Active };
        Assert.Equal([1_000_000L, 1_100_000L, 1_210_000L], new[] { new DateOnly(2027, 1, 14), new DateOnly(2027, 1, 15), new DateOnly(2028, 2, 1) }.Select(d => InvestMath.SipAmountOn(plan, d)).ToArray());
        Assert.Equal(new DateOnly(2026, 2, 15), InvestMath.NextSipDate(plan, new(2026, 1, 16)));
        Assert.Null(InvestMath.NextSipDate(new SipPlan { Status = SipStatus.Paused, StartDate = new(2026, 1, 1), DayOfMonth = 1 }, new(2026, 1, 16)));

        var monthly = new SipPlan { Id = Guid.NewGuid(), AmountMinor = 500_000, Frequency = SipFrequency.Monthly, DayOfMonth = 5, StartDate = new(2026, 1, 1), Status = SipStatus.Active };
        var buys = new[] { Tx(InvestmentTxType.Buy, "2026-01-06", 10_000, 500_000, sip: monthly.Id), Tx(InvestmentTxType.Buy, "2026-03-02", 10_000, 500_000, sip: monthly.Id), Tx(InvestmentTxType.Buy, "2026-02-05", 10_000, 500_000) };
        var states = InvestMath.Instalments(monthly, buys, new(2026, 1, 1), new(2026, 5, 31), new(2026, 4, 9)).Select(i => i.State).ToList();
        Assert.Equal([InstalmentState.Recorded, InstalmentState.NotRecorded, InstalmentState.Recorded, InstalmentState.Due, InstalmentState.Upcoming], states);

        Assert.Equal(433_333L, InvestMath.MonthlyCommitment(new SipPlan { AmountMinor = 100_000, Frequency = SipFrequency.Weekly, Status = SipStatus.Active }));
        Assert.Equal(100_000L, InvestMath.MonthlyCommitment(new SipPlan { AmountMinor = 300_001, Frequency = SipFrequency.Quarterly, Status = SipStatus.Active }));
        Assert.Equal(0L, InvestMath.MonthlyCommitment(new SipPlan { AmountMinor = 300_001, Status = SipStatus.Cancelled }));
    }

    [Theory]
    [InlineData("US0378331005", true)] // Apple – the standard ISIN example
    [InlineData("INF846K01WO1", true)] // from AMFI's NAV file
    [InlineData("INF109KC12K1", true)]
    [InlineData("US0378331006", false)] // wrong check digit
    [InlineData("INE009A0102", false)] // 11 characters
    [InlineData("us0378331005", false)] // validators upper-case input first
    [InlineData("1N0378331005", false)]
    [InlineData(null, false)]
    public void Isin_check_digit(string? isin, bool valid) => Assert.Equal(valid, InvestMath.IsValidIsin(isin));

    [Fact]
    public void Every_isin_in_a_real_amfi_file_validates()
    {
        // Run with CORE360_AMFI_FILE=<path to a downloaded NAVAll.txt>; otherwise the bundled excerpt is used.
        var path = Environment.GetEnvironmentVariable("CORE360_AMFI_FILE") is { Length: > 0 } p ? p : Path.Combine(AppContext.BaseDirectory, "Fixtures", "amfi_nav_sample.txt");
        var isins = File.ReadAllLines(path).Select(l => l.Split(';')).Where(c => c.Length >= 6 && c[0].All(char.IsAsciiDigit) && c[0].Length > 0)
            .SelectMany(c => new[] { c[1].Trim(), c[2].Trim() }).Where(s => s.Length == 12).ToList();
        Assert.NotEmpty(isins);
        Assert.All(isins, i => Assert.True(InvestMath.IsValidIsin(i), i));
    }

    [Fact]
    public void Freshness_rules()
    {
        var today = new DateOnly(2026, 11, 26);
        PriceFreshness F(PriceBasis? b, int daysAgo) => InvestMath.Freshness(b, today.AddDays(-daysAgo), today);
        Assert.Equal(
            [PriceFreshness.Current, PriceFreshness.Current, PriceFreshness.Stale, PriceFreshness.Stale, PriceFreshness.Outdated, PriceFreshness.Current, PriceFreshness.Stale, PriceFreshness.Outdated, PriceFreshness.Unavailable],
            [F(PriceBasis.Nav, 1), F(PriceBasis.Manual, 4), F(PriceBasis.EndOfDay, 5), F(PriceBasis.Nav, 10), F(PriceBasis.Nav, 11), F(PriceBasis.RealTime, 0), F(PriceBasis.Delayed, 1), F(PriceBasis.RealTime, 5), F(null, 0)]);
        Assert.Equal(PriceFreshness.Unavailable, InvestMath.Freshness(PriceBasis.Nav, null, today));
    }

    [Fact]
    public void Portfolio_values_priced_holdings_and_never_invents_prices()
    {
        var txs = Ledger().Append(Tx(InvestmentTxType.Buy, "2024-08-15", qty: 10_000, amount: 50_000, instrument: Y)).ToList();
        PricePoint Price(string date, long e4, Guid? id = null) => new() { Id = id ?? Guid.NewGuid(), InstrumentId = X, PriceDate = DateOnly.Parse(date), PriceE4 = e4, Basis = PriceBasis.Manual, Source = "manual" };
        var prices = new[] { Price("2024-09-01", 400_000), Price("2024-08-30", 380_000), new PricePoint { InstrumentId = X, PriceDate = new(2024, 9, 2), PriceE4 = 999, IsDeleted = true } };

        var r = PortfolioMath.Build(txs, prices, new DateOnly(2024, 9, 3));
        var t = r.Totals;
        Assert.Equal((80_500L, 90_000L, 9_500L, 264_500L, 4_500L, 213_000L, 2_000L, 2, 1, 0), (t.CostMinor, t.ValueMinor, t.UnrealizedMinor, t.RealizedMinor, t.DividendsMinor, t.InvestedMinor, t.ChangeMinor, t.OpenHoldings, t.UnpricedHoldings, t.StaleHoldings));
        Assert.Null(t.Xirr);
        Assert.Contains("no price", t.XirrNote);
        var y = r.Holdings.Single(h => h.InstrumentId == Y);
        Assert.Equal((50_000L, (long?)null, PriceFreshness.Unavailable, false), (y.ValueMinor, y.UnrealizedMinor, y.Freshness, y.IsPriced));
        var x = r.Holdings.Single(h => h.InstrumentId == X);
        Assert.Equal((400_000L, new DateOnly(2024, 8, 30), PriceFreshness.Current), (x.Price!.PriceE4, x.PreviousPrice!.PriceDate, x.Freshness));

        var priced = PortfolioMath.Build(Ledger(), prices, new DateOnly(2024, 9, 3));
        Assert.NotNull(priced.Totals.Xirr);
        Assert.Contains("less than a year", priced.Totals.XirrNote);
        Assert.Equal(PriceFreshness.Outdated, PortfolioMath.Build(Ledger(), prices, new DateOnly(2024, 10, 3)).Holdings[0].Freshness);
        Assert.Equal(new PortfolioTotals(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, null, "No purchases recorded yet."), PortfolioMath.Build([], [], new DateOnly(2024, 1, 1)).Totals);

        var alloc = PortfolioMath.Allocation([("Equity", 300), ("Debt", 100), ("Equity", 100), ("Zero", 0)]);
        Assert.Equal([("Equity", 400L, 8000L), ("Debt", 100L, 2000L)], alloc);
    }

    [Fact]
    public void Cash_flows_never_count_as_spending()
    {
        Assert.Equal((TransactionType.Investment, -102_000L), InvestCashFlow.Of(InvestmentTxType.Buy, 100_000, 2000));
        Assert.Equal((TransactionType.Investment, 397_000L), InvestCashFlow.Of(InvestmentTxType.Sell, 400_000, 3000));
        Assert.Equal((TransactionType.Income, 4_500L), InvestCashFlow.Of(InvestmentTxType.Dividend, 5000, 500));
        Assert.Equal(((TransactionType?)null, 0L), InvestCashFlow.Of(InvestmentTxType.Split, 0, 0));

        // A purchase lowers the bank balance but is excluded from income/expense.
        var bank = new FinancialAccount { Id = Guid.NewGuid(), OpeningBalanceMinor = 500_000 };
        var tx = new Transaction { AccountId = bank.Id, TransactionType = TransactionType.Investment, AmountMinor = -102_000 };
        Assert.Equal(398_000L, BalanceCalculator.Balance(bank, [tx]));
    }

    [Fact]
    public void Deterministic_ids_and_quantity_format()
    {
        Assert.Equal(SharedVectors.CashTxId, InvestMath.CashTransactionId(Guid.Parse("00000000-0000-0000-0000-00000000c0de")));
        Assert.Equal(SharedVectors.PriceId, InvestMath.PricePointId(Guid.Parse("00000000-0000-0000-0000-00000000c0de"), new DateOnly(2026, 11, 25), "amfi"));
        Assert.Equal(["12.5", "3", "0.0125", "-1.5"], new long[] { 125_000, 30_000, 125, -15_000 }.Select(InvestMath.FormatQuantity).ToArray());
    }

    [Fact]
    public void Amfi_parser_reads_the_current_eight_column_layout_and_skips_missing_navs()
    {
        var (rows, skipped) = AmfiNavParser.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Fixtures", "amfi_nav_sample.txt")));
        Assert.Equal((8, 1), (rows.Count, skipped));
        var axis = rows.Single(r => r.SchemeCode == "135763");
        Assert.Equal(("INF846K01WS2", "INF846K01WQ6", "Axis Children's Fund – Direct Plan – IDCW Option", 291_850L, new DateOnly(2026, 11, 25)),
            (axis.IsinGrowthOrPayout, axis.IsinReinvestment, axis.SchemeName, axis.NavE4, axis.NavDate));
        Assert.Null(rows.Single(r => r.SchemeCode == "135762").IsinReinvestment); // "-"
        Assert.Equal(242_200L, rows.Single(r => r.SchemeCode == "150685").NavE4); // 24.22

        var legacy = AmfiNavParser.Parse("119551;INF209KA12Z1;INF209KA13Z9;Some Fund - DIRECT - IDCW;105.36865;25-Nov-2026\r\n120000;x;y;Bad date;10.0;2026-11-25\n").Rows;
        Assert.Equal((1, 1_053_687L), (legacy.Count, legacy[0].NavE4)); // 6-column layout; 5 decimals rounded half away
    }
}

/// <summary>Values asserted identically by mobile/test/invest_test.dart.</summary>
public static class SharedVectors
{
    public const long Sip12 = 12_809_327;

    public static readonly Guid CashTxId = Guid.Parse("b65124a8-a5df-5fc1-a841-f9a1fd0d65c5");

    public static readonly Guid PriceId = Guid.Parse("1c5685c9-4a71-5563-88cc-6387c126ed54");
}
