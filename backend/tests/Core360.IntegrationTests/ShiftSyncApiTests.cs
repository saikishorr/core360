using System.Net;
using System.Text.Json;
namespace Core360.IntegrationTests;
[Collection(ApiCollection.Name)]
public sealed class ShiftSyncApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Cab_blocks_move_cancel_and_remain_user_scoped()
    {
        var (c, _) = await factory.RegisterAsync();
        var response = await c.PostJsonAsync("/api/v1/shifts", new { shiftDate = "2026-12-14", status = "scheduled", startUtc = "2026-12-14T12:00:00Z", endUtc = "2026-12-14T22:00:00Z", cabPickupUtc = "2026-12-14T10:30:00Z", preparationMinutes = 45, travelMinutes = 60 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var shift = await response.ReadDataAsync();
        var id = shift.GetProperty("id").GetGuid();
        async Task<JsonElement[]> Events(HttpClient client) => (await (await client.GetAsync("/api/v1/events?pageSize=200")).ReadDataAsync()).EnumerateArray().Where(e => e.GetProperty("linkedEntityType").GetString() == "WorkShift").ToArray();
        var blocks = await Events(c);
        Assert.Equal(2, blocks.Length);
        Assert.Equal(DateTime.Parse("2026-12-14T09:45:00Z").ToUniversalTime(), blocks.Single(b=>b.GetProperty("title").GetString()=="Preparation").GetProperty("startUtc").GetDateTime().ToUniversalTime());
        var (other, _) = await factory.RegisterAsync();
        Assert.Empty(await Events(other));
        var values = JsonSerializer.Deserialize<Dictionary<string,object?>>(shift.GetRawText())!;
        values["cabPickupUtc"] = "2026-12-14T10:45:00Z";
        var updated = await c.PutJsonAsync($"/api/v1/shifts/{id}",values);
        Assert.Equal(HttpStatusCode.OK,updated.StatusCode);
        var moved = await Events(c);
        Assert.Equal(blocks.Select(b=>b.GetProperty("id").GetGuid()).Order(),moved.Select(b=>b.GetProperty("id").GetGuid()).Order());
        values = JsonSerializer.Deserialize<Dictionary<string,object?>>((await updated.ReadDataAsync()).GetRawText())!;
        values["cabCancelled"] = true;
        Assert.Equal(HttpStatusCode.OK,(await c.PutJsonAsync($"/api/v1/shifts/{id}",values)).StatusCode);
        Assert.Empty(await Events(c));
        Assert.Equal(HttpStatusCode.OK,(await c.GetAsync("/api/v1/dashboard/shiftsync")).StatusCode);
    }
    [Fact]
    public async Task Task_fixed_on_another_day_is_not_proposed_today()
    {
        var (c, _) = await factory.RegisterAsync();
        var task = await (await c.PostJsonAsync("/api/v1/tasks", new { title = "Reserved tomorrow", estimatedMinutes = 30 })).ReadDataAsync();
        var id = task.GetProperty("id").GetGuid();
        var tomorrow = DateTime.UtcNow.AddDays(2);
        var saved = await c.PostJsonAsync("/api/v1/events", new { title = "Reserved tomorrow", taskId = id, startUtc = tomorrow, endUtc = tomorrow.AddMinutes(30) });
        Assert.Equal(HttpStatusCode.Created, saved.StatusCode);
        var plan = await (await c.GetAsync("/api/v1/dashboard/shiftsync")).ReadDataAsync();
        Assert.DoesNotContain(plan.GetProperty("blocks").EnumerateArray(), b => b.GetProperty("id").GetString() == id.ToString());
        Assert.Empty(plan.GetProperty("unscheduled").EnumerateArray());
    }
    [Fact]
    public async Task Invalid_cab_durations_are_rejected()
    {
        var (c, _) = await factory.RegisterAsync();
        var response = await c.PostJsonAsync("/api/v1/shifts",new {shiftDate="2026-12-14",startUtc="2026-12-14T12:00:00Z",endUtc="2026-12-14T22:00:00Z",preparationMinutes=-1});
        Assert.Equal(HttpStatusCode.BadRequest,response.StatusCode);
    }
}
