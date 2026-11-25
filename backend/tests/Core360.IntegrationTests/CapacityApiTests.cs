using System.Net;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class CapacityApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Weekly_capacity_shows_free_vs_allocated_and_actuals_per_commitment()
    {
        var (c, _) = await factory.RegisterAsync();
        await c.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 480, commuteMinutes = 60 });
        var roadmap = await (await c.PostJsonAsync("/api/v1/roadmaps", new { title = "Bank exam", kind = "examination", status = "inProgress" })).ReadDataAsync();
        var commitment = await (await c.PostJsonAsync("/api/v1/commitments", new
        {
            name = "Exam prep", kind = "examPrep", weeklyMinutes = 6000, roadmapId = roadmap.GetProperty("id").GetString(),
        })).ReadDataAsync();
        await c.PostJsonAsync("/api/v1/commitments", new { name = "Gym", kind = "fitness", weeklyMinutes = 300 });

        // Week of Monday 9 March 2026 (IST): one 21:00–05:00 shift on Tuesday, a 90-minute session on the roadmap.
        await c.PostJsonAsync("/api/v1/shifts", new { shiftDate = "2026-03-10", shiftType = "night", status = "scheduled", startUtc = "2026-03-10T15:30:00Z", endUtc = "2026-03-10T23:30:00Z" });
        await c.PostJsonAsync("/api/v1/study-sessions", new { roadmapId = roadmap.GetProperty("id").GetString(), startUtc = "2026-03-11T05:00:00Z", durationMinutes = 90 });

        var res = await (await c.GetAsync("/api/v1/dashboard/capacity?weekStart=2026-03-12")).ReadDataAsync();
        var cap = res.GetProperty("capacity");
        Assert.Equal("2026-03-09", cap.GetProperty("weekStart").GetString());
        Assert.Equal(480, cap.GetProperty("shiftMinutes").GetInt32());
        Assert.Equal(60, cap.GetProperty("commuteMinutes").GetInt32());
        Assert.Equal(10080 - 480 - 3360 - 60, cap.GetProperty("freeMinutes").GetInt32());
        Assert.Equal(6300, cap.GetProperty("allocatedMinutes").GetInt32());
        Assert.Equal("overcommitted", cap.GetProperty("status").GetString());

        var first = res.GetProperty("commitments")[0];
        Assert.Equal(commitment.GetProperty("id").GetString(), first.GetProperty("commitmentId").GetString());
        Assert.Equal(90, first.GetProperty("actualMinutes").GetInt32());
    }

    [Fact]
    public async Task Commitments_validate_hours_and_linked_records()
    {
        var (c, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/commitments", new { name = "Too much", kind = "other", weeklyMinutes = 20000 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/commitments", new { name = "Ghost", kind = "learning", weeklyMinutes = 60, roadmapId = Guid.NewGuid() })).StatusCode);

        // Another user's roadmap cannot be linked.
        var (other, _) = await factory.RegisterAsync();
        var foreign = await (await other.PostJsonAsync("/api/v1/roadmaps", new { title = "Theirs", kind = "technology", status = "inProgress" })).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/commitments", new { name = "Steal", kind = "learning", weeklyMinutes = 60, roadmapId = foreign.GetProperty("id").GetString() })).StatusCode);
    }
}
