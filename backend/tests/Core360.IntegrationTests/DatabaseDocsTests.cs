using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class DatabaseDocsTests(ApiFactory factory)
{
    private static string Id(JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task Schema_docs_queries_and_change_records_without_credentials()
    {
        var (c, _) = await factory.RegisterAsync();
        var db = Id(await (await c.PostJsonAsync("/api/v1/databases", new { name = "cinebook", engine = "postgreSql", engineVersion = "17", environmentKind = "production", host = "db.internal:5432" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/databases", new { name = "leaky", engine = "mySql", host = "admin:hunter2@db.example.com" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/databases", new { name = "leaky", engine = "sqlServer", host = "Server=x;Password=y" })).StatusCode);

        var users = Id(await (await c.PostJsonAsync("/api/v1/db-tables", new { databaseId = db, schemaName = "public", name = "users" })).ReadDataAsync());
        var shows = Id(await (await c.PostJsonAsync("/api/v1/db-tables", new { databaseId = db, name = "bookings" })).ReadDataAsync());
        var pk = await (await c.PostJsonAsync("/api/v1/db-columns", new { tableId = users, name = "id", dataType = "uuid", isPrimaryKey = true, isNullable = true })).ReadDataAsync();
        Assert.False(pk.GetProperty("isNullable").GetBoolean()); // primary keys are not nullable
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/db-columns", new { tableId = shows, name = "user_id", dataType = "uuid", referencesTableId = users, referencesColumn = "id" })).StatusCode);

        var other = Id(await (await c.PostJsonAsync("/api/v1/databases", new { name = "analytics", engine = "sqlite" })).ReadDataAsync());
        var foreign = Id(await (await c.PostJsonAsync("/api/v1/db-tables", new { databaseId = other, name = "events" })).ReadDataAsync());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/db-columns", new { tableId = shows, name = "event_id", dataType = "int", referencesTableId = foreign })).StatusCode);

        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/saved-queries", new { title = "Active users", databaseId = db, kind = "query", sql = "SELECT * FROM users WHERE active;" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/saved-queries", new { title = "Empty", sql = " " })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/db-change-records", new { databaseId = db, kind = "backup", name = "Nightly", occurredAtUtc = DateTime.UtcNow, location = "s3://backups/cinebook", sizeBytes = 1048576 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/db-change-records", new { databaseId = db, kind = "backup", name = "Bad", occurredAtUtc = DateTime.UtcNow, location = "ftp://u:p@host/x" })).StatusCode);

        var search = await (await c.GetAsync("/api/v1/search?q=active")).ReadDataAsync();
        Assert.Contains(search.EnumerateArray(), r => r.GetProperty("entityType").GetString() == "SavedQuery");
    }
}
