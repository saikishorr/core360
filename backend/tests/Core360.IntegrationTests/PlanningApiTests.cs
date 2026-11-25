using System.Net;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class PlanningApiTests(ApiFactory factory)
{
    private static string LocalDate(DateTime utc) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(utc, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata"))).ToString("yyyy-MM-dd");

    [Fact]
    public async Task One_planning_profile_per_user_with_validated_ranges()
    {
        var (c, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 420, commuteMinutes = 60 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 450 })).StatusCode);

        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await other.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 60 })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await other.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 480 })).StatusCode);
    }

    [Fact]
    public async Task Energy_forecast_explains_each_rule_for_upcoming_shifts()
    {
        var (c, _) = await factory.RegisterAsync();
        await c.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 420 });
        var now = DateTime.UtcNow;
        var sleepEnd = now.AddHours(-2);
        await c.PostJsonAsync("/api/v1/health-records", new
        {
            date = LocalDate(sleepEnd), metric = "sleep", value = 360, unit = "min", startUtc = sleepEnd.AddHours(-6), endUtc = sleepEnd,
        });
        var shiftStart = now.AddHours(6);
        var shift = await (await c.PostJsonAsync("/api/v1/shifts", new
        {
            shiftDate = LocalDate(shiftStart), shiftType = "night", status = "scheduled", startUtc = shiftStart, endUtc = shiftStart.AddHours(8),
        })).ReadDataAsync();
        await c.PostJsonAsync("/api/v1/shifts", new { shiftDate = LocalDate(now.AddDays(5)), shiftType = "night", status = "scheduled", startUtc = now.AddDays(5), endUtc = now.AddDays(5).AddHours(8) });

        var res = await (await c.GetAsync("/api/v1/dashboard/energy-forecast")).ReadDataAsync();
        Assert.Equal(60, res.GetProperty("sleepDebt").GetProperty("debtMinutes").GetInt32());
        Assert.Equal(1, res.GetProperty("sleepDebt").GetProperty("loggedDays").GetInt32());
        var shifts = res.GetProperty("shifts");
        Assert.Equal(1, shifts.GetArrayLength()); // the shift in 5 days is outside the 48 h window
        var f = shifts[0];
        Assert.Equal(shift.GetProperty("id").GetString(), f.GetProperty("shiftId").GetString());
        Assert.Equal("medium", f.GetProperty("level").GetString());
        var reasons = f.GetProperty("reasons").EnumerateArray().Select(r => $"{r.GetProperty("key").GetString()}:{r.GetProperty("points").GetInt32()}").ToList();
        Assert.Equal(["lastSleep:0", "sleepDebt:0", "awake:-1"], reasons);
        Assert.Equal("Last sleep 6h vs your 7h target", f.GetProperty("reasons")[0].GetProperty("text").GetString());
    }
}
