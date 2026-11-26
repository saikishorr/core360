using Core360.Application.Invest;

namespace Core360.Api.Infrastructure;

/// <summary>
/// Refreshes AMFI NAVs for every user's mutual fund schemes every <c>MarketData:Amfi:RefreshHours</c> (default 6). AMFI publishes once per
/// business day, so this keeps devices current without relying on mobile background execution. Disabled with
/// <c>MarketData:Amfi:Enabled=false</c> (and always in the Testing environment).
/// </summary>
public sealed class NavRefreshWorker(IServiceScopeFactory scopes, IConfiguration config, ILogger<NavRefreshWorker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromHours(Math.Clamp(config.GetValue("MarketData:Amfi:RefreshHours", 6), 1, 48)));
        do
        {
            try
            {
                using var scope = scopes.CreateScope();
                var updated = await scope.ServiceProvider.GetRequiredService<NavSyncService>().RefreshAllAsync(stoppingToken);
                log.LogInformation("NAV refresh: {Count} price point(s) updated", updated);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                log.LogWarning("NAV refresh failed: {Error}", ex.GetType().Name);
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
