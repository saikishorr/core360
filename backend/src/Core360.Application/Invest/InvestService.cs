using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Invest;

public sealed record PriceDto(long PriceE4, DateOnly PriceDate, PriceBasis Basis, string Source, DateTime RetrievedAtUtc);

/// <param name="UnrealizedBps">Unrealised gain as basis points of cost; null for unpriced or closed holdings.</param>
/// <param name="ChangeSince">Date of the previous price the change is measured from.</param>
public sealed record HoldingDto(
    Guid AccountId,
    string AccountName,
    Guid InstrumentId,
    string Name,
    string? Symbol,
    AssetClass AssetClass,
    string? Sector,
    MarketCapCategory MarketCap,
    long QuantityE4,
    long? AverageCostE4,
    long CostMinor,
    long ValueMinor,
    long? UnrealizedMinor,
    long? UnrealizedBps,
    long RealizedMinor,
    long DividendsMinor,
    long? ChangeMinor,
    DateOnly? ChangeSince,
    PriceDto? Price,
    PriceFreshness Freshness,
    long WeightBps,
    IReadOnlyList<string> Issues);

public sealed record AllocationDto(string Key, long ValueMinor, long WeightBps);

/// <param name="Kind">"position" or "sector".</param>
public sealed record ExposureAlertDto(string Kind, string Key, long WeightBps, long LimitBps);

public sealed record SipSummaryDto(Guid Id, Guid InstrumentId, string Name, long AmountMinor, SipFrequency Frequency, SipStatus Status, DateOnly? NextDate, long? NextAmountMinor, int NotRecordedLast12Months, long MonthlyCommitmentMinor);

/// <param name="Notes">Plain-language data caveats (unpriced holdings, stale prices, unavailable sources).</param>
public sealed record PortfolioDto(
    DateOnly AsOf,
    PortfolioTotals Totals,
    long? UnrealizedBps,
    IReadOnlyList<HoldingDto> Holdings,
    IReadOnlyList<AllocationDto> ByAssetClass,
    IReadOnlyList<AllocationDto> BySector,
    IReadOnlyList<AllocationDto> ByMarketCap,
    IReadOnlyList<ExposureAlertDto> Alerts,
    long SipMonthlyCommitmentMinor,
    IReadOnlyList<SipSummaryDto> Sips,
    IReadOnlyList<string> Notes);

/// <param name="ConditionMet">The condition is true at the latest recorded price.</param>
/// <param name="Fired">The latest price (recorded after the alert was created) made the condition become true – the device notifies once per <paramref name="EventKey"/>.</param>
public sealed record PriceAlertStateDto(Guid AlertId, Guid InstrumentId, string Name, PriceAlertKind Kind, bool IsActive, bool ConditionMet, bool Fired, string? EventKey, PriceDto? Latest, PriceDto? Previous, PriceFreshness Freshness);

/// <param name="ChangeSinceResearchBps">Latest recorded price vs the price noted at research time; null when either is missing.</param>
/// <param name="HeldQuantityE4">Units currently held across accounts (0 when not held).</param>
public sealed record JournalEntryDto(Guid Id, Guid InstrumentId, string Name, string? Title, ResearchDecision Decision, DateOnly ResearchDate, DateOnly NextReview, bool ReviewDue,
    long? HorizonElapsedBps, long? PriceAtResearchE4, PriceDto? Latest, long? ChangeSinceResearchBps, long HeldQuantityE4, int Revisions);

/// <param name="Notes">Method and data caveats: how returns are measured and which dates lacked prices.</param>
public sealed record PortfolioHistoryDto(DateOnly AsOf, PortfolioHistoryResult History, IReadOnlyList<string> Notes);

public sealed record PaperHoldingDto(Guid InstrumentId, string Name, long QuantityE4, long? AverageCostE4, long CostMinor, long ValueMinor, long? UnrealizedMinor, PriceDto? Price, PriceFreshness Freshness);

/// <param name="SinceEntryBps">Latest recorded price vs the entry price; null without a later recorded price.</param>
public sealed record PaperTradeDto(Guid Id, Guid InstrumentId, string Name, PaperTradeSide Side, DateOnly TradeDate, long QuantityE4, long PriceE4, DateOnly? PriceDate, long? SinceEntryBps, string? Rationale);

public sealed record PaperPortfolioDto(Guid Id, string Name, DateOnly StartDate, bool IsClosed, string? Strategy, long StartingCashMinor, long CashMinor, long HoldingsValueMinor, long TotalMinor,
    long GainMinor, long? ReturnBps, int UnpricedPositions, IReadOnlyList<PaperHoldingDto> Holdings, IReadOnlyList<PaperTradeDto> Trades, IReadOnlyList<string> Issues, string Disclaimer);

public sealed record SipProjectionDto(SipProjection Projection, int Months, int AnnualReturnBps, int StepUpBps, int InflationBps, long? RequiredMonthlyMinor, string Disclaimer);

/// <summary>Invest360 read models. Every figure comes from the user's transactions and recorded prices; nothing is estimated silently.</summary>
public sealed class InvestService(IAppDbContext db, ICurrentUser currentUser, IClock clock, IEnumerable<IMarketDataProvider> providers)
{
    public const string ProjectionDisclaimer = "Projections use the return, step-up and inflation rates you entered. They are assumptions, not expected or guaranteed outcomes.";

    public async Task<PortfolioDto> GetPortfolioAsync(CancellationToken ct)
    {
        var today = await TodayAsync(ct);
        var txs = await db.Set<InvestmentTransaction>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        var instruments = await db.Set<Instrument>().AsNoTracking().ToDictionaryAsync(i => i.Id, ct);
        var accounts = await db.Set<InvestmentAccount>().AsNoTracking().ToDictionaryAsync(a => a.Id, a => a.Name, ct);
        var prices = await RecentPricesAsync(db, txs.Select(t => t.InstrumentId).Distinct().ToList(), ct);
        var profile = await db.Set<InvestmentProfile>().AsNoTracking().FirstOrDefaultAsync(p => !p.IsDeleted, ct) ?? new InvestmentProfile();
        var result = PortfolioMath.Build(txs, prices, today);
        var total = result.Totals.ValueMinor;

        var holdings = result.Holdings.Select(h =>
        {
            var inst = instruments.GetValueOrDefault(h.InstrumentId);
            return new HoldingDto(h.AccountId, accounts.GetValueOrDefault(h.AccountId) ?? "Account", h.InstrumentId, inst?.Name ?? "Instrument", inst?.Symbol,
                inst?.AssetClass ?? AssetClass.Other, inst?.Sector, inst?.MarketCap ?? MarketCapCategory.Unknown,
                h.Position.QuantityE4, h.Position.AverageCostE4, h.Position.CostMinor, h.ValueMinor, h.UnrealizedMinor,
                h.UnrealizedMinor is { } u ? InvestMath.ReturnBps(u, h.Position.CostMinor) : null,
                h.Position.RealizedMinor, h.Position.DividendsMinor, h.ChangeMinor, h.ChangeMinor is null ? null : h.PreviousPrice?.PriceDate,
                h.Price is { } p ? new PriceDto(p.PriceE4, p.PriceDate, p.Basis, p.Source, p.RetrievedAtUtc) : null,
                h.Freshness, h.IsOpen ? InvestMath.WeightBps(h.ValueMinor, total) : 0, h.Position.Issues);
        }).OrderByDescending(h => h.ValueMinor).ThenBy(h => h.Name, StringComparer.Ordinal).ToList();

        var open = holdings.Where(h => h.QuantityE4 > 0).ToList();
        AllocationDto[] Alloc(Func<HoldingDto, string> key) => PortfolioMath.Allocation(open.Select(h => (key(h), h.ValueMinor))).Select(a => new AllocationDto(a.Key, a.ValueMinor, a.WeightBps)).ToArray();
        var bySector = Alloc(h => string.IsNullOrWhiteSpace(h.Sector) ? (h.AssetClass == AssetClass.MutualFund ? "Mutual funds (see fund factsheet)" : "Unclassified") : h.Sector!);

        // Concentration: one instrument across all accounts, and sectors of directly held securities.
        var alerts = PortfolioMath.Allocation(open.Select(h => (h.Name, h.ValueMinor))).Where(a => a.WeightBps > profile.MaxPositionBps)
            .Select(a => new ExposureAlertDto("position", a.Key, a.WeightBps, profile.MaxPositionBps)).ToList();
        alerts.AddRange(bySector.Where(s => s.WeightBps > profile.MaxSectorBps && s.Key is not "Unclassified" && !s.Key.StartsWith("Mutual funds", StringComparison.Ordinal))
            .Select(s => new ExposureAlertDto("sector", s.Key, s.WeightBps, profile.MaxSectorBps)));

        var sipPlans = await db.Set<SipPlan>().AsNoTracking().Where(s => !s.IsDeleted).ToListAsync(ct);
        var sips = sipPlans.Select(s =>
        {
            var next = InvestMath.NextSipDate(s, today);
            var missed = InvestMath.Instalments(s, txs, today.AddMonths(-12), today, today).Count(i => i.State == InstalmentState.NotRecorded);
            return new SipSummaryDto(s.Id, s.InstrumentId, instruments.GetValueOrDefault(s.InstrumentId)?.Name ?? "Scheme", s.AmountMinor, s.Frequency, s.Status, next,
                next is { } d ? InvestMath.SipAmountOn(s, d) : null, missed, InvestMath.MonthlyCommitment(s));
        }).OrderBy(s => s.NextDate ?? DateOnly.MaxValue).ThenBy(s => s.Name, StringComparer.Ordinal).ToList();

        var notes = new List<string>();
        if (result.Totals.UnpricedHoldings > 0) notes.Add($"{result.Totals.UnpricedHoldings} holding(s) have no recorded price and are shown at cost.");
        if (result.Totals.StaleHoldings > 0) notes.Add($"{result.Totals.StaleHoldings} holding(s) use a price older than 4 days.");
        if (result.Totals.XirrNote is { } xn) notes.Add(xn);
        notes.Add("Live exchange prices and market indices are unavailable: no licensed exchange data source is connected.");

        return new PortfolioDto(today, result.Totals, InvestMath.ReturnBps(result.Totals.UnrealizedMinor, open.Where(h => h.UnrealizedMinor is not null).Sum(h => h.CostMinor)),
            holdings, Alloc(h => h.AssetClass.ToString()), bySector, Alloc(h => h.MarketCap.ToString()), alerts,
            sips.Sum(s => s.MonthlyCommitmentMinor), sips, notes);
    }

    /// <summary>Every price alert with its state at the latest recorded price (same rules as the device).</summary>
    public async Task<IReadOnlyList<PriceAlertStateDto>> GetAlertsAsync(CancellationToken ct)
    {
        var today = await TodayAsync(ct);
        var alerts = await db.Set<PriceAlert>().AsNoTracking().Where(a => !a.IsDeleted).ToListAsync(ct);
        var ids = alerts.Select(a => a.InstrumentId).Distinct().ToList();
        var names = await db.Set<Instrument>().AsNoTracking().Where(i => ids.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, ct);
        var latest = PortfolioMath.LatestPrices(await RecentPricesAsync(db, ids, ct));
        static PriceDto? Dto(PricePoint? p) => p is null ? null : new PriceDto(p.PriceE4, p.PriceDate, p.Basis, p.Source, p.RetrievedAtUtc);
        return alerts.Select(a =>
        {
            latest.TryGetValue(a.InstrumentId, out var lp);
            var ev = AlertMath.Evaluate(a, lp.Latest, lp.Previous);
            return new PriceAlertStateDto(a.Id, a.InstrumentId, names.GetValueOrDefault(a.InstrumentId) ?? "Instrument", a.Kind, a.IsActive, ev.ConditionMet, ev.Fired,
                ev.Fired ? AlertMath.EventKey(a.Id, lp.Latest!) : null, Dto(lp.Latest), Dto(lp.Previous), InvestMath.Freshness(lp.Latest?.Basis, lp.Latest?.PriceDate, today));
        }).OrderByDescending(a => a.Fired).ThenBy(a => a.Name, StringComparer.Ordinal).ToList();
    }

    /// <summary>Research journal with review status and "then vs now" (price at research vs latest recorded price, current holding).</summary>
    public async Task<IReadOnlyList<JournalEntryDto>> GetJournalAsync(CancellationToken ct)
    {
        var today = await TodayAsync(ct);
        var notes = await db.Set<ResearchNote>().AsNoTracking().Where(n => !n.IsDeleted).ToListAsync(ct);
        var ids = notes.Select(n => n.InstrumentId).Distinct().ToList();
        var names = await db.Set<Instrument>().AsNoTracking().Where(i => ids.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, ct);
        var latest = PortfolioMath.LatestPrices(await RecentPricesAsync(db, ids, ct));
        var txs = await db.Set<InvestmentTransaction>().AsNoTracking().Where(t => !t.IsDeleted && ids.Contains(t.InstrumentId)).ToListAsync(ct);
        var held = txs.GroupBy(t => (t.InvestmentAccountId, t.InstrumentId)).Select(g => (g.Key.InstrumentId, InvestMath.Position(g).QuantityE4))
            .GroupBy(x => x.InstrumentId).ToDictionary(g => g.Key, g => g.Sum(x => x.QuantityE4));
        var noteIds = notes.Select(n => n.Id).ToList();
        var revisions = await db.Set<ResearchNoteRevision>().AsNoTracking().Where(r => !r.IsDeleted && noteIds.Contains(r.ResearchNoteId))
            .GroupBy(r => r.ResearchNoteId).Select(g => new { g.Key, Count = g.Count() }).ToDictionaryAsync(x => x.Key, x => x.Count, ct);
        return notes.Select(n =>
        {
            latest.TryGetValue(n.InstrumentId, out var lp);
            var change = n.PriceAtResearchE4 is { } then && lp.Latest is { } now ? InvestMath.ReturnBps(now.PriceE4 - then, then) : null;
            return new JournalEntryDto(n.Id, n.InstrumentId, names.GetValueOrDefault(n.InstrumentId) ?? "Instrument", n.Title, n.Decision, n.ResearchDate, JournalMath.NextReview(n),
                JournalMath.ReviewDue(n, today), JournalMath.HorizonElapsedBps(n, today), n.PriceAtResearchE4,
                lp.Latest is { } p ? new PriceDto(p.PriceE4, p.PriceDate, p.Basis, p.Source, p.RetrievedAtUtc) : null, change, held.GetValueOrDefault(n.InstrumentId), revisions.GetValueOrDefault(n.Id));
        }).OrderByDescending(e => e.ReviewDue).ThenBy(e => e.NextReview).ThenBy(e => e.Name, StringComparer.Ordinal).ToList();
    }

    public SipProjectionDto Project(long monthlyMinor, int months, int annualReturnBps, int stepUpBps, int inflationBps, long? targetMinor)
    {
        var errors = new Dictionary<string, string[]>();
        if (monthlyMinor is < 0 or > 100_000_000_00) errors["monthlyMinor"] = ["Monthly amount must be between 0 and ₹10 crore."];
        if (months is < 1 or > 600) errors["months"] = ["Duration must be 1–600 months."];
        if (annualReturnBps is < -5000 or > 5000) errors["annualReturnBps"] = ["Assumed return must be between -50 % and 50 %."];
        if (stepUpBps is < 0 or > 10_000) errors["stepUpBps"] = ["Step-up must be between 0 and 100 %."];
        if (inflationBps is < 0 or > 5000) errors["inflationBps"] = ["Inflation must be between 0 and 50 %."];
        if (targetMinor is < 0 or > 1_000_000_000_000_00) errors["targetMinor"] = ["Target is out of range."];
        if (errors.Count > 0) throw new ValidationAppException(errors);
        var required = targetMinor is > 0 ? InvestMath.RequiredMonthlySip(targetMinor.Value, months, annualReturnBps, stepUpBps) : (long?)null;
        return new SipProjectionDto(InvestMath.ProjectSip(monthlyMinor, months, annualReturnBps, stepUpBps, inflationBps), months, annualReturnBps, stepUpBps, inflationBps, required, ProjectionDisclaimer);
    }

    public IReadOnlyList<MarketDataSourceDto> DataSources() =>
        providers.Concat(KnownProviders.Unconfigured).Select(p => new MarketDataSourceDto(p.Id, p.Name, p.Capabilities, p.Basis, p.IsConfigured, p.Status, p.Licensing)).ToList();

    /// <summary>
    /// Prices needed for valuation: per instrument, everything from 40 days before its latest price (latest + previous price and recent
    /// history) – bounded so years of daily NAVs are not loaded for a summary.
    /// </summary>
    public const string HistoryMethod = "Values use trades dated on or before each date and the latest price recorded on or before it. Returns are simple Dietz per period (money added or withdrawn counted at mid-period) and are approximate; past performance does not indicate future results.";

    /// <summary>Month-end value history for the last <paramref name="months"/> months and today, with per-period returns and the largest drawdown.</summary>
    public async Task<PortfolioHistoryDto> GetHistoryAsync(int months, CancellationToken ct)
    {
        if (months is < 1 or > 60) throw new ValidationAppException(new Dictionary<string, string[]> { ["months"] = ["Months must be 1–60."] });
        var today = await TodayAsync(ct);
        var txs = await db.Set<InvestmentTransaction>().AsNoTracking().Where(t => !t.IsDeleted && t.TradeDate <= today).ToListAsync(ct);
        var ids = txs.Select(t => t.InstrumentId).Distinct().ToList();
        // Retention keeps daily prices for 400 days and the last point of each month before that, so month-end valuations stay available.
        var prices = ids.Count == 0 ? [] : await db.Set<PricePoint>().AsNoTracking().Where(p => !p.IsDeleted && ids.Contains(p.InstrumentId) && p.PriceDate <= today).ToListAsync(ct);
        var history = PortfolioHistory.Build(txs, prices, PortfolioHistory.MonthEnds(today, months));
        var notes = new List<string> { HistoryMethod };
        var unpriced = history.Points.Where(p => p.UnpricedHoldings > 0).Select(p => p.Date.ToString("yyyy-MM-dd")).ToList();
        if (unpriced.Count > 0) notes.Add($"No recorded price for at least one holding on {string.Join(", ", unpriced)}: those holdings are shown at cost and the affected periods are left out of returns and drawdown.");
        if (history.Points.Any(p => p.StaleHoldings > 0)) notes.Add("Some dates use a price older than 4 days (marked stale).");
        return new PortfolioHistoryDto(today, history, notes);
    }

    public const string PaperDisclaimer = "Notional money. Paper results ignore taxes, slippage, liquidity and the emotions of real money, and are not evidence of future returns.";

    /// <summary>Paper portfolios valued at the latest recorded prices; each trade with its entry price and the move since.</summary>
    public async Task<IReadOnlyList<PaperPortfolioDto>> GetPaperAsync(CancellationToken ct)
    {
        var today = await TodayAsync(ct);
        var portfolios = await db.Set<PaperPortfolio>().AsNoTracking().Where(p => !p.IsDeleted).ToListAsync(ct);
        var trades = await db.Set<PaperTrade>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        var ids = trades.Select(t => t.InstrumentId).Distinct().ToList();
        var names = await db.Set<Instrument>().AsNoTracking().Where(i => ids.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, ct);
        var prices = await RecentPricesAsync(db, ids, ct);
        var latest = PortfolioMath.LatestPrices(prices);
        static PriceDto? Dto(PricePoint? p) => p is null ? null : new PriceDto(p.PriceE4, p.PriceDate, p.Basis, p.Source, p.RetrievedAtUtc);
        return portfolios.OrderBy(p => p.IsClosed).ThenBy(p => p.Name, StringComparer.Ordinal).Select(p =>
        {
            var mine = trades.Where(t => t.PaperPortfolioId == p.Id).ToList();
            var r = PaperMath.Evaluate(p, mine, prices, today);
            var holdings = r.Holdings.Where(h => h.IsOpen).Select(h => new PaperHoldingDto(h.InstrumentId, names.GetValueOrDefault(h.InstrumentId) ?? "Instrument", h.Position.QuantityE4,
                h.Position.AverageCostE4, h.Position.CostMinor, h.ValueMinor, h.UnrealizedMinor, Dto(h.Price), h.Freshness)).OrderByDescending(h => h.ValueMinor).ToList();
            var tradeDtos = mine.OrderByDescending(t => t.TradeDate).ThenBy(t => t.Id.ToString(), StringComparer.Ordinal).Select(t =>
            {
                latest.TryGetValue(t.InstrumentId, out var lp);
                var since = lp.Latest is { } l && l.PriceDate >= t.TradeDate ? InvestMath.ReturnBps(l.PriceE4 - t.PriceE4, t.PriceE4) : null;
                return new PaperTradeDto(t.Id, t.InstrumentId, names.GetValueOrDefault(t.InstrumentId) ?? "Instrument", t.Side, t.TradeDate, t.QuantityE4, t.PriceE4, t.PriceDate, since, t.Rationale);
            }).ToList();
            return new PaperPortfolioDto(p.Id, p.Name, p.StartDate, p.IsClosed, p.Strategy, r.StartingCashMinor, r.CashMinor, r.HoldingsValueMinor, r.TotalMinor, r.GainMinor, r.ReturnBps,
                r.UnpricedPositions, holdings, tradeDtos, r.Issues, PaperDisclaimer);
        }).ToList();
    }

    public static async Task<List<PricePoint>> RecentPricesAsync(IAppDbContext db, IReadOnlyCollection<Guid> instrumentIds, CancellationToken ct)
    {
        if (instrumentIds.Count == 0) return [];
        var latest = await db.Set<PricePoint>().AsNoTracking().Where(p => !p.IsDeleted && instrumentIds.Contains(p.InstrumentId))
            .GroupBy(p => p.InstrumentId).Select(g => new { g.Key, Max = g.Max(p => p.PriceDate) }).ToListAsync(ct);
        var result = new List<PricePoint>();
        foreach (var l in latest)
        {
            var from = l.Max.AddDays(-40);
            result.AddRange(await db.Set<PricePoint>().AsNoTracking().Where(p => !p.IsDeleted && p.InstrumentId == l.Key && p.PriceDate >= from).ToListAsync(ct));
        }

        return result;
    }

    private async Task<DateOnly> TodayAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstOrDefaultAsync(ct);
        return TimeZoneHelper.LocalDate(clock.UtcNow, TimeZoneHelper.Resolve(tz));
    }
}
