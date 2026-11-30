using System.Net;
using System.Text.Json;
using Core360.Domain.Common;
namespace Core360.IntegrationTests;
[Collection(ApiCollection.Name)]
public class WorkoutHabitApiTests(ApiFactory factory)
{
    private static async Task<JsonElement> Create(HttpClient c, string resource, object body)
    {
        var r = await c.PostJsonAsync($"/api/v1/{resource}", body);
        Assert.True(r.StatusCode == HttpStatusCode.Created, await r.Content.ReadAsStringAsync());
        return await r.ReadDataAsync();
    }
    private static object Session(int minutes = 32, string status = "completed", long version = 0) => new {
        routineName = "Full Body A", date = "2026-11-29", startedAtUtc = "2026-11-29T20:00:00Z",
        endedAtUtc = new DateTime(2026, 11, 29, 20, 0, 0, DateTimeKind.Utc).AddMinutes(minutes), status, activeSeconds = 600, results = "[]", version };
    [Fact]
    public async Task Session_replays_caps_deletion_manual_ownership_and_user_scope()
    {
        var (c, _) = await factory.RegisterAsync();
        var habit = await Create(c, "habits", new { name = "Exercise", startDate = "2026-11-01", autoCompleteSource = "workout", targetCount = 2 });
        var hid = habit.GetProperty("id").GetGuid();
        var lid = WorkoutHabitRules.LogId(hid, new(2026, 11, 30));
        async Task<JsonElement> Log() => await (await c.GetAsync($"/api/v1/habit-logs/{lid}")).ReadDataAsync();
        var first = await Create(c, "workout-sessions", Session());
        Assert.Equal(1, (await Log()).GetProperty("count").GetInt32());
        var sid = first.GetProperty("id").GetGuid();
        var update = await c.PutJsonAsync($"/api/v1/workout-sessions/{sid}", Session(version: first.GetProperty("version").GetInt64()));
        Assert.Equal(HttpStatusCode.OK, update.StatusCode);
        Assert.Equal(1, (await Log()).GetProperty("count").GetInt32());
        var second = await Create(c, "workout-sessions", Session());
        var third = await Create(c, "workout-sessions", Session());
        Assert.Equal(2, (await Log()).GetProperty("count").GetInt32());
        (await c.DeleteAsync($"/api/v1/workout-sessions/{third.GetProperty("id").GetGuid()}")).EnsureSuccessStatusCode();
        Assert.Equal(2, (await Log()).GetProperty("count").GetInt32());
        (await c.DeleteAsync($"/api/v1/workout-sessions/{second.GetProperty("id").GetGuid()}")).EnsureSuccessStatusCode();
        Assert.Equal(1, (await Log()).GetProperty("count").GetInt32());
        var latest = await update.ReadDataAsync();
        (await c.PutJsonAsync($"/api/v1/workout-sessions/{sid}", Session(status: "abandoned", version: latest.GetProperty("version").GetInt64()))).EnsureSuccessStatusCode();
        Assert.Equal(0, (await Log()).GetProperty("count").GetInt32());
        var log = await Log();
        (await c.PutJsonAsync($"/api/v1/habit-logs/{lid}", new { habitId = hid, date = "2026-11-30", count = 1, note = "Manual", version = log.GetProperty("version").GetInt64() })).EnsureSuccessStatusCode();
        await Create(c, "workout-sessions", Session());
        Assert.Equal("Manual", (await Log()).GetProperty("note").GetString());
        Assert.Equal(1, (await Log()).GetProperty("count").GetInt32());
        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"/api/v1/habit-logs/{lid}")).StatusCode);
        await Create(other, "workout-sessions", Session());
        Assert.Equal(1, (await Log()).GetProperty("count").GetInt32());
    }
    [Theory]
    [InlineData(0, 10, false, "daily", true)]
    [InlineData(1, 10, false, "weekly", true)]
    [InlineData(2, 32, false, "monthly", false)]
    [InlineData(0, 9, false, "daily", false)]
    [InlineData(0, 32, true, "daily", false)]
    public async Task Shared_vectors_and_manual_health(int mask, int minutes, bool archived, string frequency, bool expected)
    {
        var (c, _) = await factory.RegisterAsync();
        var habit = await Create(c, "habits", new { name = "Exercise", startDate = "2026-11-01", autoCompleteSource = "workout", daysOfWeekMask = mask, isArchived = archived, frequency });
        var lid = WorkoutHabitRules.LogId(habit.GetProperty("id").GetGuid(), new(2026, 11, 30));
        var health = await Create(c, "health-records", new { date = "2026-11-30", metric = "workout", value = minutes, unit = "min", source = "manual" });
        Assert.Equal(expected ? HttpStatusCode.OK : HttpStatusCode.NotFound, (await c.GetAsync($"/api/v1/habit-logs/{lid}")).StatusCode);
        (await c.DeleteAsync($"/api/v1/health-records/{health.GetProperty("id").GetGuid()}")).EnsureSuccessStatusCode();
        if (expected) Assert.Equal(0, (await (await c.GetAsync($"/api/v1/habit-logs/{lid}")).ReadDataAsync()).GetProperty("count").GetInt32());
    }
}
