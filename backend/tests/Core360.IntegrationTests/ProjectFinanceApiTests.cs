using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class ProjectFinanceApiTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Profit_counts_invoice_payments_once_plus_tagged_income_and_expenses()
    {
        var (c, _) = await factory.RegisterAsync();
        var account = Id(await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" })).ReadDataAsync());
        var client = Id(await (await c.PostJsonAsync("/api/v1/clients", new { name = "Acme" })).ReadDataAsync());
        var project = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Acme app", clientId = client, budgetMinor = 500000 })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/projects", new { name = "Bad", budgetMinor = -1 })).StatusCode);

        var invoice = Id(await (await c.PostJsonAsync("/api/v1/invoices", new { clientId = client, projectId = project, number = "INV-2026-001", issuedOn = "2026-03-01", dueOn = "2026-03-15", status = "sent" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/billing-lines", new { invoiceId = invoice, description = "Build", quantityMilli = 1000, unitPriceMinor = 1000000 });
        await c.PostJsonAsync("/api/v1/invoice-payments", new { invoiceId = invoice, amountMinor = 800000, receivedOn = "2026-03-10", accountId = account });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "income", status = "cleared", amountMinor = 50000, accountId = account, occurredAtUtc = "2026-03-11T10:00:00Z", projectId = project, notes = "Tip" });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", status = "cleared", amountMinor = 600000, accountId = account, occurredAtUtc = "2026-03-12T10:00:00Z", projectId = project, notes = "Contractor" });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", status = "expected", amountMinor = 99999, accountId = account, occurredAtUtc = "2026-04-12T10:00:00Z", projectId = project });
        await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "vps", projectId = project, costMinor = 120000, cycle = "yearly" });

        var f = await (await c.GetAsync($"/api/v1/devdesk/projects/{project}/finance")).ReadDataAsync();
        var fin = f.GetProperty("finance");
        Assert.Equal((850000L, 600000L, 250000L, 294, 1200, true), (fin.GetProperty("incomeMinor").GetInt64(), fin.GetProperty("expenseMinor").GetInt64(), fin.GetProperty("profitMinor").GetInt64(), fin.GetProperty("marginPermille").GetInt32(), fin.GetProperty("budgetUsedPermille").GetInt32(), fin.GetProperty("overBudget").GetBoolean()));
        Assert.Equal((800000L, 50000L, 10000L), (f.GetProperty("invoicedIncomeMinor").GetInt64(), f.GetProperty("otherIncomeMinor").GetInt64(), f.GetProperty("recurringInfraMonthlyMinor").GetInt64()));

        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/devdesk/projects/{project}/finance")).StatusCode);
    }
}
