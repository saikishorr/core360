using System.Globalization;
using Core360.Domain.FinTrack;

namespace Core360.Domain.Common;

/// <summary>An open FIFO lot: what is still held from one acquisition and what it cost (paise, charges included).</summary>
public sealed record InvestLot(DateOnly Acquired, long QuantityE4, long CostMinor);

/// <param name="InvestedMinor">All money ever put in (buy amounts + buy charges).</param>
/// <param name="CostMinor">Cost basis of what is still held (FIFO).</param>
/// <param name="RealizedMinor">Net sale proceeds minus the FIFO cost of the units sold.</param>
/// <param name="DividendsMinor">Dividends received, net of tax deducted.</param>
/// <param name="Issues">Data problems found while replaying (e.g. selling more than held) – the position needs review.</param>
public sealed record PositionResult(
    long QuantityE4,
    long CostMinor,
    long InvestedMinor,
    long ProceedsMinor,
    long RealizedMinor,
    long DividendsMinor,
    long ChargesMinor,
    IReadOnlyList<InvestLot> Lots,
    IReadOnlyList<string> Issues)
{
    /// <summary>Average cost per unit × 10,000 rupees of what is still held; null when nothing is held.</summary>
    public long? AverageCostE4 => QuantityE4 <= 0 ? null : InvestMath.DivRound((Int128)CostMinor * 1_000_000, QuantityE4);
}

public enum PriceFreshness { Current, Stale, Outdated, Unavailable }

public sealed record CashFlow(DateOnly Date, long AmountMinor);

/// <param name="InvestedMinor">Instalments paid (principal only).</param>
/// <param name="ValueMinor">Estimated value at the end under the assumed return.</param>
/// <param name="RealValueMinor">The same value in today's money (deflated by the assumed inflation).</param>
public sealed record SipProjection(long InvestedMinor, long ValueMinor, long GainMinor, long RealValueMinor, long FinalInstalmentMinor);

public enum InstalmentState { Recorded, Due, NotRecorded, Upcoming }

public sealed record SipInstalment(DateOnly DueDate, InstalmentState State, Guid? TransactionId);

/// <summary>
/// The FinTrack side of an investment transaction. Buying moves cash into holdings (negative Investment movement), selling moves it back
/// (positive, net of charges); a dividend is real income (net of tax deducted). Corporate actions move no cash.
/// </summary>
public static class InvestCashFlow
{
    public static (TransactionType? Type, long AmountMinor) Of(InvestmentTxType type, long amountMinor, long chargesMinor) => type switch
    {
        InvestmentTxType.Buy => (TransactionType.Investment, -(amountMinor + chargesMinor)),
        InvestmentTxType.Sell => (TransactionType.Investment, amountMinor - chargesMinor),
        InvestmentTxType.Dividend => (TransactionType.Income, amountMinor - chargesMinor),
        _ => (null, 0),
    };

    public static string Note(InvestmentTxType type, string instrument) => type switch
    {
        InvestmentTxType.Buy => $"Invest360: bought {instrument}",
        InvestmentTxType.Sell => $"Invest360: sold {instrument}",
        _ => $"Invest360: dividend from {instrument}",
    };
}

/// <summary>
/// Invest360 maths in scaled integers. Mirrors <c>mobile/lib/core/domain/invest.dart</c> – keep the test vectors identical
/// (backend/tests/Core360.UnitTests/InvestMathTests.cs ↔ mobile/test/invest_test.dart).
/// </summary>
public static class InvestMath
{
    public const long UnitScale = 10_000;

    /// <summary>a / b rounded half away from zero (b &gt; 0).</summary>
    public static long DivRound(Int128 a, long b)
    {
        if (b <= 0) throw new ArgumentOutOfRangeException(nameof(b));
        var q = Int128.Abs(a) * 2 + b;
        var r = q / (2 * (Int128)b);
        return (long)(a < 0 ? -r : r);
    }

    /// <summary>Quantity (E4) × price (E4) in paise, rounded half away from zero.</summary>
    public static long TradeValueMinor(long quantityE4, long priceE4) => DivRound((Int128)quantityE4 * priceE4, 1_000_000);

    /// <summary>Order in which same-day events are replayed: corporate actions take effect before trades of that day.</summary>
    public static int Rank(InvestmentTxType t) => t switch
    {
        InvestmentTxType.Split => 0,
        InvestmentTxType.Bonus => 1,
        InvestmentTxType.Buy => 2,
        InvestmentTxType.Sell => 3,
        _ => 4,
    };

    public static IEnumerable<InvestmentTransaction> Ordered(IEnumerable<InvestmentTransaction> txs) =>
        txs.Where(t => !t.IsDeleted).OrderBy(t => t.TradeDate).ThenBy(t => Rank(t.TxType)).ThenBy(t => t.Id.ToString(), StringComparer.Ordinal);

    /// <summary>Replays one account's transactions in one instrument (FIFO lots; buy charges are part of cost, sell charges reduce proceeds).</summary>
    public static PositionResult Position(IEnumerable<InvestmentTransaction> transactions)
    {
        var lots = new List<(DateOnly Date, long Qty, long Cost)>();
        long invested = 0, proceeds = 0, realized = 0, dividends = 0, charges = 0;
        var issues = new List<string>();
        foreach (var t in Ordered(transactions))
        {
            switch (t.TxType)
            {
                case InvestmentTxType.Buy:
                    lots.Add((t.TradeDate, t.QuantityE4, t.AmountMinor + t.ChargesMinor));
                    invested += t.AmountMinor + t.ChargesMinor;
                    charges += t.ChargesMinor;
                    break;
                case InvestmentTxType.Sell:
                {
                    var net = t.AmountMinor - t.ChargesMinor;
                    proceeds += net;
                    charges += t.ChargesMinor;
                    var remaining = t.QuantityE4;
                    long soldCost = 0;
                    for (var i = 0; i < lots.Count && remaining > 0; i++)
                    {
                        var (date, qty, cost) = lots[i];
                        if (qty <= 0) continue;
                        var take = Math.Min(qty, remaining);
                        var part = take == qty ? cost : DivRound((Int128)cost * take, qty);
                        lots[i] = (date, qty - take, cost - part);
                        soldCost += part;
                        remaining -= take;
                    }

                    if (remaining > 0)
                    {
                        issues.Add($"Sell on {Iso(t.TradeDate)} exceeds the units held by {FormatQuantity(remaining)}.");
                    }

                    realized += net - soldCost;
                    lots.RemoveAll(l => l.Qty <= 0);
                    break;
                }

                case InvestmentTxType.Dividend:
                    dividends += t.AmountMinor - t.ChargesMinor;
                    break;
                case InvestmentTxType.Split when t is { RatioNew: > 0, RatioOld: > 0 }:
                    for (var i = 0; i < lots.Count; i++)
                    {
                        lots[i] = (lots[i].Date, (long)((Int128)lots[i].Qty * t.RatioNew.Value / t.RatioOld.Value), lots[i].Cost);
                    }

                    break;
                case InvestmentTxType.Bonus when t is { RatioNew: > 0, RatioOld: > 0 }:
                {
                    var held = lots.Sum(l => l.Qty);
                    var bonus = (long)((Int128)held * t.RatioNew.Value / t.RatioOld.Value);
                    if (bonus > 0)
                    {
                        lots.Add((t.TradeDate, bonus, 0)); // bonus units are acquired at zero cost on the allotment date
                    }

                    break;
                }

                default:
                    issues.Add($"{t.TxType} on {Iso(t.TradeDate)} has no valid ratio and was ignored.");
                    break;
            }
        }

        return new PositionResult(lots.Sum(l => l.Qty), lots.Sum(l => l.Cost), invested, proceeds, realized, dividends, charges,
            lots.Select(l => new InvestLot(l.Date, l.Qty, l.Cost)).ToList(), issues);
    }

    /// <summary>
    /// True when replaying the position with <paramref name="candidate"/> applied (replacing its previous version, or removed when deleted)
    /// sells more units than are held at any point – including later sells invalidated by a back-dated change.
    /// </summary>
    public static bool Oversells(IEnumerable<InvestmentTransaction> others, InvestmentTransaction candidate)
    {
        var list = others.Where(t => t.Id != candidate.Id).ToList();
        if (!candidate.IsDeleted) list.Add(candidate);
        return Position(list).Issues.Any(i => i.Contains("exceeds the units held", StringComparison.Ordinal));
    }

    /// <summary>
    /// Price age rule: end-of-day prices and NAVs are current for 4 calendar days (weekends and holidays), stale up to 10,
    /// then outdated. Real-time and delayed quotes are current only on their own day.
    /// </summary>
    public static PriceFreshness Freshness(PriceBasis? basis, DateOnly? priceDate, DateOnly today)
    {
        if (basis is null || priceDate is null) return PriceFreshness.Unavailable;
        var age = today.DayNumber - priceDate.Value.DayNumber;
        if (basis is PriceBasis.RealTime or PriceBasis.Delayed)
        {
            return age <= 0 ? PriceFreshness.Current : age <= 4 ? PriceFreshness.Stale : PriceFreshness.Outdated;
        }

        return age <= 4 ? PriceFreshness.Current : age <= 10 ? PriceFreshness.Stale : PriceFreshness.Outdated;
    }

    /// <summary>Gain as basis points of the base (rounded half away from zero); null when the base is not positive.</summary>
    public static long? ReturnBps(long gainMinor, long baseMinor) => baseMinor <= 0 ? null : DivRound((Int128)gainMinor * 10_000, baseMinor);

    /// <summary>Weight of each part in basis points of the total.</summary>
    public static long WeightBps(long partMinor, long totalMinor) => totalMinor <= 0 ? 0 : DivRound((Int128)partMinor * 10_000, totalMinor);

    /// <summary>
    /// Annualised internal rate of return (Excel XIRR convention: actual days / 365). Bisection on [-0.9999, 100] so every
    /// platform finds the same root. Null when the flows do not contain both an outflow and an inflow or have no root there.
    /// </summary>
    public static double? Xirr(IReadOnlyList<CashFlow> flows)
    {
        var list = flows.Where(f => f.AmountMinor != 0).OrderBy(f => f.Date).ToList();
        if (list.Count < 2 || !list.Any(f => f.AmountMinor < 0) || !list.Any(f => f.AmountMinor > 0)) return null;
        var first = list[0].Date.DayNumber;
        double Npv(double rate) => list.Sum(f => f.AmountMinor / Math.Pow(1 + rate, (f.Date.DayNumber - first) / 365.0));
        double lo = -0.9999, hi = 100;
        var fLo = Npv(lo);
        var fHi = Npv(hi);
        if (double.IsNaN(fLo) || double.IsNaN(fHi) || Math.Sign(fLo) == Math.Sign(fHi)) return null;
        for (var i = 0; i < 200 && hi - lo > 1e-12; i++)
        {
            var mid = (lo + hi) / 2;
            var fMid = Npv(mid);
            if (fMid == 0) return mid;
            if (Math.Sign(fMid) == Math.Sign(fLo))
            {
                lo = mid;
                fLo = fMid;
            }
            else
            {
                hi = mid;
            }
        }

        return (lo + hi) / 2;
    }

    /// <summary>Compound annual growth rate between two values; null when either value is not positive or no time passed.</summary>
    public static double? Cagr(long startMinor, long endMinor, DateOnly from, DateOnly to)
    {
        var days = to.DayNumber - from.DayNumber;
        if (startMinor <= 0 || endMinor <= 0 || days <= 0) return null;
        return Math.Pow(endMinor / (double)startMinor, 365.0 / days) - 1;
    }

    /// <summary>
    /// SIP projection: instalments at the start of each month, monthly compounding at annual rate / 12, the instalment stepped up
    /// every 12 months, values rounded to the paisa each month. All rates are assumptions supplied by the user.
    /// </summary>
    public static SipProjection ProjectSip(long monthlyMinor, int months, int annualReturnBps, int stepUpBps, int inflationBps)
    {
        if (monthlyMinor < 0 || months < 0 || months > 600) throw new ArgumentOutOfRangeException(nameof(months));
        var i = annualReturnBps / 10_000.0 / 12;
        double balance = 0;
        long invested = 0, payment = monthlyMinor;
        for (var m = 0; m < months; m++)
        {
            if (m > 0 && m % 12 == 0)
            {
                payment = (long)Math.Round(payment * (1 + stepUpBps / 10_000.0), MidpointRounding.AwayFromZero);
            }

            balance += payment;
            invested += payment;
            balance = Math.Round(balance * (1 + i), MidpointRounding.AwayFromZero);
        }

        var value = (long)balance;
        var real = (long)Math.Round(value / Math.Pow(1 + inflationBps / 10_000.0, months / 12.0), MidpointRounding.AwayFromZero);
        return new SipProjection(invested, value, value - invested, real, months == 0 ? 0 : payment);
    }

    /// <summary>Smallest monthly instalment (whole rupees) whose projected value reaches <paramref name="targetMinor"/>.</summary>
    public static long RequiredMonthlySip(long targetMinor, int months, int annualReturnBps, int stepUpBps)
    {
        if (targetMinor <= 0 || months <= 0) return 0;
        long lo = 0, hi = (targetMinor + 99) / 100; // rupees
        while (lo < hi)
        {
            var mid = (lo + hi) / 2;
            if (ProjectSip(mid * 100, months, annualReturnBps, stepUpBps, 0).ValueMinor >= targetMinor) hi = mid;
            else lo = mid + 1;
        }

        return lo * 100;
    }

    /// <summary>Scheduled instalment dates of a SIP between <paramref name="from"/> and <paramref name="to"/> (inclusive).</summary>
    public static IEnumerable<DateOnly> SipDates(SipFrequency frequency, int dayOfMonth, DateOnly start, DateOnly? end, DateOnly from, DateOnly to)
    {
        var last = end is { } e && e < to ? e : to;
        if (last < start) yield break;
        if (frequency == SipFrequency.Weekly)
        {
            var skip = Math.Max(0, (from.DayNumber - start.DayNumber + 6) / 7);
            for (var d = start.AddDays(skip * 7); d <= last; d = d.AddDays(7))
            {
                if (d >= from) yield return d;
            }

            yield break;
        }

        var step = frequency == SipFrequency.Quarterly ? 3 : 1;
        var day = Math.Clamp(dayOfMonth, 1, 28);
        var first = new DateOnly(start.Year, start.Month, day);
        if (first < start) first = first.AddMonths(step);
        if (from > first)
        {
            var monthsAhead = ((from.Year - first.Year) * 12) + from.Month - first.Month;
            var periods = Math.Max(0, monthsAhead / step - 1);
            first = first.AddMonths(periods * step);
        }

        for (var d = first; d <= last; d = d.AddMonths(step))
        {
            if (d >= from) yield return d;
        }
    }

    /// <summary>Next instalment on or after <paramref name="today"/> for an active plan.</summary>
    public static DateOnly? NextSipDate(SipPlan plan, DateOnly today) =>
        plan.Status != SipStatus.Active ? null : SipDates(plan.Frequency, plan.DayOfMonth, plan.StartDate, plan.EndDate, today, today.AddYears(1)).Cast<DateOnly?>().FirstOrDefault();

    /// <summary>Instalment amount for a due date after the annual step-ups since the start date.</summary>
    public static long SipAmountOn(SipPlan plan, DateOnly due)
    {
        var years = Math.Max(0, ((due.Year - plan.StartDate.Year) * 12 + due.Month - plan.StartDate.Month - (due.Day < plan.StartDate.Day ? 1 : 0)) / 12);
        long amount = plan.AmountMinor;
        for (var y = 0; y < years && y < 50; y++)
        {
            amount = (long)Math.Round(amount * (1 + plan.StepUpBps / 10_000.0), MidpointRounding.AwayFromZero);
        }

        return amount;
    }

    /// <summary>
    /// Matches scheduled instalments in [<paramref name="from"/>, <paramref name="to"/>] with recorded SIP purchases: a purchase counts for the
    /// instalment if it is within 3 days before to 7 days after the due date. Unmatched past instalments are "not recorded" (possibly failed).
    /// </summary>
    public static IReadOnlyList<SipInstalment> Instalments(SipPlan plan, IEnumerable<InvestmentTransaction> purchases, DateOnly from, DateOnly to, DateOnly today)
    {
        var pool = purchases.Where(t => !t.IsDeleted && t.SipPlanId == plan.Id && t.TxType == InvestmentTxType.Buy).OrderBy(t => t.TradeDate).ThenBy(t => t.Id.ToString(), StringComparer.Ordinal).ToList();
        var result = new List<SipInstalment>();
        foreach (var due in SipDates(plan.Frequency, plan.DayOfMonth, plan.StartDate, plan.EndDate, from, to))
        {
            var match = pool.FirstOrDefault(t => t.TradeDate.DayNumber >= due.DayNumber - 3 && t.TradeDate.DayNumber <= due.DayNumber + 7);
            if (match is not null)
            {
                pool.Remove(match);
                result.Add(new SipInstalment(due, InstalmentState.Recorded, match.Id));
            }
            else
            {
                var state = due > today ? InstalmentState.Upcoming : today.DayNumber - due.DayNumber > 7 ? InstalmentState.NotRecorded : InstalmentState.Due;
                result.Add(new SipInstalment(due, state, null));
            }
        }

        return result;
    }

    /// <summary>Monthly-equivalent commitment of an active SIP (weekly × 52 / 12, quarterly / 3).</summary>
    public static long MonthlyCommitment(SipPlan plan) => plan.Status != SipStatus.Active ? 0 : plan.Frequency switch
    {
        SipFrequency.Weekly => DivRound((Int128)plan.AmountMinor * 52, 12),
        SipFrequency.Quarterly => DivRound(plan.AmountMinor, 3),
        _ => plan.AmountMinor,
    };

    /// <summary>ISIN format and check digit (letters → 10–35, then Luhn over the digit string).</summary>
    public static bool IsValidIsin(string? isin)
    {
        if (isin is null || isin.Length != 12) return false;
        if (!char.IsAsciiLetterUpper(isin[0]) || !char.IsAsciiLetterUpper(isin[1]) || !char.IsAsciiDigit(isin[11])) return false;
        var digits = new System.Text.StringBuilder();
        foreach (var c in isin)
        {
            if (char.IsAsciiDigit(c)) digits.Append(c);
            else if (char.IsAsciiLetterUpper(c)) digits.Append((c - 'A' + 10).ToString(CultureInfo.InvariantCulture));
            else return false;
        }

        var sum = 0;
        var s = digits.ToString();
        for (var i = 0; i < s.Length; i++)
        {
            var d = s[s.Length - 1 - i] - '0';
            if (i % 2 == 1)
            {
                d *= 2;
                if (d > 9) d -= 9;
            }

            sum += d;
        }

        return sum % 10 == 0;
    }

    /// <summary>Id of the FinTrack cash transaction mirrored from an investment transaction – the same on every device and the server.</summary>
    public static Guid CashTransactionId(Guid investmentTransactionId) => DeterministicId.Create($"core360:invest-cash-tx:{investmentTransactionId}");

    /// <summary>Id of a provider price point (one per instrument, market date and source) – re-fetching never duplicates.</summary>
    public static Guid PricePointId(Guid instrumentId, DateOnly date, string source) => DeterministicId.Create($"core360:price:{instrumentId}:{Iso(date)}:{source}");

    /// <summary>"12.5", "3", "0.0125" – quantity E4 without trailing zeros.</summary>
    public static string FormatQuantity(long quantityE4)
    {
        var whole = Math.Abs(quantityE4) / UnitScale;
        var frac = (Math.Abs(quantityE4) % UnitScale).ToString("0000", CultureInfo.InvariantCulture).TrimEnd('0');
        return (quantityE4 < 0 ? "-" : string.Empty) + whole.ToString(CultureInfo.InvariantCulture) + (frac.Length > 0 ? "." + frac : string.Empty);
    }

    private static string Iso(DateOnly d) => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
}

/// <summary>One holding (account × instrument) with its valuation. Unpriced holdings are valued at cost and flagged – never at an invented price.</summary>
public sealed record HoldingView(
    Guid AccountId,
    Guid InstrumentId,
    PositionResult Position,
    PricePoint? Price,
    PricePoint? PreviousPrice,
    PriceFreshness Freshness,
    long ValueMinor,
    long? UnrealizedMinor,
    long? ChangeMinor)
{
    public bool IsOpen => Position.QuantityE4 > 0;

    public bool IsPriced => Price is not null;
}

/// <param name="UnrealizedMinor">Over priced open holdings only.</param>
/// <param name="ChangeMinor">Movement since each priced holding's previous price (not necessarily "today").</param>
/// <param name="Xirr">Null when there are no cash flows or an open holding has no price (the terminal value would be a guess).</param>
public sealed record PortfolioTotals(
    long CostMinor,
    long ValueMinor,
    long UnrealizedMinor,
    long RealizedMinor,
    long DividendsMinor,
    long ChargesMinor,
    long InvestedMinor,
    long ChangeMinor,
    int OpenHoldings,
    int UnpricedHoldings,
    int StaleHoldings,
    double? Xirr,
    string? XirrNote);

public sealed record PortfolioResult(IReadOnlyList<HoldingView> Holdings, PortfolioTotals Totals);

public static class PortfolioMath
{
    /// <summary>Latest price per instrument: newest market date, then newest retrieval, then id (deterministic).</summary>
    public static Dictionary<Guid, (PricePoint Latest, PricePoint? Previous)> LatestPrices(IEnumerable<PricePoint> prices) =>
        prices.Where(p => !p.IsDeleted && p.PriceE4 > 0).GroupBy(p => p.InstrumentId).ToDictionary(g => g.Key, g =>
        {
            var ordered = g.OrderByDescending(p => p.PriceDate).ThenByDescending(p => p.RetrievedAtUtc).ThenBy(p => p.Id.ToString(), StringComparer.Ordinal).ToList();
            return (ordered[0], ordered.FirstOrDefault(p => p.PriceDate < ordered[0].PriceDate));
        });

    public static PortfolioResult Build(IEnumerable<InvestmentTransaction> transactions, IEnumerable<PricePoint> prices, DateOnly today)
    {
        var txs = transactions.Where(t => !t.IsDeleted).ToList();
        var latest = LatestPrices(prices);
        var holdings = new List<HoldingView>();
        foreach (var g in txs.GroupBy(t => (t.InvestmentAccountId, t.InstrumentId)).OrderBy(g => g.Key.InvestmentAccountId.ToString(), StringComparer.Ordinal).ThenBy(g => g.Key.InstrumentId.ToString(), StringComparer.Ordinal))
        {
            var pos = InvestMath.Position(g);
            latest.TryGetValue(g.Key.InstrumentId, out var p);
            var price = p.Latest;
            long value;
            long? unrealized = null, change = null;
            if (pos.QuantityE4 > 0 && price is not null)
            {
                value = InvestMath.TradeValueMinor(pos.QuantityE4, price.PriceE4);
                unrealized = value - pos.CostMinor;
                if (p.Previous is { } prev) change = value - InvestMath.TradeValueMinor(pos.QuantityE4, prev.PriceE4);
            }
            else
            {
                value = pos.QuantityE4 > 0 ? pos.CostMinor : 0;
            }

            holdings.Add(new HoldingView(g.Key.InvestmentAccountId, g.Key.InstrumentId, pos, price, p.Previous,
                InvestMath.Freshness(price?.Basis, price?.PriceDate, today), value, unrealized, change));
        }

        var open = holdings.Where(h => h.IsOpen).ToList();
        var unpriced = open.Count(h => !h.IsPriced);
        var flows = new List<CashFlow>();
        foreach (var t in txs)
        {
            switch (t.TxType)
            {
                case InvestmentTxType.Buy: flows.Add(new CashFlow(t.TradeDate, -(t.AmountMinor + t.ChargesMinor))); break;
                case InvestmentTxType.Sell:
                case InvestmentTxType.Dividend: flows.Add(new CashFlow(t.TradeDate, t.AmountMinor - t.ChargesMinor)); break;
            }
        }

        double? xirr = null;
        string? note = null;
        if (unpriced > 0)
        {
            note = $"{unpriced} open holding(s) have no price, so the portfolio return cannot be calculated.";
        }
        else if (flows.Count == 0)
        {
            note = "No purchases recorded yet.";
        }
        else
        {
            var value = open.Sum(h => h.ValueMinor);
            if (value > 0) flows.Add(new CashFlow(today, value));
            xirr = InvestMath.Xirr(flows);
            if (xirr is null) note = "Not enough cash flows (or no solution) for an annualised return.";
            else if (flows.Min(f => f.Date).DayNumber > today.DayNumber - 365) note = "Held for less than a year – the annualised figure is extrapolated and volatile.";
        }

        var totals = new PortfolioTotals(
            open.Sum(h => h.Position.CostMinor),
            open.Sum(h => h.ValueMinor),
            open.Sum(h => h.UnrealizedMinor ?? 0),
            holdings.Sum(h => h.Position.RealizedMinor),
            holdings.Sum(h => h.Position.DividendsMinor),
            holdings.Sum(h => h.Position.ChargesMinor),
            holdings.Sum(h => h.Position.InvestedMinor),
            open.Sum(h => h.ChangeMinor ?? 0),
            open.Count,
            unpriced,
            open.Count(h => h.IsPriced && h.Freshness != PriceFreshness.Current),
            xirr,
            note);
        return new PortfolioResult(holdings, totals);
    }

    /// <summary>Weights (bps of the portfolio value) per key, largest first; ties by key.</summary>
    public static IReadOnlyList<(string Key, long ValueMinor, long WeightBps)> Allocation(IEnumerable<(string Key, long ValueMinor)> parts)
    {
        var grouped = parts.GroupBy(p => p.Key).Select(g => (Key: g.Key, Value: g.Sum(x => x.ValueMinor))).Where(x => x.Value > 0).ToList();
        var total = grouped.Sum(g => g.Value);
        return grouped.OrderByDescending(g => g.Value).ThenBy(g => g.Key, StringComparer.Ordinal)
            .Select(g => (g.Key, g.Value, InvestMath.WeightBps(g.Value, total))).ToList();
    }
}

public sealed record AlertEvaluation(bool ConditionMet, bool Fired, PricePoint? Latest, PricePoint? Previous);

/// <summary>Price alert rules (mirrors <c>AlertMath</c> in <c>invest.dart</c>, same vectors).</summary>
public static class AlertMath
{
    public static bool Condition(PriceAlert a, long price, long? previous) => a.Kind switch
    {
        PriceAlertKind.AtOrAbove => a.ThresholdE4 is { } t && price >= t,
        PriceAlertKind.AtOrBelow => a.ThresholdE4 is { } t && price <= t,
        PriceAlertKind.EntersRange => a.RangeLowE4 is { } lo && a.RangeHighE4 is { } hi && price >= lo && price <= hi,
        PriceAlertKind.MovesBy => a.MoveBps is { } m && previous is { } p && p > 0 && (Int128)Math.Abs(price - p) * 10_000 >= (Int128)m * p,
        _ => false,
    };

    /// <summary>
    /// <c>Fired</c>: the latest price was recorded after the alert was created and the condition is true now but was not at the previous
    /// price (for MovesBy: the latest move is large enough). A condition already true when the alert is created is reported, not fired.
    /// </summary>
    public static AlertEvaluation Evaluate(PriceAlert a, PricePoint? latest, PricePoint? previous)
    {
        if (latest is null) return new AlertEvaluation(false, false, null, previous);
        var met = Condition(a, latest.PriceE4, previous?.PriceE4);
        var wasMet = a.Kind != PriceAlertKind.MovesBy && previous is not null && Condition(a, previous.PriceE4, null);
        var fresh = latest.RetrievedAtUtc > a.CreatedAtUtc;
        return new AlertEvaluation(met, a.IsActive && !a.IsDeleted && met && !wasMet && fresh, latest, previous);
    }

    /// <summary>Stable notification key: one notification per alert and triggering price.</summary>
    public static string EventKey(Guid alertId, PricePoint latest) => $"invest-alert-{alertId}-{latest.PriceDate:yyyy-MM-dd}-{latest.Source}";
}

/// <summary>
/// Price history retention for provider prices (manual and imported prices are the user's records and are never pruned):
/// every point of the last <see cref="DailyDays"/> days is kept; older points are thinned to the last point of each calendar month,
/// which keeps long-term charts and month-end valuations while bounding what every device syncs (~13 months daily + 12 a year).
/// </summary>
public static class PriceRetention
{
    public const int DailyDays = 400;

    public static IReadOnlyList<PricePoint> ToPrune(IEnumerable<PricePoint> points, DateOnly today)
    {
        var cutoff = today.AddDays(-DailyDays);
        return points.Where(p => !p.IsDeleted && p.Source is not ("manual" or "import") && p.PriceDate < cutoff)
            .GroupBy(p => (p.InstrumentId, p.Source, p.PriceDate.Year, p.PriceDate.Month))
            .SelectMany(g => g.OrderByDescending(p => p.PriceDate).ThenByDescending(p => p.RetrievedAtUtc).Skip(1))
            .ToList();
    }
}

/// <summary>Research journal rules (mirrors <c>JournalMath</c> in <c>invest.dart</c>, same vectors).</summary>
public static class JournalMath
{
    public const int DefaultReviewDays = 90;

    /// <summary>Open decisions keep being reviewed; rejected and exited theses are closed.</summary>
    public static bool IsOpen(ResearchDecision d) => d is ResearchDecision.Researching or ResearchDecision.Watching or ResearchDecision.Invested;

    /// <summary>Next review: the chosen date, else 90 days after the last review (or the research date).</summary>
    public static DateOnly NextReview(ResearchNote n) => n.NextReviewOn ?? (n.LastReviewedOn ?? n.ResearchDate).AddDays(DefaultReviewDays);

    public static bool ReviewDue(ResearchNote n, DateOnly today) => !n.IsDeleted && IsOpen(n.Decision) && NextReview(n) <= today;

    /// <summary>Share of the planned horizon elapsed, in basis points (0–10,000); null without a horizon.</summary>
    public static long? HorizonElapsedBps(ResearchNote n, DateOnly today)
    {
        if (n.PlannedHorizonMonths is not (> 0)) return null;
        var end = n.ResearchDate.AddMonths(n.PlannedHorizonMonths.Value);
        var total = end.DayNumber - n.ResearchDate.DayNumber;
        return Math.Clamp(InvestMath.DivRound((Int128)Math.Max(0, today.DayNumber - n.ResearchDate.DayNumber) * 10_000, total), 0, 10_000);
    }

    /// <summary>True when a thesis field changed, so the previous version is kept.</summary>
    public static bool ThesisChanged(ResearchNote before, ResearchNote after) =>
        before.Thesis != after.Thesis || before.ExpectedDevelopments != after.ExpectedDevelopments || before.Risks != after.Risks
        || before.ValuationAssumptions != after.ValuationAssumptions || before.ReconsiderIf != after.ReconsiderIf || before.Decision != after.Decision;
}

/// <summary>Portfolio value on a past date: trades dated on or before it, valued at the latest price recorded on or before it (at cost when there is none).</summary>
public sealed record ValuationPoint(DateOnly Date, long ValueMinor, long CostMinor, int OpenHoldings, int UnpricedHoldings, int StaleHoldings);

/// <param name="NetFlowMinor">Money added (purchases incl. charges) minus money taken out (sale proceeds and dividends, after charges) in the period.</param>
/// <param name="GainMinor">Change in value not explained by money added or withdrawn; null when either end has an unpriced holding.</param>
/// <param name="ReturnBps">Simple Dietz return for the period (flows assumed mid-period); null when the gain is unknown or nothing was invested.</param>
public sealed record HistoryPeriod(DateOnly From, DateOnly To, long StartMinor, long EndMinor, long NetFlowMinor, long? GainMinor, long? ReturnBps);

/// <param name="MaxDrawdownBps">Largest fall of the chained return index from an earlier peak (0 or negative); null when no period could be measured.</param>
/// <param name="PeriodsExcluded">Periods without a return because a holding had no price; the index restarts after each.</param>
public sealed record PortfolioHistoryResult(IReadOnlyList<ValuationPoint> Points, IReadOnlyList<HistoryPeriod> Periods, long? MaxDrawdownBps, DateOnly? PeakDate, DateOnly? TroughDate, int PeriodsMeasured, int PeriodsExcluded);

/// <summary>
/// Value history derived from stored records (mirrors <c>PortfolioHistory</c> in <c>invest.dart</c>, same vectors). Nothing is stored or estimated:
/// a date without a recorded price for a holding shows that holding at cost and the period is excluded from returns and drawdown.
/// </summary>
public static class PortfolioHistory
{
    public const long IndexBase = 100_000_000;

    public static ValuationPoint ValueOn(IReadOnlyList<InvestmentTransaction> txs, IReadOnlyList<PricePoint> prices, DateOnly date)
    {
        var t = PortfolioMath.Build(txs.Where(x => x.TradeDate <= date), prices.Where(p => p.PriceDate <= date), date).Totals;
        return new ValuationPoint(date, t.ValueMinor, t.CostMinor, t.OpenHoldings, t.UnpricedHoldings, t.StaleHoldings);
    }

    /// <summary>The last day of each of the <paramref name="months"/> months before today's month, then today.</summary>
    public static IReadOnlyList<DateOnly> MonthEnds(DateOnly today, int months)
    {
        var first = new DateOnly(today.Year, today.Month, 1);
        var list = new List<DateOnly>();
        for (var i = months; i >= 1; i--) list.Add(first.AddMonths(1 - i).AddDays(-1));
        list.Add(today);
        return list;
    }

    /// <summary>Net money added to the portfolio for trades dated after <paramref name="after"/> up to and including <paramref name="upTo"/>.</summary>
    public static long NetFlow(IEnumerable<InvestmentTransaction> txs, DateOnly after, DateOnly upTo) =>
        txs.Where(t => !t.IsDeleted && t.TradeDate > after && t.TradeDate <= upTo).Sum(t => t.TxType switch
        {
            InvestmentTxType.Buy => t.AmountMinor + t.ChargesMinor,
            InvestmentTxType.Sell or InvestmentTxType.Dividend => -(t.AmountMinor - t.ChargesMinor),
            _ => 0L,
        });

    public static HistoryPeriod Period(IEnumerable<InvestmentTransaction> txs, ValuationPoint s, ValuationPoint e)
    {
        var flow = NetFlow(txs, s.Date, e.Date);
        long? gain = s.UnpricedHoldings == 0 && e.UnpricedHoldings == 0 ? e.ValueMinor - s.ValueMinor - flow : null;
        var denominator = 2 * s.ValueMinor + flow;
        long? bps = gain is { } g && denominator > 0 ? InvestMath.DivRound((Int128)g * 20_000, denominator) : null;
        return new HistoryPeriod(s.Date, e.Date, s.ValueMinor, e.ValueMinor, flow, gain, bps);
    }

    public static PortfolioHistoryResult Build(IEnumerable<InvestmentTransaction> transactions, IEnumerable<PricePoint> prices, IReadOnlyList<DateOnly> dates)
    {
        var txs = transactions.Where(t => !t.IsDeleted).ToList();
        var px = prices.ToList();
        var points = dates.Select(d => ValueOn(txs, px, d)).ToList();
        var periods = new List<HistoryPeriod>();
        for (var i = 1; i < points.Count; i++) periods.Add(Period(txs, points[i - 1], points[i]));

        long index = IndexBase, peak = IndexBase;
        DateOnly? peakDate = points.FirstOrDefault()?.Date, maxPeak = null, trough = null;
        long? maxDd = null;
        int measured = 0, excluded = 0;
        for (var i = 0; i < periods.Count; i++)
        {
            var p = periods[i];
            if (p.ReturnBps is not { } r)
            {
                if (points[i].UnpricedHoldings > 0 || points[i + 1].UnpricedHoldings > 0) excluded++;
                index = peak = IndexBase;
                peakDate = p.To;
                continue;
            }

            measured++;
            index = Math.Max(0, InvestMath.DivRound((Int128)index * (10_000 + r), 10_000));
            if (index >= peak)
            {
                peak = index;
                peakDate = p.To;
                maxDd ??= 0;
                continue;
            }

            var dd = InvestMath.DivRound((Int128)(index - peak) * 10_000, peak);
            if (maxDd is null || dd < maxDd)
            {
                maxDd = dd;
                maxPeak = peakDate;
                trough = p.To;
            }
        }

        return new PortfolioHistoryResult(points, periods, maxDd, maxPeak, trough, measured, excluded);
    }
}

/// <param name="CashMinor">Notional cash left: starting cash minus purchases (incl. charges) plus sale proceeds (after charges).</param>
/// <param name="ReturnBps">Total gain as basis points of the starting cash.</param>
/// <param name="Issues">Replay problems (selling more than held, spending more notional cash than available).</param>
public sealed record PaperResult(long StartingCashMinor, long CashMinor, long HoldingsValueMinor, long TotalMinor, long GainMinor, long? ReturnBps, int OpenPositions, int UnpricedPositions,
    IReadOnlyList<HoldingView> Holdings, IReadOnlyList<string> Issues);

/// <summary>Paper portfolio maths (mirrors <c>PaperMath</c> in <c>invest.dart</c>, same vectors). Positions reuse the FIFO rules of real holdings.</summary>
public static class PaperMath
{
    public static InvestmentTransaction ToTransaction(PaperTrade t) => new()
    {
        Id = t.Id,
        InvestmentAccountId = t.PaperPortfolioId,
        InstrumentId = t.InstrumentId,
        TxType = t.Side == PaperTradeSide.Buy ? InvestmentTxType.Buy : InvestmentTxType.Sell,
        TradeDate = t.TradeDate,
        QuantityE4 = t.QuantityE4,
        PriceE4 = t.PriceE4,
        AmountMinor = InvestMath.TradeValueMinor(t.QuantityE4, t.PriceE4),
        ChargesMinor = t.ChargesMinor,
        IsDeleted = t.IsDeleted,
    };

    /// <summary>Running notional cash in trade order (date, buys before sells, id); one issue per purchase that leaves it below zero.</summary>
    public static IReadOnlyList<string> CashIssues(long startingCashMinor, IEnumerable<PaperTrade> trades)
    {
        var cash = startingCashMinor;
        var issues = new List<string>();
        foreach (var t in InvestMath.Ordered(trades.Select(ToTransaction)))
        {
            cash += t.TxType == InvestmentTxType.Buy ? -(t.AmountMinor + t.ChargesMinor) : t.AmountMinor - t.ChargesMinor;
            if (cash < 0 && t.TxType == InvestmentTxType.Buy) issues.Add($"The purchase on {t.TradeDate:yyyy-MM-dd} needs more notional cash than is available.");
        }

        return issues;
    }

    public static PaperResult Evaluate(PaperPortfolio portfolio, IEnumerable<PaperTrade> trades, IEnumerable<PricePoint> prices, DateOnly today)
    {
        var list = trades.Where(t => !t.IsDeleted && t.PaperPortfolioId == portfolio.Id).ToList();
        var txs = list.Select(ToTransaction).ToList();
        var built = PortfolioMath.Build(txs, prices, today);
        var cash = portfolio.StartingCashMinor + txs.Sum(t => t.TxType == InvestmentTxType.Buy ? -(t.AmountMinor + t.ChargesMinor) : t.AmountMinor - t.ChargesMinor);
        var value = built.Totals.ValueMinor;
        var gain = cash + value - portfolio.StartingCashMinor;
        var issues = built.Holdings.SelectMany(h => h.Position.Issues).Concat(CashIssues(portfolio.StartingCashMinor, list)).ToList();
        return new PaperResult(portfolio.StartingCashMinor, cash, value, cash + value, gain, InvestMath.ReturnBps(gain, portfolio.StartingCashMinor),
            built.Totals.OpenHoldings, built.Totals.UnpricedHoldings, built.Holdings, issues);
    }
}
