using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class RoutineApiTests(ApiFactory factory)
{
    private static async Task<JsonElement> Post(HttpClient c, string url, object body)
    {
        var res = await c.PostJsonAsync(url, body);
        var data = await res.ReadDataAsync();
        Assert.True(res.IsSuccessStatusCode, data.ToString());
        return data;
    }

    private static async Task<List<JsonElement>> Blocks(HttpClient c)
    {
        var events = await (await c.GetAsync("/api/v1/events?pageSize=200")).ReadDataAsync();
        return events.EnumerateArray().Where(e => e.TryGetProperty("routineItemId", out var r) && r.ValueKind == JsonValueKind.String)
            .OrderBy(e => e.GetProperty("startUtc").GetDateTime()).ToList();
    }

    private static async Task<(Guid Template, Guid Off)> SetupRoutineAsync(HttpClient c)
    {
        var template = (await Post(c, "/api/v1/routine-templates", new { name = "Night routine", appliesTo = "shiftDay", minSleepMinutes = 420, recoveryBufferMinutes = 120 })).GetProperty("id").GetGuid();
        await Post(c, "/api/v1/routine-items", new { routineTemplateId = template, title = "Dinner", kind = "meal", anchor = "shiftStart", offsetMinutes = -90, durationMinutes = 30 });
        await Post(c, "/api/v1/routine-items", new { routineTemplateId = template, title = "Sleep", kind = "sleep", anchor = "shiftEnd", offsetMinutes = 60, durationMinutes = 420, reminderMinutesBefore = 15 });
        var off = (await Post(c, "/api/v1/routine-templates", new { name = "Off day", appliesTo = "offDay" })).GetProperty("id").GetGuid();
        await Post(c, "/api/v1/routine-items", new { routineTemplateId = off, title = "Gym", kind = "workout", anchor = "dayStart", offsetMinutes = 420, durationMinutes = 60 });
        return (template, off);
    }

    [Fact]
    public async Task Completed_blocks_survive_cancellation_and_overtime_moves_pending_sleep()
    {
        var (c, _) = await factory.RegisterAsync();
        await SetupRoutineAsync(c);
        var shift = await Post(c, "/api/v1/shifts", new { shiftDate = "2026-05-01", shiftType = "night", status = "scheduled", startUtc = "2026-05-01T15:30:00Z", endUtc = "2026-05-01T23:30:00Z" });
        var blocks = await Blocks(c);
        var meal = blocks.Single(b => b.GetProperty("title").GetString() == "Dinner");
        var sleep = blocks.Single(b => b.GetProperty("title").GetString() == "Sleep");
        await Post(c, "/api/v1/routine-logs", new { date = "2026-05-01", calendarEventId = meal.GetProperty("id").GetGuid(), title = "Dinner", kind = "meal", status = "done", plannedMinutes = 30, actualMinutes = 30 });
        var edit = JsonSerializer.Deserialize<Dictionary<string, object?>>(shift.GetRawText())!;
        edit["overtimeMinutes"] = 90;
        var response = await c.PutJsonAsync($"/api/v1/shifts/{shift.GetProperty("id").GetGuid()}", edit);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var updated = await response.ReadDataAsync();
        Assert.Equal(sleep.GetProperty("startUtc").GetDateTime().AddMinutes(90), (await Blocks(c)).Single(b => b.GetProperty("title").GetString() == "Sleep").GetProperty("startUtc").GetDateTime());
        edit = JsonSerializer.Deserialize<Dictionary<string, object?>>(updated.GetRawText())!;
        edit["status"] = "cancelled";
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/shifts/{shift.GetProperty("id").GetGuid()}", edit)).StatusCode);
        Assert.Contains(await Blocks(c), b => b.GetProperty("id").GetGuid() == meal.GetProperty("id").GetGuid());
        Assert.DoesNotContain(await Blocks(c), b => b.GetProperty("id").GetGuid() == sleep.GetProperty("id").GetGuid());
    }

    [Fact]
    public async Task Overnight_shift_generates_blocks_and_moving_it_moves_only_unedited_blocks()
    {
        var (c, _) = await factory.RegisterAsync();
        await SetupRoutineAsync(c);

        // 21:00–05:00 IST on 10 Mar 2026 = 15:30Z–23:30Z.
        var shift = await Post(c, "/api/v1/shifts", new { shiftDate = "2026-03-10", shiftType = "night", status = "scheduled", startUtc = "2026-03-10T15:30:00Z", endUtc = "2026-03-10T23:30:00Z" });
        var blocks = await Blocks(c);
        Assert.Equal(2, blocks.Count);
        Assert.Equal(DateTime.Parse("2026-03-10T14:00:00Z").ToUniversalTime(), blocks[0].GetProperty("startUtc").GetDateTime().ToUniversalTime());
        Assert.Equal(DateTime.Parse("2026-03-11T00:30:00Z").ToUniversalTime(), blocks[1].GetProperty("startUtc").GetDateTime().ToUniversalTime());
        Assert.Equal("2026-03-10", blocks[1].GetProperty("routineDate").GetString());
        Assert.Equal(15, blocks[1].GetProperty("reminderMinutesBefore").GetInt32());

        // The user edits the sleep block: it must never be moved again.
        var sleep = blocks[1];
        var edit = JsonSerializer.Deserialize<Dictionary<string, object?>>(sleep.GetRawText())!;
        edit["title"] = "Sleep (blackout curtains)";
        var put = await c.PutJsonAsync($"/api/v1/events/{sleep.GetProperty("id").GetGuid()}", edit);
        Assert.Equal(HttpStatusCode.OK, put.StatusCode);
        Assert.True((await put.ReadDataAsync()).GetProperty("isUserEdited").GetBoolean());

        // Move the shift two days later.
        var moved = JsonSerializer.Deserialize<Dictionary<string, object?>>(shift.GetRawText())!;
        moved["shiftDate"] = "2026-03-12";
        moved["startUtc"] = "2026-03-12T15:30:00Z";
        moved["endUtc"] = "2026-03-12T23:30:00Z";
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/shifts/{shift.GetProperty("id").GetGuid()}", moved)).StatusCode);

        var after = await Blocks(c);
        var dinner = after.Single(b => b.GetProperty("title").GetString() == "Dinner");
        Assert.Equal(DateTime.Parse("2026-03-12T14:00:00Z").ToUniversalTime(), dinner.GetProperty("startUtc").GetDateTime().ToUniversalTime());
        var keptSleep = after.Single(b => b.GetProperty("id").GetGuid() == sleep.GetProperty("id").GetGuid());
        Assert.Equal(DateTime.Parse("2026-03-11T00:30:00Z").ToUniversalTime(), keptSleep.GetProperty("startUtc").GetDateTime().ToUniversalTime());

        // 10 Mar is now an off day, 12 Mar is not.
        var gym = after.Where(b => b.GetProperty("title").GetString() == "Gym").ToList();
        Assert.Contains(gym, g => g.GetProperty("routineDate").GetString() == "2026-03-10");
        Assert.DoesNotContain(gym, g => g.GetProperty("routineDate").GetString() == "2026-03-12");
    }

    [Fact]
    public async Task Cancelling_or_deleting_a_shift_removes_its_generated_blocks()
    {
        var (c, _) = await factory.RegisterAsync();
        await SetupRoutineAsync(c);
        var shift = await Post(c, "/api/v1/shifts", new { shiftDate = "2026-04-01", shiftType = "night", status = "scheduled", startUtc = "2026-04-01T15:30:00Z", endUtc = "2026-04-01T23:30:00Z" });
        Assert.Equal(2, (await Blocks(c)).Count(b => b.TryGetProperty("routineShiftId", out var s) && s.ValueKind == JsonValueKind.String));

        var id = shift.GetProperty("id").GetGuid();
        var del = await c.DeleteAsync($"/api/v1/shifts/{id}?version={shift.GetProperty("version").GetInt64()}");
        Assert.Equal(HttpStatusCode.OK, del.StatusCode);

        var after = await Blocks(c);
        Assert.DoesNotContain(after, b => b.TryGetProperty("routineShiftId", out var s) && s.ValueKind == JsonValueKind.String && s.GetGuid() == id);
        Assert.Contains(after, b => b.GetProperty("title").GetString() == "Gym" && b.GetProperty("routineDate").GetString() == "2026-04-01");
    }

    [Fact]
    public async Task Invalid_routine_items_are_rejected()
    {
        var (c, _) = await factory.RegisterAsync();
        var (template, off) = await SetupRoutineAsync(c);

        var tooLong = await c.PostJsonAsync("/api/v1/routine-items", new { routineTemplateId = template, title = "x", kind = "custom", anchor = "shiftEnd", offsetMinutes = 0, durationMinutes = 2000 });
        Assert.Equal(HttpStatusCode.BadRequest, tooLong.StatusCode);
        var wrongAnchor = await c.PostJsonAsync("/api/v1/routine-items", new { routineTemplateId = off, title = "x", kind = "custom", anchor = "shiftStart", offsetMinutes = 0, durationMinutes = 30 });
        Assert.Equal(HttpStatusCode.BadRequest, wrongAnchor.StatusCode);
    }
}
