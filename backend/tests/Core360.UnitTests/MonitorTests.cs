using System.Net;
using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/monitoring_test.dart (MonitorMath); NetworkGuard is server-only.</summary>
public class MonitorTests
{
    [Theory]
    [InlineData(200, null, true)]
    [InlineData(301, null, true)]
    [InlineData(404, null, false)]
    [InlineData(503, null, false)]
    [InlineData(204, 204, true)]
    [InlineData(200, 204, false)]
    [InlineData(null, null, false)]
    public void Is_up(int? status, int? expected, bool up) => Assert.Equal(up, MonitorMath.IsUp(status, expected));

    [Fact]
    public void Due_incidents_and_uptime()
    {
        var now = new DateTime(2026, 3, 10, 12, 0, 0, DateTimeKind.Utc);
        Assert.True(MonitorMath.IsDue(null, 15, now));
        Assert.False(MonitorMath.IsDue(now.AddMinutes(-14), 15, now));
        Assert.True(MonitorMath.IsDue(now.AddMinutes(-15), 15, now));
        Assert.True(MonitorMath.IsDue(now.AddMinutes(-5), 1, now)); // interval never below 5 minutes
        Assert.False(MonitorMath.IsDue(now.AddMinutes(-4), 1, now));

        Assert.Equal((1, false, false), MonitorMath.Evaluate(0, false, 3, false));
        Assert.Equal((3, true, false), MonitorMath.Evaluate(2, false, 3, false));
        Assert.Equal((4, false, false), MonitorMath.Evaluate(3, false, 3, true)); // already open
        Assert.Equal((0, false, true), MonitorMath.Evaluate(4, true, 3, true));
        Assert.Equal((0, false, false), MonitorMath.Evaluate(0, true, 3, false));
        Assert.Equal((1, true, false), MonitorMath.Evaluate(0, false, 0, false)); // threshold at least 1

        Assert.Null(MonitorMath.UptimePermille(0, 0));
        Assert.Equal(1000, MonitorMath.UptimePermille(5, 5));
        Assert.Equal(666, MonitorMath.UptimePermille(2, 3));
    }

    [Theory]
    [InlineData("8.8.8.8", true)]
    [InlineData("1.1.1.1", true)]
    [InlineData("127.0.0.1", false)]
    [InlineData("10.1.2.3", false)]
    [InlineData("172.16.0.1", false)]
    [InlineData("172.32.0.1", true)]
    [InlineData("192.168.1.1", false)]
    [InlineData("169.254.169.254", false)]
    [InlineData("100.64.0.1", false)]
    [InlineData("0.0.0.0", false)]
    [InlineData("224.0.0.1", false)]
    [InlineData("::1", false)]
    [InlineData("fe80::1", false)]
    [InlineData("fd00::1", false)]
    [InlineData("::ffff:10.0.0.1", false)]
    [InlineData("2606:4700:4700::1111", true)]
    [InlineData("::10.0.0.1", false)]
    [InlineData("64:ff9b::a9fe:a9fe", false)] // NAT64 form of 169.254.169.254
    [InlineData("64:ff9b::808:808", true)]
    [InlineData("64:ff9b:1::808:808", false)]
    [InlineData("2002:7f00:1::", false)] // 6to4 form of 127.0.0.1
    [InlineData("2002:808:808::", true)]
    [InlineData("2001:0:808:808::", false)] // Teredo
    public void Network_guard_blocks_non_public_addresses(string ip, bool isPublic) => Assert.Equal(isPublic, NetworkGuard.IsPublic(IPAddress.Parse(ip)));

    [Theory]
    [InlineData("https://example.com/health", true)]
    [InlineData("http://example.com", true)]
    [InlineData("ftp://example.com", false)]
    [InlineData("https://user:pass@example.com", false)]
    [InlineData("http://localhost:5000", false)]
    [InlineData("http://api.localhost", false)]
    [InlineData("http://metadata.google.internal", false)]
    [InlineData("http://169.254.169.254/latest", false)]
    [InlineData("http://[::1]/", false)]
    [InlineData("http://8.8.8.8/", true)]
    [InlineData("example.com", false)]
    public void Allowed_urls(string url, bool allowed) => Assert.Equal(allowed, NetworkGuard.IsAllowedUrl(url, out _));
}
