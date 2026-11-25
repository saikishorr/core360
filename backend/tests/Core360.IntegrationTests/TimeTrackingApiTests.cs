using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class TimeTrackingApiTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task One_active_timer_manual_entries_and_the_time_report()
    {
        var (c, _) = await factory.RegisterAsync();
        var pid = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "ChitLAN", status = "active" })).ReadDataAsync());
        var task = Id(await (await c.PostJsonAsync("/api/v1/tasks", new { title = "Peer discovery", projectId = pid, estimatedMinutes = 60 })).ReadDataAsync());
        var now = DateTime.UtcNow;

        var running = await c.PostJsonAsync("/api/v1/dev-time-entries", new { projectId = pid, taskItemId = task, state = "running", startedAtUtc = now.AddMinutes(-20), lastResumedAtUtc = now.AddMinutes(-20) });
        Assert.Equal(HttpStatusCode.Created, running.StatusCode);
        var second = await c.PostJsonAsync("/api/v1/dev-time-entries", new { projectId = pid, state = "running", startedAtUtc = now, lastResumedAtUtc = now });
        Assert.Equal(HttpStatusCode.BadRequest, second.StatusCode); // only one active timer

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/dev-time-entries", new
        {
            projectId = pid, taskItemId = task, state = "stopped", isManual = true, startedAtUtc = now.AddHours(-3), stoppedAtUtc = now.AddHours(-2), accumulatedSeconds = 3600, description = "Pairing",
        })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/dev-time-entries", new
        {
            projectId = pid, state = "stopped", startedAtUtc = now.AddHours(-3), stoppedAtUtc = now.AddHours(-2), accumulatedSeconds = 7200,
        })).StatusCode); // longer than start → end
        var other = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Other" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/dev-time-entries", new
        {
            projectId = other, taskItemId = task, state = "stopped", startedAtUtc = now.AddHours(-1), stoppedAtUtc = now, accumulatedSeconds = 60,
        })).StatusCode);

        var report = await (await c.GetAsync("/api/v1/devdesk/time")).ReadDataAsync();
        var summary = report.GetProperty("summary");
        var total = summary.GetProperty("totalMinutes").GetInt32();
        Assert.InRange(total, 80, 81); // 60 manual + ~20 running
        Assert.Equal(2, summary.GetProperty("entries").GetInt32());
        Assert.Equal(total, summary.GetProperty("byProject").GetProperty(pid).GetInt32());
        Assert.Equal(pid, report.GetProperty("active").GetProperty("projectId").GetString());
        Assert.InRange(report.GetProperty("activeElapsedSeconds").GetInt64(), 1190, 1260);

        Assert.Equal(HttpStatusCode.BadRequest, (await c.GetAsync("/api/v1/devdesk/time?from=2026-03-10&to=2026-03-01")).StatusCode);
        var (stranger, _) = await factory.RegisterAsync();
        var empty = await (await stranger.GetAsync("/api/v1/devdesk/time")).ReadDataAsync();
        Assert.Equal((0, JsonValueKind.Null), (empty.GetProperty("summary").GetProperty("totalMinutes").GetInt32(), empty.GetProperty("active").ValueKind));
    }
}
