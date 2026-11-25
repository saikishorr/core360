using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Core360.IntegrationTests;

/// <summary>Phase 5 security review: DevDesk records can never point at another user's data, and secrets never reach exports.</summary>
[Collection(ApiCollection.Name)]
public sealed class DevDeskSecurityTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task References_to_another_users_records_are_rejected()
    {
        var (alice, _) = await factory.RegisterAsync();
        var (bob, _) = await factory.RegisterAsync();
        var aliceProject = Id(await (await alice.PostJsonAsync("/api/v1/projects", new { name = "Alice private" })).ReadDataAsync());
        var aliceAccount = Id(await (await alice.PostJsonAsync("/api/v1/accounts", new { name = "Alice bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" })).ReadDataAsync());
        var aliceAsset = Id(await (await alice.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "alice-vps" })).ReadDataAsync());
        var aliceTask = Id(await (await alice.PostJsonAsync("/api/v1/tasks", new { title = "Alice task", projectId = aliceProject })).ReadDataAsync());

        var bobProject = Id(await (await bob.PostJsonAsync("/api/v1/projects", new { name = "Bob" })).ReadDataAsync());
        var bobClient = Id(await (await bob.PostJsonAsync("/api/v1/clients", new { name = "Bob client" })).ReadDataAsync());
        var bobInvoice = Id(await (await bob.PostJsonAsync("/api/v1/invoices", new { clientId = bobClient, number = "INV-1", issuedOn = "2026-03-01", dueOn = "2026-03-10", status = "sent" })).ReadDataAsync());
        await bob.PostJsonAsync("/api/v1/billing-lines", new { invoiceId = bobInvoice, description = "Work", quantityMilli = 1000, unitPriceMinor = 1000 });

        var attempts = new (string Url, object Body)[]
        {
            ("/api/v1/dev-issues", new { projectId = aliceProject, title = "x" }),
            ("/api/v1/tasks", new { title = "x", projectId = aliceProject }),
            ("/api/v1/invoice-payments", new { invoiceId = bobInvoice, amountMinor = 100, receivedOn = "2026-03-02", accountId = aliceAccount }),
            ("/api/v1/monitors", new { name = "x", targetUrl = "https://example.com", infraAssetId = aliceAsset }),
            ("/api/v1/dev-time-entries", new { projectId = bobProject, taskItemId = aliceTask, state = "stopped", startedAtUtc = DateTime.UtcNow.AddHours(-1), stoppedAtUtc = DateTime.UtcNow, accumulatedSeconds = 60 }),
            ("/api/v1/transactions", new { transactionType = "expense", status = "cleared", amountMinor = 1, accountId = aliceAccount, occurredAtUtc = DateTime.UtcNow }),
            ("/api/v1/deployments", new { projectId = aliceProject, versionName = "1.0.0" }),
            ("/api/v1/snippets", new { title = "x", language = "sql", projectId = aliceProject }),
        };
        foreach (var (url, body) in attempts)
        {
            var res = await bob.PostJsonAsync(url, body);
            Assert.True(res.StatusCode == HttpStatusCode.BadRequest, $"{url} accepted a reference to another user's record ({res.StatusCode})");
        }

        // Nothing leaked into Bob's data and Alice's records are untouched.
        var bobTx = await (await bob.GetAsync("/api/v1/transactions")).ReadDataAsync();
        Assert.Empty((bobTx.ValueKind == JsonValueKind.Array ? bobTx : bobTx.GetProperty("items")).EnumerateArray());
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync($"/api/v1/projects/{aliceProject}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync($"/api/v1/devdesk/projects/{aliceProject}/finance")).StatusCode);
    }

    [Fact]
    public async Task Exports_never_contain_secret_values()
    {
        var (c, _) = await factory.RegisterAsync();
        var col = Id(await (await c.PostJsonAsync("/api/v1/api-collections", new { name = "API", authType = "bearer", authValue = "{{token}}" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-environments", new { collectionId = col, name = "Prod", variables = "token=TOPSECRET-123", secretNames = "token" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-collections", new { name = "Leak", authType = "bearer", authValue = "TOPSECRET-123" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/databases", new { name = "db", engine = "postgreSql", host = "admin:TOPSECRET-123@db.example.com" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "vps", notes = "root password=TOPSECRET-123" })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/api-environments", new { collectionId = col, name = "Prod", variables = "baseUrl=https://api.example.com\ntoken=", secretNames = "token" })).StatusCode);

        var export = await c.GetFromJsonAsync<JsonElement>("/api/v1/account/export");
        var text = export.GetRawText();
        Assert.DoesNotContain("TOPSECRET-123", text, StringComparison.Ordinal);
        Assert.Contains("ApiEnvironment", text, StringComparison.Ordinal); // the environment itself is exported – by name, without secret values
    }
}
