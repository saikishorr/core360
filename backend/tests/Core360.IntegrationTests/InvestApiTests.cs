using System.Net;
using System.Text.Json;
using Core360.Application.Invest;
using Core360.Domain.Common;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.IntegrationTests;

/// <summary>Invest360 phase 1 through the full HTTP pipeline: validation, FinTrack cash mirroring, portfolio maths, NAV sync, SIPs, isolation and offline sync.</summary>
[Collection(ApiCollection.Name)]
public sealed class InvestApiTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    private static List<JsonElement> Items(JsonElement e) => (e.ValueKind == JsonValueKind.Array ? e : e.GetProperty("items")).EnumerateArray().ToList();

    private static async Task<List<JsonElement>> InvestCashAsync(HttpClient c) =>
        Items(await (await c.GetAsync("/api/v1/transactions")).ReadDataAsync()).Where(t => t.GetProperty("sourceType").GetString() == "InvestmentTransaction").ToList();

    private static async Task<long> BalanceAsync(HttpClient c, string accountId) =>
        Items(await (await c.GetAsync("/api/v1/finance/balances")).ReadDataAsync()).Single(b => b.GetProperty("accountId").GetString() == accountId).GetProperty("balanceMinor").GetInt64();

    [Fact]
    public async Task Trades_value_the_portfolio_and_mirror_cash_into_fintrack_without_counting_as_spending()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var bank = Id(await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 1_000_000, openingDate = "2025-01-01" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "Groww", kind = "demat", referenceLast4 = "12345" })).StatusCode);
        var demat = Id(await (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "Groww demat", platform = "Groww", kind = "demat", cashAccountId = bank, referenceLast4 = "9F2K" })).ReadDataAsync());

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/instruments", new { name = "Bad", assetClass = "equity", exchange = "nse", symbol = "BAD", isin = "US0378331006" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/instruments", new { name = "No symbol", assetClass = "equity", exchange = "nse" })).StatusCode);
        var stock = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Test Industries", assetClass = "equity", exchange = "nse", symbol = "testco", sector = "Capital Goods", marketCap = "small" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/instruments", new { name = "Dup", assetClass = "equity", exchange = "nse", symbol = "TESTCO" })).StatusCode);

        // Buy 10 units for ₹1,000 + ₹20 charges, paid from the bank.
        var buyBody = new { investmentAccountId = demat, instrumentId = stock, txType = "buy", tradeDate = today.AddDays(-30), quantityE4 = 100_000, priceE4 = 1_000_000, amountMinor = 100_000, chargesMinor = 2000, cashAccountId = bank, externalRef = "ORD-1", purpose = "Long term" };
        var buy = await (await c.PostJsonAsync("/api/v1/investment-transactions", buyBody)).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", buyBody)).StatusCode); // duplicate order reference
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", buyBody with { externalRef = "ORD-2", priceE4 = 2_000_000 })).StatusCode); // qty × price ≠ amount
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = demat, instrumentId = stock, txType = "sell", tradeDate = today, quantityE4 = 200_000, amountMinor = 1 })).StatusCode); // oversell
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = demat, instrumentId = stock, txType = "sell", tradeDate = today.AddDays(-40), quantityE4 = 10_000, amountMinor = 1 })).StatusCode); // before the purchase
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = demat, instrumentId = stock, txType = "split", tradeDate = today, ratioNew = 2 })).StatusCode);

        var cash = Assert.Single(await InvestCashAsync(c));
        Assert.Equal(("investment", -102_000L, InvestMath.CashTransactionId(Guid.Parse(Id(buy))).ToString()), (cash.GetProperty("transactionType").GetString(), cash.GetProperty("amountMinor").GetInt64(), Id(cash)));
        Assert.Equal(898_000L, await BalanceAsync(c, bank));
        var month = await (await c.GetAsync($"/api/v1/finance/summary?year={today.AddDays(-30).Year}&month={today.AddDays(-30).Month}")).ReadDataAsync();
        Assert.Equal(0L, month.GetProperty("expenseMinor").GetInt64()); // investing is not spending

        // Unpriced holdings are shown at cost and flagged – never at an invented price.
        var p0 = await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync();
        Assert.Equal((102_000L, 1), (p0.GetProperty("totals").GetProperty("valueMinor").GetInt64(), p0.GetProperty("totals").GetProperty("unpricedHoldings").GetInt32()));
        Assert.Equal("unavailable", p0.GetProperty("holdings")[0].GetProperty("freshness").GetString());
        Assert.Equal(JsonValueKind.Null, p0.GetProperty("totals").GetProperty("xirr").ValueKind);

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1_200_000, basis = "realTime", source = "manual" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1_200_000, basis = "nav", source = "amfi" })).StatusCode); // provider prices are server-made
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today.AddDays(-1), priceE4 = 1_150_000, basis = "manual" });
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1_200_000, basis = "manual" });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1, basis = "manual" })).StatusCode); // duplicate date

        // Sell 4 units for ₹600 − ₹5 charges: FIFO cost 4/10 × 1,020 = 408 → realised 187.
        var sell = await (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = demat, instrumentId = stock, txType = "sell", tradeDate = today.AddDays(-2), quantityE4 = 40_000, amountMinor = 60_000, chargesMinor = 500, cashAccountId = bank })).ReadDataAsync();
        var dividend = await (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = demat, instrumentId = stock, txType = "dividend", tradeDate = today.AddDays(-1), amountMinor = 1000, chargesMinor = 100, cashAccountId = bank })).ReadDataAsync();
        Assert.Equal(898_000L + 59_500 + 900, await BalanceAsync(c, bank));
        Assert.Contains(await InvestCashAsync(c), t => t.GetProperty("transactionType").GetString() == "income" && t.GetProperty("amountMinor").GetInt64() == 900);

        var p = await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync();
        var totals = p.GetProperty("totals");
        Assert.Equal((61_200L, 72_000L, 10_800L, 18_700L, 900L, 1), (totals.GetProperty("costMinor").GetInt64(), totals.GetProperty("valueMinor").GetInt64(), totals.GetProperty("unrealizedMinor").GetInt64(),
            totals.GetProperty("realizedMinor").GetInt64(), totals.GetProperty("dividendsMinor").GetInt64(), totals.GetProperty("openHoldings").GetInt32()));
        var h = p.GetProperty("holdings")[0];
        Assert.Equal((60_000L, 1_020_000L, 3_000L, "current", "manual", 10_000L), (h.GetProperty("quantityE4").GetInt64(), h.GetProperty("averageCostE4").GetInt64(), h.GetProperty("changeMinor").GetInt64(),
            h.GetProperty("freshness").GetString(), h.GetProperty("price").GetProperty("source").GetString(), h.GetProperty("weightBps").GetInt64()));
        Assert.NotEqual(JsonValueKind.Null, totals.GetProperty("xirr").ValueKind);
        Assert.Contains(p.GetProperty("alerts").EnumerateArray(), a => a.GetProperty("kind").GetString() == "position"); // one holding = 100 % > 20 %
        Assert.Contains(p.GetProperty("notes").EnumerateArray(), n => n.GetString()!.Contains("no licensed exchange data source"));

        var nw = await (await c.GetAsync("/api/v1/finance/net-worth")).ReadDataAsync();
        Assert.Equal((72_000L, 958_400L + 72_000), (nw.GetProperty("portfolioMinor").GetInt64(), nw.GetProperty("netWorthMinor").GetInt64()));

        // Editing the purchase updates its single mirror; deleting the dividend removes its income.
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/investment-transactions/{Id(buy)}", new { investmentAccountId = demat, instrumentId = stock, txType = "buy", tradeDate = today.AddDays(-30), quantityE4 = 100_000, priceE4 = 1_000_000, amountMinor = 100_000, chargesMinor = 3000, cashAccountId = bank, externalRef = "ORD-1", version = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await c.DeleteAsync($"/api/v1/investment-transactions/{Id(dividend)}")).StatusCode);
        var mirrors = await InvestCashAsync(c);
        Assert.Equal(2, mirrors.Count);
        Assert.Contains(mirrors, t => t.GetProperty("amountMinor").GetInt64() == -103_000);
        Assert.Equal(1_000_000L - 103_000 + 59_500, await BalanceAsync(c, bank));

        // Clients cannot fabricate investment cash movements in FinTrack.
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "investment", status = "cleared", amountMinor = -5000, accountId = bank, occurredAtUtc = DateTime.UtcNow })).StatusCode);

        // Another user sees nothing and cannot reference these records.
        var (other, _) = await factory.RegisterAsync();
        var theirs = await (await other.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync();
        Assert.Equal(0, theirs.GetProperty("holdings").GetArrayLength());
        var otherAccount = Id(await (await other.PostJsonAsync("/api/v1/investment-accounts", new { name = "Mine", kind = "demat" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = otherAccount, instrumentId = stock, txType = "buy", tradeDate = today, quantityE4 = 10_000, amountMinor = 100 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1, basis = "manual" })).StatusCode);
        Assert.NotEqual(HttpStatusCode.OK, (await other.GetAsync($"/api/v1/investment-transactions/{Id(sell)}")).StatusCode);
    }

    [Fact]
    public async Task Nav_refresh_records_published_navs_once_and_reports_mismatches()
    {
        AmfiNavProvider.ResetCache();
        factory.Amfi.Fail = false;
        factory.Amfi.Text = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "amfi_nav_sample.txt"));
        var (c, _) = await factory.RegisterAsync();
        var folio = Id(await (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "NJ Wealth", kind = "mutualFundPlatform" })).ReadDataAsync());
        var fund = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Axis Children's Fund – Direct IDCW", assetClass = "mutualFund", schemeCode = "135763", isin = "INF846K01WS2", fundPlan = "direct", fundOption = "idcw" })).ReadDataAsync());
        var wrongIsin = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Mislabelled", assetClass = "mutualFund", schemeCode = "135762", isin = "INF109KC12K1" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/instruments", new { name = "Unknown", assetClass = "mutualFund", schemeCode = "424242" });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/instruments", new { name = "Stock with code", assetClass = "equity", schemeCode = "1" })).StatusCode);
        await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = folio, instrumentId = fund, txType = "buy", tradeDate = Today().AddDays(-60), quantityE4 = 1_000_000, amountMinor = 25_000_00 });

        var downloadsBefore = factory.Amfi.Downloads;
        var r = await (await c.PostAsync("/api/v1/invest/nav/refresh", null)).ReadDataAsync();
        Assert.Equal((1, 0, 2), (r.GetProperty("updated").GetInt32(), r.GetProperty("unchanged").GetInt32(), r.GetProperty("problems").GetInt32()));
        Assert.Contains(r.GetProperty("items").EnumerateArray(), i => i.GetProperty("instrumentId").GetString() == wrongIsin && i.GetProperty("outcome").GetString()!.Contains("ISIN does not match"));
        var again = await (await c.PostAsync("/api/v1/invest/nav/refresh", null)).ReadDataAsync();
        Assert.Equal((0, 1), (again.GetProperty("updated").GetInt32(), again.GetProperty("unchanged").GetInt32()));
        Assert.Equal(downloadsBefore + 1, factory.Amfi.Downloads); // cached download shared by both refreshes

        var prices = Items(await (await c.GetAsync("/api/v1/price-points")).ReadDataAsync());
        var nav = Assert.Single(prices);
        Assert.Equal(("amfi", "nav", "2026-11-25", 291_850L, InvestMath.PricePointId(Guid.Parse(fund), new DateOnly(2026, 11, 25), "amfi").ToString()),
            (nav.GetProperty("source").GetString(), nav.GetProperty("basis").GetString(), nav.GetProperty("priceDate").GetString(), nav.GetProperty("priceE4").GetInt64(), Id(nav)));
        var holding = (await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync()).GetProperty("holdings")[0];
        Assert.Equal(291_850L, holding.GetProperty("valueMinor").GetInt64()); // 100 units × ₹29.1850

        // Provider down: a clear error and the last NAV stays as it was.
        AmfiNavProvider.ResetCache();
        factory.Amfi.Fail = true;
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostAsync("/api/v1/invest/nav/refresh", null)).StatusCode);
        Assert.Single(Items(await (await c.GetAsync("/api/v1/price-points")).ReadDataAsync()));
        factory.Amfi.Fail = false;

        var sources = (await (await c.GetAsync("/api/v1/invest/data-sources")).ReadDataAsync()).EnumerateArray().ToList();
        Assert.Contains(sources, s => s.GetProperty("id").GetString() == "amfi" && s.GetProperty("isConfigured").GetBoolean());
        Assert.Contains(sources, s => s.GetProperty("id").GetString() == "groww" && !s.GetProperty("isConfigured").GetBoolean());
    }

    [Fact]
    public async Task Sips_show_next_instalment_commitment_and_projection_assumptions()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var folio = Id(await (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "MFCentral", kind = "mutualFundFolio" })).ReadDataAsync());
        var fund = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Index fund", assetClass = "mutualFund" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/sip-plans", new { investmentAccountId = folio, instrumentId = fund, amountMinor = 500_000, frequency = "monthly", dayOfMonth = 31, startDate = today, status = "active" })).StatusCode);
        var sip = Id(await (await c.PostJsonAsync("/api/v1/sip-plans", new { investmentAccountId = folio, instrumentId = fund, amountMinor = 500_000, frequency = "monthly", dayOfMonth = 5, startDate = today.AddMonths(-3), status = "active", stepUpBps = 1000 })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = folio, instrumentId = fund, txType = "dividend", tradeDate = today, amountMinor = 100, sipPlanId = sip })).StatusCode);

        var s = (await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync());
        Assert.Equal(500_000L, s.GetProperty("sipMonthlyCommitmentMinor").GetInt64());
        var row = s.GetProperty("sips")[0];
        Assert.True(DateOnly.Parse(row.GetProperty("nextDate").GetString()!) >= today);
        Assert.True(row.GetProperty("notRecordedLast12Months").GetInt32() >= 2); // instalments due over 7 days ago with no purchase recorded

        var proj = await (await c.GetAsync("/api/v1/invest/sip-projection?monthlyMinor=1000000&months=12&annualReturnBps=1200&targetMinor=12809327")).ReadDataAsync();
        Assert.Equal((12_809_327L, 1_000_000L), (proj.GetProperty("projection").GetProperty("valueMinor").GetInt64(), proj.GetProperty("requiredMonthlyMinor").GetInt64()));
        Assert.Contains("not expected or guaranteed", proj.GetProperty("disclaimer").GetString());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.GetAsync("/api/v1/invest/sip-projection?monthlyMinor=1000&months=0&annualReturnBps=1200")).StatusCode);
    }

    [Fact]
    public async Task Profile_limits_drive_exposure_alerts_and_moving_a_trade_cannot_orphan_sales()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-profiles", new { riskTolerance = "moderate", horizonMonths = 0, maxPositionBps = 2000, maxSectorBps = 3500 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-profiles", new { riskTolerance = "moderate", horizonMonths = 60, maxPositionBps = 50, maxSectorBps = 3500 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-profiles", new { riskTolerance = "moderate", horizonMonths = 60, maxPositionBps = 2000, maxSectorBps = 3500, emergencyFundMonths = 40 })).StatusCode);
        var profile = Id(await (await c.PostJsonAsync("/api/v1/investment-profiles", new { riskTolerance = "conservative", horizonMonths = 36, maxPositionBps = 6000, maxSectorBps = 5000, emergencyFundMonths = 6 })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/investment-profiles", new { riskTolerance = "moderate" })).StatusCode); // one per user

        var acc = Id(await (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "Demat", kind = "demat" })).ReadDataAsync());
        var a = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Alpha", assetClass = "equity", exchange = "bse", symbol = "500001", sector = "Banks" })).ReadDataAsync());
        var b = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Beta", assetClass = "equity", exchange = "bse", symbol = "500002", sector = "Banks" })).ReadDataAsync());
        var buyA = Id(await (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = acc, instrumentId = a, txType = "buy", tradeDate = today.AddDays(-20), quantityE4 = 10_000, amountMinor = 70_000 })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = acc, instrumentId = b, txType = "buy", tradeDate = today.AddDays(-20), quantityE4 = 10_000, amountMinor = 30_000 });
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = a, priceDate = today, priceE4 = 70_000, basis = "manual" });
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = b, priceDate = today, priceE4 = 30_000, basis = "manual" });

        var alerts = (await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync()).GetProperty("alerts").EnumerateArray().Select(x => (x.GetProperty("kind").GetString(), x.GetProperty("key").GetString(), x.GetProperty("weightBps").GetInt64())).ToList();
        Assert.Equal([("position", "Alpha", 7000L), ("sector", "Banks", 10000L)], alerts); // 70 % > 60 % limit; Beta at 30 % is fine

        // A sale of Alpha depends on the Alpha purchase: moving that purchase to Beta would leave the sale uncovered.
        await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = acc, instrumentId = a, txType = "sell", tradeDate = today.AddDays(-5), quantityE4 = 5_000, amountMinor = 36_000 });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/investment-transactions/{buyA}", new { investmentAccountId = acc, instrumentId = b, txType = "buy", tradeDate = today.AddDays(-20), quantityE4 = 10_000, amountMinor = 70_000, version = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/investment-profiles/{profile}", new { riskTolerance = "aggressive", horizonMonths = 120, maxPositionBps = 8000, maxSectorBps = 10_000, emergencyFundMonths = 3, version = 1 })).StatusCode);
    }

    [Fact]
    public async Task Scheduled_nav_refresh_updates_every_users_schemes()
    {
        AmfiNavProvider.ResetCache();
        factory.Amfi.Fail = false;
        factory.Amfi.Text = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "amfi_nav_sample.txt"));
        var (c1, _) = await factory.RegisterAsync();
        var (c2, _) = await factory.RegisterAsync();
        await c1.PostJsonAsync("/api/v1/instruments", new { name = "Fund", assetClass = "mutualFund", schemeCode = "150685" });
        await c2.PostJsonAsync("/api/v1/instruments", new { name = "Fund", assetClass = "mutualFund", schemeCode = "150684" });
        using (var scope = factory.Services.CreateScope())
        {
            Assert.True(await scope.ServiceProvider.GetRequiredService<NavSyncService>().RefreshAllAsync(CancellationToken.None) >= 2);
        }

        var p1 = Assert.Single(Items(await (await c1.GetAsync("/api/v1/price-points")).ReadDataAsync()));
        var p2 = Assert.Single(Items(await (await c2.GetAsync("/api/v1/price-points")).ReadDataAsync()));
        Assert.Equal((242_200L, 230_600L), (p1.GetProperty("priceE4").GetInt64(), p2.GetProperty("priceE4").GetInt64())); // each user sees only their own scheme
        var pull = await (await c1.GetAsync("/api/v1/sync/pull?cursor=0")).ReadDataAsync();
        Assert.Contains(pull.GetProperty("changes").EnumerateArray(), ch => ch.GetProperty("entityType").GetString() == "PricePoint");
    }

    [Fact]
    public async Task Watchlists_and_price_alerts_validate_and_report_crossings()
    {
        AmfiNavProvider.ResetCache();
        factory.Amfi.Fail = false;
        factory.Amfi.Text = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "amfi_nav_sample.txt"));
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var fund = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "ICICI Transport Direct", assetClass = "mutualFund", schemeCode = "150685" })).ReadDataAsync());
        var wl = Id(await (await c.PostJsonAsync("/api/v1/watchlists", new { name = "Research" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/watchlists", new { name = " " })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/watchlist-items", new { watchlistId = wl, instrumentId = fund, addedOn = today, note = "Logistics growth" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/watchlist-items", new { watchlistId = wl, instrumentId = fund, addedOn = today })).StatusCode); // already listed

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "atOrAbove" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "entersRange", rangeLowE4 = 300_000, rangeHighE4 = 200_000 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "movesBy", moveBps = 5 })).StatusCode);
        var range = await (await c.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "entersRange", rangeLowE4 = 200_000, rangeHighE4 = 250_000, thresholdE4 = 1, isActive = true })).ReadDataAsync();
        Assert.Equal(JsonValueKind.Null, range.GetProperty("thresholdE4").ValueKind); // fields of other kinds are cleared
        await c.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "atOrAbove", thresholdE4 = 300_000, isActive = true });

        var before = (await (await c.GetAsync("/api/v1/invest/alerts")).ReadDataAsync()).EnumerateArray().ToList();
        Assert.All(before, a => Assert.False(a.GetProperty("conditionMet").GetBoolean())); // no price yet

        await c.PostAsync("/api/v1/invest/nav/refresh", null); // NAV 24.22 recorded after the alerts were created
        var after = (await (await c.GetAsync("/api/v1/invest/alerts")).ReadDataAsync()).EnumerateArray().ToList();
        var fired = Assert.Single(after, a => a.GetProperty("fired").GetBoolean());
        Assert.Equal((Id(range), "entersRange", 242_200L), (fired.GetProperty("alertId").GetString(), fired.GetProperty("kind").GetString(), fired.GetProperty("latest").GetProperty("priceE4").GetInt64()));
        Assert.StartsWith($"invest-alert-{Id(range)}-2026-11-25-amfi", fired.GetProperty("eventKey").GetString());
        Assert.False(after.Single(a => a.GetProperty("kind").GetString() == "atOrAbove").GetProperty("conditionMet").GetBoolean());

        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(0, (await (await other.GetAsync("/api/v1/invest/alerts")).ReadDataAsync()).GetArrayLength());
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/price-alerts", new { instrumentId = fund, kind = "movesBy", moveBps = 500 })).StatusCode);
    }

    [Fact]
    public async Task Old_provider_prices_are_thinned_and_devices_receive_the_deletions()
    {
        var (c, _) = await factory.RegisterAsync();
        var fund = Guid.Parse(Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Old fund", assetClass = "mutualFund", schemeCode = "777001" })).ReadDataAsync()));
        var manual = Id(await (await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = fund, priceDate = "2023-01-10", priceE4 = 100_000, basis = "manual" })).ReadDataAsync());
        using (var scope = factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<Core360.Infrastructure.Persistence.AppDbContext>();
            var userId = (await db.Set<Core360.Domain.FinTrack.Instrument>().IgnoreQueryFilters().FirstAsync(i => i.Id == fund)).UserId;
            foreach (var day in new[] { 5, 6, 27 })
            {
                var date = new DateOnly(2023, 3, day);
                db.Set<Core360.Domain.FinTrack.PricePoint>().Add(new Core360.Domain.FinTrack.PricePoint
                {
                    Id = InvestMath.PricePointId(fund, date, "amfi"), UserId = userId, InstrumentId = fund, PriceDate = date, PriceE4 = 100_000 + day, Basis = Core360.Domain.FinTrack.PriceBasis.Nav,
                    Source = "amfi", RetrievedAtUtc = DateTime.UtcNow, CreatedAtUtc = DateTime.UtcNow, UpdatedAtUtc = DateTime.UtcNow, Version = 1,
                });
            }

            await db.SaveChangesAsync();
            Assert.Equal(2, await scope.ServiceProvider.GetRequiredService<NavSyncService>().PruneAsync(CancellationToken.None));
        }

        var left = Items(await (await c.GetAsync("/api/v1/price-points")).ReadDataAsync()).Select(p => p.GetProperty("priceDate").GetString()).OrderBy(x => x).ToList();
        Assert.Equal(["2023-01-10", "2023-03-27"], left); // manual price and the March month-end kept
        Assert.Contains(manual, Items(await (await c.GetAsync("/api/v1/price-points")).ReadDataAsync()).Select(Id));
        var pull = await (await c.GetAsync("/api/v1/sync/pull?cursor=0")).ReadDataAsync();
        Assert.Equal(2, pull.GetProperty("changes").EnumerateArray().Count(ch => ch.GetProperty("entityType").GetString() == "PricePoint" && ch.GetProperty("isDeleted").GetBoolean()));
    }

    [Fact]
    public async Task Research_journal_versions_the_thesis_and_compares_then_with_now()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var stock = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Gamma Ltd", assetClass = "equity", exchange = "nse", symbol = "GAMMA" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/research-notes", new { instrumentId = stock, thesis = " ", researchDate = today, decision = "researching" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/research-notes", new { instrumentId = stock, thesis = "x", researchDate = today.AddDays(5), decision = "researching" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/research-notes", new { instrumentId = stock, thesis = "x", researchDate = today, nextReviewOn = today.AddDays(-1), decision = "researching" })).StatusCode);

        var body = new { instrumentId = stock, thesis = "Order book doubles in two years", researchDate = today.AddDays(-100), risks = "Execution delays", reconsiderIf = "Order inflow falls two quarters in a row",
            plannedHorizonMonths = 24, decision = "researching", priceAtResearchE4 = 1_000_000, priceAtResearchDate = today.AddDays(-100) };
        var note = await (await c.PostJsonAsync("/api/v1/research-notes", body)).ReadDataAsync();
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1_150_000, basis = "manual" });

        // Review notes alone do not create a revision; a changed thesis field does (the previous text is kept).
        await c.PutJsonAsync($"/api/v1/research-notes/{Id(note)}", new { body.instrumentId, body.thesis, body.researchDate, body.risks, body.reconsiderIf, body.plannedHorizonMonths, body.decision, body.priceAtResearchE4, body.priceAtResearchDate, reviewNotes = "Q2 orders +18 %", version = 1 });
        Assert.Equal(0, Items(await (await c.GetAsync("/api/v1/research-note-revisions")).ReadDataAsync()).Count);
        await c.PutJsonAsync($"/api/v1/research-notes/{Id(note)}", new { body.instrumentId, body.thesis, body.researchDate, risks = "Execution delays; customer concentration", body.reconsiderIf, body.plannedHorizonMonths, decision = "invested", decisionDate = today, body.priceAtResearchE4, body.priceAtResearchDate, reviewNotes = "Q2 orders +18 %", version = 2 });
        var rev = Assert.Single(Items(await (await c.GetAsync("/api/v1/research-note-revisions")).ReadDataAsync()));
        Assert.Equal(("Execution delays", "researching"), (rev.GetProperty("risks").GetString(), rev.GetProperty("decision").GetString()));

        var j = Assert.Single((await (await c.GetAsync("/api/v1/invest/journal")).ReadDataAsync()).EnumerateArray());
        Assert.Equal(("invested", true, 1500L, 1_150_000L, 1, 0L), (j.GetProperty("decision").GetString(), j.GetProperty("reviewDue").GetBoolean(), j.GetProperty("changeSinceResearchBps").GetInt64(),
            j.GetProperty("latest").GetProperty("priceE4").GetInt64(), j.GetProperty("revisions").GetInt32(), j.GetProperty("heldQuantityE4").GetInt64()));
        Assert.InRange(j.GetProperty("horizonElapsedBps").GetInt64(), 1300, 1400); // ~100 of ~730 days

        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(0, (await (await other.GetAsync("/api/v1/invest/journal")).ReadDataAsync()).GetArrayLength());
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/research-notes", new { instrumentId = stock, thesis = "x", researchDate = today, decision = "researching" })).StatusCode);
    }

    [Fact]
    public async Task Offline_investment_batch_syncs_once_with_the_device_made_cash_mirror()
    {
        var (c, _) = await factory.RegisterAsync();
        Guid N() => Guid.NewGuid();
        var (bank, demat, inst, buy) = (N(), N(), N(), N());
        var cashTx = InvestMath.CashTransactionId(buy);
        object M(string type, Guid id, object payload) => new { mutationId = Guid.NewGuid(), entityType = type, entityId = id, operation = "upsert", baseVersion = (long?)null, payload };
        var body = new
        {
            deviceId = "phone",
            mutations = new[]
            {
                M("FinancialAccount", bank, new { name = "Bank", accountType = "bank", openingBalanceMinor = 100_000, openingDate = "2026-01-01" }),
                M("InvestmentAccount", demat, new { name = "Demat", kind = "demat", cashAccountId = bank }),
                M("Instrument", inst, new { name = "ETF", assetClass = "etf", exchange = "nse", symbol = "NIFTYBEES" }),
                M("InvestmentTransaction", buy, new { investmentAccountId = demat, instrumentId = inst, txType = "buy", tradeDate = "2026-03-02", quantityE4 = 20_000, amountMinor = 50_000, cashAccountId = bank }),
                M("Transaction", cashTx, new { transactionType = "investment", status = "cleared", amountMinor = -50_000, accountId = bank, occurredAtUtc = "2026-03-02T12:00:00Z", sourceType = "InvestmentTransaction", sourceId = buy }),
            },
        };
        var first = await (await c.PostJsonAsync("/api/v1/sync/push", body)).ReadDataAsync();
        Assert.All(first.GetProperty("results").EnumerateArray(), r => Assert.Equal("applied", r.GetProperty("status").GetString()));
        await c.PostJsonAsync("/api/v1/sync/push", body); // retried push (lost reply)
        var mirror = Assert.Single(await InvestCashAsync(c));
        Assert.Equal(cashTx.ToString(), Id(mirror));
        Assert.Equal(50_000L, await BalanceAsync(c, bank.ToString()));
    }

    [Fact]
    public async Task History_values_month_ends_from_recorded_prices_with_returns_and_drawdown()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var firstOfMonth = new DateOnly(today.Year, today.Month, 1);
        DateOnly me1 = firstOfMonth.AddDays(-1), me2 = firstOfMonth.AddMonths(-1).AddDays(-1);
        var acc = Id(await (await c.PostJsonAsync("/api/v1/investment-accounts", new { name = "Demat", kind = "demat" })).ReadDataAsync());
        var stock = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "History Co", assetClass = "equity", exchange = "nse", symbol = "HIST" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/investment-transactions", new { investmentAccountId = acc, instrumentId = stock, txType = "buy", tradeDate = me2.AddDays(-5), quantityE4 = 100_000, amountMinor = 100_000 })).StatusCode);
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = me2, priceE4 = 1_100_000, basis = "manual" });
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = me1, priceE4 = 990_000, basis = "manual" });

        var h = await (await c.GetAsync("/api/v1/invest/history?months=2")).ReadDataAsync();
        var history = h.GetProperty("history");
        Assert.Equal([110_000L, 99_000, 99_000], history.GetProperty("points").EnumerateArray().Select(p => p.GetProperty("valueMinor").GetInt64()));
        Assert.Equal([-1_000L, 0], history.GetProperty("periods").EnumerateArray().Select(p => p.GetProperty("returnBps").GetInt64()));
        Assert.Equal(-1_000, history.GetProperty("maxDrawdownBps").GetInt64());
        Assert.Equal(me2.ToString("yyyy-MM-dd"), history.GetProperty("peakDate").GetString());
        Assert.Contains(h.GetProperty("notes").EnumerateArray(), n => n.GetString()!.Contains("simple Dietz", StringComparison.Ordinal));

        Assert.Equal(HttpStatusCode.BadRequest, (await c.GetAsync("/api/v1/invest/history?months=0")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.GetAsync("/api/v1/invest/history?months=61")).StatusCode);

        var (other, _) = await factory.RegisterAsync();
        var theirs = (await (await other.GetAsync("/api/v1/invest/history")).ReadDataAsync()).GetProperty("history");
        Assert.Equal(13, theirs.GetProperty("points").GetArrayLength());
        Assert.All(theirs.GetProperty("points").EnumerateArray(), p => Assert.Equal(0, p.GetProperty("valueMinor").GetInt64()));
    }

    [Fact]
    public async Task Paper_trades_keep_their_entry_price_stay_out_of_real_figures_and_cannot_be_backdated()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var stock = Id(await (await c.PostJsonAsync("/api/v1/instruments", new { name = "Paper Co", assetClass = "equity", exchange = "nse", symbol = "PAPR" })).ReadDataAsync());
        var pf = Id(await (await c.PostJsonAsync("/api/v1/paper-portfolios", new { name = "Capex ideas", startingCashMinor = 1_000_000, startDate = today.AddDays(-10), strategy = "Buy capital goods after order wins" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/paper-portfolios", new { name = "Empty", startingCashMinor = 0, startDate = today })).StatusCode);

        object Trade(string side, int days, long qty, long price) => new { paperPortfolioId = pf, instrumentId = stock, side, tradeDate = today.AddDays(days), quantityE4 = qty, priceE4 = price, chargesMinor = 0, rationale = "Order book" };
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/paper-trades", Trade("buy", -30, 10_000, 1_000_000))).StatusCode); // hindsight
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/paper-trades", Trade("buy", 0, 2_000_000, 1_000_000))).StatusCode); // ₹20,000 > ₹10,000 cash
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/paper-trades", Trade("sell", 0, 10_000, 1_000_000))).StatusCode); // nothing held
        var buy = Id(await (await c.PostJsonAsync("/api/v1/paper-trades", Trade("buy", 0, 50_000, 1_000_000))).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/paper-trades/{buy}", new { paperPortfolioId = pf, instrumentId = stock, side = "buy", tradeDate = today, quantityE4 = 50_000, priceE4 = 900_000, version = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/paper-trades/{buy}", new { paperPortfolioId = pf, instrumentId = stock, side = "buy", tradeDate = today, quantityE4 = 50_000, priceE4 = 1_000_000, rationale = "Order book doubled", version = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/paper-portfolios/{pf}", new { name = "Capex ideas", startingCashMinor = 5_000_000, startDate = today.AddDays(-10), version = 1 })).StatusCode);
        await c.PostJsonAsync("/api/v1/price-points", new { instrumentId = stock, priceDate = today, priceE4 = 1_100_000, basis = "manual" });

        var paper = (await (await c.GetAsync("/api/v1/invest/paper")).ReadDataAsync()).EnumerateArray().Single();
        Assert.Equal((950_000L, 55_000L, 5_000L, 50L), (paper.GetProperty("cashMinor").GetInt64(), paper.GetProperty("holdingsValueMinor").GetInt64(), paper.GetProperty("gainMinor").GetInt64(), paper.GetProperty("returnBps").GetInt64()));
        var t = paper.GetProperty("trades")[0];
        Assert.Equal((1_000_000L, 1_000L, "Order book doubled"), (t.GetProperty("priceE4").GetInt64(), t.GetProperty("sinceEntryBps").GetInt64(), t.GetProperty("rationale").GetString()));
        Assert.Contains("Notional money", paper.GetProperty("disclaimer").GetString());

        // Never part of the real portfolio, FinTrack or net worth.
        Assert.Equal(0, (await (await c.GetAsync("/api/v1/invest/portfolio")).ReadDataAsync()).GetProperty("holdings").GetArrayLength());
        Assert.Empty(await InvestCashAsync(c));
        Assert.Equal(0, (await (await c.GetAsync("/api/v1/finance/net-worth")).ReadDataAsync()).GetProperty("portfolioMinor").GetInt64());

        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(0, (await (await other.GetAsync("/api/v1/invest/paper")).ReadDataAsync()).GetArrayLength());
        var theirs = Id(await (await other.PostJsonAsync("/api/v1/paper-portfolios", new { name = "Mine", startingCashMinor = 100_000, startDate = today })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/paper-trades", new { paperPortfolioId = pf, instrumentId = stock, side = "buy", tradeDate = today, quantityE4 = 1, priceE4 = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/paper-trades", new { paperPortfolioId = theirs, instrumentId = stock, side = "buy", tradeDate = today, quantityE4 = 1, priceE4 = 1 })).StatusCode);
    }
}
