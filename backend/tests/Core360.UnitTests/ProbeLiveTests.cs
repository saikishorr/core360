using Core360.Application.Monitoring;
using Core360.Domain.DevDesk;

namespace Core360.UnitTests;

/// <summary>Real network checks – run only with CORE360_NET_TESTS=1 (skipped silently otherwise, e.g. in CI).</summary>
public class ProbeLiveTests
{
    private static bool Enabled => Environment.GetEnvironmentVariable("CORE360_NET_TESTS") == "1";

    [Fact]
    public async Task Real_https_check_records_status_and_certificate_expiry()
    {
        if (!Enabled) return;
        var r = await new HttpEndpointProbe().CheckAsync(new MonitoredEndpoint { TargetUrl = "https://example.com/", Method = "GET", TimeoutSeconds = 15 }, CancellationToken.None);
        Assert.Null(r.Error);
        Assert.InRange(r.StatusCode ?? 0, 200, 399);
        Assert.NotNull(r.SslExpiresAtUtc);
        Assert.True(r.SslExpiresAtUtc > DateTime.UtcNow);
    }

    [Fact]
    public async Task Host_names_resolving_to_loopback_are_blocked_at_connect_time()
    {
        if (!Enabled) return;
        // localtest.me resolves to 127.0.0.1 – the URL itself looks public, the connect-time guard must stop it.
        var r = await new HttpEndpointProbe().CheckAsync(new MonitoredEndpoint { TargetUrl = "http://localtest.me/", Method = "GET", TimeoutSeconds = 10 }, CancellationToken.None);
        Assert.Null(r.StatusCode);
        Assert.Contains("private or local", r.Error);
    }
}
