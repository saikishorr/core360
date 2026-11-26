using System.Globalization;
using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Invest;

public enum MarketDataCapability { Quotes, HistoricalPrices, Fundamentals, CorporateActions, Indices, MutualFundNav, Ipo, Announcements, Holdings }

/// <summary>
/// A market data source. Every source declares what it can provide, how fresh its prices are and under which terms it may be used.
/// Sources that need a licence, subscription or credentials stay <see cref="IsConfigured"/> = false until they are set up – nothing
/// is ever simulated in their place.
/// </summary>
public interface IMarketDataProvider
{
    string Id { get; }

    string Name { get; }

    IReadOnlyList<MarketDataCapability> Capabilities { get; }

    PriceBasis? Basis { get; }

    bool IsConfigured { get; }

    string Status { get; }

    string Licensing { get; }
}

public sealed record MarketDataSourceDto(string Id, string Name, IReadOnlyList<MarketDataCapability> Capabilities, PriceBasis? Basis, bool IsConfigured, string Status, string Licensing);

/// <summary>Prices typed in by the user (e.g. from a contract note or broker app). Always labelled "manual" with their market date.</summary>
public sealed class ManualPriceProvider : IMarketDataProvider
{
    public string Id => "manual";

    public string Name => "Manual entry";

    public IReadOnlyList<MarketDataCapability> Capabilities { get; } = [MarketDataCapability.Quotes, MarketDataCapability.HistoricalPrices, MarketDataCapability.CorporateActions];

    public PriceBasis? Basis => PriceBasis.Manual;

    public bool IsConfigured => true;

    public string Status => "Available – prices you record, shown with their date.";

    public string Licensing => "Your own records.";
}

/// <summary>A documented source that is not connected yet (needs a subscription, licence or credentials). Listed so its absence is explicit.</summary>
public sealed record UnconfiguredProvider(string Id, string Name, IReadOnlyList<MarketDataCapability> Capabilities, PriceBasis? Basis, string Status, string Licensing) : IMarketDataProvider
{
    public bool IsConfigured => false;
}

public static class KnownProviders
{
    public static readonly IReadOnlyList<IMarketDataProvider> Unconfigured =
    [
        new UnconfiguredProvider("groww", "Groww Trading API (read-only)", [MarketDataCapability.Holdings, MarketDataCapability.Quotes, MarketDataCapability.HistoricalPrices], PriceBasis.RealTime,
            "Not connected – requires your Groww Trading API subscription and access token; the read-only integration is planned for Invest360 phase 2.",
            "Groww Trading API terms; personal use; tokens must stay server-side."),
        new UnconfiguredProvider("exchange-vendor", "Licensed NSE/BSE data vendor", [MarketDataCapability.Quotes, MarketDataCapability.HistoricalPrices, MarketDataCapability.Indices, MarketDataCapability.CorporateActions, MarketDataCapability.Announcements], PriceBasis.Delayed,
            "Not connected – exchange prices, indices (NIFTY 50, SENSEX…) and announcements need a licensed vendor. Unofficial scraping is not used.",
            "Exchange data licence required."),
        new UnconfiguredProvider("fundamentals", "Company financial statements", [MarketDataCapability.Fundamentals], null,
            "Not connected – fundamentals and research scores are not available until a documented source is added (Invest360 phase 3).",
            "Depends on the provider."),
        new UnconfiguredProvider("ipo", "SEBI / exchange IPO filings", [MarketDataCapability.Ipo], null,
            "Not connected – IPO tracking is planned for Invest360 phase 4.",
            "Public filings; provider terms apply."),
    ];
}

/// <summary>One scheme line of AMFI's published NAV file.</summary>
public sealed record NavRow(string SchemeCode, string? IsinGrowthOrPayout, string? IsinReinvestment, string SchemeName, long NavE4, DateOnly NavDate);

/// <summary>Parser for AMFI's "NAVAll.txt": code;ISIN payout/growth;ISIN reinvestment;name[;plan;option];NAV;dd-MMM-yyyy (layout verified 2026-11-26).</summary>
public static class AmfiNavParser
{
    public static (IReadOnlyList<NavRow> Rows, int Skipped) Parse(string text)
    {
        var rows = new List<NavRow>();
        var skipped = 0;
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim();
            if (line.Length == 0 || !char.IsAsciiDigit(line[0])) continue; // headers, fund-house and category lines
            var p = line.Split(';');
            if (p.Length < 6 || !p[0].All(char.IsAsciiDigit)
                || !decimal.TryParse(p[^2].Trim(), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var nav) || nav <= 0
                || !DateOnly.TryParseExact(p[^1].Trim(), "dd-MMM-yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date))
            {
                skipped++; // "N.A." NAVs and malformed lines are skipped, never guessed
                continue;
            }

            static string? Isin(string s) => s.Trim() is { Length: 12 } v && InvestMath.IsValidIsin(v) ? v : null;

            // 6 columns (older layout) or 8 (name;plan;option): the NAV and date are always the last two.
            var name = string.Join(" – ", p[3..^2].Select(x => x.Trim()).Where(x => x.Length > 0));
            rows.Add(new NavRow(p[0].Trim(), Isin(p[1]), Isin(p[2]), name, (long)decimal.Round(nav * 10_000m, 0, MidpointRounding.AwayFromZero), date));
        }

        return (rows, skipped);
    }
}

/// <summary>Downloads the AMFI NAV file. Swappable in tests.</summary>
public interface IAmfiFeed
{
    Task<string> DownloadAsync(CancellationToken ct);
}

/// <param name="url">Override with <c>MarketData:Amfi:Url</c> (https only).</param>
public sealed class HttpAmfiFeed(string? url = null) : IAmfiFeed
{
    public const string DefaultUrl = "https://portal.amfiindia.com/spages/NAVAll.txt";

    private static readonly HttpClient Http = new(new SocketsHttpHandler { PooledConnectionLifetime = TimeSpan.FromMinutes(10), AutomaticDecompression = System.Net.DecompressionMethods.All })
    {
        Timeout = TimeSpan.FromSeconds(45),
        DefaultRequestHeaders = { { "User-Agent", "Core360-PersonalERP/1.0" } },
    };

    public async Task<string> DownloadAsync(CancellationToken ct)
    {
        if (!Uri.TryCreate(string.IsNullOrWhiteSpace(url) ? DefaultUrl : url, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps)
        {
            throw new InvalidOperationException("The AMFI NAV URL must be an https URL.");
        }

        Exception? last = null;
        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                using var response = await Http.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead, ct);
                response.EnsureSuccessStatusCode();
                if (response.Content.Headers.ContentLength is > 50_000_000) throw new InvalidOperationException("NAV file is unexpectedly large.");
                return await response.Content.ReadAsStringAsync(ct);
            }
            catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException && !ct.IsCancellationRequested)
            {
                last = ex;
                if (attempt < 2) await Task.Delay(TimeSpan.FromSeconds(2 << attempt), ct); // 2 s, then 4 s
            }
        }

        throw new MarketDataUnavailableException("AMFI NAV file could not be downloaded.", last);
    }
}

public sealed class MarketDataUnavailableException(string message, Exception? inner = null) : Exception(message, inner);

/// <summary>AMFI's published end-of-day NAVs. One download is cached for <see cref="CacheFor"/> and shared by every user.</summary>
public sealed class AmfiNavProvider(IAmfiFeed feed, IClock clock) : IMarketDataProvider
{
    public static readonly TimeSpan CacheFor = TimeSpan.FromMinutes(30);

    private static readonly SemaphoreSlim Gate = new(1, 1);
    private static (DateTime At, IReadOnlyDictionary<string, NavRow> Rows, int Skipped)? _cache;

    public string Id => "amfi";

    public string Name => "AMFI published NAV";

    public IReadOnlyList<MarketDataCapability> Capabilities { get; } = [MarketDataCapability.MutualFundNav, MarketDataCapability.HistoricalPrices];

    public PriceBasis? Basis => PriceBasis.Nav;

    public bool IsConfigured => true;

    public string Status => "Available – end-of-day NAV published by AMFI for each valuation date (not intraday prices).";

    public string Licensing => "Public data published by the Association of Mutual Funds in India.";

    public async Task<(IReadOnlyDictionary<string, NavRow> Rows, DateTime RetrievedAtUtc, int Skipped)> LatestAsync(CancellationToken ct)
    {
        await Gate.WaitAsync(ct);
        try
        {
            if (_cache is { } c && clock.UtcNow - c.At < CacheFor) return (c.Rows, c.At, c.Skipped);
            var (rows, skipped) = AmfiNavParser.Parse(await feed.DownloadAsync(ct));
            var map = new Dictionary<string, NavRow>(StringComparer.Ordinal);
            foreach (var r in rows) map[r.SchemeCode] = r;
            _cache = (clock.UtcNow, map, skipped);
            return (map, clock.UtcNow, skipped);
        }
        finally
        {
            Gate.Release();
        }
    }

    /// <summary>Test hook: forget the cached download.</summary>
    public static void ResetCache() => _cache = null;
}

public sealed record NavRefreshItemDto(Guid InstrumentId, string Name, string? SchemeCode, string Outcome, DateOnly? NavDate, long? NavE4);

public sealed record NavRefreshDto(DateTime RetrievedAtUtc, int Updated, int Unchanged, int Problems, IReadOnlyList<NavRefreshItemDto> Items);

/// <summary>
/// Writes AMFI NAVs as server-generated <see cref="PricePoint"/>s (one per scheme and NAV date, deterministic id, with a sync change),
/// for mutual fund instruments that have a scheme code. An ISIN that does not belong to the scheme is reported, not overwritten.
/// </summary>
public sealed class NavSyncService(IAppDbContext db, AmfiNavProvider amfi, IClock clock)
{
    public async Task<NavRefreshDto> RefreshUserAsync(Guid userId, CancellationToken ct)
    {
        var instruments = await db.Set<Instrument>().IgnoreQueryFilters()
            .Where(i => i.UserId == userId && !i.IsDeleted && i.AssetClass == AssetClass.MutualFund && i.SchemeCode != null).ToListAsync(ct);
        if (instruments.Count == 0) return new NavRefreshDto(clock.UtcNow, 0, 0, 0, []);
        var (rows, at, _) = await amfi.LatestAsync(ct);
        var items = new List<NavRefreshItemDto>();
        int updated = 0, unchanged = 0, problems = 0;
        foreach (var inst in instruments)
        {
            if (!rows.TryGetValue(inst.SchemeCode!, out var row))
            {
                problems++;
                items.Add(new(inst.Id, inst.Name, inst.SchemeCode, "Scheme code not found in the AMFI file", null, null));
                continue;
            }

            if (inst.Isin is { } isin && isin != row.IsinGrowthOrPayout && isin != row.IsinReinvestment)
            {
                problems++;
                items.Add(new(inst.Id, inst.Name, inst.SchemeCode, $"ISIN does not match scheme \"{row.SchemeName}\" – check the scheme code", row.NavDate, null));
                continue;
            }

            var id = InvestMath.PricePointId(inst.Id, row.NavDate, Id);
            var existing = await db.Set<PricePoint>().IgnoreQueryFilters().FirstOrDefaultAsync(p => p.Id == id, ct);
            if (existing is { IsDeleted: false } && existing.PriceE4 == row.NavE4)
            {
                unchanged++;
                items.Add(new(inst.Id, inst.Name, inst.SchemeCode, "Already up to date", row.NavDate, row.NavE4));
                continue;
            }

            var now = clock.UtcNow;
            if (existing is null)
            {
                existing = new PricePoint { Id = id, UserId = userId, InstrumentId = inst.Id, CreatedAtUtc = now, Version = 0 };
                db.Set<PricePoint>().Add(existing);
            }

            if (existing.UserId != userId) continue; // ids are derived from the instrument id, so this cannot belong to someone else
            existing.PriceDate = row.NavDate;
            existing.PriceE4 = row.NavE4;
            existing.Basis = PriceBasis.Nav;
            existing.Source = Id;
            existing.RetrievedAtUtc = at;
            existing.IsDeleted = false;
            existing.DeletedAtUtc = null;
            existing.Version++;
            existing.UpdatedAtUtc = now;
            db.SyncChanges.Add(new SyncChange { UserId = userId, EntityType = nameof(PricePoint), EntityId = id, Version = existing.Version, IsDeleted = false, ChangedAtUtc = now });
            updated++;
            items.Add(new(inst.Id, inst.Name, inst.SchemeCode, "Updated", row.NavDate, row.NavE4));
        }

        await db.SaveChangesAsync(ct);
        return new NavRefreshDto(at, updated, unchanged, problems, items);
    }

    /// <summary>Scheduled refresh for every user with mutual fund schemes (background worker), followed by the retention prune.</summary>
    public async Task<int> RefreshAllAsync(CancellationToken ct)
    {
        var users = await db.Set<Instrument>().IgnoreQueryFilters().Where(i => !i.IsDeleted && i.SchemeCode != null).Select(i => i.UserId).Distinct().ToListAsync(ct);
        var total = 0;
        foreach (var u in users)
        {
            total += (await RefreshUserAsync(u, ct)).Updated;
        }

        await PruneAsync(ct);
        return total;
    }

    /// <summary>Applies <see cref="PriceRetention"/> to provider prices of every user (soft delete + sync change so devices drop them too). Returns how many were pruned.</summary>
    public async Task<int> PruneAsync(CancellationToken ct)
    {
        var cutoff = DateOnly.FromDateTime(clock.UtcNow).AddDays(-PriceRetention.DailyDays);
        var old = await db.Set<PricePoint>().IgnoreQueryFilters()
            .Where(p => !p.IsDeleted && p.Source != "manual" && p.Source != "import" && p.PriceDate < cutoff).ToListAsync(ct);
        var prune = PriceRetention.ToPrune(old, DateOnly.FromDateTime(clock.UtcNow));
        var now = clock.UtcNow;
        foreach (var p in prune)
        {
            p.IsDeleted = true;
            p.DeletedAtUtc = now;
            p.Version++;
            p.UpdatedAtUtc = now;
            db.SyncChanges.Add(new SyncChange { UserId = p.UserId, EntityType = nameof(PricePoint), EntityId = p.Id, Version = p.Version, IsDeleted = true, ChangedAtUtc = now });
        }

        if (prune.Count > 0) await db.SaveChangesAsync(ct);
        return prune.Count;
    }

    private const string Id = "amfi";
}
