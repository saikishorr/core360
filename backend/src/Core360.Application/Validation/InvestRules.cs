using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

// Invest360 business rules. Ownership of every referenced record (account, instrument, cash account, SIP) is checked
// by EntityWriteService for all foreign keys; these validators add the investment-specific rules.

public sealed class InvestmentAccountValidator : IEntityValidator<InvestmentAccount>
{
    public Task ValidateAsync(InvestmentAccount e, InvestmentAccount? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "An investment account needs a name.");
        ctx.Errors.When(e.ReferenceLast4 is { } r && (r.Length is < 1 or > 4 || !r.All(char.IsAsciiLetterOrDigit)), nameof(e.ReferenceLast4),
            "Store at most the last 4 characters of a client code or folio number.");
        return Task.CompletedTask;
    }
}

public sealed class InstrumentValidator : IEntityValidator<Instrument>
{
    public async Task ValidateAsync(Instrument e, Instrument? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        e.Isin = string.IsNullOrWhiteSpace(e.Isin) ? null : e.Isin.Trim().ToUpperInvariant();
        e.Symbol = string.IsNullOrWhiteSpace(e.Symbol) ? null : e.Symbol.Trim().ToUpperInvariant();
        e.SchemeCode = string.IsNullOrWhiteSpace(e.SchemeCode) ? null : e.SchemeCode.Trim();
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "An instrument needs a name.");
        err.When(e.Isin is not null && !InvestMath.IsValidIsin(e.Isin), nameof(e.Isin), "Not a valid ISIN (12 characters with a valid check digit, e.g. INE009A01021).");
        err.When(e.SchemeCode is not null && (e.SchemeCode.Length > 10 || !e.SchemeCode.All(char.IsAsciiDigit)), nameof(e.SchemeCode), "The AMFI scheme code is numeric (e.g. 120503).");
        err.When(e.SchemeCode is not null && e.AssetClass != AssetClass.MutualFund, nameof(e.SchemeCode), "Only mutual fund schemes have an AMFI scheme code.");
        err.When(e.Exchange != ListingExchange.None && e.Symbol is null, nameof(e.Symbol), "Enter the trading symbol for a listed instrument.");
        err.When(e.ExpenseRatioBps is < 0 or > 1000, nameof(e.ExpenseRatioBps), "Expense ratio must be between 0 and 10 %.");

        var others = ctx.Db.Set<Instrument>().AsNoTracking().Where(i => i.Id != e.Id && !i.IsDeleted);
        if (e.Isin is { } isin)
        {
            err.When(await others.AnyAsync(i => i.Isin == isin, ct), nameof(e.Isin), "An instrument with this ISIN already exists.");
        }

        if (e.Symbol is { } symbol && e.Exchange != ListingExchange.None)
        {
            var exchange = e.Exchange;
            err.When(await others.AnyAsync(i => i.Exchange == exchange && i.Symbol == symbol, ct), nameof(e.Symbol), "This symbol already exists on that exchange.");
        }

        if (e.SchemeCode is { } code)
        {
            err.When(await others.AnyAsync(i => i.SchemeCode == code, ct), nameof(e.SchemeCode), "A scheme with this AMFI code already exists.");
        }
    }
}

public sealed class InvestmentTransactionValidator : IEntityValidator<InvestmentTransaction>
{
    public const long MaxAmountMinor = TransactionValidator.MaxAmountMinor;

    public const long MaxQuantityE4 = 1_000_000_000_000_0; // 1 billion units

    public async Task ValidateAsync(InvestmentTransaction e, InvestmentTransaction? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.TradeDate == default, nameof(e.TradeDate), "Trade date is required.");
        err.When(e.TradeDate > DateOnly.FromDateTime(ctx.NowUtc).AddDays(1), nameof(e.TradeDate), "The trade date cannot be in the future.");
        err.When(e.AmountMinor is < 0 or > MaxAmountMinor, nameof(e.AmountMinor), "Amount is out of range.");
        err.When(e.ChargesMinor < 0, nameof(e.ChargesMinor), "Charges cannot be negative.");
        err.When(e.QuantityE4 is < 0 or > MaxQuantityE4, nameof(e.QuantityE4), "Quantity is out of range.");
        err.When(e.PriceE4 is <= 0, nameof(e.PriceE4), "Price must be positive.");

        switch (e.TxType)
        {
            case InvestmentTxType.Buy or InvestmentTxType.Sell:
                err.When(e.QuantityE4 <= 0, nameof(e.QuantityE4), "Quantity must be positive.");
                err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be positive.");
                err.When(e.TxType == InvestmentTxType.Sell && e.ChargesMinor > e.AmountMinor, nameof(e.ChargesMinor), "Charges cannot exceed the sale value.");
                err.When(e.RatioNew is not null || e.RatioOld is not null, nameof(e.RatioNew), "Only splits and bonus issues have a ratio.");
                if (e.PriceE4 is { } price && e.QuantityE4 > 0 && e.AmountMinor > 0)
                {
                    // The amount is authoritative; a price that does not match it within 0.5 % (or ₹1) is almost always a typo.
                    var implied = InvestMath.TradeValueMinor(e.QuantityE4, price);
                    var tolerance = Math.Max(100, e.AmountMinor / 200);
                    err.When(Math.Abs(implied - e.AmountMinor) > tolerance, nameof(e.PriceE4), "Quantity × price does not match the amount.");
                }

                break;
            case InvestmentTxType.Dividend:
                err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Dividend amount must be positive.");
                err.When(e.ChargesMinor > e.AmountMinor, nameof(e.ChargesMinor), "Tax deducted cannot exceed the dividend.");
                err.When(e.QuantityE4 != 0 || e.RatioNew is not null || e.RatioOld is not null, nameof(e.QuantityE4), "A dividend has an amount only.");
                break;
            default: // Split, Bonus
                err.When(e.RatioNew is not (>= 1 and <= 1000) || e.RatioOld is not (>= 1 and <= 1000), nameof(e.RatioNew), "Enter both ratio parts (1–1000).");
                err.When(e.TxType == InvestmentTxType.Split && e.RatioNew == e.RatioOld, nameof(e.RatioNew), "A 1:1 split changes nothing.");
                err.When(e.AmountMinor != 0 || e.ChargesMinor != 0 || e.QuantityE4 != 0 || e.CashAccountId is not null, nameof(e.AmountMinor), "Corporate actions carry a ratio only (no amount, quantity or cash).");
                break;
        }

        err.When(e.SipPlanId is not null && e.TxType != InvestmentTxType.Buy, nameof(e.SipPlanId), "Only purchases can be SIP instalments.");
        if (e.SipPlanId is { } sipId)
        {
            var sip = await ctx.Db.Set<SipPlan>().AsNoTracking().FirstOrDefaultAsync(s => s.Id == sipId && !s.IsDeleted, ct);
            err.When(sip is not null && (sip.InstrumentId != e.InstrumentId || sip.InvestmentAccountId != e.InvestmentAccountId), nameof(e.SipPlanId), "The SIP is for another scheme or account.");
        }

        if (e.CashAccountId is { } cashId)
        {
            var currency = await ctx.Db.Set<FinancialAccount>().AsNoTracking().Where(a => a.Id == cashId && !a.IsDeleted).Select(a => a.Currency).FirstOrDefaultAsync(ct);
            err.When(currency is not null && currency != Money.DefaultCurrency, nameof(e.CashAccountId), "Investments are tracked in INR – choose an INR account.");
        }

        if (e.ExternalRef is { Length: > 0 } reference)
        {
            var duplicate = await ctx.Db.Set<InvestmentTransaction>().AsNoTracking()
                .AnyAsync(t => t.Id != e.Id && !t.IsDeleted && t.InvestmentAccountId == e.InvestmentAccountId && t.ExternalRef == reference, ct);
            err.When(duplicate, nameof(e.ExternalRef), "A transaction with this reference was already recorded (duplicate import?).");
        }

        if (err.HasErrors)
        {
            return;
        }

        // Replay the whole position: a new or back-dated sell must never leave any sale uncovered.
        var history = await ctx.Db.Set<InvestmentTransaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.InvestmentAccountId == e.InvestmentAccountId && t.InstrumentId == e.InstrumentId && t.Id != e.Id).ToListAsync(ct);
        err.When(InvestMath.Oversells(history, e), nameof(e.QuantityE4), "This would sell more units than are held at that date.");
        if (previous is not null && (previous.InvestmentAccountId != e.InvestmentAccountId || previous.InstrumentId != e.InstrumentId))
        {
            var old = await ctx.Db.Set<InvestmentTransaction>().AsNoTracking()
                .Where(t => !t.IsDeleted && t.InvestmentAccountId == previous.InvestmentAccountId && t.InstrumentId == previous.InstrumentId && t.Id != e.Id).ToListAsync(ct);
            err.When(InvestMath.Oversells(old, new InvestmentTransaction { Id = e.Id, IsDeleted = true }), nameof(e.InstrumentId),
                "Moving this transaction would leave sales of the original holding uncovered.");
        }
    }
}

public sealed class PricePointValidator : IEntityValidator<PricePoint>
{
    public async Task ValidateAsync(PricePoint e, PricePoint? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        e.Source = string.IsNullOrWhiteSpace(e.Source) ? "manual" : e.Source.Trim().ToLowerInvariant();
        err.When(e.PriceE4 <= 0 || e.PriceE4 > 10_000_000_000_000, nameof(e.PriceE4), "Price must be positive.");
        err.When(e.PriceDate == default || e.PriceDate > DateOnly.FromDateTime(ctx.NowUtc).AddDays(1), nameof(e.PriceDate), "The price date cannot be in the future.");
        // Provider prices (AMFI, brokers) are written by the server only, so a client can never label its own number as provider data.
        err.When(e.Source is not ("manual" or "import"), nameof(e.Source), "Prices you record are manual or imported; provider prices come from the server.");
        err.When(e.Basis is not PriceBasis.Manual, nameof(e.Basis), "Prices you enter are recorded as manual prices.");
        if (e.RetrievedAtUtc == default)
        {
            e.RetrievedAtUtc = ctx.NowUtc;
        }

        var duplicate = await ctx.Db.Set<PricePoint>().AsNoTracking()
            .AnyAsync(p => p.Id != e.Id && !p.IsDeleted && p.InstrumentId == e.InstrumentId && p.PriceDate == e.PriceDate && p.Source == e.Source, ct);
        err.When(duplicate, nameof(e.PriceDate), "A price from this source already exists for that date – edit it instead.");
    }
}

public sealed class SipPlanValidator : IEntityValidator<SipPlan>
{
    public Task ValidateAsync(SipPlan e, SipPlan? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.AmountMinor is <= 0 or > InvestmentTransactionValidator.MaxAmountMinor, nameof(e.AmountMinor), "SIP amount must be positive.");
        err.When(e.DayOfMonth is < 1 or > 28, nameof(e.DayOfMonth), "Choose an instalment day between 1 and 28.");
        err.When(e.StartDate == default, nameof(e.StartDate), "Start date is required.");
        err.When(e.EndDate is { } end && end < e.StartDate, nameof(e.EndDate), "End date must be after the start date.");
        err.When(e.StepUpBps is < 0 or > 10_000, nameof(e.StepUpBps), "Annual step-up must be between 0 and 100 %.");
        return Task.CompletedTask;
    }
}

public sealed class InvestmentProfileValidator : IEntityValidator<InvestmentProfile>
{
    public async Task ValidateAsync(InvestmentProfile e, InvestmentProfile? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.HorizonMonths is < 1 or > 600, nameof(e.HorizonMonths), "Horizon must be 1–600 months.");
        err.When(e.MaxPositionBps is < 100 or > 10_000, nameof(e.MaxPositionBps), "Position limit must be 1–100 %.");
        err.When(e.MaxSectorBps is < 100 or > 10_000, nameof(e.MaxSectorBps), "Sector limit must be 1–100 %.");
        err.When(e.EmergencyFundMonths is < 0 or > 36, nameof(e.EmergencyFundMonths), "Emergency fund must be 0–36 months.");
        err.When(await ctx.Db.Set<InvestmentProfile>().AsNoTracking().AnyAsync(p => p.Id != e.Id && !p.IsDeleted, ct), nameof(e.Id), "You already have an investment profile – edit it instead.");
    }
}

/// <summary>
/// Mirrors the cash side of an investment transaction into FinTrack exactly once (deterministic id): purchases debit and sales credit the
/// cash account as <see cref="TransactionType.Investment"/> movements (never expense or income); dividends credit it as income.
/// Edits update the mirror, deletes or removing the cash account remove it. REST only – sync clients run
/// <c>syncInvestmentCash</c> in <c>local_hooks.dart</c> with the same id.
/// </summary>
public sealed class InvestmentCashHook : IEntityWriteHook<InvestmentTransaction>
{
    public async Task OnWritingAsync(InvestmentTransaction e, InvestmentTransaction? previous, WriteContext ctx, CancellationToken ct)
    {
        var txId = InvestMath.CashTransactionId(e.Id);
        var existing = await ctx.Db.Set<Transaction>().FirstOrDefaultAsync(t => t.Id == txId, ct);
        var wanted = await DesiredAsync(e, ctx, ct);
        if (wanted is null)
        {
            if (existing is { IsDeleted: false })
            {
                existing.IsDeleted = true;
                existing.DeletedAtUtc = ctx.NowUtc;
                Touch(existing, ctx);
            }

            return;
        }

        if (existing is null)
        {
            wanted.Id = txId;
            ctx.SideEffects.Add(wanted);
            return;
        }

        if (existing.IsDeleted || existing.AmountMinor != wanted.AmountMinor || existing.AccountId != wanted.AccountId || existing.TransactionType != wanted.TransactionType
            || existing.OccurredAtUtc != wanted.OccurredAtUtc || existing.Notes != wanted.Notes)
        {
            existing.IsDeleted = false;
            existing.DeletedAtUtc = null;
            existing.TransactionType = wanted.TransactionType;
            existing.AmountMinor = wanted.AmountMinor;
            existing.AccountId = wanted.AccountId;
            existing.OccurredAtUtc = wanted.OccurredAtUtc;
            existing.Merchant = wanted.Merchant;
            existing.Notes = wanted.Notes;
            Touch(existing, ctx);
        }
    }

    private static async Task<Transaction?> DesiredAsync(InvestmentTransaction e, WriteContext ctx, CancellationToken ct)
    {
        if (e.IsDeleted || e.CashAccountId is not { } cash) return null;
        var (type, amount) = InvestCashFlow.Of(e.TxType, e.AmountMinor, e.ChargesMinor);
        if (type is null || amount == 0) return null;
        var name = await ctx.Db.Set<Instrument>().AsNoTracking().Where(i => i.Id == e.InstrumentId).Select(i => i.Name).FirstOrDefaultAsync(ct) ?? "Investment";
        return new Transaction
        {
            TransactionType = type.Value,
            Status = TransactionStatus.Cleared,
            AmountMinor = amount,
            Currency = Money.DefaultCurrency,
            AccountId = cash,
            Merchant = name,
            OccurredAtUtc = e.TradeDate.ToDateTime(new TimeOnly(12, 0), DateTimeKind.Utc),
            Notes = InvestCashFlow.Note(e.TxType, name),
            SourceType = nameof(InvestmentTransaction),
            SourceId = e.Id,
        };
    }

    private static void Touch(Transaction t, WriteContext ctx)
    {
        t.Version++;
        t.UpdatedAtUtc = ctx.NowUtc;
        ctx.Db.SyncChanges.Add(new Core360.Domain.Platform.SyncChange { UserId = ctx.UserId, EntityType = nameof(Transaction), EntityId = t.Id, Version = t.Version, IsDeleted = t.IsDeleted, ChangedAtUtc = ctx.NowUtc });
    }
}

public sealed class WatchlistValidator : IEntityValidator<Watchlist>
{
    public Task ValidateAsync(Watchlist e, Watchlist? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A watchlist needs a name.");
        return Task.CompletedTask;
    }
}

public sealed class WatchlistItemValidator : IEntityValidator<WatchlistItem>
{
    public async Task ValidateAsync(WatchlistItem e, WatchlistItem? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AddedOn == default, nameof(e.AddedOn), "The date added is required.");
        ctx.Errors.When(e.AddedPriceE4 is <= 0, nameof(e.AddedPriceE4), "Price must be positive.");
        var duplicate = await ctx.Db.Set<WatchlistItem>().AsNoTracking()
            .AnyAsync(i => i.Id != e.Id && !i.IsDeleted && i.WatchlistId == e.WatchlistId && i.InstrumentId == e.InstrumentId, ct);
        ctx.Errors.When(duplicate, nameof(e.InstrumentId), "This instrument is already on the watchlist.");
    }
}

public sealed class PriceAlertValidator : IEntityValidator<PriceAlert>
{
    public const long MaxPriceE4 = 10_000_000_000_000;

    public Task ValidateAsync(PriceAlert e, PriceAlert? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        switch (e.Kind)
        {
            case PriceAlertKind.AtOrAbove or PriceAlertKind.AtOrBelow:
                err.When(e.ThresholdE4 is not (> 0 and <= MaxPriceE4), nameof(e.ThresholdE4), "Enter the alert price.");
                break;
            case PriceAlertKind.EntersRange:
                err.When(e.RangeLowE4 is not (> 0 and <= MaxPriceE4) || e.RangeHighE4 is not (> 0 and <= MaxPriceE4), nameof(e.RangeLowE4), "Enter both ends of the range.");
                err.When(e.RangeLowE4 > e.RangeHighE4, nameof(e.RangeHighE4), "The upper end must not be below the lower end.");
                break;
            case PriceAlertKind.MovesBy:
                err.When(e.MoveBps is not (>= 10 and <= 10_000), nameof(e.MoveBps), "Enter a move between 0.1 % and 100 %.");
                break;
        }

        // Keep only the fields of the chosen kind so a stale value can never trigger.
        if (e.Kind is not (PriceAlertKind.AtOrAbove or PriceAlertKind.AtOrBelow)) e.ThresholdE4 = null;
        if (e.Kind != PriceAlertKind.EntersRange) (e.RangeLowE4, e.RangeHighE4) = (null, null);
        if (e.Kind != PriceAlertKind.MovesBy) e.MoveBps = null;
        return Task.CompletedTask;
    }
}

public sealed class ResearchNoteValidator : IEntityValidator<ResearchNote>
{
    public Task ValidateAsync(ResearchNote e, ResearchNote? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.Thesis), nameof(e.Thesis), "Write the investment thesis.");
        err.When(e.ResearchDate == default || e.ResearchDate > DateOnly.FromDateTime(ctx.NowUtc).AddDays(1), nameof(e.ResearchDate), "The research date cannot be in the future.");
        err.When(e.PlannedHorizonMonths is < 1 or > 600, nameof(e.PlannedHorizonMonths), "Planned duration must be 1–600 months.");
        err.When(e.NextReviewOn is { } r && r < e.ResearchDate, nameof(e.NextReviewOn), "The review date must be on or after the research date.");
        err.When(e.PriceAtResearchE4 is <= 0, nameof(e.PriceAtResearchE4), "Price must be positive.");
        err.When(e.DecisionDate is { } d && d < e.ResearchDate, nameof(e.DecisionDate), "The decision date must be on or after the research date.");
        return Task.CompletedTask;
    }
}

/// <summary>Keeps the previous thesis whenever a thesis field changes (REST; sync clients do the same in <c>local_hooks.dart</c>).</summary>
public sealed class ResearchNoteRevisionHook : IEntityWriteHook<ResearchNote>
{
    public Task OnWritingAsync(ResearchNote e, ResearchNote? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is not null && !e.IsDeleted && JournalMath.ThesisChanged(previous, e))
        {
            ctx.SideEffects.Add(new ResearchNoteRevision
            {
                ResearchNoteId = e.Id, CapturedAtUtc = ctx.NowUtc, Thesis = previous.Thesis, ExpectedDevelopments = previous.ExpectedDevelopments, Risks = previous.Risks,
                ValuationAssumptions = previous.ValuationAssumptions, ReconsiderIf = previous.ReconsiderIf, Decision = previous.Decision,
            });
        }

        return Task.CompletedTask;
    }
}

public sealed class PaperPortfolioValidator : IEntityValidator<PaperPortfolio>
{
    public const long MaxCashMinor = 1_000_000_000_000; // ₹1,000 crore

    public async Task ValidateAsync(PaperPortfolio e, PaperPortfolio? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A paper portfolio needs a name.");
        err.When(e.StartingCashMinor is < 100 or > MaxCashMinor, nameof(e.StartingCashMinor), "Starting cash must be between ₹1 and ₹1,000 crore.");
        err.When(e.StartDate == default || e.StartDate > DateOnly.FromDateTime(ctx.NowUtc).AddDays(1), nameof(e.StartDate), "The start date cannot be in the future.");
        if (previous is not null && !e.IsDeleted && (previous.StartingCashMinor != e.StartingCashMinor || previous.StartDate != e.StartDate))
        {
            var hasTrades = await ctx.Db.Set<PaperTrade>().AsNoTracking().AnyAsync(t => t.PaperPortfolioId == e.Id && !t.IsDeleted, ct);
            err.When(hasTrades, nameof(e.StartingCashMinor), "Starting cash and start date are fixed once the portfolio has trades.");
        }
    }
}

/// <summary>
/// Paper trades are entered at the price of the day and cannot be backdated by more than a week (offline devices sync late) or edited afterwards –
/// otherwise hindsight would flatter the results. Only the rationale can change.
/// </summary>
public sealed class PaperTradeValidator : IEntityValidator<PaperTrade>
{
    public const int MaxBackdateDays = 7;

    public async Task ValidateAsync(PaperTrade e, PaperTrade? previous, WriteContext ctx, CancellationToken ct)
    {
        if (e.IsDeleted) return;
        var err = ctx.Errors;
        err.When(e.QuantityE4 is <= 0 or > 1_000_000_000_000, nameof(e.QuantityE4), "Enter the number of units.");
        err.When(e.PriceE4 is <= 0 or > PriceAlertValidator.MaxPriceE4, nameof(e.PriceE4), "Enter the price.");
        err.When(e.ChargesMinor is < 0 or > PaperPortfolioValidator.MaxCashMinor, nameof(e.ChargesMinor), "Charges cannot be negative.");
        err.When(e.PriceDate is { } pd && (pd > e.TradeDate || pd < e.TradeDate.AddDays(-10)), nameof(e.PriceDate), "The recorded price must be from the 10 days before the trade.");
        if (previous is null)
        {
            var today = DateOnly.FromDateTime(ctx.NowUtc);
            err.When(e.TradeDate > today.AddDays(1) || e.TradeDate < today.AddDays(-MaxBackdateDays), nameof(e.TradeDate), "Paper trades use the day you enter them – backdating would let hindsight in.");
        }
        else
        {
            err.When(previous.PaperPortfolioId != e.PaperPortfolioId || previous.InstrumentId != e.InstrumentId || previous.Side != e.Side || previous.TradeDate != e.TradeDate
                || previous.QuantityE4 != e.QuantityE4 || previous.PriceE4 != e.PriceE4 || previous.ChargesMinor != e.ChargesMinor || previous.PriceDate != e.PriceDate,
                nameof(e.PriceE4), "A paper trade keeps its original price, size and date. Delete it and enter a new one instead.");
        }

        if (err.HasErrors) return;
        var portfolio = await ctx.Db.Set<PaperPortfolio>().AsNoTracking().FirstOrDefaultAsync(p => p.Id == e.PaperPortfolioId && !p.IsDeleted, ct);
        if (portfolio is null) return; // the generic ownership check reports a missing parent
        err.When(previous is null && portfolio.IsClosed, nameof(e.PaperPortfolioId), "This paper portfolio is closed.");
        err.When(e.TradeDate < portfolio.StartDate, nameof(e.TradeDate), "The trade is before the portfolio's start date.");
        var others = await ctx.Db.Set<PaperTrade>().AsNoTracking().Where(t => t.PaperPortfolioId == e.PaperPortfolioId && t.Id != e.Id && !t.IsDeleted).ToListAsync(ct);
        var mine = others.Where(t => t.InstrumentId == e.InstrumentId).Select(PaperMath.ToTransaction).ToList();
        err.When(InvestMath.Oversells(mine, PaperMath.ToTransaction(e)), nameof(e.QuantityE4), "This would sell more units than the paper portfolio holds.");
        err.When(PaperMath.CashIssues(portfolio.StartingCashMinor, [.. others, e]).Count > 0, nameof(e.QuantityE4), "Not enough notional cash for this purchase.");
    }
}
