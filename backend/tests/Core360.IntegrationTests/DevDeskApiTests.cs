using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class DevDeskApiTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Dev_tasks_keep_stage_and_status_in_step_and_bugs_feed_the_summary()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var project = await (await c.PostJsonAsync("/api/v1/projects", new
        {
            name = "Clapper Ink", status = "active", projectType = "mobileApp", priority = "high", currentVersion = "1.2.0", colorHex = "#0D9488", targetDate = today.AddDays(5),
        })).ReadDataAsync();
        var pid = Id(project);
        Assert.Equal("mobileApp", project.GetProperty("projectType").GetString());
        var env = await (await c.PostJsonAsync("/api/v1/project-environments", new { projectId = pid, name = "Production", kind = "production", url = "https://example.com" })).ReadDataAsync();
        var release = await (await c.PostJsonAsync("/api/v1/project-releases", new { projectId = pid, versionName = "1.3.0", releasedOn = today.AddDays(3) })).ReadDataAsync();

        // A stage decides the status; a status change (planner tick) moves the stage.
        var task = await (await c.PostJsonAsync("/api/v1/tasks", new
        {
            title = "Offline export", projectId = pid, kind = "feature", status = "todo", devStage = "codeReview", acceptanceCriteria = "- exports work offline", releaseId = Id(release),
            dueAtUtc = DateTime.UtcNow.AddDays(2),
        })).ReadDataAsync();
        Assert.Equal(("inProgress", "codeReview"), (task.GetProperty("status").GetString(), task.GetProperty("devStage").GetString()));
        var done = await (await c.PutJsonAsync($"/api/v1/tasks/{Id(task)}", new
        {
            title = "Offline export", projectId = pid, kind = "feature", status = "done", devStage = "codeReview", releaseId = Id(release), version = 1,
        })).ReadDataAsync();
        Assert.Equal(("done", "completed"), (done.GetProperty("status").GetString(), done.GetProperty("devStage").GetString()));
        Assert.False(done.GetProperty("completedAtUtc").ValueKind == JsonValueKind.Null);
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Fix crash on resume", projectId = pid, kind = "task", status = "todo", devStage = "backlog" });
        await c.PostJsonAsync("/api/v1/tasks", new { title = "Personal errand", status = "todo" }); // not a project task

        // Bugs: resolving stamps the time; reopening clears it.
        var bug = await (await c.PostJsonAsync("/api/v1/dev-issues", new
        {
            projectId = pid, title = "Crash on resume", severity = "critical", status = "open", environmentId = Id(env), affectedVersion = "1.2.0", stepsToReproduce = "1. Open\n2. Background\n3. Resume",
        })).ReadDataAsync();
        Assert.Equal(JsonValueKind.Null, bug.GetProperty("resolvedAtUtc").ValueKind);
        var reported = bug.GetProperty("reportedAtUtc").GetDateTime();
        var resolved = await (await c.PutJsonAsync($"/api/v1/dev-issues/{Id(bug)}", new
        {
            projectId = pid, title = "Crash on resume", severity = "critical", status = "resolved", reportedAtUtc = reported, rootCause = "Null state", fixedVersion = "1.3.0", fixedInReleaseId = Id(release), version = 1,
        })).ReadDataAsync();
        Assert.NotEqual(JsonValueKind.Null, resolved.GetProperty("resolvedAtUtc").ValueKind);
        await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = pid, title = "Typo on login", severity = "low", status = "investigating" });

        var other = await (await c.PostJsonAsync("/api/v1/projects", new { name = "Old site", status = "onHold" })).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/dev-issues", new { projectId = Id(other), title = "Wrong env", environmentId = Id(env) })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/tasks", new { title = "Wrong release", projectId = Id(other), releaseId = Id(release) })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/projects", new { name = "Bad", colorHex = "teal", repositoryUrl = "ftp://x" })).StatusCode);

        await c.PostJsonAsync("/api/v1/notes", new { kind = "knowledge", knowledgeType = "errorSolution", title = "CORS preflight 405", content = "Enable OPTIONS.", projectId = pid, entryDate = today });
        await c.PostJsonAsync("/api/v1/notes", new { kind = "note", title = "Groceries", content = "milk", entryDate = today });

        var s = await (await c.GetAsync("/api/v1/devdesk/summary")).ReadDataAsync();
        var projects = s.GetProperty("projects");
        Assert.Equal((2, 1, 1), (projects.GetProperty("total").GetInt32(), projects.GetProperty("active").GetInt32(), projects.GetProperty("paused").GetInt32()));
        Assert.Equal(1, s.GetProperty("pendingTasks").GetInt32());
        Assert.Equal(1, s.GetProperty("tasksByStage").GetProperty("backlog").GetInt32());
        var bugs = s.GetProperty("bugs");
        Assert.Equal((2, 1, 0, 1), (bugs.GetProperty("total").GetInt32(), bugs.GetProperty("open").GetInt32(), bugs.GetProperty("criticalOpen").GetInt32(), bugs.GetProperty("resolvedInWindow").GetInt32()));
        Assert.Equal(1, bugs.GetProperty("openBySeverity").GetProperty("low").GetInt32());
        Assert.Equal(["project"], s.GetProperty("deadlines").EnumerateArray().Select(d => d.GetProperty("kind").GetString()));
        Assert.Equal("1.3.0", s.GetProperty("upcomingReleases")[0].GetProperty("versionName").GetString());
        Assert.Equal(["CORS preflight 405"], s.GetProperty("recentNotes").EnumerateArray().Select(n => n.GetProperty("title").GetString()));
        var progress = s.GetProperty("projectProgress").EnumerateArray().ToList();
        Assert.Equal(50, progress.Single(p => p.GetProperty("name").GetString() == "Clapper Ink").GetProperty("progressPercent").GetInt32());
        Assert.Equal(JsonValueKind.Null, progress.Single(p => p.GetProperty("name").GetString() == "Old site").GetProperty("progressPercent").ValueKind); // no tasks = no data

        var filtered = await (await c.GetAsync($"/api/v1/devdesk/summary?projectId={Id(other)}")).ReadDataAsync();
        Assert.Equal(0, filtered.GetProperty("bugs").GetProperty("total").GetInt32());
        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/devdesk/summary?projectId={pid}")).StatusCode);
        Assert.Equal(0, (await (await stranger.GetAsync("/api/v1/devdesk/summary")).ReadDataAsync()).GetProperty("projects").GetProperty("total").GetInt32());
    }

    [Fact]
    public async Task Editing_a_snippet_file_keeps_the_previous_version_on_rest_but_not_on_sync()
    {
        var (c, _) = await factory.RegisterAsync();
        var snippet = await (await c.PostJsonAsync("/api/v1/snippets", new { title = "Retry with backoff", language = "csharp", tags = "resilience" })).ReadDataAsync();
        var file = await (await c.PostJsonAsync("/api/v1/snippet-files", new { snippetId = Id(snippet), fileName = "Retry.cs", content = "v1" })).ReadDataAsync();
        await c.PutJsonAsync($"/api/v1/snippet-files/{Id(file)}", new { snippetId = Id(snippet), fileName = "Retry.cs", content = "v2", version = 1 });
        await c.PutJsonAsync($"/api/v1/snippet-files/{Id(file)}", new { snippetId = Id(snippet), fileName = "Retry.cs", content = "v2", version = 2 }); // unchanged content
        var revisions = await (await c.GetAsync("/api/v1/snippet-revisions")).ReadDataAsync();
        var items = revisions.ValueKind == JsonValueKind.Array ? revisions : revisions.GetProperty("items");
        Assert.Equal(["v1"], items.EnumerateArray().Select(r => r.GetProperty("content").GetString()));

        var push = await (await c.PostJsonAsync("/api/v1/sync/push", new
        {
            deviceId = "test-device",
            mutations = new[]
            {
                new { mutationId = Guid.NewGuid(), entityType = "SnippetFile", entityId = Guid.Parse(Id(file)), operation = "upsert", baseVersion = (long?)3, payload = (object)new { snippetId = Id(snippet), fileName = "Retry.cs", content = "v3" } },
            },
        })).ReadDataAsync();
        Assert.Equal("applied", push.GetProperty("results")[0].GetProperty("status").GetString());
        var after = await (await c.GetAsync("/api/v1/snippet-revisions")).ReadDataAsync();
        Assert.Single((after.ValueKind == JsonValueKind.Array ? after : after.GetProperty("items")).EnumerateArray()); // the device captures its own revision

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/snippets", new { title = "Bad", language = "C Sharp!" })).StatusCode);
    }
}
