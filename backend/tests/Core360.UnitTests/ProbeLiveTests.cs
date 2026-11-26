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
    public async Task Real_amfi_nav_file_downloads_and_parses()
    {
        if (!Enabled) return;
        var text = await new Core360.Application.Invest.HttpAmfiFeed().DownloadAsync(CancellationToken.None);
        var (rows, skipped) = Core360.Application.Invest.AmfiNavParser.Parse(text);
        Assert.True(rows.Count > 5000, $"only {rows.Count} schemes parsed");
        Assert.True(skipped < rows.Count / 10, $"{skipped} lines skipped");
        Assert.True(rows.Max(r => r.NavDate) > DateOnly.FromDateTime(DateTime.UtcNow).AddDays(-10), "latest NAV date is older than 10 days");
        Assert.Throws<AggregateException>(() => new Core360.Application.Invest.HttpAmfiFeed("http://portal.amfiindia.com/spages/NAVAll.txt").DownloadAsync(CancellationToken.None).Wait()); // https only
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
