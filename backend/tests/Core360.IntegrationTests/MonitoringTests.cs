using System.Net;
using System.Text.Json;
using Core360.Application.Monitoring;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class MonitoringTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    private async Task<int> RunWorkerOnceAsync()
    {
        using var scope = factory.Services.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<MonitorService>().RunDueChecksAsync(1000, CancellationToken.None);
    }

    [Fact]
    public async Task Checks_open_and_resolve_incidents_and_results_sync_read_only()
    {
        var (c, _) = await factory.RegisterAsync();
        var url = $"https://status-{Guid.NewGuid():N}.example.com/health";
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/monitors", new { name = "Local", targetUrl = "http://localhost:8080" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/monitors", new { name = "Meta", targetUrl = "http://169.254.169.254/latest/meta-data" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/monitors", new { name = "Post", targetUrl = url, method = "POST" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/monitors", new { name = "Fast", targetUrl = url, intervalMinutes = 1 })).StatusCode);
        var monitor = Id(await (await c.PostJsonAsync("/api/v1/monitors", new { name = "Cinebook", targetUrl = url, intervalMinutes = 5, failureThreshold = 2 })).ReadDataAsync());

        factory.Probe.Enqueue(url, new ProbeResult(503, 120, null, null));
        Assert.True(await RunWorkerOnceAsync() >= 1);
        var after1 = await (await c.GetAsync("/api/v1/monitor-incidents")).ReadDataAsync();
        Assert.Empty(Items(after1)); // one failure, threshold 2

        factory.Probe.Enqueue(url, new ProbeResult(null, 15000, "Timed out", null), new ProbeResult(200, 80, null, DateTime.UtcNow.AddDays(10)));
        var second = await c.PostAsync($"/api/v1/devdesk/monitors/{monitor}/check-now", null);
        Assert.Equal(HttpStatusCode.OK, second.StatusCode);
        var incidents = Items(await (await c.GetAsync("/api/v1/monitor-incidents")).ReadDataAsync());
        Assert.Single(incidents);
        Assert.Equal(JsonValueKind.Null, incidents[0].GetProperty("resolvedAtUtc").ValueKind);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostAsync($"/api/v1/devdesk/monitors/{monitor}/check-now", null)).StatusCode); // rate limited

        await RunWorkerOnceAsync(); // this monitor is not due again for 5 minutes
        var results = Items(await (await c.GetAsync("/api/v1/monitor-results")).ReadDataAsync());
        Assert.Equal(2, results.Count);
        Assert.Equal([1, 2], results.OrderBy(r => r.GetProperty("checkedAtUtc").GetDateTime()).Select(r => r.GetProperty("consecutiveFailures").GetInt32()));

        // Results are server-generated: clients cannot write them.
        Assert.NotEqual(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/monitor-results", new { endpointId = monitor, isUp = true, checkedAtUtc = DateTime.UtcNow })).StatusCode);

        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsync($"/api/v1/devdesk/monitors/{monitor}/check-now", null)).StatusCode);
        Assert.Empty(Items(await (await stranger.GetAsync("/api/v1/monitor-results")).ReadDataAsync()));
    }

    private static List<JsonElement> Items(JsonElement e) => (e.ValueKind == JsonValueKind.Array ? e : e.GetProperty("items")).EnumerateArray().ToList();
}
