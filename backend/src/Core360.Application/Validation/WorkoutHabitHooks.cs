using System.Text.Json;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class WorkoutHabitSessionHook : IEntityWriteHook<WorkoutSession>
{
    public async Task OnWritingAsync(WorkoutSession e, WorkoutSession? previous, WriteContext ctx, CancellationToken ct)
    {
        var user = await ctx.Db.Users.AsNoTracking().FirstAsync(u => u.Id == ctx.UserId, ct);
        var day = DateOnly.FromDateTime(TimeZoneHelper.UtcToLocal(e.StartedAtUtc, TimeZoneHelper.Resolve(user.TimeZone)));
        var minutes = (decimal)(e.EndedAtUtc - e.StartedAtUtc).TotalSeconds / 60;
        var keys = new HashSet<string> { $"session:{e.Id}", $"health:{FitnessIds.SessionLog(e.Id)}" };
        if (e.HealthRecordId is { } health) keys.Add($"health:{health}");
        if (previous?.HealthRecordId is { } old) keys.Add($"health:{old}");
        await WorkoutHabitSync.Apply(ctx, keys, $"session:{e.Id}", day, minutes,
            !e.IsDeleted && e.Status == WorkoutSessionStatus.Completed,
            $"Auto: {e.RoutineName} · {(int)minutes} min", ct);
    }
}

public sealed class WorkoutHabitHealthHook : IEntityWriteHook<HealthRecord>
{
    public async Task OnWritingAsync(HealthRecord e, HealthRecord? previous, WriteContext ctx, CancellationToken ct)
    {
        // Session mirrors never count independently, even after their session was deleted.
        var sessions = await ctx.Db.Set<WorkoutSession>().IgnoreQueryFilters().AsNoTracking().Where(s => s.UserId == ctx.UserId).ToListAsync(ct);
        if (sessions.Any(s => s.HealthRecordId == e.Id || FitnessIds.SessionLog(s.Id) == e.Id)) return;
        if (e.Metric != HealthMetric.Workout && previous?.Metric != HealthMetric.Workout) return;
        await WorkoutHabitSync.Apply(ctx, [$"health:{e.Id}"], $"health:{e.Id}", e.Date, e.Value,
            !e.IsDeleted && e.Metric == HealthMetric.Workout && e.Source == HealthRecordSource.Manual && e.Unit == "min",
            $"Auto: Workout · {(int)Math.Min(e.Value, 1000000)} min", ct);
    }
}

internal static class WorkoutHabitSync
{
    public static async Task Apply(WriteContext ctx, IReadOnlyCollection<string> removeKeys, string key, DateOnly day,
        decimal minutes, bool completed, string note, CancellationToken ct)
    {
        var habits = await ctx.Db.Set<Habit>().AsNoTracking().Where(h => h.UserId == ctx.UserId).ToListAsync(ct);
        var logs = await ctx.Db.Set<HabitLog>().IgnoreQueryFilters().Where(l => l.UserId == ctx.UserId).ToListAsync(ct);
        foreach (var habit in habits)
        {
            var eligible = completed && WorkoutHabitRules.Eligible(habit, day, minutes);
            var targets = logs.Where(l => l.HabitId == habit.Id && (l.Date == day || l.AutoWorkoutSources != null)).ToList();
            if (eligible && !targets.Any(l => l.Date == day))
                targets.Add(new HabitLog { Id = WorkoutHabitRules.LogId(habit.Id, day), HabitId = habit.Id, Date = day, Count = 0, AutoWorkoutSources = "{}" });
            foreach (var log in targets)
            {
                if (log.IsDeleted || log.AutoWorkoutSources is null) continue;
                var sources = JsonSerializer.Deserialize<SortedDictionary<string, string>>(log.AutoWorkoutSources)!;
                foreach (var remove in removeKeys) sources.Remove(remove);
                if (eligible && log.Date == day) sources[key] = note;
                var json = JsonSerializer.Serialize(sources);
                var count = Math.Min(habit.TargetCount, sources.Count);
                var description = sources.Values.FirstOrDefault() ?? "";
                if (description.Length > 500) description = description[..500];
                if (log.AutoWorkoutSources == json && log.Count == count && log.Note == description) continue;
                log.AutoWorkoutSources = json;
                log.Count = count;
                log.Note = description;
                if (!logs.Contains(log)) ctx.SideEffects.Add(log);
                else
                {
                    log.Version++;
                    log.UpdatedAtUtc = ctx.NowUtc;
                    ctx.Db.SyncChanges.Add(new SyncChange { UserId = ctx.UserId, EntityType = nameof(HabitLog), EntityId = log.Id, Version = log.Version, ChangedAtUtc = ctx.NowUtc });
                }
            }
        }
    }
}
