using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class FinanceTests(ApiFactory factory)
{
    private static async Task<(Guid Cash, Guid Bank, Guid Salary, Guid Food)> SetupAsync(HttpClient client)
    {
        var accounts = await (await client.GetAsync("/api/v1/accounts")).ReadDataAsync();
        var cash = accounts[0].GetProperty("id").GetGuid();
        var bank = (await (await client.PostJsonAsync("/api/v1/accounts", new { name = "HDFC Savings", accountType = "bank", openingBalanceMinor = 10_000_00, openingDate = "2026-01-01" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var cats = await (await client.GetAsync("/api/v1/categories?pageSize=100")).ReadDataAsync();
        Guid Find(string name) => cats.EnumerateArray().First(c => c.GetProperty("name").GetString() == name).GetProperty("id").GetGuid();
        return (cash, bank, Find("Salary"), Find("Food & Dining"));
    }

    [Fact]
    public async Task Transfers_are_not_counted_as_income_or_expense()
    {
        var (client, _) = await factory.RegisterAsync();
        var (cash, bank, salary, food) = await SetupAsync(client);
        var now = DateTime.UtcNow;

        await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "income", amountMinor = 50_000_00, accountId = bank, categoryId = salary, occurredAtUtc = now });
        await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "transfer", amountMinor = 2_000_00, accountId = bank, toAccountId = cash, occurredAtUtc = now });
        await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 450_75, accountId = cash, categoryId = food, occurredAtUtc = now, merchant = "Cafe" });

        var summary = await (await client.GetAsync($"/api/v1/finance/summary?year={now.Year}&month={now.Month}")).ReadDataAsync();
        Assert.Equal(50_000_00, summary.GetProperty("incomeMinor").GetInt64());
        Assert.Equal(450_75, summary.GetProperty("expenseMinor").GetInt64());

        var balances = await (await client.GetAsync("/api/v1/finance/balances")).ReadDataAsync();
        long Bal(Guid id) => balances.EnumerateArray().First(b => b.GetProperty("accountId").GetGuid() == id).GetProperty("balanceMinor").GetInt64();
        Assert.Equal(58_000_00, Bal(bank));
        Assert.Equal(1_549_25, Bal(cash));

        var net = await (await client.GetAsync("/api/v1/finance/net-worth")).ReadDataAsync();
        Assert.Equal(59_549_25, net.GetProperty("netWorthMinor").GetInt64());
    }

    [Fact]
    public async Task Invalid_money_movements_are_rejected()
    {
        var (client, _) = await factory.RegisterAsync();
        var (cash, bank, salary, food) = await SetupAsync(client);
        var now = DateTime.UtcNow;

        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "transfer", amountMinor = 100, accountId = cash, toAccountId = cash, occurredAtUtc = now })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "transfer", amountMinor = 100, accountId = cash, toAccountId = bank, categoryId = food, occurredAtUtc = now })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = -5, accountId = cash, occurredAtUtc = now })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 100, accountId = cash, categoryId = salary, occurredAtUtc = now })).StatusCode);
    }

    [Fact]
    public async Task Source_linked_transactions_cannot_be_duplicated()
    {
        var (client, _) = await factory.RegisterAsync();
        var (_, bank, salary, _) = await SetupAsync(client);
        var sourceId = Guid.NewGuid();
        var tx = new { transactionType = "income", amountMinor = 80_000_00, accountId = bank, categoryId = salary, occurredAtUtc = DateTime.UtcNow, sourceType = "SalaryRecord", sourceId };

        Assert.Equal(HttpStatusCode.Created, (await client.PostJsonAsync("/api/v1/transactions", tx)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/transactions", tx)).StatusCode);
    }

    [Fact]
    public async Task Budget_status_flags_overspending_and_intelligence_explains_it()
    {
        var (client, _) = await factory.RegisterAsync();
        var (cash, _, _, food) = await SetupAsync(client);
        await client.PostJsonAsync("/api/v1/budgets", new { name = "Food", categoryId = food, limitMinor = 1_000_00, alertThresholdPercent = 80 });
        await client.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 1_200_00, accountId = cash, categoryId = food, occurredAtUtc = DateTime.UtcNow });

        var now = DateTime.UtcNow;
        var summary = await (await client.GetAsync($"/api/v1/finance/summary?year={now.Year}&month={now.Month}")).ReadDataAsync();
        var budget = summary.GetProperty("budgets")[0];
        Assert.True(budget.GetProperty("exceeded").GetBoolean());
        Assert.Equal(-200_00, budget.GetProperty("remainingMinor").GetInt64());

        var insights = await (await client.PostAsync("/api/v1/insights/refresh", null)).ReadDataAsync();
        var insight = insights.EnumerateArray().First(i => i.GetProperty("ruleKey").GetString() == "finance.budget");
        Assert.Contains("₹1,200.00", insight.GetProperty("explanation").GetString());

        // Re-running is idempotent.
        var again = await (await client.PostAsync("/api/v1/insights/refresh", null)).ReadDataAsync();
        Assert.Equal(insights.GetArrayLength(), again.GetArrayLength());
    }

    [Fact]
    public async Task Dashboard_aggregates_all_modules()
    {
        var (client, _) = await factory.RegisterAsync();
        await client.PostJsonAsync("/api/v1/tasks", new { title = "Today", dueAtUtc = DateTime.UtcNow.AddHours(1), priority = "urgent" });

        var dashboard = await (await client.GetAsync("/api/v1/dashboard")).ReadDataAsync();

        Assert.Equal("Test User", dashboard.GetProperty("displayName").GetString());
        Assert.True(dashboard.GetProperty("tasks").GetProperty("priorities").GetArrayLength() >= 1);
        Assert.True(dashboard.TryGetProperty("finance", out _));
        Assert.True(dashboard.TryGetProperty("career", out _));
    }
}

[Collection(ApiCollection.Name)]
public sealed class SyncTests(ApiFactory factory)
{
    [Fact]
    public async Task Push_is_idempotent_and_pull_returns_changes()
    {
        var (client, _) = await factory.RegisterAsync();
        var initial = await (await client.GetAsync("/api/v1/sync/pull?cursor=0")).ReadDataAsync();
        var cursor = initial.GetProperty("nextCursor").GetInt64();
        Assert.True(initial.GetProperty("changes").GetArrayLength() > 0); // seeded categories + cash

        var taskId = Guid.NewGuid();
        var mutationId = Guid.NewGuid();
        var push = new
        {
            deviceId = "test-device",
            mutations = new[]
            {
                new { mutationId, entityType = "TaskItem", entityId = taskId, operation = "upsert", baseVersion = (long?)null, payload = (object)new { title = "Offline task", priority = "medium" } },
            },
        };

        var first = await (await client.PostJsonAsync("/api/v1/sync/push", push)).ReadDataAsync();
        Assert.Equal("applied", first.GetProperty("results")[0].GetProperty("status").GetString());

        var retry = await (await client.PostJsonAsync("/api/v1/sync/push", push)).ReadDataAsync();
        Assert.Equal("duplicate", retry.GetProperty("results")[0].GetProperty("status").GetString());

        var pulled = await (await client.GetAsync($"/api/v1/sync/pull?cursor={cursor}")).ReadDataAsync();
        var change = Assert.Single(pulled.GetProperty("changes").EnumerateArray());
        Assert.Equal(taskId, change.GetProperty("entityId").GetGuid());
        Assert.Equal("Offline task", change.GetProperty("record").GetProperty("title").GetString());
    }

    /// <summary>The rules the app's push order relies on: parents first, and one change per record on the version returned before it.</summary>
    [Fact]
    public async Task Push_needs_parents_first_and_a_delete_on_the_version_the_edit_returned()
    {
        var (client, _) = await factory.RegisterAsync();
        Guid goal = Guid.NewGuid(), task = Guid.NewGuid();
        async Task<List<System.Text.Json.JsonElement>> Push(params (string Type, Guid Id, string Operation, long? Base, object? Payload)[] changes)
        {
            var body = new { mutations = changes.Select(c => new { mutationId = Guid.NewGuid(), entityType = c.Type, entityId = c.Id, operation = c.Operation, baseVersion = c.Base, payload = c.Payload }) };
            return [.. (await (await client.PostJsonAsync("/api/v1/sync/push", body)).ReadDataAsync()).GetProperty("results").EnumerateArray()];
        }

        string? Status(System.Text.Json.JsonElement r) => r.GetProperty("status").GetString();
        (string, Guid, string, long?, object?) newTask = ("TaskItem", task, "upsert", null, new { title = "Task", goalId = goal });
        (string, Guid, string, long?, object?) newGoal = ("Goal", goal, "upsert", null, new { title = "Goal" });

        Assert.Equal("rejected", Status((await Push(newTask))[0]));
        Assert.All(await Push(newGoal, newTask), r => Assert.Equal("applied", Status(r)));

        var edited = (await Push(("TaskItem", task, "upsert", 1, new { title = "Edited", goalId = goal })))[0];
        Assert.Equal("applied", Status(edited));
        Assert.Equal("conflict", Status((await Push(("TaskItem", task, "delete", 1, null)))[0]));
        Assert.Equal("applied", Status((await Push(("TaskItem", task, "delete", edited.GetProperty("version").GetInt64(), null)))[0]));

        // The app deletes a new record without a version when it cannot know whether the first upload arrived.
        Assert.Equal("applied", Status((await Push(("Goal", goal, "delete", null, null)))[0]));
        Assert.Equal("rejected", Status((await Push(("Goal", Guid.NewGuid(), "delete", null, null)))[0]));
    }

    [Fact]
    public async Task Stale_offline_edit_produces_conflict_with_server_copy()
    {
        var (client, _) = await factory.RegisterAsync();
        var created = await (await client.PostJsonAsync("/api/v1/transactions", new
        {
            transactionType = "expense",
            amountMinor = 500_00,
            accountId = (await (await client.GetAsync("/api/v1/accounts")).ReadDataAsync())[0].GetProperty("id").GetGuid(),
            occurredAtUtc = DateTime.UtcNow,
        })).ReadDataAsync();
        var id = created.GetProperty("id").GetGuid();
        var accountId = created.GetProperty("accountId").GetGuid();

        // Device A edits (v1 -> v2).
        await client.PutJsonAsync($"/api/v1/transactions/{id}", new { transactionType = "expense", amountMinor = 600_00, accountId, occurredAtUtc = DateTime.UtcNow, version = 1 });

        // Device B was offline and still has v1.
        var push = new
        {
            mutations = new[]
            {
                new { mutationId = Guid.NewGuid(), entityType = "Transaction", entityId = id, operation = "upsert", baseVersion = (long?)1, payload = (object)new { transactionType = "expense", amountMinor = 700_00, accountId, occurredAtUtc = DateTime.UtcNow } },
            },
        };
        var result = (await (await client.PostJsonAsync("/api/v1/sync/push", push)).ReadDataAsync()).GetProperty("results")[0];

        Assert.Equal("conflict", result.GetProperty("status").GetString());
        Assert.Equal(60_000, result.GetProperty("serverRecord").GetProperty("amountMinor").GetInt64());
        var current = await (await client.GetAsync($"/api/v1/transactions/{id}")).ReadDataAsync();
        Assert.Equal(60_000, current.GetProperty("amountMinor").GetInt64());
    }

    [Fact]
    public async Task Sync_clients_run_hooks_locally_so_server_does_not_duplicate_them()
    {
        var (client, _) = await factory.RegisterAsync();
        var company = (await (await client.PostJsonAsync("/api/v1/companies", new { name = "Beta" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var app = (await (await client.PostJsonAsync("/api/v1/job-applications", new { companyId = company, jobTitle = "SDE", stage = "applied" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var push = new
        {
            mutations = new[]
            {
                new { mutationId = Guid.NewGuid(), entityType = "Interview", entityId = Guid.NewGuid(), operation = "upsert", baseVersion = (long?)null, payload = (object)new { jobApplicationId = app, roundName = "Synced round", scheduledAtUtc = DateTime.UtcNow.AddDays(2) } },
            },
        };
        var result = (await (await client.PostJsonAsync("/api/v1/sync/push", push)).ReadDataAsync()).GetProperty("results")[0];
        Assert.Equal("applied", result.GetProperty("status").GetString());

        var tasks = await (await client.GetAsync("/api/v1/tasks?q=Synced")).ReadDataAsync();
        Assert.Equal(0, tasks.GetArrayLength());
    }

    [Fact]
    public async Task Interview_creates_preparation_task_and_stage_history()
    {
        var (client, _) = await factory.RegisterAsync();
        var company = (await (await client.PostJsonAsync("/api/v1/companies", new { name = "Acme" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var app = (await (await client.PostJsonAsync("/api/v1/job-applications", new { companyId = company, jobTitle = ".NET Developer", stage = "applied" })).ReadDataAsync()).GetProperty("id").GetGuid();

        var interview = await client.PostJsonAsync("/api/v1/interviews", new { jobApplicationId = app, roundName = "Technical 1", roundType = "technical", scheduledAtUtc = DateTime.UtcNow.AddDays(3) });
        Assert.Equal(HttpStatusCode.Created, interview.StatusCode);

        var tasks = await (await client.GetAsync("/api/v1/tasks?q=Technical")).ReadDataAsync();
        var prep = Assert.Single(tasks.EnumerateArray());
        Assert.Equal("interviewPrep", prep.GetProperty("kind").GetString());

        var application = await (await client.GetAsync($"/api/v1/job-applications/{app}")).ReadDataAsync();
        Assert.Equal("interviewScheduled", application.GetProperty("stage").GetString());

        var history = await (await client.GetAsync("/api/v1/application-stage-changes")).ReadDataAsync();
        Assert.Equal(2, history.GetArrayLength());
    }
}
