using Core360.Domain.Common;

namespace Core360.Domain.FinTrack;

// Invest360 – market-linked investments inside FinTrack.
// Scaled integers only: quantities in 1/10,000 units (QuantityE4), per-unit prices in 1/10,000 rupee (PriceE4),
// amounts in paise (…Minor). Mirrors mobile/lib/core/domain/invest.dart.

public enum InvestmentAccountKind { Demat, MutualFundPlatform, MutualFundFolio, Other }

/// <summary>A broker / platform account (e.g. a Groww demat, an NJ Wealth or MFCentral folio). Holdings are derived from its transactions.</summary>
public sealed class InvestmentAccount : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    /// <summary>Free text: "Groww", "NJ Wealth", "Zerodha", "CAMS"…</summary>
    public string? Platform { get; set; }

    public InvestmentAccountKind Kind { get; set; }

    /// <summary>FinTrack account that normally pays for purchases and receives proceeds (default for new transactions).</summary>
    public Guid? CashAccountId { get; set; }

    /// <summary>Only the last four characters of a client code / folio number are ever stored.</summary>
    public string? ReferenceLast4 { get; set; }

    public bool IsArchived { get; set; }

    public string? Notes { get; set; }
}

public enum AssetClass { Equity, Etf, MutualFund, Bond, Reit, Other }

public enum ListingExchange { None, Nse, Bse }

public enum MarketCapCategory { Unknown, Large, Mid, Small, Micro }

public enum FundPlan { Direct, Regular }

public enum FundOption { Growth, Idcw }

/// <summary>A tradable instrument (stock, ETF, mutual fund scheme…). The user's own reference record – nothing is pre-filled from a vendor.</summary>
public sealed class Instrument : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public AssetClass AssetClass { get; set; }

    public ListingExchange Exchange { get; set; }

    /// <summary>Exchange trading symbol (NSE symbol or BSE scrip code).</summary>
    public string? Symbol { get; set; }

    /// <summary>12-character ISIN, check digit validated.</summary>
    public string? Isin { get; set; }

    public string? Sector { get; set; }

    public string? Industry { get; set; }

    public MarketCapCategory MarketCap { get; set; }

    // Mutual fund details
    public string? Amc { get; set; }

    /// <summary>AMFI scheme code – used to match published NAVs.</summary>
    public string? SchemeCode { get; set; }

    public FundPlan? FundPlan { get; set; }

    public FundOption? FundOption { get; set; }

    /// <summary>SEBI category, e.g. "Flexi Cap", "Liquid".</summary>
    public string? FundCategory { get; set; }

    /// <summary>Total expense ratio in basis points (0.65 % = 65).</summary>
    public int? ExpenseRatioBps { get; set; }

    public string? ExitLoad { get; set; }

    public string? Benchmark { get; set; }

    public string? Notes { get; set; }
}

/// <summary>Buy and Sell carry quantity and gross amount; Dividend carries the amount; Split and Bonus carry a ratio.</summary>
public enum InvestmentTxType { Buy, Sell, Dividend, Split, Bonus }

public enum RecordSource { Manual, CsvImport, Statement, Groww, Amfi }

/// <summary>
/// One investment event – the single source of truth for holdings, cost basis (FIFO) and realised gains.
/// When <see cref="CashAccountId"/> is set the cash side is mirrored into FinTrack once (never as an expense).
/// </summary>
public sealed class InvestmentTransaction : UserOwnedEntity
{
    public Guid InvestmentAccountId { get; set; }

    public Guid InstrumentId { get; set; }

    public InvestmentTxType TxType { get; set; }

    public DateOnly TradeDate { get; set; }

    /// <summary>Units × 10,000 (Buy/Sell).</summary>
    public long QuantityE4 { get; set; }

    /// <summary>Price per unit × 10,000 rupees, informational (the amount is authoritative).</summary>
    public long? PriceE4 { get; set; }

    /// <summary>Gross trade value (Buy/Sell) or gross dividend, in paise.</summary>
    public long AmountMinor { get; set; }

    /// <summary>Brokerage, STT, exchange and SEBI fees, GST and stamp duty (Buy/Sell) or tax deducted (Dividend), in paise.</summary>
    public long ChargesMinor { get; set; }

    /// <summary>Split: <c>RatioOld</c> units become <c>RatioNew</c> units. Bonus: <c>RatioNew</c> new units for every <c>RatioOld</c> held.</summary>
    public int? RatioNew { get; set; }

    public int? RatioOld { get; set; }

    /// <summary>FinTrack account debited (Buy) or credited (Sell, Dividend). Null = cash side not tracked in FinTrack.</summary>
    public Guid? CashAccountId { get; set; }

    public Guid? SipPlanId { get; set; }

    /// <summary>Broker order / contract note / statement reference – used to detect duplicate imports.</summary>
    public string? ExternalRef { get; set; }

    public RecordSource Source { get; set; }

    /// <summary>Why this was bought (goal, thesis, emergency reserve…).</summary>
    public string? Purpose { get; set; }

    public string? Notes { get; set; }
}

/// <summary>How a price was obtained. Nav = published end-of-day mutual fund NAV.</summary>
public enum PriceBasis { RealTime, Delayed, EndOfDay, Nav, Manual }

/// <summary>A price observation (latest quotes, history and NAV history). Every point keeps its source, market date and retrieval time.</summary>
public sealed class PricePoint : UserOwnedEntity
{
    public Guid InstrumentId { get; set; }

    /// <summary>Market date the price applies to (NAV date, trading day).</summary>
    public DateOnly PriceDate { get; set; }

    public long PriceE4 { get; set; }

    public PriceBasis Basis { get; set; }

    /// <summary>Provider id: "manual", "amfi", "groww"…</summary>
    public string Source { get; set; } = "manual";

    public DateTime RetrievedAtUtc { get; set; }
}

public enum SipFrequency { Monthly, Weekly, Quarterly }

public enum SipStatus { Active, Paused, Cancelled, Completed }

/// <summary>A systematic investment plan. Instalments are recorded as Buy transactions with <c>SipPlanId</c>.</summary>
public sealed class SipPlan : UserOwnedEntity
{
    public Guid InvestmentAccountId { get; set; }

    public Guid InstrumentId { get; set; }

    public long AmountMinor { get; set; }

    public SipFrequency Frequency { get; set; }

    /// <summary>Monthly / quarterly instalment day (1–28).</summary>
    public int DayOfMonth { get; set; } = 1;

    public DateOnly StartDate { get; set; }

    public DateOnly? EndDate { get; set; }

    public SipStatus Status { get; set; }

    /// <summary>Annual step-up in basis points (10 % = 1000), applied every 12 instalment months.</summary>
    public int StepUpBps { get; set; }

    public Guid? CashAccountId { get; set; }

    public Guid? SavingsGoalId { get; set; }

    public string? Notes { get; set; }
}

public enum RiskTolerance { Conservative, Moderate, Aggressive }

/// <summary>Personal investment preferences and exposure limits (one per user).</summary>
public sealed class InvestmentProfile : UserOwnedEntity
{
    public RiskTolerance RiskTolerance { get; set; } = RiskTolerance.Moderate;

    public int HorizonMonths { get; set; } = 60;

    /// <summary>Alert when one holding exceeds this share of the portfolio (bps, 2000 = 20 %).</summary>
    public int MaxPositionBps { get; set; } = 2000;

    /// <summary>Alert when one sector exceeds this share of the portfolio.</summary>
    public int MaxSectorBps { get; set; } = 3500;

    /// <summary>Months of essential expenses kept outside investments.</summary>
    public int EmergencyFundMonths { get; set; } = 6;

    public string? PreferredSectors { get; set; }

    public string? Notes { get; set; }
}

/// <summary>A named list of instruments being researched or followed (no holdings needed).</summary>
public sealed class Watchlist : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Notes { get; set; }

    public double SortOrder { get; set; }
}

public sealed class WatchlistItem : UserOwnedEntity
{
    public Guid WatchlistId { get; set; }

    public Guid InstrumentId { get; set; }

    /// <summary>Why it is on the list / what would make it interesting.</summary>
    public string? Note { get; set; }

    public DateOnly AddedOn { get; set; }

    /// <summary>Latest recorded price when added (for "since added"); null when none was recorded.</summary>
    public long? AddedPriceE4 { get; set; }
}

public enum PriceAlertKind { AtOrAbove, AtOrBelow, EntersRange, MovesBy }

/// <summary>
/// A price alert. It fires when a price recorded after the alert was created makes the condition become true (a crossing), so the same
/// condition never notifies twice for the same price. Delivered as a local notification after sync.
/// </summary>
public sealed class PriceAlert : UserOwnedEntity
{
    public Guid InstrumentId { get; set; }

    public PriceAlertKind Kind { get; set; }

    /// <summary>AtOrAbove / AtOrBelow: the price (× 10,000).</summary>
    public long? ThresholdE4 { get; set; }

    /// <summary>EntersRange: the user's own research entry range (× 10,000).</summary>
    public long? RangeLowE4 { get; set; }

    public long? RangeHighE4 { get; set; }

    /// <summary>MovesBy: move between two consecutive recorded prices, in basis points (500 = 5 %).</summary>
    public int? MoveBps { get; set; }

    public bool IsActive { get; set; } = true;

    public string? Note { get; set; }
}

public enum ResearchDecision { Researching, Watching, Invested, Rejected, Exited }

/// <summary>
/// An investment research journal entry: the thesis and what it rests on, written before deciding, so expectations can later be compared
/// with what actually happened. Changes to the thesis are versioned (<see cref="ResearchNoteRevision"/>).
/// </summary>
public sealed class ResearchNote : UserOwnedEntity
{
    public Guid InstrumentId { get; set; }

    public string? Title { get; set; }

    public string Thesis { get; set; } = string.Empty;

    public DateOnly ResearchDate { get; set; }

    /// <summary>Figures the thesis relies on, with their source and date (the user's notes – nothing is filled in automatically).</summary>
    public string? SupportingData { get; set; }

    public string? ExpectedDevelopments { get; set; }

    public string? Risks { get; set; }

    public string? ValuationAssumptions { get; set; }

    public int? PlannedHorizonMonths { get; set; }

    /// <summary>Conditions that would invalidate the thesis.</summary>
    public string? ReconsiderIf { get; set; }

    public ResearchDecision Decision { get; set; }

    public DateOnly? DecisionDate { get; set; }

    /// <summary>Latest recorded price when the note was written (snapshot for "then vs now"), with its market date.</summary>
    public long? PriceAtResearchE4 { get; set; }

    public DateOnly? PriceAtResearchDate { get; set; }

    public DateOnly? NextReviewOn { get; set; }

    public DateOnly? LastReviewedOn { get; set; }

    /// <summary>What actually happened so far (filled in at reviews).</summary>
    public string? ReviewNotes { get; set; }
}

/// <summary>The previous version of a journal entry's thesis fields, kept whenever one of them changes.</summary>
public sealed class ResearchNoteRevision : UserOwnedEntity
{
    public Guid ResearchNoteId { get; set; }

    public DateTime CapturedAtUtc { get; set; }

    public string Thesis { get; set; } = string.Empty;

    public string? ExpectedDevelopments { get; set; }

    public string? Risks { get; set; }

    public string? ValuationAssumptions { get; set; }

    public string? ReconsiderIf { get; set; }

    public ResearchDecision Decision { get; set; }
}

public enum PaperTradeSide
{
    Buy,
    Sell,
}

/// <summary>A practice portfolio for testing your own ideas with notional cash. Never mirrored into FinTrack, net worth or the real portfolio.</summary>
public sealed class PaperPortfolio : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    /// <summary>Notional cash at the start; fixed once trades exist.</summary>
    public long StartingCashMinor { get; set; }

    public DateOnly StartDate { get; set; }

    /// <summary>The idea being tested, in the user's own words.</summary>
    public string? Strategy { get; set; }

    public string? Notes { get; set; }

    public bool IsClosed { get; set; }
}

/// <summary>A notional trade. Price, size and date are fixed at entry so results cannot be improved with hindsight.</summary>
public sealed class PaperTrade : UserOwnedEntity
{
    public Guid PaperPortfolioId { get; set; }

    public Guid InstrumentId { get; set; }

    public PaperTradeSide Side { get; set; }

    public DateOnly TradeDate { get; set; }

    public long QuantityE4 { get; set; }

    /// <summary>Price used at entry (₹ × 10⁴).</summary>
    public long PriceE4 { get; set; }

    public long ChargesMinor { get; set; }

    /// <summary>Market date of the recorded price used; null when the user typed the price.</summary>
    public DateOnly? PriceDate { get; set; }

    public string? Rationale { get; set; }
}
