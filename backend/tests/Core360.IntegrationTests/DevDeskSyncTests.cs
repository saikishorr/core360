using System.Text.Json;
using Core360.Domain.Common;

namespace Core360.IntegrationTests;

/// <summary>Phase 5 offline check: a batch created offline on the device syncs in one push, in outbox order, without duplicates.</summary>
[Collection(ApiCollection.Name)]
public sealed class DevDeskSyncTests(ApiFactory factory)
{
    [Fact]
    public async Task Offline_devdesk_batch_applies_in_order_once_and_is_idempotent()
    {
        var (c, _) = await factory.RegisterAsync();
        Guid N() => Guid.NewGuid();
        var (project, env, task, bug, snippet, file, revision, client, account, invoice, line, payment) = (N(), N(), N(), N(), N(), N(), N(), N(), N(), N(), N(), N());
        var paymentTx = BillingMath.PaymentTransactionId(payment);
        var now = DateTime.UtcNow;
        object M(string type, Guid id, object payload) => new { mutationId = Guid.NewGuid(), entityType = type, entityId = id, operation = "upsert", baseVersion = (long?)null, payload };
        var mutations = new[]
        {
            M("Project", project, new { name = "Offline app", status = "active", projectType = "mobileApp" }),
            M("ProjectEnvironment", env, new { projectId = project, name = "Production", kind = "production" }),
            M("TaskItem", task, new { title = "Sync engine", projectId = project, status = "inProgress", devStage = "codeReview", kind = "feature" }),
            M("DevIssue", bug, new { projectId = project, title = "Conflict on resume", severity = "high", status = "open", environmentId = env, reportedAtUtc = now.AddHours(-1) }),
            M("CodeSnippet", snippet, new { title = "Retry", language = "dart" }),
            M("SnippetFile", file, new { snippetId = snippet, fileName = "retry.dart", content = "v2" }),
            M("SnippetRevision", revision, new { snippetId = snippet, snippetFileId = file, fileName = "retry.dart", content = "v1", capturedAtUtc = now }),
            M("Client", client, new { name = "Acme" }),
            M("FinancialAccount", account, new { name = "Bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" }),
            M("Invoice", invoice, new { clientId = client, projectId = project, number = "INV-OFF-001", issuedOn = "2026-03-01", dueOn = "2026-03-15", status = "sent" }),
            M("BillingLine", line, new { invoiceId = invoice, description = "Build", quantityMilli = 1000, unitPriceMinor = 500000 }),
            M("InvoicePayment", payment, new { invoiceId = invoice, amountMinor = 500000, receivedOn = "2026-03-10", accountId = account }),
            M("Transaction", paymentTx, new { transactionType = "income", status = "cleared", amountMinor = 500000, accountId = account, occurredAtUtc = "2026-03-10T12:00:00Z", sourceType = "InvoicePayment", sourceId = payment }),
        };
        var body = new { deviceId = "offline-phone", mutations };

        var first = await (await c.PostJsonAsync("/api/v1/sync/push", body)).ReadDataAsync();
        var statuses = first.GetProperty("results").EnumerateArray().Select(r => r.GetProperty("status").GetString()).ToList();
        Assert.All(statuses, s => Assert.Equal("applied", s));

        var retry = await (await c.PostJsonAsync("/api/v1/sync/push", body)).ReadDataAsync(); // same mutation ids – e.g. the reply was lost
        Assert.Equal(mutations.Length, retry.GetProperty("results").GetArrayLength());

        static List<JsonElement> Items(JsonElement e) => (e.ValueKind == JsonValueKind.Array ? e : e.GetProperty("items")).EnumerateArray().ToList();
        var txs = Items(await (await c.GetAsync("/api/v1/transactions")).ReadDataAsync());
        Assert.Single(txs, t => t.GetProperty("sourceType").GetString() == "InvoicePayment"); // device-made income, no second one from the server hook
        Assert.Equal(paymentTx.ToString(), txs.Single().GetProperty("id").GetString());
        Assert.Single(Items(await (await c.GetAsync("/api/v1/snippet-revisions")).ReadDataAsync())); // only the device's revision
        var t = await (await c.GetAsync($"/api/v1/tasks/{task}")).ReadDataAsync();
        Assert.Equal(("codeReview", "inProgress"), (t.GetProperty("devStage").GetString(), t.GetProperty("status").GetString()));

        var f = await (await c.GetAsync("/api/v1/devdesk/freelance")).ReadDataAsync();
        Assert.Equal((0L, 500000L), (f.GetProperty("outstandingMinor").GetInt64(), f.GetProperty("invoices")[0].GetProperty("paidMinor").GetInt64()));

        // A second device pulling from scratch receives every record of the batch.
        var pull = await (await c.GetAsync("/api/v1/sync/pull?cursor=0")).ReadDataAsync();
        var types = pull.GetProperty("changes").EnumerateArray().Select(ch => ch.GetProperty("entityType").GetString()).ToHashSet();
        foreach (var type in new[] { "Project", "ProjectEnvironment", "TaskItem", "DevIssue", "CodeSnippet", "SnippetFile", "SnippetRevision", "Client", "Invoice", "BillingLine", "InvoicePayment", "Transaction" })
        {
            Assert.Contains(type, types);
        }
    }
}
