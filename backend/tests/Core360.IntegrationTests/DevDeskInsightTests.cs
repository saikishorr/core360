using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class DevDeskInsightTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task DevDesk_rules_explain_bugs_budget_renewals_estimates_backups_releases_and_shift_conflicts()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var now = DateTime.UtcNow;
        var account = Id(await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" })).ReadDataAsync());
        var p = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Cinebook", status = "active", budgetMinor = 100000 })).ReadDataAsync());

        await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = p, title = "Payments fail", severity = "critical", status = "open", reportedAtUtc = now.AddDays(-5) });
        await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = p, title = "Fresh critical", severity = "critical", status = "open", reportedAtUtc = now.AddHours(-3) });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", status = "cleared", amountMinor = 95000, accountId = account, occurredAtUtc = now.AddDays(-1), projectId = p });
        await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "domain", name = "cinebook.in", renewalDate = today.AddDays(5), reminderDaysBefore = 30, autoRenew = false });
        await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "domain", name = "auto.in", renewalDate = today.AddDays(5), reminderDaysBefore = 30, autoRenew = true });
        var task = Id(await (await c.PostJsonAsync("/api/v1/tasks", new { title = "Seat map", projectId = p, estimatedMinutes = 60, status = "inProgress" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/dev-time-entries", new { projectId = p, taskItemId = task, state = "stopped", isManual = true, startedAtUtc = now.AddHours(-3), stoppedAtUtc = now.AddHours(-1), accumulatedSeconds = 5400 });
        await c.PostJsonAsync("/api/v1/backup-schedules", new { name = "Nightly", frequency = "daily", lastSucceededOn = today.AddDays(-4) });
        await c.PostJsonAsync("/api/v1/databases", new { name = "prod-db", engine = "postgreSql", environmentKind = "production" });
        foreach (var t in new[] { "Booking", "Refunds", "Offers" })
        {
            await c.PostJsonAsync("/api/v1/tasks", new { title = t, projectId = p, kind = "feature", status = "done" });
        }

        var shiftDay = today.AddDays(2);
        await c.PostJsonAsync("/api/v1/shifts", new
        {
            shiftDate = shiftDay, shiftType = "regular", status = "scheduled",
            startUtc = shiftDay.ToDateTime(new TimeOnly(3, 30), DateTimeKind.Utc), endUtc = shiftDay.ToDateTime(new TimeOnly(12, 30), DateTimeKind.Utc),
        });
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Migrate payments", projectId = p, estimatedMinutes = 180, status = "todo", dueAtUtc = shiftDay.ToDateTime(new TimeOnly(10, 0), DateTimeKind.Utc) });

        var insights = await (await c.PostAsync("/api/v1/insights/refresh", null)).ReadDataAsync();
        var titles = (insights.ValueKind == JsonValueKind.Array ? insights : insights.GetProperty("items")).EnumerateArray().Select(i => i.GetProperty("title").GetString()!).ToList();
        Assert.Contains("Critical bug still open: Payments fail", titles);
        Assert.DoesNotContain("Critical bug still open: Fresh critical", titles);
        Assert.Contains("Cinebook has used 95% of its budget", titles);
        Assert.Contains("cinebook.in renews in 5 day(s)", titles);
        Assert.DoesNotContain(titles, t => t.StartsWith("auto.in", StringComparison.Ordinal));
        Assert.Contains("Seat map is over its estimate", titles);
        Assert.Contains("Backup overdue: Nightly", titles);
        Assert.Contains("No backup schedule for prod-db", titles);
        Assert.Contains("3 finished item(s) in Cinebook are not released", titles);
        Assert.Contains("Migrate payments is due on a shift day", titles);
        Assert.DoesNotContain(titles, t => t.StartsWith("No activity", StringComparison.Ordinal)); // fresh project is not stale
    }
}
