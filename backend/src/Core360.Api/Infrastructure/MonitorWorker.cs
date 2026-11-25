using Core360.Application.Monitoring;

namespace Core360.Api.Infrastructure;

/// <summary>
/// Runs due monitoring checks once a minute (at most <c>Monitoring:MaxChecksPerRun</c>, default 50). Disabled with
/// <c>Monitoring:Enabled=false</c> (and always in the Testing environment).
/// </summary>
public sealed class MonitorWorker(IServiceScopeFactory scopes, IConfiguration config, ILogger<MonitorWorker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var max = config.GetValue("Monitoring:MaxChecksPerRun", 50);
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(config.GetValue("Monitoring:TickSeconds", 60)));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                using var scope = scopes.CreateScope();
                var checkedCount = await scope.ServiceProvider.GetRequiredService<MonitorService>().RunDueChecksAsync(max, stoppingToken);
                if (checkedCount > 0) log.LogInformation("Monitoring: {Count} endpoint(s) checked", checkedCount);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                // Never log URLs or responses – only the failure type.
                log.LogWarning("Monitoring run failed: {Error}", ex.GetType().Name);
            }
        }
    }
}
