using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class ApiWorkspaceTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Collections_requests_and_environments_keep_secrets_out_of_the_server()
    {
        var (c, _) = await factory.RegisterAsync();
        var col = await (await c.PostJsonAsync("/api/v1/api-collections", new { name = "Cinebook API", authType = "bearer", authValue = "{{token}}" })).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-collections", new { name = "Leaky", authType = "bearer", authValue = "eyJhbGciOi.real.token" })).StatusCode);

        var reqRes = await c.PostJsonAsync("/api/v1/api-requests", new
        {
            collectionId = Id(col), name = "List shows", method = "get", endpoint = "{{baseUrl}}/shows", headers = "Accept: application/json", queryParams = "page=1",
        });
        Assert.True(reqRes.StatusCode == HttpStatusCode.Created, await reqRes.Content.ReadAsStringAsync());
        var req = await reqRes.ReadDataAsync();
        Assert.Equal("GET", req.GetProperty("method").GetString()); // normalised
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-requests", new { collectionId = Id(col), name = "Bad", method = "FETCH", endpoint = "https://x" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-requests", new { collectionId = Id(col), name = "Bad", endpoint = "ftp://x" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-requests", new { collectionId = Id(col), name = "Bad", endpoint = "https://x", bodyType = "xml" })).StatusCode);

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/api-environments", new
        {
            collectionId = Id(col), name = "Staging", kind = "staging", variables = "baseUrl=https://staging.example.com\ntoken=", secretNames = "token",
        })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/api-environments", new
        {
            collectionId = Id(col), name = "Prod", kind = "production", variables = "baseUrl=https://example.com\ntoken=abc123", secretNames = "token",
        })).StatusCode);

        var (stranger, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/api-requests/{Id(req)}")).StatusCode);
    }
}
