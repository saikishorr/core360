using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class FreelanceTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Invoice_payments_record_income_once_and_feed_the_freelance_summary()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var account = Id(await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" })).ReadDataAsync());
        var client = Id(await (await c.PostJsonAsync("/api/v1/clients", new { name = "Acme Studios", email = "billing@acme.example", taxId = "29ABCDE1234F1Z5" })).ReadDataAsync());
        var project = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Acme site", status = "active", clientId = client, projectType = "freelance" })).ReadDataAsync());

        var invoice = Id(await (await c.PostJsonAsync("/api/v1/invoices", new { clientId = client, projectId = project, number = "INV-2026-001", issuedOn = today.AddDays(-20), dueOn = today.AddDays(-5), status = "sent" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/billing-lines", new { invoiceId = invoice, description = "Development (10 h)", quantityMilli = 10_000, unitPriceMinor = 150000, taxRateBps = 1800 });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/billing-lines", new { description = "Orphan", quantityMilli = 1000, unitPriceMinor = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/billing-lines", new { invoiceId = invoice, description = "Bad tax", quantityMilli = 1000, unitPriceMinor = 1, taxRateBps = 20000 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/invoices", new { clientId = client, number = "INV-2026-001", issuedOn = today, dueOn = today })).StatusCode); // duplicate number

        var paymentRes = await c.PostJsonAsync("/api/v1/invoice-payments", new { invoiceId = invoice, amountMinor = 1000000, receivedOn = today, accountId = account, method = "UPI" });
        Assert.Equal(HttpStatusCode.Created, paymentRes.StatusCode);
        var payment = await paymentRes.ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/invoice-payments", new { invoiceId = invoice, amountMinor = 800000, receivedOn = today, accountId = account })).StatusCode); // more than due (770,000 left)

        var txs = (await (await c.GetAsync("/api/v1/transactions")).ReadDataAsync());
        var income = (txs.ValueKind == JsonValueKind.Array ? txs : txs.GetProperty("items")).EnumerateArray().Where(t => t.GetProperty("sourceType").GetString() == "InvoicePayment").ToList();
        Assert.Single(income);
        Assert.Equal(("income", 1000000L, Id(payment)), (income[0].GetProperty("transactionType").GetString(), income[0].GetProperty("amountMinor").GetInt64(), income[0].GetProperty("sourceId").GetString()));

        // A re-sent payment (e.g. edited notes) never creates a second income entry.
        await c.PutJsonAsync($"/api/v1/invoice-payments/{Id(payment)}", new { invoiceId = invoice, amountMinor = 1000000, receivedOn = today, accountId = account, method = "UPI", reference = "UTR123", version = 1 });
        var again = (await (await c.GetAsync("/api/v1/transactions")).ReadDataAsync());
        Assert.Single((again.ValueKind == JsonValueKind.Array ? again : again.GetProperty("items")).EnumerateArray().Where(t => t.GetProperty("sourceType").GetString() == "InvoicePayment"));

        await c.PostJsonAsync("/api/v1/payment-milestones", new { clientId = client, projectId = project, title = "Launch (40 %)", amountMinor = 700000, dueOn = today.AddDays(30) });
        var s = await (await c.GetAsync("/api/v1/devdesk/freelance")).ReadDataAsync();
        Assert.Equal((770000L, 770000L, 1000000L, 700000L), (s.GetProperty("outstandingMinor").GetInt64(), s.GetProperty("overdueMinor").GetInt64(), s.GetProperty("receivedThisMonthMinor").GetInt64(), s.GetProperty("pendingMilestonesMinor").GetInt64()));
        Assert.Equal("overdue", s.GetProperty("invoices")[0].GetProperty("state").GetString());

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/invoices/{invoice}", new { clientId = client, number = "INV-2026-001", issuedOn = today.AddDays(-20), dueOn = today.AddDays(-5), status = "cancelled", version = 1 })).StatusCode);

        Assert.Equal(HttpStatusCode.OK, (await c.DeleteAsync($"/api/v1/invoice-payments/{Id(payment)}")).StatusCode);
        var afterDelete = (await (await c.GetAsync("/api/v1/transactions")).ReadDataAsync());
        Assert.Empty((afterDelete.ValueKind == JsonValueKind.Array ? afterDelete : afterDelete.GetProperty("items")).EnumerateArray().Where(t => t.GetProperty("sourceType").GetString() == "InvoicePayment"));
    }
}
