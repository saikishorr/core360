using System.Net;
using System.Text.Json;
using Core360.Domain.Platform;
using Core360.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.IntegrationTests;

/// <summary>Sync behaviour that only shows with real concurrent transactions.</summary>
[Collection(ApiCollection.Name)]
public sealed class PostgresSyncTests(ApiFactory factory)
{
    private static async Task<Guid> CreateNoteAsync(HttpClient client, string title) =>
        (await (await client.PostJsonAsync("/api/v1/notes", new { title, entryDate = "2026-01-01" })).ReadDataAsync()).GetProperty("id").GetGuid();

    private static Guid UserId(JsonElement auth) => auth.GetProperty("user").GetProperty("id").GetGuid();

    private static SyncChange NoteChange(Guid userId, Guid id) => new() { UserId = userId, EntityType = "Note", EntityId = id, Version = 1, ChangedAtUtc = DateTime.UtcNow };

    private static async Task<(HashSet<Guid> Ids, long Cursor)> PullAsync(HttpClient client, long cursor)
    {
        var page = await (await client.GetAsync($"/api/v1/sync/pull?cursor={cursor}")).ReadDataAsync();
        return ([.. page.GetProperty("changes").EnumerateArray().Select(c => c.GetProperty("entityId").GetGuid())], page.GetProperty("nextCursor").GetInt64());
    }

    [PostgresFact]
    public async Task A_change_that_commits_late_is_not_skipped_by_another_devices_pull()
    {
        var (client, auth) = await factory.RegisterAsync();
        var user = UserId(auth);
        Guid slow = await CreateNoteAsync(client, "slow"), fast = await CreateNoteAsync(client, "fast");
        var (_, start) = await PullAsync(client, 0);

        using var scopeA = factory.Services.CreateScope();
        using var scopeB = factory.Services.CreateScope();
        var a = scopeA.ServiceProvider.GetRequiredService<AppDbContext>();
        var b = scopeB.ServiceProvider.GetRequiredService<AppDbContext>();
        await using var transaction = await a.Database.BeginTransactionAsync();
        a.SyncChanges.Add(NoteChange(user, slow));
        await a.SaveChangesAsync(); // has its sequence number, not committed yet
        b.SyncChanges.Add(NoteChange(user, fast));
        var second = b.SaveChangesAsync();
        await Task.WhenAny(second, Task.Delay(500));

        var (seen, cursor) = await PullAsync(client, start); // the other device pulls right now
        await transaction.CommitAsync();
        await second;
        seen.UnionWith((await PullAsync(client, cursor)).Ids);

        Assert.Equal([slow, fast], seen.OrderBy(id => id == slow ? 0 : 1));
    }

    [PostgresFact]
    public async Task Users_do_not_wait_for_each_other()
    {
        var (clientA, authA) = await factory.RegisterAsync();
        var (clientB, _) = await factory.RegisterAsync();
        using var scope = factory.Services.CreateScope();
        var a = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await using var transaction = await a.Database.BeginTransactionAsync();
        a.SyncChanges.Add(NoteChange(UserId(authA), Guid.NewGuid()));
        await a.SaveChangesAsync();

        await CreateNoteAsync(clientB, "not blocked").WaitAsync(TimeSpan.FromSeconds(10));
    }

    [PostgresFact]
    public async Task Concurrent_pushes_all_reach_a_device_that_pulls_meanwhile()
    {
        var (client, _) = await factory.RegisterAsync();
        var (_, cursor) = await PullAsync(client, 0);
        var ids = Enumerable.Range(0, 120).Select(_ => Guid.NewGuid()).ToList();
        var pushes = Task.WhenAll(ids.Chunk(10).Select(chunk => client.PostJsonAsync("/api/v1/sync/push", new
        {
            mutations = chunk.Select(id => new { mutationId = Guid.NewGuid(), entityType = "Note", entityId = id, operation = "upsert", payload = new { title = "n", entryDate = "2026-01-01" } }),
        })));

        var seen = new HashSet<Guid>();
        bool done;
        do
        {
            done = pushes.IsCompleted;
            (var page, cursor) = await PullAsync(client, cursor);
            seen.UnionWith(page);
        }
        while (!done);

        Assert.All(await pushes, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));
        Assert.Empty(ids.Except(seen));
    }

    [PostgresTheory]
    [InlineData("pg_cancel_backend")] // statement timeout or an administrator cancelling the query
    [InlineData("pg_terminate_backend")] // database restart or failover
    public async Task A_database_interruption_is_reported_as_temporary_and_the_retry_succeeds(string interrupt)
    {
        var (client, _) = await factory.RegisterAsync();
        var id = await CreateNoteAsync(client, "v1");
        var push = new
        {
            mutations = new[] { new { mutationId = Guid.NewGuid(), entityType = "Note", entityId = id, operation = "upsert", baseVersion = 1, payload = new { title = "v2", entryDate = "2026-01-01" } } },
        };

        using var scope = factory.Services.CreateScope();
        using var otherScope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var admin = otherScope.ServiceProvider.GetRequiredService<AppDbContext>(); // the activity view is frozen inside a transaction
        HttpResponseMessage response;
        await using (var transaction = await db.Database.BeginTransactionAsync())
        {
            await db.Database.ExecuteSqlAsync($"""SELECT 1 FROM notes WHERE "Id" = {id} FOR UPDATE""");
            var pending = client.PostJsonAsync("/api/v1/sync/push", push);
            var interrupted = 0;
            for (var i = 0; i < 100 && interrupted == 0; i++)
            {
                await Task.Delay(50);
#pragma warning disable EF1002 // fixed test values
                interrupted = (await admin.Database.SqlQueryRaw<bool>($"SELECT {interrupt}(pid) AS \"Value\" FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'").ToListAsync()).Count;
#pragma warning restore EF1002
            }

            Assert.Equal(1, interrupted);
            response = await pending;
        }

        Assert.True(response.StatusCode == HttpStatusCode.ServiceUnavailable, $"{(int)response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
        var retry = await (await client.PostJsonAsync("/api/v1/sync/push", push)).ReadDataAsync();
        Assert.Equal("applied", retry.GetProperty("results")[0].GetProperty("status").GetString());
    }
}
