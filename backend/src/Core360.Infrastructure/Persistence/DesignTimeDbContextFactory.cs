using Core360.Application.Common;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace Core360.Infrastructure.Persistence;

/// <summary>Used only by `dotnet ef`. Reads CORE360_DESIGN_CONNECTION or falls back to a local placeholder.</summary>
public sealed class DesignTimeDbContextFactory : IDesignTimeDbContextFactory<AppDbContext>
{
    public AppDbContext CreateDbContext(string[] args)
    {
        var connection = Environment.GetEnvironmentVariable("CORE360_DESIGN_CONNECTION")
            ?? "Host=localhost;Port=5432;Database=core360;Username=core360";
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection, o => o.MigrationsHistoryTable("__ef_migrations_history"))
            .Options;
        return new AppDbContext(options, new NoUser());
    }

    private sealed class NoUser : ICurrentUser
    {
        public Guid? UserId => null;

        public string? IpAddress => null;
    }
}
