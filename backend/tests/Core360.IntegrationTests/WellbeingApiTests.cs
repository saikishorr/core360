using System.Net;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class WellbeingApiTests(ApiFactory factory)
{
    private static object Push(params (string Type, Guid Id, object Payload)[] items) => new
    {
        deviceId = "test-device",
        mutations = items.Select(i => new { mutationId = Guid.NewGuid(), entityType = i.Type, entityId = i.Id, operation = "upsert", baseVersion = (long?)null, payload = i.Payload }).ToArray(),
    };

    [Fact]
    public async Task Offline_energy_check_ins_sync_later_and_invalid_levels_are_rejected()
    {
        var (c, _) = await factory.RegisterAsync();
        var ok = Guid.NewGuid();
        var bad = Guid.NewGuid();
        var at = DateTime.UtcNow.AddHours(-5);
        var res = await (await c.PostJsonAsync("/api/v1/sync/push", Push(
            ("EnergyCheckIn", ok, new { atUtc = at, level = 2, context = "shiftEnd", note = "long night" }),
            ("EnergyCheckIn", bad, new { atUtc = at, level = 7, context = "manual" })))).ReadDataAsync();

        Assert.Equal("applied", res.GetProperty("results")[0].GetProperty("status").GetString());
        Assert.Equal("rejected", res.GetProperty("results")[1].GetProperty("status").GetString());
        var stored = await (await c.GetAsync($"/api/v1/energy-check-ins/{ok}")).ReadDataAsync();
        Assert.Equal(2, stored.GetProperty("level").GetInt32());
        Assert.Equal("shiftEnd", stored.GetProperty("context").GetString());
    }

    [Fact]
    public async Task Sleep_records_keep_source_and_interruptions_and_weight_goals_need_a_target()
    {
        var (c, _) = await factory.RegisterAsync();
        var sleep = await c.PostJsonAsync("/api/v1/health-records", new
        {
            date = "2026-03-11", metric = "sleep", value = 450, unit = "min", startUtc = "2026-03-10T18:00:00Z", endUtc = "2026-03-11T01:30:00Z",
            source = "phoneSignals", interruptions = 2,
        });
        Assert.Equal(HttpStatusCode.Created, sleep.StatusCode);
        var body = await sleep.ReadDataAsync();
        Assert.Equal("phoneSignals", body.GetProperty("source").GetString());
        Assert.Equal(2, body.GetProperty("interruptions").GetInt32());

        var water = await c.PostJsonAsync("/api/v1/health-records", new { date = "2026-03-11", metric = "water", value = 500, unit = "ml", interruptions = 1 });
        Assert.Equal(HttpStatusCode.BadRequest, water.StatusCode);

        var noTarget = await c.PostJsonAsync("/api/v1/goals", new { title = "Lose weight", area = "health", horizon = "shortTerm", status = "inProgress", targetMetric = "weight" });
        Assert.Equal(HttpStatusCode.BadRequest, noTarget.StatusCode);
        var goal = await c.PostJsonAsync("/api/v1/goals", new { title = "Lose weight", area = "health", horizon = "shortTerm", status = "inProgress", targetMetric = "weight", targetValue = 72.5 });
        Assert.Equal(HttpStatusCode.Created, goal.StatusCode);
    }
}

[Collection(ApiCollection.Name)]
public sealed class CloseOutApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Close_out_logs_feed_adherence_and_a_day_closes_only_once()
    {
        var (c, _) = await factory.RegisterAsync();
        var template = (await (await c.PostJsonAsync("/api/v1/routine-templates", new { name = "Night", appliesTo = "shiftDay" })).ReadDataAsync()).GetProperty("id").GetGuid();
        await c.PostJsonAsync("/api/v1/routine-items", new { routineTemplateId = template, title = "Study", kind = "study", anchor = "shiftEnd", offsetMinutes = 540, durationMinutes = 60 });
        await c.PostJsonAsync("/api/v1/routine-items", new { routineTemplateId = template, title = "Dinner", kind = "meal", anchor = "shiftStart", offsetMinutes = -90, durationMinutes = 30 });
        await c.PostJsonAsync("/api/v1/shifts", new { shiftDate = "2026-03-10", shiftType = "night", status = "scheduled", startUtc = "2026-03-10T15:30:00Z", endUtc = "2026-03-10T23:30:00Z" });

        var events = await (await c.GetAsync("/api/v1/events?pageSize=50")).ReadDataAsync();
        var study = events.EnumerateArray().Single(e => e.GetProperty("title").GetString() == "Study");
        var log = await c.PostJsonAsync("/api/v1/routine-logs", new
        {
            date = "2026-03-10", calendarEventId = study.GetProperty("id").GetGuid(), kind = "study", title = "Study", status = "partial", plannedMinutes = 60, actualMinutes = 35,
        });
        Assert.Equal(HttpStatusCode.Created, log.StatusCode);
        var skippedWithTime = await c.PostJsonAsync("/api/v1/routine-logs", new { date = "2026-03-10", kind = "meal", title = "Dinner", status = "skipped", plannedMinutes = 30, actualMinutes = 10 });
        Assert.Equal(HttpStatusCode.BadRequest, skippedWithTime.StatusCode);

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/close-outs", new { date = "2026-03-10", completedAtUtc = "2026-03-11T00:00:00Z" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/close-outs", new { date = "2026-03-10", completedAtUtc = "2026-03-11T00:05:00Z" })).StatusCode);

        var a = await (await c.GetAsync("/api/v1/dashboard/adherence?from=2026-03-10&to=2026-03-10")).ReadDataAsync();
        Assert.Equal(2, a.GetProperty("plannedItems").GetInt32());
        Assert.Equal(25, a.GetProperty("completedPercent").GetInt32());
        Assert.Equal(60, a.GetProperty("studyPlannedMinutes").GetInt32());
        Assert.Equal(35, a.GetProperty("studyActualMinutes").GetInt32());
        Assert.Equal(1, a.GetProperty("closeOutStreak").GetInt32());
    }
}

[Collection(ApiCollection.Name)]
public sealed class SignalApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Signal_days_sync_when_opted_in_and_bad_aggregates_are_rejected()
    {
        var (c, _) = await factory.RegisterAsync();
        var ok = await c.PostJsonAsync("/api/v1/signal-days", new
        {
            date = "2026-03-11", screenOnMinutes = 212, unlockCount = 41, longestFreeMinutes = 333,
            longestFreeStartUtc = "2026-03-10T19:42:00Z", longestFreeEndUtc = "2026-03-11T01:15:00Z",
            notificationsByHour = string.Join(',', Enumerable.Repeat(1, 24)),
        });
        Assert.Equal(HttpStatusCode.Created, ok.StatusCode);

        var badHours = await c.PostJsonAsync("/api/v1/signal-days", new { date = "2026-03-12", notificationsByHour = "1,2,3" });
        Assert.Equal(HttpStatusCode.BadRequest, badHours.StatusCode);
        var badMinutes = await c.PostJsonAsync("/api/v1/signal-days", new { date = "2026-03-13", screenOnMinutes = 2000 });
        Assert.Equal(HttpStatusCode.BadRequest, badMinutes.StatusCode);
        var duplicateDate = await c.PostJsonAsync("/api/v1/signal-days", new { date = "2026-03-11", unlockCount = 1 });
        Assert.Equal(HttpStatusCode.BadRequest, duplicateDate.StatusCode); // unique per day
    }
}

[Collection(ApiCollection.Name)]
public sealed class DraftApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Drafts_post_once_cannot_be_reopened_and_never_count_as_spending()
    {
        var (c, _) = await factory.RegisterAsync();
        var cash = (await (await c.GetAsync("/api/v1/accounts")).ReadDataAsync())[0].GetProperty("id").GetGuid();
        var now = DateTime.UtcNow.AddMinutes(-5);
        var draft = await (await c.PostJsonAsync("/api/v1/transaction-drafts", new
        {
            status = "pending", direction = "debit", kind = "foodDelivery", amountMinor = 45_000, merchant = "Swiggy", occurredAtUtc = now, dedupeKey = "DEBIT:45000:1:swiggy",
        })).ReadDataAsync();
        var draftId = draft.GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/transaction-drafts", new
        {
            status = "pending", direction = "debit", kind = "payment", amountMinor = 45_000, occurredAtUtc = now, dedupeKey = "DEBIT:45000:1:swiggy",
        })).StatusCode);

        var before = await (await c.GetAsync($"/api/v1/finance/summary?year={now.Year}&month={now.Month}")).ReadDataAsync();
        Assert.Equal(0, before.GetProperty("expenseMinor").GetInt64());

        var tx = new { transactionType = "expense", amountMinor = 45_000, accountId = cash, occurredAtUtc = now, merchant = "Swiggy", sourceType = "TransactionDraft", sourceId = draftId };
        var created = await (await c.PostJsonAsync("/api/v1/transactions", tx)).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/transactions", tx)).StatusCode); // posted only once

        var confirm = new Dictionary<string, object?>
        {
            ["status"] = "confirmed", ["direction"] = "debit", ["kind"] = "foodDelivery", ["amountMinor"] = 45_000, ["merchant"] = "Swiggy", ["occurredAtUtc"] = now,
            ["dedupeKey"] = "DEBIT:45000:1:swiggy", ["transactionId"] = created.GetProperty("id").GetGuid(), ["version"] = draft.GetProperty("version").GetInt64(),
        };
        var confirmed = await c.PutJsonAsync($"/api/v1/transaction-drafts/{draftId}", confirm);
        Assert.Equal(HttpStatusCode.OK, confirmed.StatusCode);
        var reopen = new Dictionary<string, object?>(confirm) { ["status"] = "pending", ["version"] = (await confirmed.ReadDataAsync()).GetProperty("version").GetInt64() };
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/transaction-drafts/{draftId}", reopen)).StatusCode);

        var after = await (await c.GetAsync($"/api/v1/finance/summary?year={now.Year}&month={now.Month}")).ReadDataAsync();
        Assert.Equal(45_000, after.GetProperty("expenseMinor").GetInt64());
    }
}

[Collection(ApiCollection.Name)]
public sealed class ShiftWorkInsightTests(ApiFactory factory)
{
    [Fact]
    public async Task Engine_explains_energy_and_subscription_insights_with_approvable_actions()
    {
        var (c, _) = await factory.RegisterAsync();
        var cash = (await (await c.GetAsync("/api/v1/accounts")).ReadDataAsync())[0].GetProperty("id").GetGuid();
        var ist = TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata");
        var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, ist));
        for (var i = 1; i <= 7; i++)
        {
            var date = today.AddDays(-i);
            await c.PostJsonAsync("/api/v1/health-records", new { date = date.ToString("yyyy-MM-dd"), metric = "sleep", value = i <= 3 ? 300 : 450, unit = "min" });
            var at = TimeZoneInfo.ConvertTimeToUtc(date.ToDateTime(new TimeOnly(15, 0)), ist);
            await c.PostJsonAsync("/api/v1/energy-check-ins", new { atUtc = at, level = i <= 3 ? 2 : 4, context = "manual" });
        }

        foreach (var daysAgo in new[] { 60, 30, 0 })
        {
            await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 649_00, accountId = cash, occurredAtUtc = DateTime.UtcNow.AddDays(-daysAgo).AddMinutes(-1), merchant = "NETFLIX" });
        }

        var insights = await (await c.PostJsonAsync("/api/v1/insights/refresh", new { })).ReadDataAsync();
        var list = insights.EnumerateArray().ToList();
        var energy = list.Single(i => i.GetProperty("ruleKey").GetString() == "life.energy_sleep");
        Assert.Contains("2.0/5 (3 check-ins)", energy.GetProperty("explanation").GetString());
        Assert.Contains("\"entityType\":\"Reminder\"", energy.GetProperty("suggestedActionJson").GetString());

        var sub = list.Single(i => i.GetProperty("ruleKey").GetString() == "finance.subscription_candidate");
        Assert.Contains("3 payments", sub.GetProperty("explanation").GetString());
        Assert.Contains("\"entityType\":\"Subscription\"", sub.GetProperty("suggestedActionJson").GetString());

        // Nothing was created: actions apply only after approval.
        var subs = await (await c.GetAsync("/api/v1/subscriptions")).ReadDataAsync();
        Assert.Equal(0, subs.GetArrayLength());
    }
}
