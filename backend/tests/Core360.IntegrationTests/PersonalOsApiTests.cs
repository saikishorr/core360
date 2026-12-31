using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class PersonalOsApiTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    private static async Task Rejects(HttpClient c, string path, object body) =>
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/" + path, body)).StatusCode);

    [Fact]
    public async Task Personal_and_learning_records_validate_and_stay_private()
    {
        var (c, _) = await factory.RegisterAsync();
        var goal = Id(await (await c.PostJsonAsync("/api/v1/goals", new { title = "Move to cloud" })).ReadDataAsync());
        var decision = Id(await (await c.PostJsonAsync("/api/v1/decisions", new { title = "Take the AWS course", decidedOn = "2026-03-01", choice = "Yes", confidence = 4, reviewOn = "2026-06-01", goalId = goal })).ReadDataAsync());
        await Rejects(c, "decisions", new { title = "No choice", decidedOn = "2026-03-01", choice = " " });
        await Rejects(c, "decisions", new { title = "Past review", decidedOn = "2026-03-01", choice = "x", reviewOn = "2026-02-01" });

        await c.PostJsonAsync("/api/v1/period-reviews", new { kind = "week", startDate = "2026-03-02", endDate = "2026-03-08", wentWell = "Shipped" });
        await Rejects(c, "period-reviews", new { kind = "week", startDate = "2026-03-02", endDate = "2026-03-08" });
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/period-reviews", new { kind = "month", startDate = "2026-03-02", endDate = "2026-03-31" })).StatusCode);

        await Rejects(c, "library-items", new { title = "Book", kind = "book", status = "inProgress", totalUnits = 100, currentUnit = 101 });
        var topic = Id(await (await c.PostJsonAsync("/api/v1/learning-topics", new { title = "VPC routing", area = "networking", understoodOn = "2026-03-01", assessmentScore = 70 })).ReadDataAsync());
        await Rejects(c, "learning-topics", new { title = "Bad score", area = "aws", assessmentScore = 101 });
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/learning-entries", new { topic = "Route tables", learnedOn = "2026-03-01", learningTopicId = topic, selfAssessment = 3 })).StatusCode);

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/record-links", new { fromType = "LearningTopic", fromId = topic, toType = "DecisionEntry", toId = decision })).StatusCode);
        await Rejects(c, "record-links", new { fromType = "DecisionEntry", fromId = decision, toType = "LearningTopic", toId = topic }); // same link, other direction
        await Rejects(c, "record-links", new { fromType = "User", fromId = decision, toType = "LearningTopic", toId = topic });

        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/decisions/{decision}")).StatusCode);
        await Rejects(stranger, "learning-entries", new { topic = "Steal", learnedOn = "2026-03-01", learningTopicId = topic });
    }

    [Fact]
    public async Task Dev_records_reject_credentials()
    {
        var (c, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/architecture-diagrams", new { title = "Shop", kind = "system", diagramText = "web -> api: HTTPS" })).StatusCode);
        await Rejects(c, "architecture-diagrams", new { title = "Leaky", kind = "system", diagramText = "api -> db: Password=hunter2" });
        await Rejects(c, "architecture-diagrams", new { title = "Leaky", kind = "system", diagramText = "web -> api", notes = "-----BEGIN PRIVATE KEY-----" });
        await Rejects(c, "service-incidents", new { title = "Down", severity = "high", status = "investigating", startedAtUtc = "2026-03-01T10:00:00Z", timeline = "10:05 key was -----BEGIN RSA PRIVATE KEY-----" });
        await Rejects(c, "service-incidents", new { title = "Down", severity = "high", status = "resolved", startedAtUtc = "2026-03-01T10:00:00Z" });
        await Rejects(c, "service-incidents", new { title = "Down", severity = "high", status = "resolved", startedAtUtc = "2026-03-01T10:00:00Z", resolvedAtUtc = "2026-03-01T09:00:00Z" });
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/infra-assets", new { name = "AWS production", kind = "cloudAccount", status = "active" })).StatusCode);
        var client = Id(await (await c.PostJsonAsync("/api/v1/clients", new { name = "Acme" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/client-interactions", new { clientId = client, channel = "call", occurredAtUtc = "2026-03-01T10:00:00Z", summary = "Agreed scope" })).StatusCode);
        await Rejects(c, "client-interactions", new { clientId = Guid.NewGuid(), channel = "call", occurredAtUtc = "2026-03-01T10:00:00Z", summary = "Ghost" });
    }

    [Fact]
    public async Task Due_reviews_follow_ups_incidents_revisions_dates_and_instalments_become_recommendations()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));
        async Task<string> Add(string path, object body) => Id(await (await c.PostJsonAsync("/api/v1/" + path, body)).ReadDataAsync());

        await Add("decisions", new { title = "Move to containers", decidedOn = today.AddDays(-90), choice = "Yes", expectedOutcome = "Faster releases", reviewOn = today });
        await Add("decisions", new { title = "Already reviewed", decidedOn = today.AddDays(-90), choice = "Yes", reviewOn = today, reviewedOn = today, actualOutcome = "Fine" });
        var client = await Add("clients", new { name = "Acme" });
        await Add("client-interactions", new { clientId = client, channel = "call", occurredAtUtc = DateTime.UtcNow.AddDays(-5), summary = "Send the estimate", followUpOn = today.AddDays(-1) });
        await Add("client-interactions", new { clientId = client, channel = "call", occurredAtUtc = DateTime.UtcNow.AddDays(-5), summary = "Done already", followUpOn = today, followUpDone = true });
        await Add("service-incidents", new { title = "Portal down", severity = "high", status = "investigating", startedAtUtc = DateTime.UtcNow.AddHours(-2) });
        await Add("service-incidents", new { title = "Old outage", severity = "high", status = "resolved", startedAtUtc = DateTime.UtcNow.AddHours(-5), resolvedAtUtc = DateTime.UtcNow.AddHours(-4) });
        await Add("learning-topics", new { title = "VPC routing", area = "networking", nextRevisionDate = today });
        await Add("life-events", new { title = "Anniversary", kind = "family", eventDate = today.AddDays(3).AddYears(-4), repeatsYearly = true });
        await Add("life-events", new { title = "Far away", kind = "travel", eventDate = today.AddDays(20) });
        var loan = await Add("loans", new { name = "Bike loan", principalMinor = 100_000_00, annualRateBps = 1000, tenureMonths = 24, startDate = today.AddDays(-40), emiMinor = 4_600_00 });
        await Add("loan-payments", new { loanId = loan, dueDate = today.AddDays(-1), amountMinor = 4_600_00, status = "due" });
        var company = await Add("companies", new { name = "Example Cloud" });
        await Add("job-applications", new { companyId = company, jobTitle = "Platform engineer", stage = "applied", followUpAtUtc = DateTime.UtcNow.AddDays(-1) });
        await Add("job-applications", new { companyId = company, jobTitle = "Closed role", stage = "rejected", followUpAtUtc = DateTime.UtcNow.AddDays(-1) });

        var insights = await (await c.PostAsync("/api/v1/insights/refresh", null)).ReadDataAsync();
        var titles = (insights.ValueKind == JsonValueKind.Array ? insights : insights.GetProperty("items")).EnumerateArray().Select(i => i.GetProperty("title").GetString()!).ToList();
        Assert.Contains("Look back on: Move to containers", titles);
        Assert.Contains("Open incident: Portal down", titles);
        Assert.Contains("Time to revise: VPC routing", titles);
        Assert.Contains(titles, t => t.StartsWith("Anniversary on", StringComparison.Ordinal));
        Assert.Contains("Follow up on your application: Platform engineer", titles);
        Assert.Contains("EMI not marked as paid: Bike loan", titles);
        Assert.Single(titles, t => t == "Follow up with Acme");
        Assert.DoesNotContain(titles, t => t.Contains("Already reviewed") || t.Contains("Old outage") || t.Contains("Far away") || t.Contains("Closed role"));
    }

    [Fact]
    public async Task Assets_health_anomalies_salary_plan_and_tax()
    {
        var (c, _) = await factory.RegisterAsync();
        var bank = Id(await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 300_000_00, openingDate = "2026-01-01" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/asset-items", new { name = "Bike", kind = "vehicle", valueMinor = 80_000_00, valuedOn = "2026-03-01", includeInNetWorth = true });
        await c.PostJsonAsync("/api/v1/asset-items", new { name = "Owed to a friend", kind = "otherLiability", valueMinor = 5_000_00, valuedOn = "2026-03-01", includeInNetWorth = true });
        await c.PostJsonAsync("/api/v1/asset-items", new { name = "Sold phone", kind = "electronics", valueMinor = 9_000_00, valuedOn = "2026-03-01", includeInNetWorth = true, isClosed = true });
        var worth = await (await c.GetAsync("/api/v1/finance/net-worth")).ReadDataAsync();
        Assert.Equal(80_000_00, worth.GetProperty("assetsMinor").GetInt64());
        Assert.Equal(375_000_00, worth.GetProperty("netWorthMinor").GetInt64());

        var cats = await (await c.GetAsync("/api/v1/categories?pageSize=100")).ReadDataAsync();
        var food = cats.EnumerateArray().First(x => x.GetProperty("name").GetString() == "Food & Dining").GetProperty("id").GetString();
        for (var i = 0; i < 5; i++)
        {
            await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 200_00, accountId = bank, categoryId = food, occurredAtUtc = DateTime.UtcNow.AddDays(-40 - i * 7) });
        }

        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 700_00, accountId = bank, categoryId = food, occurredAtUtc = DateTime.UtcNow.AddDays(-1) });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 5_000_00, accountId = bank, categoryId = food, occurredAtUtc = DateTime.UtcNow.AddDays(-2) });
        var anomaly = Assert.Single((await (await c.GetAsync("/api/v1/finance/anomalies")).ReadDataAsync()).EnumerateArray());
        Assert.Equal(5_000_00, anomaly.GetProperty("amountMinor").GetInt64());
        Assert.Equal(200_00, anomaly.GetProperty("usualMinor").GetInt64());

        var health = await (await c.GetAsync("/api/v1/finance/health")).ReadDataAsync();
        Assert.True(health.GetProperty("monthsCounted").GetInt32() >= 1);
        Assert.Equal(JsonValueKind.Null, health.TryGetProperty("savingsRateBps", out var rate) ? rate.ValueKind : JsonValueKind.Null); // no income recorded

        object Plan(long flexible) => new { month = "2026-03-01", salaryMinor = 100, commitmentsMinor = 20, essentialsMinor = 30, emergencyMinor = 10, goalsMinor = 10, investmentsMinor = 10, flexibleMinor = flexible, confirmedAtUtc = DateTime.UtcNow };
        await Rejects(c, "salary-allocations", Plan(21));
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/salary-allocations", Plan(20))).StatusCode);
        await Rejects(c, "salary-allocations", Plan(20)); // one plan per month

        var tax = await (await c.PostJsonAsync("/api/v1/finance/tax-estimate", new { grossSalaryMinor = 1_500_000_00 })).ReadDataAsync();
        Assert.Equal(97_500_00, tax.GetProperty("newRegime").GetProperty("totalMinor").GetInt64());
        await Rejects(c, "finance/tax-estimate", new { grossSalaryMinor = -1 });
    }
}
