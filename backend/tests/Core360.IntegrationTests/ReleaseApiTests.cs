using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class ReleaseApiTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Changelog_draft_is_generated_from_linked_work_without_saving_and_publishing_stamps_the_time()
    {
        var (c, _) = await factory.RegisterAsync();
        var project = await (await c.PostJsonAsync("/api/v1/projects", new { name = "Core360", status = "active" })).ReadDataAsync();
        var pid = Id(project);
        var release = await (await c.PostJsonAsync("/api/v1/project-releases", new
        {
            projectId = pid, versionName = "0.5.0", releasedOn = "2026-12-01", status = "planned", releaseType = "minor", title = "DevDesk", breakingChanges = "Bottom bar changed",
        })).ReadDataAsync();
        Assert.Equal(JsonValueKind.Null, release.GetProperty("publishedAtUtc").ValueKind);
        var rid = Id(release);
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Snippet library", projectId = pid, kind = "feature", status = "done", releaseId = rid });
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Kanban drag", projectId = pid, kind = "feature", status = "inProgress", releaseId = rid });
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Loose end", projectId = pid, kind = "task", status = "done" });
        await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = pid, title = "Stage lost on tick", status = "resolved", fixedInReleaseId = rid });
        await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = pid, title = "Long notes slow", status = "open", affectedVersion = "0.5.0" });

        var draft = await (await c.GetAsync($"/api/v1/devdesk/releases/{rid}/changelog-draft")).ReadDataAsync();
        Assert.Equal(
            "## 0.5.0 – DevDesk (2026-12-01)\n\n### New features\n- Snippet library\n\n### Bug fixes\n- Stage lost on tick\n\n### Breaking changes\n- Bottom bar changed\n\n### Known issues\n- Long notes slow\n",
            draft.GetProperty("markdown").GetString());
        Assert.Equal((1, 1, 1), (draft.GetProperty("tasks").GetInt32(), draft.GetProperty("fixedBugs").GetInt32(), draft.GetProperty("knownIssues").GetInt32()));
        Assert.Equal(["Loose end"], draft.GetProperty("unreleasedCompleted").EnumerateArray().Select(t => t.GetProperty("title").GetString()));
        Assert.Equal("0.6.0", draft.GetProperty("suggestedNextVersions").GetProperty("minor").GetString());
        var unchanged = await (await c.GetAsync($"/api/v1/project-releases/{rid}")).ReadDataAsync();
        Assert.Equal((1L, JsonValueKind.Null), (unchanged.GetProperty("version").GetInt64(), unchanged.GetProperty("changelog").ValueKind));

        var published = await (await c.PutJsonAsync($"/api/v1/project-releases/{rid}", new
        {
            projectId = pid, versionName = "0.5.0", releasedOn = "2026-12-01", status = "released", releaseType = "minor", title = "DevDesk", changelog = draft.GetProperty("markdown").GetString(), version = 1,
        })).ReadDataAsync();
        Assert.NotEqual(JsonValueKind.Null, published.GetProperty("publishedAtUtc").ValueKind);

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/project-releases", new { projectId = pid, versionName = "0.5.0", releasedOn = "2026-12-02" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/project-releases", new { projectId = pid, versionName = "next one", releaseType = "patch", releasedOn = "2026-12-02" })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/project-releases", new { projectId = pid, versionName = "Spring drop", releasedOn = "2026-12-02" })).StatusCode); // no type: free text

        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/devdesk/releases/{rid}/changelog-draft")).StatusCode);
    }
}
