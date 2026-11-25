using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Core360.Application.Common;
using Core360.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.IntegrationTests;

/// <summary>Runs the real API pipeline against an in-memory SQLite database.</summary>
public sealed class ApiFactory : WebApplicationFactory<Core360.Api.Program>
{
    private readonly SqliteConnection _connection = new("DataSource=:memory:");

    public ApiFactory()
    {
        _connection.Open();
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("Jwt:SigningKey", "integration-tests-signing-key-0123456789abcdef");
        builder.UseSetting("RateLimits:AuthPerMinute", "1000");
        builder.UseSetting("RateLimits:HeavyPerMinute", "1000");
        builder.UseSetting("Storage:Root", Path.Combine(Path.GetTempPath(), "core360-tests", Guid.NewGuid().ToString("N")));
        builder.ConfigureServices(services =>
        {
            services.AddDbContext<AppDbContext>(o => o.UseSqlite(_connection));
        });
    }

    protected override void ConfigureClient(HttpClient client)
    {
        base.ConfigureClient(client);
        using var scope = Services.CreateScope();
        scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.EnsureCreated();
    }

    protected override void Dispose(bool disposing)
    {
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

[CollectionDefinition(Name)]
public sealed class ApiCollection : ICollectionFixture<ApiFactory>
{
    public const string Name = "api";
}
