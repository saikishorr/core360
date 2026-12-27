using System.Net;
using System.Net.Sockets;

namespace Core360.Domain.Common;

/// <summary>Monitoring maths. Mirrors <c>mobile/lib/core/domain/monitoring.dart</c> – keep the vectors identical.</summary>
public static class MonitorMath
{
    public const int MinIntervalMinutes = 5;
    public const int MaxEnabledPerUser = 25;

    /// <summary>Without an expected status any 2xx or 3xx answer counts as up.</summary>
    public static bool IsUp(int? statusCode, int? expectedStatus) =>
        statusCode is { } s && (expectedStatus is { } e ? s == e : s is >= 200 and < 400);

    public static bool IsDue(DateTime? lastCheckedAtUtc, int intervalMinutes, DateTime nowUtc) =>
        lastCheckedAtUtc is not { } last || nowUtc >= last.AddMinutes(Math.Max(MinIntervalMinutes, intervalMinutes));

    /// <summary>
    /// After a check: the new run of consecutive failures, whether an incident opens (threshold reached and none open)
    /// and whether the open incident resolves (first success).
    /// </summary>
    public static (int ConsecutiveFailures, bool OpenIncident, bool ResolveIncident) Evaluate(int consecutiveFailures, bool isUp, int threshold, bool hasOpenIncident)
    {
        if (isUp) return (0, false, hasOpenIncident);
        var failures = consecutiveFailures + 1;
        return (failures, !hasOpenIncident && failures >= Math.Max(1, threshold), false);
    }

    /// <summary>Share of successful checks in permille (rounded down); null without checks – "no data", never 100 %.</summary>
    public static int? UptimePermille(int up, int total) => total <= 0 ? null : (int)((long)up * 1000 / total);
}

/// <summary>Blocks monitoring requests to private, loopback, link-local (cloud metadata) and other non-public addresses.</summary>
public static class NetworkGuard
{
    public static bool IsPublic(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        if (IPAddress.IsLoopback(address) || address.Equals(IPAddress.Any) || address.Equals(IPAddress.IPv6Any) || address.Equals(IPAddress.Broadcast)) return false;
        if (address.AddressFamily == AddressFamily.InterNetwork)
        {
            var b = address.GetAddressBytes();
            return !(b[0] == 0 || b[0] == 10 || b[0] == 127 || b[0] >= 224
                     || (b[0] == 100 && b[1] >= 64 && b[1] <= 127)
                     || (b[0] == 169 && b[1] == 254)
                     || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
                     || (b[0] == 192 && b[1] == 168)
                     || (b[0] == 192 && b[1] == 0 && b[2] == 0)
                     || (b[0] == 198 && (b[1] == 18 || b[1] == 19)));
        }

        if (address.AddressFamily == AddressFamily.InterNetworkV6)
        {
            var b = address.GetAddressBytes();

            // Transition formats carry an IPv4 address that a gateway on the way may deliver to.
            if (b.AsSpan(0, 12).SequenceEqual(new byte[] { 0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0 })) return IsPublic(new IPAddress(b.AsSpan(12, 4))); // NAT64
            if (b[0] == 0x20 && b[1] == 0x02) return IsPublic(new IPAddress(b.AsSpan(2, 4))); // 6to4
            if (b.AsSpan(0, 12).IndexOfAnyExcept((byte)0) < 0 // IPv4-compatible
                || (b[0] == 0 && b[1] == 0x64 && b[2] == 0xFF && b[3] == 0x9B) // local-use NAT64
                || (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0 && b[3] == 0)) return false; // Teredo

            return !(address.IsIPv6LinkLocal || address.IsIPv6SiteLocal || address.IsIPv6Multicast || (b[0] & 0xFE) == 0xFC);
        }

        return false;
    }

    /// <summary>Only absolute http(s) URLs without credentials and with a host name or public IP literal.</summary>
    public static bool IsAllowedUrl(string? url, out Uri? uri)
    {
        uri = null;
        if (!Uri.TryCreate(url, UriKind.Absolute, out var u) || (u.Scheme != Uri.UriSchemeHttp && u.Scheme != Uri.UriSchemeHttps) || !string.IsNullOrEmpty(u.UserInfo)) return false;
        if (u.HostNameType is UriHostNameType.IPv4 or UriHostNameType.IPv6 && !IsPublic(IPAddress.Parse(u.IdnHost.Trim('[', ']')))) return false;
        if (u.IdnHost.Equals("localhost", StringComparison.OrdinalIgnoreCase) || u.IdnHost.EndsWith(".localhost", StringComparison.OrdinalIgnoreCase) || u.IdnHost.EndsWith(".internal", StringComparison.OrdinalIgnoreCase)) return false;
        uri = u;
        return true;
    }
}
