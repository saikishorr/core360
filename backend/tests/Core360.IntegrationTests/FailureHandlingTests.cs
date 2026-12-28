using System.Data.Common;
using Core360.Api.Infrastructure;
using Core360.Application.Common;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging.Abstractions;

namespace Core360.IntegrationTests;

public sealed class FailureHandlingTests
{
    private sealed class FakeDbException(string? state) : DbException("db")
    {
        public override string? SqlState => state;
    }

    private sealed class ProductionEnvironment : IHostEnvironment
    {
        public string EnvironmentName { get; set; } = "Production";

        public string ApplicationName { get; set; } = "test";

        public string ContentRootPath { get; set; } = ".";

        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }

    [Theory]
    [InlineData("40P01", true)] // deadlock
    [InlineData("57014", true)] // cancelled or timed out
    [InlineData("53300", true)] // too many connections
    [InlineData("25006", true)] // read-only after a failover
    [InlineData("42703", true)] // missing column: migration not applied yet
    [InlineData("23505", false)] // unique violation
    [InlineData("23503", false)] // foreign key violation
    [InlineData("22001", false)] // value too long
    [InlineData(null, false)] // SQLite reports no state
    public void Only_failures_of_the_database_itself_are_temporary(string? state, bool temporary) =>
        Assert.Equal(temporary, DatabaseFailure.IsTemporary(new DbUpdateException("save", new FakeDbException(state))));

    [Fact]
    public async Task Failures_reach_the_client_with_a_status_it_can_act_on()
    {
        async Task<int> StatusFor(Exception ex)
        {
            var context = new DefaultHttpContext();
            await new ExceptionHandlingMiddleware(_ => throw ex, NullLogger<ExceptionHandlingMiddleware>.Instance, new ProductionEnvironment()).InvokeAsync(context);
            return context.Response.StatusCode;
        }

        Assert.Equal(413, await StatusFor(new BadHttpRequestException("Request body too large.", 413)));
        Assert.Equal(400, await StatusFor(new BadHttpRequestException("Bad chunk.")));
        Assert.Equal(503, await StatusFor(new DbUpdateException("save", new FakeDbException("57014"))));
        Assert.Equal(500, await StatusFor(new InvalidOperationException("bug")));
    }
}
