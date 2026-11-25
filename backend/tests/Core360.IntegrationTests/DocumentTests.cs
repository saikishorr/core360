using System.Net;
using System.Net.Http.Headers;
using System.Text;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class DocumentTests(ApiFactory factory)
{
    private static MultipartFormDataContent File(string text, string contentType = "application/pdf")
    {
        var part = new ByteArrayContent(Encoding.UTF8.GetBytes(text));
        part.Headers.ContentType = new MediaTypeHeaderValue(contentType);
        return new MultipartFormDataContent { { part, "file", "resume.pdf" } };
    }

    [Fact]
    public async Task Upload_and_download_round_trip_with_hash_and_size()
    {
        var (client, _) = await factory.RegisterAsync();
        var doc = await (await client.PostJsonAsync("/api/v1/documents", new { title = "Resume v3", category = "resume", fileName = "resume.pdf" })).ReadDataAsync();
        var id = doc.GetProperty("id").GetGuid();

        var upload = await client.PutAsync($"/api/v1/documents/{id}/content", File("%PDF-1.7 hello"));
        Assert.Equal(HttpStatusCode.OK, upload.StatusCode);
        var meta = await upload.ReadDataAsync();
        Assert.Equal(14, meta.GetProperty("sizeBytes").GetInt64());
        Assert.Equal(64, meta.GetProperty("sha256").GetString()!.Length);
        Assert.Equal(2, meta.GetProperty("version").GetInt64());

        var download = await client.GetAsync($"/api/v1/documents/{id}/content");
        Assert.Equal("%PDF-1.7 hello", await download.Content.ReadAsStringAsync());
        Assert.Equal("application/pdf", download.Content.Headers.ContentType!.MediaType);
    }

    [Fact]
    public async Task Clients_cannot_set_storage_pointers_or_read_other_users_files()
    {
        var (alice, _) = await factory.RegisterAsync();
        var (bob, _) = await factory.RegisterAsync();
        var doc = await (await alice.PostJsonAsync("/api/v1/documents", new { title = "Offer letter", category = "offerLetter", fileName = "offer.pdf" })).ReadDataAsync();
        var id = doc.GetProperty("id").GetGuid();
        var meta = await (await alice.PutAsync($"/api/v1/documents/{id}/content", File("secret"))).ReadDataAsync();
        var key = meta.GetProperty("storageKey").GetString();

        // Bob tries to point his own record at Alice's blob.
        var bobDoc = await (await bob.PostJsonAsync("/api/v1/documents", new { title = "x", category = "other", fileName = "x.pdf", storageKey = key, sizeBytes = 6 })).ReadDataAsync();
        Assert.Equal(System.Text.Json.JsonValueKind.Null, bobDoc.GetProperty("storageKey").ValueKind);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync($"/api/v1/documents/{bobDoc.GetProperty("id").GetGuid()}/content")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync($"/api/v1/documents/{id}/content")).StatusCode);
    }

    [Fact]
    public async Task Disallowed_types_and_missing_records_are_rejected()
    {
        var (client, _) = await factory.RegisterAsync();
        var doc = await (await client.PostJsonAsync("/api/v1/documents", new { title = "Script", category = "other", fileName = "a.html" })).ReadDataAsync();

        var html = await client.PutAsync($"/api/v1/documents/{doc.GetProperty("id").GetGuid()}/content", File("<script>", "text/html"));
        Assert.Equal(HttpStatusCode.BadRequest, html.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.PutAsync($"/api/v1/documents/{Guid.NewGuid()}/content", File("x"))).StatusCode);
    }
}
