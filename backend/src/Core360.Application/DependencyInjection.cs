using Core360.Application.Account;
using Core360.Application.Auth;
using Core360.Application.Common;
using Core360.Application.Dashboard;
using Core360.Application.DevDesk;
using Core360.Application.Documents;
using Core360.Application.Entities;
using Core360.Application.Finance;
using Core360.Application.Intelligence;
using Core360.Application.Invest;
using Core360.Application.Monitoring;
using Core360.Application.Revision;
using Core360.Application.Search;
using Core360.Application.Sync;
using Core360.Application.Validation;
using Core360.Domain.Identity;
using Microsoft.AspNetCore.Identity;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddApplication(this IServiceCollection services)
    {
        services.AddSingleton<IClock, SystemClock>();
        services.AddScoped<IPasswordHasher<User>, PasswordHasher<User>>();
        services.Configure<PasswordHasherOptions>(o => o.IterationCount = 220_000); // OWASP 2026 for PBKDF2-HMAC-SHA512; older hashes are replaced at the next sign-in
        services.AddScoped<IAuditLogger, AuditLogger>();
        services.AddScoped<AuthService>();
        services.AddScoped<AccountService>();
        services.AddScoped<EntityWriteService>();
        services.AddScoped<EntityQueryService>();
        services.AddScoped<SyncService>();
        services.AddScoped<FinanceService>();
        services.AddScoped<DashboardService>();
        services.AddScoped<ShiftWorkService>();
        services.AddScoped<RevisionService>();
        services.AddScoped<DevDeskService>();
        services.AddScoped<MonitorService>();
        services.AddSingleton<IEndpointProbe, HttpEndpointProbe>();
        services.AddScoped<SearchService>();
        services.AddScoped<IntelligenceEngine>();
        services.AddScoped<DocumentService>();

        // Invest360: market data sources (only documented, authorised ones; unconfigured sources are listed as such).
        services.AddScoped<InvestService>();
        services.AddScoped<NavSyncService>();
        services.AddSingleton<IAmfiFeed>(new HttpAmfiFeed());
        services.AddSingleton<AmfiNavProvider>();
        services.AddSingleton<IMarketDataProvider, ManualPriceProvider>();
        services.AddSingleton<IMarketDataProvider>(sp => sp.GetRequiredService<AmfiNavProvider>());

        // Register every validator and hook implementation in this assembly against each interface it implements.
        var openTypes = new[] { typeof(IEntityValidator<>), typeof(IEntityWriteHook<>), typeof(IInsightRule) };
        foreach (var type in typeof(DependencyInjection).Assembly.GetTypes().Where(t => t is { IsClass: true, IsAbstract: false }))
        {
            foreach (var iface in type.GetInterfaces())
            {
                var match = iface.IsGenericType ? openTypes.Contains(iface.GetGenericTypeDefinition()) : openTypes.Contains(iface);
                if (match)
                {
                    services.AddScoped(iface, type);
                }
            }
        }

        return services;
    }
}
