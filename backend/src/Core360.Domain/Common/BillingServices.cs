using System.Globalization;
using System.Text.RegularExpressions;
using Core360.Domain.DevDesk;

namespace Core360.Domain.Common;

public enum InvoiceState { Draft, Sent, PartiallyPaid, Paid, Overdue, Cancelled }

public sealed record BillingTotals(long SubtotalMinor, long TaxMinor, long TotalMinor);

/// <summary>Invoice and quotation maths in integer minor units. Mirrors <c>mobile/lib/core/domain/billing.dart</c> – same vectors.</summary>
public static partial class BillingMath
{
    /// <summary>Quantity (thousandths) × unit price, rounded half up to the minor unit (negative lines – discounts – round half away from zero).</summary>
    public static long LineAmount(long quantityMilli, long unitPriceMinor)
    {
        var raw = quantityMilli * unitPriceMinor;
        return raw >= 0 ? (raw + 500) / 1000 : -((-raw + 500) / 1000);
    }

    public static long LineTax(long amountMinor, int taxRateBps)
    {
        var raw = amountMinor * taxRateBps;
        return raw >= 0 ? (raw + 5000) / 10000 : -((-raw + 5000) / 10000);
    }

    /// <summary>Tax is calculated per line and summed (so every line on the document adds up exactly).</summary>
    public static BillingTotals Totals(IEnumerable<BillingLine> lines)
    {
        long sub = 0, tax = 0;
        foreach (var l in lines.Where(l => !l.IsDeleted))
        {
            var amount = LineAmount(l.QuantityMilli, l.UnitPriceMinor);
            sub += amount;
            tax += LineTax(amount, l.TaxRateBps);
        }

        return new BillingTotals(sub, tax, sub + tax);
    }

    public static InvoiceState State(InvoiceStatus status, long totalMinor, long paidMinor, DateOnly dueOn, DateOnly today)
    {
        if (status == InvoiceStatus.Cancelled) return InvoiceState.Cancelled;
        if (totalMinor > 0 && paidMinor >= totalMinor) return InvoiceState.Paid;
        if (status == InvoiceStatus.Draft) return InvoiceState.Draft;
        if (dueOn < today) return InvoiceState.Overdue;
        return paidMinor > 0 ? InvoiceState.PartiallyPaid : InvoiceState.Sent;
    }

    [GeneratedRegex(@"(\d+)\s*$")]
    private static partial Regex TrailingNumber();

    /// <summary>Next document number "PREFIX-YYYY-NNN" after the highest number already used for that prefix and year.</summary>
    public static string NextNumber(string prefix, int year, IEnumerable<string> existing)
    {
        var start = $"{prefix}-{year.ToString(CultureInfo.InvariantCulture)}-";
        var max = existing.Where(n => n.StartsWith(start, StringComparison.OrdinalIgnoreCase))
            .Select(n => TrailingNumber().Match(n[start.Length..]) is { Success: true } m && int.TryParse(m.Groups[1].Value, CultureInfo.InvariantCulture, out var v) ? v : 0)
            .DefaultIfEmpty(0).Max();
        return start + (max + 1).ToString("000", CultureInfo.InvariantCulture);
    }

    /// <summary>Id of the FinTrack income transaction for a payment – the same on every device and the server.</summary>
    public static Guid PaymentTransactionId(Guid paymentId) => DeterministicId.Create($"core360:invoice-payment-tx:{paymentId}");
}
