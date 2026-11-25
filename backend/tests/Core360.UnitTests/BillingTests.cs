using Core360.Domain.Common;
using Core360.Domain.DevDesk;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/billing_test.dart.</summary>
public class BillingTests
{
    [Theory]
    [InlineData(1000, 150000, 150000)]
    [InlineData(1500, 199999, 299999)] // 299 998.5 → half up
    [InlineData(333, 100, 33)] // 33.3 → 33
    [InlineData(2500, 1, 3)] // 2.5 → 3
    [InlineData(1000, -50000, -50000)] // discount line
    [InlineData(1500, -1, -2)] // -1.5 → -2 (half away from zero)
    public void Line_amounts(long qtyMilli, long unit, long expected) => Assert.Equal(expected, BillingMath.LineAmount(qtyMilli, unit));

    [Fact]
    public void Tax_totals_states_numbers_and_transaction_ids()
    {
        Assert.Equal(27000, BillingMath.LineTax(150000, 1800));
        Assert.Equal(1, BillingMath.LineTax(5, 1800)); // 0.9 → 1
        Assert.Equal(0, BillingMath.LineTax(2, 1800)); // 0.36 → 0
        Assert.Equal(-9000, BillingMath.LineTax(-50000, 1800));

        var lines = new[]
        {
            new BillingLine { QuantityMilli = 10_000, UnitPriceMinor = 150000, TaxRateBps = 1800 }, // 10 h × ₹1,500 = 1,500,000 + 270,000
            new BillingLine { QuantityMilli = 1000, UnitPriceMinor = 99900, TaxRateBps = 0 },
            new BillingLine { QuantityMilli = 1000, UnitPriceMinor = -100000, TaxRateBps = 1800 }, // discount
            new BillingLine { QuantityMilli = 1000, UnitPriceMinor = 777, TaxRateBps = 1800, IsDeleted = true },
        };
        Assert.Equal(new BillingTotals(1499900, 252000, 1751900), BillingMath.Totals(lines));

        var today = new DateOnly(2026, 3, 10);
        Assert.Equal(InvoiceState.Draft, BillingMath.State(InvoiceStatus.Draft, 1000, 0, today.AddDays(-5), today));
        Assert.Equal(InvoiceState.Sent, BillingMath.State(InvoiceStatus.Sent, 1000, 0, today, today));
        Assert.Equal(InvoiceState.Overdue, BillingMath.State(InvoiceStatus.Sent, 1000, 400, today.AddDays(-1), today));
        Assert.Equal(InvoiceState.PartiallyPaid, BillingMath.State(InvoiceStatus.Sent, 1000, 400, today.AddDays(3), today));
        Assert.Equal(InvoiceState.Paid, BillingMath.State(InvoiceStatus.Sent, 1000, 1000, today.AddDays(-9), today));
        Assert.Equal(InvoiceState.Cancelled, BillingMath.State(InvoiceStatus.Cancelled, 1000, 0, today, today));
        Assert.Equal(InvoiceState.Sent, BillingMath.State(InvoiceStatus.Sent, 0, 0, today, today)); // empty invoice is not "paid"

        Assert.Equal("INV-2026-001", BillingMath.NextNumber("INV", 2026, []));
        Assert.Equal("INV-2026-013", BillingMath.NextNumber("INV", 2026, ["INV-2026-002", "inv-2026-012", "INV-2025-099", "QUO-2026-050", "INV-2026-x"]));
        Assert.Equal("INV-2026-1000", BillingMath.NextNumber("INV", 2026, ["INV-2026-999"]));

        Assert.Equal(Guid.Parse("99dc0eba-c84e-5fb4-a66a-85ce84157a8b"), BillingMath.PaymentTransactionId(Guid.Parse("00000000-0000-0000-0000-00000000c0de")));
    }
}
