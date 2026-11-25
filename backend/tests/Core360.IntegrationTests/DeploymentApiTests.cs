using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class DeploymentApiTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Deployments_stamp_times_take_the_environment_kind_and_feed_the_summary()
    {
        var (c, _) = await factory.RegisterAsync();
        var pid = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Clapper Ink", status = "active" })).ReadDataAsync());
        var staging = await (await c.PostJsonAsync("/api/v1/project-environments", new { projectId = pid, name = "Staging", kind = "staging" })).ReadDataAsync();

        var planned = await (await c.PostJsonAsync("/api/v1/deployments", new
        {
            projectId = pid, versionName = "1.3.0", environmentId = Id(staging), environmentKind = "production", status = "planned", scheduledAtUtc = DateTime.UtcNow.AddDays(1),
            preDeployChecklist = "- [ ] Tests pass\n- [ ] Backup taken", rollbackInstructions = "Redeploy 1.2.0",
        })).ReadDataAsync();
        Assert.Equal("staging", planned.GetProperty("environmentKind").GetString()); // taken from the environment
        Assert.Equal(JsonValueKind.Null, planned.GetProperty("deployedAtUtc").ValueKind);

        var done = await (await c.PostJsonAsync("/api/v1/deployments", new { projectId = pid, versionName = "1.2.0", environmentKind = "production", status = "succeeded", branch = "main", commitRef = "a1b2c3d" })).ReadDataAsync();
        Assert.NotEqual(JsonValueKind.Null, done.GetProperty("finishedAtUtc").ValueKind);
        await c.PostJsonAsync("/api/v1/deployments", new { projectId = pid, versionName = "1.2.1", environmentKind = "production", status = "rolledBack" });

        var s = await (await c.GetAsync("/api/v1/devdesk/summary")).ReadDataAsync();
        var stats = s.GetProperty("deployments");
        Assert.Equal((3, 1, 1, 50, 1), (stats.GetProperty("total").GetInt32(), stats.GetProperty("succeeded").GetInt32(), stats.GetProperty("rolledBack").GetInt32(), stats.GetProperty("successRatePercent").GetInt32(), stats.GetProperty("scheduled").GetInt32()));
        Assert.Equal(2, s.GetProperty("recentDeployments").GetArrayLength());
        Assert.Equal("1.3.0", s.GetProperty("scheduledDeployments")[0].GetProperty("versionName").GetString());

        var other = Id(await (await c.PostJsonAsync("/api/v1/projects", new { name = "Other" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/deployments", new { projectId = other, versionName = "1.0.0", environmentId = Id(staging) })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/deployments", new { projectId = pid, versionName = " " })).StatusCode);
    }
}
