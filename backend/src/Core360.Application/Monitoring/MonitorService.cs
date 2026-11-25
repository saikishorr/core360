using System.Diagnostics;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Monitoring;

public sealed record ProbeResult(int? StatusCode, int DurationMs, string? Error, DateTime? SslExpiresAtUtc);

/// <summary>Performs one real HTTP check. Abstracted so tests never touch the network.</summary>
public interface IEndpointProbe
{
    Task<ProbeResult> CheckAsync(MonitoredEndpoint endpoint, CancellationToken ct);
}

/// <summary>
/// HTTP probe with SSRF protection: the host name is resolved at connect time and every resolved address must be public
/// (no loopback, private, link-local/metadata or multicast ranges), redirects are not followed, and the TLS certificate
/// is validated normally while its expiry is recorded.
/// </summary>
public sealed class HttpEndpointProbe : IEndpointProbe
{
    public async Task<ProbeResult> CheckAsync(MonitoredEndpoint endpoint, CancellationToken ct)
    {
        if (!NetworkGuard.IsAllowedUrl(endpoint.TargetUrl, out var uri))
        {
            return new ProbeResult(null, 0, "Blocked: only public http(s) URLs can be monitored.", null);
        }

        DateTime? sslExpiry = null;
        using var handler = new SocketsHttpHandler
        {
            AllowAutoRedirect = false,
            UseCookies = false,
            ConnectTimeout = TimeSpan.FromSeconds(Math.Clamp(endpoint.TimeoutSeconds, 2, 60)),
            PooledConnectionLifetime = TimeSpan.Zero,
            ConnectCallback = async (context, token) =>
            {
                var addresses = await Dns.GetHostAddressesAsync(context.DnsEndPoint.Host, token);
                if (addresses.Length == 0 || addresses.Any(a => !NetworkGuard.IsPublic(a)))
                {
                    throw new HttpRequestException("Blocked: the host resolves to a private or local address.");
                }

                var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                try
                {
                    await socket.ConnectAsync(new IPEndPoint(addresses[0], context.DnsEndPoint.Port), token);
                    return new NetworkStream(socket, ownsSocket: true);
                }
                catch
                {
                    socket.Dispose();
                    throw;
                }
            },
            SslOptions = new SslClientAuthenticationOptions
            {
                RemoteCertificateValidationCallback = (_, cert, _, errors) =>
                {
                    if (cert is not null) sslExpiry = cert.GetExpirationDateString() is { } s && DateTime.TryParse(s, out var d) ? d.ToUniversalTime() : null;
                    return errors == SslPolicyErrors.None;
                },
            },
        };
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(Math.Clamp(endpoint.TimeoutSeconds, 2, 60)) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Core360-Monitor/1.0");
        var watch = Stopwatch.StartNew();
        try
        {
            using var request = new HttpRequestMessage(endpoint.Method == "HEAD" ? HttpMethod.Head : HttpMethod.Get, uri);
            using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
            return new ProbeResult((int)response.StatusCode, (int)watch.ElapsedMilliseconds, null, sslExpiry);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or IOException or SocketException)
        {
            var message = ex is TaskCanceledException ? "Timed out" : ex.InnerException?.Message ?? ex.Message;
            return new ProbeResult(null, (int)watch.ElapsedMilliseconds, message.Length > 300 ? message[..300] : message, sslExpiry);
        }
    }
}

/// <summary>
/// Scheduled monitoring (runs without a signed-in user): every query ignores the user filter and is scoped by the
/// endpoint's own <c>UserId</c>. Results and incidents are server-generated records with a <see cref="SyncChange"/> each.
/// </summary>
public sealed class MonitorService(IAppDbContext db, IEndpointProbe probe, IClock clock)
{
    public const int ResultRetentionDays = 7;

    /// <summary>At most this many results are kept per monitor (bounds what every device syncs: 25 monitors × 300).</summary>
    public const int MaxResultsPerEndpoint = 300;

    /// <summary>Checks every enabled endpoint that is due; returns how many were checked.</summary>
    public async Task<int> RunDueChecksAsync(int maxChecks, CancellationToken ct)
    {
        var now = clock.UtcNow;
        var endpoints = await db.Set<MonitoredEndpoint>().IgnoreQueryFilters().Where(e => e.IsEnabled && !e.IsDeleted).ToListAsync(ct);
        var ids = endpoints.Select(e => e.Id).ToList();
        var last = await db.Set<MonitorResult>().IgnoreQueryFilters().Where(r => ids.Contains(r.EndpointId) && !r.IsDeleted)
            .GroupBy(r => r.EndpointId).Select(g => new { Id = g.Key, At = g.Max(r => r.CheckedAtUtc) }).ToDictionaryAsync(x => x.Id, x => (DateTime?)x.At, ct);
        var due = endpoints.Where(e => MonitorMath.IsDue(last.GetValueOrDefault(e.Id), e.IntervalMinutes, now))
            .OrderBy(e => last.GetValueOrDefault(e.Id) ?? DateTime.MinValue).Take(maxChecks).ToList();
        foreach (var endpoint in due)
        {
            await CheckAsync(endpoint, manual: false, ct);
        }

        await PruneAsync(ct);
        return due.Count;
    }

    /// <summary>Check now (user action). At most one manual check a minute per endpoint.</summary>
    public async Task<MonitorResult> CheckNowAsync(Guid userId, Guid endpointId, CancellationToken ct)
    {
        var endpoint = await db.Set<MonitoredEndpoint>().FirstOrDefaultAsync(e => e.Id == endpointId && e.UserId == userId && !e.IsDeleted, ct) ?? throw new NotFoundException();
        var recent = await db.Set<MonitorResult>().AnyAsync(r => r.EndpointId == endpointId && r.IsManual && r.CheckedAtUtc > clock.UtcNow.AddMinutes(-1), ct);
        if (recent)
        {
            throw new ValidationAppException(new Dictionary<string, string[]> { ["endpoint"] = ["Checked less than a minute ago – try again shortly."] });
        }

        return await CheckAsync(endpoint, manual: true, ct);
    }

    private async Task<MonitorResult> CheckAsync(MonitoredEndpoint endpoint, bool manual, CancellationToken ct)
    {
        var probeResult = await probe.CheckAsync(endpoint, ct);
        var now = clock.UtcNow;
        var userId = endpoint.UserId;
        var previous = await db.Set<MonitorResult>().IgnoreQueryFilters().Where(r => r.UserId == userId && r.EndpointId == endpoint.Id && !r.IsDeleted)
            .OrderByDescending(r => r.CheckedAtUtc).Select(r => (int?)r.ConsecutiveFailures).FirstOrDefaultAsync(ct) ?? 0;
        var open = await db.Set<MonitorIncident>().IgnoreQueryFilters().FirstOrDefaultAsync(i => i.UserId == userId && i.EndpointId == endpoint.Id && !i.IsDeleted && i.ResolvedAtUtc == null, ct);
        var isUp = probeResult.Error is null && MonitorMath.IsUp(probeResult.StatusCode, endpoint.ExpectedStatus);
        var (failures, openIncident, resolveIncident) = MonitorMath.Evaluate(previous, isUp, endpoint.FailureThreshold, open is not null);

        var result = New(new MonitorResult
        {
            EndpointId = endpoint.Id,
            CheckedAtUtc = now,
            IsUp = isUp,
            StatusCode = probeResult.StatusCode,
            DurationMs = probeResult.DurationMs,
            Error = probeResult.Error ?? (isUp ? null : $"Unexpected status {probeResult.StatusCode}"),
            SslExpiresAtUtc = probeResult.SslExpiresAtUtc,
            ConsecutiveFailures = failures,
            IsManual = manual,
        }, userId, now);
        db.Set<MonitorResult>().Add(result);

        if (openIncident)
        {
            db.Set<MonitorIncident>().Add(New(new MonitorIncident { EndpointId = endpoint.Id, StartedAtUtc = now, Reason = result.Error, FailedChecks = failures }, userId, now));
        }
        else if (open is not null && !isUp)
        {
            open.FailedChecks = failures;
            Touch(open, now);
        }

        if (resolveIncident && open is not null)
        {
            open.ResolvedAtUtc = now;
            Touch(open, now);
        }

        await db.SaveChangesAsync(ct);
        return result;
    }

    /// <summary>Removes results older than the retention window and beyond the per-monitor cap (with a delete change so devices drop them too).</summary>
    private async Task PruneAsync(CancellationToken ct)
    {
        var cutoff = clock.UtcNow.AddDays(-ResultRetentionDays);
        var old = await db.Set<MonitorResult>().IgnoreQueryFilters().Where(r => r.CheckedAtUtc < cutoff && !r.IsDeleted).Take(500).ToListAsync(ct);
        foreach (var r in old)
        {
            r.IsDeleted = true;
            r.DeletedAtUtc = clock.UtcNow;
            Touch(r, clock.UtcNow, deleted: true);
        }

        var over = await db.Set<MonitorResult>().IgnoreQueryFilters().Where(r => !r.IsDeleted).GroupBy(r => r.EndpointId)
            .Where(g => g.Count() > MaxResultsPerEndpoint).Select(g => g.Key).ToListAsync(ct);
        foreach (var endpointId in over)
        {
            var extra = await db.Set<MonitorResult>().IgnoreQueryFilters().Where(r => r.EndpointId == endpointId && !r.IsDeleted)
                .OrderByDescending(r => r.CheckedAtUtc).Skip(MaxResultsPerEndpoint).Take(500).ToListAsync(ct);
            foreach (var r in extra)
            {
                r.IsDeleted = true;
                r.DeletedAtUtc = clock.UtcNow;
                Touch(r, clock.UtcNow, deleted: true);
            }

            old.AddRange(extra);
        }

        if (old.Count > 0) await db.SaveChangesAsync(ct);
    }

    private T New<T>(T entity, Guid userId, DateTime now) where T : Core360.Domain.Common.UserOwnedEntity
    {
        entity.UserId = userId;
        entity.CreatedAtUtc = now;
        entity.UpdatedAtUtc = now;
        entity.Version = 1;
        Change(entity, now);
        return entity;
    }

    private void Touch(Core360.Domain.Common.UserOwnedEntity entity, DateTime now, bool deleted = false)
    {
        entity.Version++;
        entity.UpdatedAtUtc = now;
        Change(entity, now, deleted);
    }

    private void Change(Core360.Domain.Common.UserOwnedEntity entity, DateTime now, bool deleted = false) => db.SyncChanges.Add(new SyncChange
    {
        UserId = entity.UserId, EntityType = entity.GetType().Name, EntityId = entity.Id, Version = entity.Version, IsDeleted = deleted, ChangedAtUtc = now,
    });
}
