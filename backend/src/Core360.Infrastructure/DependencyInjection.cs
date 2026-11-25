using Core360.Application.Auth;
using Core360.Application.Common;
using Core360.Application.Documents;
using Core360.Infrastructure.Storage;
using Core360.Infrastructure.Persistence;
using Core360.Infrastructure.Security;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddInfrastructure(this IServiceCollection services, IConfiguration configuration, bool configureDatabase = true)
    {
        var jwt = configuration.GetSection(JwtOptions.Section).Get<JwtOptions>() ?? new JwtOptions();
        jwt.Validate();
        services.AddSingleton(jwt);
        services.AddSingleton(configuration.GetSection("Auth").Get<AuthOptions>() ?? new AuthOptions());
        services.AddScoped<ITokenService, JwtTokenService>();
        services.AddSingleton(configuration.GetSection("Documents").Get<DocumentOptions>() ?? new DocumentOptions());
        var storageRoot = configuration["Storage:Root"];
        services.AddSingleton<IBlobStore>(new FileSystemBlobStore(string.IsNullOrWhiteSpace(storageRoot) ? Path.Combine(AppContext.BaseDirectory, "data", "blobs") : storageRoot));

        if (configureDatabase)
        {
            var connection = configuration.GetConnectionString("Core360")
                ?? throw new InvalidOperationException("ConnectionStrings:Core360 is not configured (set ConnectionStrings__Core360).");
            services.AddDbContext<AppDbContext>(o => o.UseNpgsql(connection, npgsql =>
                npgsql.MigrationsHistoryTable("__ef_migrations_history")));
        }

        services.AddScoped<IAppDbContext>(sp => sp.GetRequiredService<AppDbContext>());
        return services;
    }
}
