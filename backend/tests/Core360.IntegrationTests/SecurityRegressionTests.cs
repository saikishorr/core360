using System.Buffers.Binary;
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Core360.Application.Auth;
using Core360.Domain.Identity;
using Core360.Infrastructure.Persistence;
using Core360.Infrastructure.Security;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace Core360.IntegrationTests;

/// <summary>One regression test per weakness fixed in the 2026-12-28 security assessment (docs/audits/SECURITY_ASSESSMENT_2026-12-28.md).</summary>
[Collection(ApiCollection.Name)]
public sealed class SecurityRegressionTests(ApiFactory factory)
{
    private const string Password = "Passw0rd!123";

    private static StringContent Json(string body) => new(body, Encoding.UTF8, "application/json");

    [Fact]
    public async Task A_password_hash_of_an_earlier_version_still_signs_in_and_is_replaced_by_a_stronger_one()
    {
        static uint Iterations(string hash) => BinaryPrimitives.ReadUInt32BigEndian(Convert.FromBase64String(hash).AsSpan(5));

        var email = $"old{Guid.NewGuid():N}@example.com";
        await factory.RegisterAsync(email);
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(u => u.Email == email);
        Assert.Equal(220_000u, Iterations(user.PasswordHash));

        user.PasswordHash = new PasswordHasher<User>(Options.Create(new PasswordHasherOptions { IterationCount = 100_000 })).HashPassword(user, Password);
        await db.SaveChangesAsync();
        var login = new { email, password = Password };
        Assert.Equal(HttpStatusCode.OK, (await factory.CreateClient().PostJsonAsync("/api/v1/auth/login", login)).StatusCode);

        await db.Entry(user).ReloadAsync();
        Assert.Equal(220_000u, Iterations(user.PasswordHash));
        Assert.Equal(HttpStatusCode.OK, (await factory.CreateClient().PostJsonAsync("/api/v1/auth/login", login)).StatusCode);
    }

    [Fact]
    public async Task Password_change_invalidates_old_access_tokens_and_keeps_the_calling_device_signed_in()
    {
        var (thief, auth) = await factory.RegisterAsync();
        var oldRefresh = auth.GetProperty("refreshToken").GetString();
        var change = await thief.PostJsonAsync("/api/v1/auth/change-password", new { currentPassword = Password, newPassword = "Another1pass" });
        Assert.Equal(HttpStatusCode.OK, change.StatusCode);

        Assert.Equal(HttpStatusCode.Unauthorized, (await thief.GetAsync("/api/v1/tasks")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await factory.CreateClient().PostJsonAsync("/api/v1/auth/refresh", new { refreshToken = oldRefresh })).StatusCode);

        var renewed = await change.ReadDataAsync();
        var owner = factory.CreateClient();
        owner.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", renewed.GetProperty("accessToken").GetString());
        Assert.Equal(HttpStatusCode.OK, (await owner.GetAsync("/api/v1/tasks")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await owner.PostJsonAsync("/api/v1/auth/refresh", new { refreshToken = renewed.GetProperty("refreshToken").GetString() })).StatusCode);
    }

    [Fact]
    public async Task Access_tokens_of_a_deleted_account_are_rejected()
    {
        var (client, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.OK, (await client.PostJsonAsync("/api/v1/account/delete", new { password = Password })).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/tasks")).StatusCode);
    }

    [Fact]
    public async Task A_refresh_token_used_twice_at_the_same_moment_yields_one_session_at_most()
    {
        var (_, auth) = await factory.RegisterAsync();
        var token = new RefreshRequest(auth.GetProperty("refreshToken").GetString()!);
        AuthResponse? other = null;
        var race = new RacingTokens();
        await using var host = factory.WithWebHostBuilder(b => b.ConfigureServices(s => s.AddSingleton<ITokenService>(sp =>
        {
            race.Inner = new JwtTokenService(sp.GetRequiredService<JwtOptions>(), sp.GetRequiredService<Core360.Application.Common.IClock>());
            return race;
        })));
        using var first = host.Services.CreateScope();
        // The second request completes after the first one has validated the token but before it saves the rotation.
        race.Interleave = () =>
        {
            using var second = host.Services.CreateScope();
            other = second.ServiceProvider.GetRequiredService<AuthService>().RefreshAsync(token, CancellationToken.None).GetAwaiter().GetResult();
        };
        await Assert.ThrowsAsync<Core360.Application.Common.UnauthorizedAppException>(() =>
            first.ServiceProvider.GetRequiredService<AuthService>().RefreshAsync(token, CancellationToken.None));

        // Double use is reuse: the whole family is revoked, including the winner's new token.
        Assert.NotNull(other);
        Assert.Equal(HttpStatusCode.Unauthorized, (await factory.CreateClient().PostJsonAsync("/api/v1/auth/refresh", new { refreshToken = other.RefreshToken })).StatusCode);
    }

    private sealed class RacingTokens : ITokenService
    {
        public ITokenService Inner = null!;

        public Action? Interleave;

        public TimeSpan RefreshTokenLifetime => Inner.RefreshTokenLifetime;

        public AccessToken CreateAccessToken(User user)
        {
            var run = Interleave;
            Interleave = null;
            run?.Invoke();
            return Inner.CreateAccessToken(user);
        }
    }

    [Theory]
    [InlineData("change-me-to-a-random-secret-of-at-least-32-bytes")]
    [InlineData("short")]
    public void Placeholder_and_short_signing_keys_are_refused(string key) =>
        Assert.Throws<InvalidOperationException>(() => new JwtOptions { SigningKey = key }.Validate());

    [Fact]
    public async Task Forwarded_for_is_ignored_from_untrusted_peers_but_honoured_from_the_reverse_proxy()
    {
        factory.CreateClient().Dispose(); // creates the schema
        await using var host = factory.WithWebHostBuilder(b => b.UseSetting("RateLimits:AuthPerMinute", "3"));

        async Task<List<int>> Attempts(string peer) => (await Task.WhenAll(Enumerable.Range(1, 6).Select(i => host.Server.SendAsync(ctx =>
        {
            var body = Encoding.UTF8.GetBytes("{\"refreshToken\":\"x\"}");
            ctx.Connection.RemoteIpAddress = IPAddress.Parse(peer);
            ctx.Request.Method = "POST";
            ctx.Request.Path = "/api/v1/auth/refresh";
            ctx.Request.Headers["X-Forwarded-For"] = $"198.51.100.{i}";
            ctx.Request.ContentType = "application/json";
            ctx.Request.ContentLength = body.Length;
            ctx.Request.Body = new MemoryStream(body);
        })))).Select(c => c.Response.StatusCode).ToList();

        Assert.Equal(3, (await Attempts("203.0.113.9")).Count(s => s == StatusCodes.Status429TooManyRequests)); // spoofed header: one bucket
        Assert.DoesNotContain(StatusCodes.Status429TooManyRequests, await Attempts("172.18.0.1")); // Docker bridge / proxy: one bucket per client
    }

    [Theory]
    [InlineData("[]")]
    [InlineData("5")]
    [InlineData("{\"id\":5,\"title\":\"x\"}")]
    public async Task Malformed_resource_bodies_are_client_errors(string body)
    {
        var (client, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsync("/api/v1/tasks", Json(body))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsync($"/api/v1/tasks/{Guid.NewGuid()}", Json(body))).StatusCode);
    }

    [Fact]
    public async Task Error_messages_never_reveal_internal_type_names()
    {
        var (client, _) = await factory.RegisterAsync();
        foreach (var (url, body) in new[] { ("/api/v1/tasks", "{\"title\":\"x\",\"status\":\"nonsense\"}"), ("/api/v1/auth/login", "{\"email\":5,\"password\":\"x\"}") })
        {
            var response = await client.PostAsync(url, Json(body));
            var text = await response.Content.ReadAsStringAsync();
            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
            Assert.DoesNotContain("Core360.", text);
            Assert.DoesNotContain("System.", text);
        }
    }

    [Fact]
    public async Task Responses_carry_security_headers_and_personal_data_is_not_cacheable()
    {
        var (client, _) = await factory.RegisterAsync();
        foreach (var url in new[] { "/api/v1/tasks", $"/api/v1/tasks/{Guid.NewGuid()}" }) // success and error responses
        {
            var headers = (await client.GetAsync(url)).Headers;
            Assert.Equal("nosniff", headers.GetValues("X-Content-Type-Options").Single());
            Assert.Equal("DENY", headers.GetValues("X-Frame-Options").Single());
            Assert.Equal("no-referrer", headers.GetValues("Referrer-Policy").Single());
            Assert.Contains("default-src 'none'", headers.GetValues("Content-Security-Policy").Single());
            Assert.True(headers.CacheControl!.NoStore);
        }
    }

    [Fact]
    public async Task Extreme_page_numbers_do_not_overflow_the_offset()
    {
        var (client, _) = await factory.RegisterAsync();
        await client.PostJsonAsync("/api/v1/tasks", new { title = "Only one" });
        var response = await client.GetAsync($"/api/v1/tasks?page={int.MaxValue}&pageSize=200");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal(0, (await response.ReadDataAsync()).GetArrayLength());
    }

    [Theory]
    [InlineData("text/html")]
    [InlineData("not a mime type")]
    public async Task Downloads_never_use_a_content_type_outside_the_allow_list(string contentType)
    {
        var (client, _) = await factory.RegisterAsync();
        var doc = await (await client.PostJsonAsync("/api/v1/documents", new { title = "Doc", category = "resume", fileName = "a.pdf" })).ReadDataAsync();
        var id = doc.GetProperty("id").GetGuid();
        var part = new ByteArrayContent(Encoding.UTF8.GetBytes("<script>alert(1)</script>"));
        part.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
        var meta = await (await client.PutAsync($"/api/v1/documents/{id}/content", new MultipartFormDataContent { { part, "file", "a.pdf" } })).ReadDataAsync();
        var edit = await client.PutJsonAsync($"/api/v1/documents/{id}", new { title = "Doc", category = "resume", fileName = "a.pdf", contentType, version = meta.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.OK, edit.StatusCode);

        var download = await client.GetAsync($"/api/v1/documents/{id}/content");
        Assert.Equal(HttpStatusCode.OK, download.StatusCode);
        Assert.Equal("application/octet-stream", download.Content.Headers.ContentType!.MediaType);
        Assert.Equal("attachment", download.Content.Headers.ContentDisposition!.DispositionType);
    }

    [Theory]
    [InlineData("64:ff9b::a9fe:a9fe")] // NAT64 form of 169.254.169.254
    [InlineData("2002:7f00:1::")] // 6to4 form of 127.0.0.1
    [InlineData("::127.0.0.1")]
    [InlineData("2001:0:7f00:1::")] // Teredo
    public void Monitoring_refuses_ipv6_forms_of_private_ipv4_addresses(string ip) =>
        Assert.False(Core360.Domain.Common.NetworkGuard.IsPublic(IPAddress.Parse(ip)));
}
