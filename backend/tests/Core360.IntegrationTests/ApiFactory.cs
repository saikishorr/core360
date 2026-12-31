using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Core360.Application.Common;
using Core360.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.IntegrationTests;

/// <summary>
/// Runs the real API pipeline against an in-memory SQLite database, or – when CORE360_TEST_POSTGRES holds a connection
/// string – against a new PostgreSQL database on that server, created from the migrations and dropped afterwards.
/// </summary>
public sealed class ApiFactory : WebApplicationFactory<Core360.Api.Program>
{
    public static readonly string? PostgresServer = Environment.GetEnvironmentVariable("CORE360_TEST_POSTGRES") is { Length: > 0 } c ? c : null;

    private readonly SqliteConnection _connection = new("DataSource=:memory:");
    private readonly string? _postgres = PostgresServer is null ? null : $"{PostgresServer};Database=core360_test_{Guid.NewGuid():N}";
    private readonly Lock _createLock = new();
    private bool _created;

    public ApiFactory()
    {
        _connection.Open();
    }

    /// <summary>Monitoring never touches the network in tests: answers are scripted per URL.</summary>
    public FakeProbe Probe { get; } = new();

    /// <summary>AMFI NAV downloads never touch the network in tests.</summary>
    public FakeAmfiFeed Amfi { get; } = new();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("Jwt:SigningKey", "integration-tests-signing-key-0123456789abcdef");
        builder.UseSetting("RateLimits:AuthPerMinute", "1000");
        builder.UseSetting("RateLimits:HeavyPerMinute", "1000");
        builder.UseSetting("Storage:Root", Path.Combine(Path.GetTempPath(), "core360-tests", Guid.NewGuid().ToString("N")));
        builder.ConfigureServices(services =>
        {
            services.AddDbContext<AppDbContext>(o => _ = _postgres is null ? o.UseSqlite(_connection) : o.UseNpgsql(_postgres));
            services.AddSingleton<Core360.Application.Monitoring.IEndpointProbe>(Probe);
            services.AddSingleton<Core360.Application.Invest.IAmfiFeed>(Amfi);
        });
    }

    protected override void ConfigureClient(HttpClient client)
    {
        base.ConfigureClient(client);
        lock (_createLock)
        {
            if (_created)
            {
                return;
            }

            using var scope = Services.CreateScope();
            var database = scope.ServiceProvider.GetRequiredService<AppDbContext>().Database;
            if (_postgres is null)
            {
                database.EnsureCreated();
            }
            else
            {
                // On Windows, being refused by a database that does not exist yet can look like a broken connection, and the migration fails.
                database.GetService<IRelationalDatabaseCreator>().Create();
                database.Migrate();
            }

            _created = true;
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && _postgres is not null && _created)
        {
            _created = false;
            using var scope = Services.CreateScope();
            scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.EnsureDeleted();
        }

        base.Dispose(disposing);
        _connection.Dispose();
    }

    public async Task<(HttpClient Client, JsonElement Auth)> RegisterAsync(string? email = null, string password = "Passw0rd!123")
    {
        var client = CreateClient();
        email ??= $"user{Guid.NewGuid():N}@example.com";
        var response = await client.PostAsJsonAsync("/api/v1/auth/register", new { email, password, displayName = "Test User" });
        var body = await response.ReadDataAsync();
        response.EnsureSuccessStatusCode();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", body.GetProperty("accessToken").GetString());
        return (client, body);
    }
}

public static class HttpExtensions
{
    public static async Task<JsonElement> ReadDataAsync(this HttpResponseMessage response)
    {
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        return json.TryGetProperty("data", out var data) && data.ValueKind != JsonValueKind.Null ? data : json;
    }

    public static Task<HttpResponseMessage> PostJsonAsync(this HttpClient client, string url, object body) =>
        client.PostAsJsonAsync(url, body, JsonDefaults.Options);

    public static Task<HttpResponseMessage> PutJsonAsync(this HttpClient client, string url, object body) =>
        client.PutAsJsonAsync(url, body, JsonDefaults.Options);
}

/// <summary>For behaviour SQLite cannot show, such as concurrent transactions. Skipped without CORE360_TEST_POSTGRES.</summary>
public sealed class PostgresTheoryAttribute : TheoryAttribute
{
    public PostgresTheoryAttribute() => Skip = ApiFactory.PostgresServer is null ? "Set CORE360_TEST_POSTGRES to run." : null!;
}

public sealed class PostgresFactAttribute : FactAttribute
{
    public PostgresFactAttribute() => Skip = ApiFactory.PostgresServer is null ? "Set CORE360_TEST_POSTGRES to run." : null!;
}

[CollectionDefinition(Name)]
public sealed class ApiCollection : ICollectionFixture<ApiFactory>
{
    public const string Name = "api";
}

public sealed class FakeProbe : Core360.Application.Monitoring.IEndpointProbe
{
    private readonly System.Collections.Concurrent.ConcurrentDictionary<string, System.Collections.Concurrent.ConcurrentQueue<Core360.Application.Monitoring.ProbeResult>> _answers = new();

    public void Enqueue(string url, params Core360.Application.Monitoring.ProbeResult[] results)
    {
        var q = _answers.GetOrAdd(url, _ => new());
        foreach (var r in results) q.Enqueue(r);
    }

    public Task<Core360.Application.Monitoring.ProbeResult> CheckAsync(Core360.Domain.DevDesk.MonitoredEndpoint endpoint, CancellationToken ct) =>
        Task.FromResult(_answers.TryGetValue(endpoint.TargetUrl, out var q) && q.TryDequeue(out var r) ? r : new Core360.Application.Monitoring.ProbeResult(200, 50, null, null));
}

public sealed class FakeAmfiFeed : Core360.Application.Invest.IAmfiFeed
{
    public string Text { get; set; } = string.Empty;

    public bool Fail { get; set; }

    public int Downloads { get; private set; }

    public Task<string> DownloadAsync(CancellationToken ct)
    {
        Downloads++;
        return Fail ? throw new Core360.Application.Invest.MarketDataUnavailableException("offline") : Task.FromResult(Text);
    }
}
