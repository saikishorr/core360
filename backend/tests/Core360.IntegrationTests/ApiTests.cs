using Microsoft.Extensions.DependencyInjection;
using Microsoft.EntityFrameworkCore;
using Core360.Application.Entities;
using Core360.Domain.CareerOS;
using Core360.Infrastructure.Persistence;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class AuthTests(ApiFactory factory)
{
    [Fact]
    public async Task Register_seeds_default_categories_and_cash_account()
    {
        var (client, _) = await factory.RegisterAsync();

        var categories = await (await client.GetAsync("/api/v1/categories?pageSize=100")).ReadDataAsync();
        var accounts = await (await client.GetAsync("/api/v1/accounts")).ReadDataAsync();

        Assert.True(categories.GetArrayLength() >= 15);
        Assert.Equal("Cash", accounts[0].GetProperty("name").GetString());
    }

    [Fact]
    public async Task Weak_password_and_duplicate_email_are_rejected()
    {
        var client = factory.CreateClient();
        var weak = await client.PostAsJsonAsync("/api/v1/auth/register", new { email = "weak@example.com", password = "short", displayName = "W" });
        Assert.Equal(HttpStatusCode.BadRequest, weak.StatusCode);

        var email = $"dup{Guid.NewGuid():N}@example.com";
        await factory.RegisterAsync(email);
        var dup = await client.PostAsJsonAsync("/api/v1/auth/register", new { email, password = "Passw0rd!123", displayName = "D" });
        Assert.Equal(HttpStatusCode.BadRequest, dup.StatusCode);
    }

    [Fact]
    public async Task Login_failure_is_generic_and_protected_endpoints_require_token()
    {
        var client = factory.CreateClient();
        var res = await client.PostAsJsonAsync("/api/v1/auth/login", new { email = "nobody@example.com", password = "Wrong123456" });
        Assert.Equal(HttpStatusCode.Unauthorized, res.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/tasks")).StatusCode);
    }

    [Fact]
    public async Task Refresh_rotates_tokens_and_reuse_revokes_family()
    {
        var (client, auth) = await factory.RegisterAsync();
        var original = auth.GetProperty("refreshToken").GetString();

        var first = await client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = original });
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        var rotated = (await first.ReadDataAsync()).GetProperty("refreshToken").GetString();
        Assert.NotEqual(original, rotated);

        // Replaying the old token is treated as theft and revokes the rotated token too.
        var replay = await client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = original });
        Assert.Equal(HttpStatusCode.Unauthorized, replay.StatusCode);
        var afterReplay = await client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = rotated });
        Assert.Equal(HttpStatusCode.Unauthorized, afterReplay.StatusCode);
    }

    [Fact]
    public async Task Account_lockout_after_repeated_failures()
    {
        var email = $"lock{Guid.NewGuid():N}@example.com";
        await factory.RegisterAsync(email);
        var client = factory.CreateClient();
        for (var i = 0; i < 5; i++)
        {
            await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password = "Wrong123456" });
        }

        var correct = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password = "Passw0rd!123" });
        Assert.Equal(HttpStatusCode.Unauthorized, correct.StatusCode);
    }

    [Fact]
    public async Task Delete_account_removes_all_data()
    {
        var email = $"del{Guid.NewGuid():N}@example.com";
        var (client, _) = await factory.RegisterAsync(email);
        await client.PostJsonAsync("/api/v1/tasks", new { title = "Something" });

        var wrong = await client.PostJsonAsync("/api/v1/account/delete", new { password = "nope" });
        Assert.Equal(HttpStatusCode.BadRequest, wrong.StatusCode);

        var ok = await client.PostJsonAsync("/api/v1/account/delete", new { password = "Passw0rd!123" });
        Assert.Equal(HttpStatusCode.OK, ok.StatusCode);

        var login = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new { email, password = "Passw0rd!123" });
        Assert.Equal(HttpStatusCode.Unauthorized, login.StatusCode);
    }

    [Fact]
    public async Task Export_contains_user_records()
    {
        var (client, _) = await factory.RegisterAsync();
        await client.PostJsonAsync("/api/v1/notes", new { title = "Exported note", content = "hello", entryDate = "2026-01-01" });

        var json = await client.GetFromJsonAsync<JsonElement>("/api/v1/account/export");

        Assert.Equal("core360-export", json.GetProperty("format").GetString());
        Assert.Equal("Exported note", json.GetProperty("data").GetProperty("Note")[0].GetProperty("title").GetString());
    }
}

[Collection(ApiCollection.Name)]
public sealed class IsolationAndCrudTests(ApiFactory factory)
{
    [Fact]
    public async Task Users_cannot_read_or_modify_each_others_records()
    {
        var (alice, _) = await factory.RegisterAsync();
        var (bob, _) = await factory.RegisterAsync();

        var created = await (await alice.PostJsonAsync("/api/v1/tasks", new { title = "Alice private task", priority = "high" })).ReadDataAsync();
        var id = created.GetProperty("id").GetGuid();

        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync($"/api/v1/tasks/{id}")).StatusCode);
        Assert.Equal(0, (await (await bob.GetAsync("/api/v1/tasks")).ReadDataAsync()).GetArrayLength());

        // Bob cannot take over Alice's id either via update or via create-with-id.
        var hijack = await bob.PutJsonAsync($"/api/v1/tasks/{id}", new { title = "pwned", version = 1 });
        Assert.NotEqual(HttpStatusCode.OK, hijack.StatusCode);
        var hijackCreate = await bob.PostJsonAsync("/api/v1/tasks", new { id, title = "pwned" });
        Assert.NotEqual(HttpStatusCode.Created, hijackCreate.StatusCode);

        var stillAlice = await (await alice.GetAsync($"/api/v1/tasks/{id}")).ReadDataAsync();
        Assert.Equal("Alice private task", stillAlice.GetProperty("title").GetString());
    }

    [Fact]
    public async Task Foreign_keys_must_reference_own_records()
    {
        var (alice, _) = await factory.RegisterAsync();
        var (bob, _) = await factory.RegisterAsync();
        var goal = await (await alice.PostJsonAsync("/api/v1/goals", new { title = "Alice goal" })).ReadDataAsync();

        var res = await bob.PostJsonAsync("/api/v1/tasks", new { title = "Link", goalId = goal.GetProperty("id").GetGuid() });

        Assert.Equal(HttpStatusCode.BadRequest, res.StatusCode);
    }

    [Fact]
    public async Task Update_requires_matching_version_and_never_silently_overwrites()
    {
        var (client, _) = await factory.RegisterAsync();
        var task = await (await client.PostJsonAsync("/api/v1/tasks", new { title = "v1" })).ReadDataAsync();
        var id = task.GetProperty("id").GetGuid();

        var ok = await client.PutJsonAsync($"/api/v1/tasks/{id}", new { title = "v2", version = 1 });
        Assert.Equal(HttpStatusCode.OK, ok.StatusCode);
        Assert.Equal(2, (await ok.ReadDataAsync()).GetProperty("version").GetInt64());

        var stale = await client.PutJsonAsync($"/api/v1/tasks/{id}", new { title = "stale", version = 1 });
        Assert.Equal(HttpStatusCode.Conflict, stale.StatusCode);
        var body = await stale.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("v2", body.GetProperty("error").GetProperty("current").GetProperty("title").GetString());
    }

    [Fact]
    public async Task Soft_delete_hides_record_and_search_finds_others()
    {
        var (client, _) = await factory.RegisterAsync();
        var a = await (await client.PostJsonAsync("/api/v1/tasks", new { title = "Renew passport" })).ReadDataAsync();
        await client.PostJsonAsync("/api/v1/notes", new { title = "Passport documents list", entryDate = "2026-02-02" });

        var del = await client.DeleteAsync($"/api/v1/tasks/{a.GetProperty("id").GetGuid()}");
        Assert.Equal(HttpStatusCode.OK, del.StatusCode);

        var results = await (await client.GetAsync("/api/v1/search?q=passport")).ReadDataAsync();
        Assert.Single(results.EnumerateArray());
        Assert.Equal("Note", results[0].GetProperty("entityType").GetString());
    }

    [Fact]
    public async Task Search_takes_wildcards_literally_and_compiles_one_query_for_all_words()
    {
        using var scope = factory.Services.CreateScope();
        var projects = scope.ServiceProvider.GetRequiredService<AppDbContext>().Set<Project>();
        string Sql(string term) => projects.Where(EntityQueryService.BuildSearchPredicate<Project>(["Name", "Description"], term)).CreateDbCommand().CommandText;
        Assert.Equal(Sql("alpha"), Sql("beta"));

        var (client, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.Created, (await client.PostJsonAsync("/api/v1/notes", new { title = "100% done_here", entryDate = "2026-02-02" })).StatusCode);
        foreach (var (word, found) in new[] { ("0% D", 1), ("e_h", 1), ("%%", 0), ("o_h", 0), ("' OR 1=1 --", 0) })
        {
            var hits = await (await client.GetAsync($"/api/v1/search?q={Uri.EscapeDataString(word)}")).ReadDataAsync();
            Assert.Equal(found, hits.GetArrayLength());
        }
    }

    [Fact]
    public async Task Validation_errors_use_standard_envelope()
    {
        var (client, _) = await factory.RegisterAsync();
        var res = await client.PostJsonAsync("/api/v1/tasks", new { title = "", recurrenceRule = "FREQ=SOMETIMES" });
        Assert.Equal(HttpStatusCode.BadRequest, res.StatusCode);
        var body = await res.Content.ReadFromJsonAsync<JsonElement>();
        Assert.False(body.GetProperty("success").GetBoolean());
        var details = body.GetProperty("error").GetProperty("details");
        Assert.True(details.TryGetProperty("title", out _));
        Assert.True(details.TryGetProperty("recurrenceRule", out _));
    }

    /// <summary>Shared vectors with mobile/test/local_store_sync_test.dart: repeats follow the user's calendar, not UTC.</summary>
    [Theory]
    [InlineData("Asia/Kolkata", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "2026-01-09T20:00:00Z", "2026-01-11T20:00:00Z")] // Saturday 01:30 in India, still Friday in UTC
    [InlineData("Asia/Kolkata", "FREQ=MONTHLY", "2026-01-30T20:00:00Z", "2026-02-27T20:00:00Z")] // 31 January to 28 February
    [InlineData("Asia/Kolkata", "FREQ=YEARLY", "2028-02-29T04:30:00Z", "2029-02-28T04:30:00Z")] // leap day
    [InlineData("America/New_York", "FREQ=DAILY", "2026-03-07T14:00:00Z", "2026-03-08T13:00:00Z")] // 09:00 stays 09:00 when the clocks change
    [InlineData("America/New_York", "FREQ=DAILY", "2026-03-07T07:30:00Z", "2026-03-08T07:30:00Z")] // 02:30 does not exist that day: 03:30
    public async Task Repeating_tasks_follow_the_users_own_time_zone(string timeZone, string rule, string due, string expected)
    {
        var (client, _) = await factory.RegisterAsync();
        (await client.PutJsonAsync("/api/v1/account/profile", new { timeZone })).EnsureSuccessStatusCode();
        var id = (await (await client.PostJsonAsync("/api/v1/tasks", new { title = "Repeat", recurrenceRule = rule, dueAtUtc = due })).ReadDataAsync()).GetProperty("id").GetGuid();
        (await client.PutJsonAsync($"/api/v1/tasks/{id}", new { title = "Repeat", recurrenceRule = rule, dueAtUtc = due, status = "done", version = 1 })).EnsureSuccessStatusCode();

        var next = Assert.Single((await (await client.GetAsync("/api/v1/tasks?pageSize=100")).ReadDataAsync()).EnumerateArray(), t => t.GetProperty("id").GetGuid() != id);
        Assert.Equal(DateTime.Parse(expected).ToUniversalTime(), next.GetProperty("dueAtUtc").GetDateTime().ToUniversalTime());
    }

    [Fact]
    public async Task Readiness_includes_the_database_and_liveness_does_not()
    {
        var client = factory.CreateClient();
        Assert.Equal("Healthy", await client.GetStringAsync("/health"));
        Assert.Equal("Healthy", await client.GetStringAsync("/health/ready"));

        using var broken = factory.WithWebHostBuilder(b => b.ConfigureServices(s => s.AddScoped(_ =>
            new DbContextOptionsBuilder<AppDbContext>().UseSqlite("DataSource=/no/such/folder/core360.db;Mode=ReadOnly").Options)));
        using var brokenClient = broken.Server.CreateClient();
        Assert.Equal(HttpStatusCode.OK, (await brokenClient.GetAsync("/health")).StatusCode);
        var ready = await brokenClient.GetAsync("/health/ready");
        Assert.Equal(HttpStatusCode.ServiceUnavailable, ready.StatusCode);
        Assert.Equal("Unhealthy", await ready.Content.ReadAsStringAsync()); // no server or path details
    }

    [Fact]
    public async Task Completing_recurring_task_creates_next_occurrence()
    {
        var (client, _) = await factory.RegisterAsync();
        var due = new DateTime(2026, 3, 6, 12, 0, 0, DateTimeKind.Utc);
        var task = await (await client.PostJsonAsync("/api/v1/tasks", new { title = "Weekly review", recurrenceRule = "FREQ=WEEKLY", dueAtUtc = due })).ReadDataAsync();
        var id = task.GetProperty("id").GetGuid();

        var done = await client.PutJsonAsync($"/api/v1/tasks/{id}", new { title = "Weekly review", recurrenceRule = "FREQ=WEEKLY", dueAtUtc = due, status = "done", version = 1 });
        Assert.Equal(HttpStatusCode.OK, done.StatusCode);

        var all = await (await client.GetAsync("/api/v1/tasks?q=Weekly")).ReadDataAsync();
        var next = all.EnumerateArray().Single(t => t.GetProperty("status").GetString() == "todo");
        Assert.Equal(due.AddDays(7), next.GetProperty("dueAtUtc").GetDateTime().ToUniversalTime());
    }

    [Fact]
    public async Task Task_dependency_cycles_are_rejected()
    {
        var (client, _) = await factory.RegisterAsync();
        var a = (await (await client.PostJsonAsync("/api/v1/tasks", new { title = "A" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var b = (await (await client.PostJsonAsync("/api/v1/tasks", new { title = "B" })).ReadDataAsync()).GetProperty("id").GetGuid();

        Assert.Equal(HttpStatusCode.Created, (await client.PostJsonAsync("/api/v1/task-dependencies", new { taskId = a, dependsOnTaskId = b })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostJsonAsync("/api/v1/task-dependencies", new { taskId = b, dependsOnTaskId = a })).StatusCode);
    }
}
