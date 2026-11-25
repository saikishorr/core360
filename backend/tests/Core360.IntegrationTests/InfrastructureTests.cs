using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class InfrastructureTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Assets_dns_backups_and_renewals_in_the_summary()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var domain = Id(await (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "domain", name = "cinebook.in", provider = "Registrar", renewalDate = today.AddDays(20), reminderDaysBefore = 30, costMinor = 99900, cycle = "yearly" })).ReadDataAsync());
        await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "sslCertificate", name = "cinebook.in TLS", parentAssetId = domain, renewalDate = today.AddDays(-2), reminderDaysBefore = 14 });
        await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "vps-1", renewalDate = today.AddDays(90), reminderDaysBefore = 7 });
        var server = Id(await (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "vps-2" })).ReadDataAsync());

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "subdomain", name = "api", parentAssetId = server })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "x", notes = "root password=hunter2" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/infra-assets", new { kind = "server", name = "x", notes = "-----BEGIN OPENSSH PRIVATE KEY-----" })).StatusCode);

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/dns-records", new { domainAssetId = domain, type = "a", name = "@", value = "203.0.113.10", ttl = 3600 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/dns-records", new { domainAssetId = server, type = "cname", name = "www", value = "x" })).StatusCode);

        await c.PostJsonAsync("/api/v1/backup-schedules", new { name = "Nightly DB", frequency = "daily", lastSucceededOn = today.AddDays(-3), retentionDays = 14, location = "s3://backups" });
        await c.PostJsonAsync("/api/v1/backup-schedules", new { name = "Weekly files", frequency = "weekly", lastSucceededOn = today.AddDays(-2) });

        var s = await (await c.GetAsync("/api/v1/devdesk/summary")).ReadDataAsync();
        var renewals = s.GetProperty("renewals").EnumerateArray().Select(r => (r.GetProperty("name").GetString(), r.GetProperty("state").GetString(), r.GetProperty("daysLeft").GetInt32())).ToList();
        Assert.Equal([("cinebook.in TLS", "overdue", -2), ("cinebook.in", "dueSoon", 20)], renewals);
        Assert.Equal(1, s.GetProperty("backupsOverdue").GetInt32());
    }
}
