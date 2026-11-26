using System.Text.Json;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Intelligence;

// Weight-gain program rules. They explain their data and propose nothing automatically: routine and calorie changes are
// approved and applied on the device (core/domain/fitness_insights.dart), which uses the same maths (FitnessServices.cs).

internal static class FitnessData
{
    public sealed record StepResult(Guid StepId, IReadOnlyList<int> Reps, bool Skipped);

    public static List<StepResult> Parse(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            var list = new List<StepResult>();
            foreach (var e in doc.RootElement.EnumerateArray())
            {
                if (!e.TryGetProperty("stepId", out var id) || !Guid.TryParse(id.GetString(), out var stepId))
                {
                    continue;
                }

                var reps = e.TryGetProperty("reps", out var r) && r.ValueKind == JsonValueKind.Array ? r.EnumerateArray().Select(x => x.GetInt32()).ToList() : [];
                list.Add(new StepResult(stepId, reps, e.TryGetProperty("skipped", out var s) && s.ValueKind == JsonValueKind.True));
            }

            return list;
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException or FormatException)
        {
            return [];
        }
    }

    public static string Reps(IReadOnlyList<int> reps) => string.Join("/", reps);
}

/// <summary>Double progression: top of the rep range on every set in two sessions in a row → next rung (approval on the device).</summary>
public sealed class ProgressionRule : IInsightRule
{
    public string Key => "life.fitness_progression";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var from = ctx.NowUtc.AddDays(-42);
        var sessions = await ctx.Db.Set<WorkoutSession>().AsNoTracking()
            .Where(s => !s.IsDeleted && s.WorkoutRoutineId != null && s.StartedAtUtc > from && s.Status != WorkoutSessionStatus.Abandoned)
            .OrderByDescending(s => s.StartedAtUtc).ToListAsync(ct);
        if (sessions.Count < 2)
        {
            return [];
        }

        var routineIds = sessions.Select(s => s.WorkoutRoutineId!.Value).Distinct().ToList();
        var steps = await ctx.Db.Set<RoutineStep>().AsNoTracking().Where(s => routineIds.Contains(s.WorkoutRoutineId) && !s.IsDeleted).ToListAsync(ct);
        var exerciseIds = steps.Select(s => s.ExerciseId).ToList();
        var exercises = await ctx.Db.Set<ExerciseDefinition>().AsNoTracking().Where(x => exerciseIds.Contains(x.Id)).ToDictionaryAsync(x => x.Id, ct);
        var parsed = sessions.Select(s => (s, results: FitnessData.Parse(s.Results))).ToList();
        var list = new List<InsightCandidate>();
        foreach (var step in steps.Where(s => s.RepMax is not null))
        {
            var history = parsed.Where(p => p.s.WorkoutRoutineId == step.WorkoutRoutineId)
                .Select(p => (p.s, r: p.results.FirstOrDefault(r => r.StepId == step.Id)))
                .Where(p => p.r is { Skipped: false }).Take(2).ToList();
            if (!Progression.ShouldProgress(history.Select(h => h.r!.Reps).ToList(), step.Sets, step.RepMax))
            {
                continue;
            }

            var exercise = exercises.GetValueOrDefault(step.ExerciseId);
            var rung = Progression.Next(step.Sets, step.SlowTempo, exercise?.HarderVariationId is not null);
            if (rung == ProgressionRung.None)
            {
                continue;
            }

            var why = string.Join(" and ", history.Select(h => $"{FitnessData.Reps(h.r!.Reps)} on {TimeZoneHelper.LocalDate(h.s.StartedAtUtc, ctx.Zone):d MMM}"));
            var next = rung switch { ProgressionRung.AddSet => $"add a set ({step.Sets + 1} sets)", ProgressionRung.SlowTempo => "slow the tempo (3 s down, 1 s pause)", _ => "move to the harder variation" };
            list.Add(new InsightCandidate($"{step.Id}:{rung}:{history[0].s.Id}", "life", $"Ready to progress: {exercise?.Name ?? "exercise"}",
                $"You hit the top of the range ({step.RepMax}) on every set: {why}. Next: {next}. Approve it in the app – nothing changes until you do.",
                InsightSeverity.Suggestion, nameof(RoutineStep), step.Id));
        }

        return list;
    }
}

/// <summary>Weekly weight-gain rate from 7-day moving averages: too slow twice → +150 kcal, too fast → −100 kcal, too few weigh-ins → weigh in.</summary>
public sealed class GainRateRule : IInsightRule
{
    public string Key => "life.gain_rate";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var profile = await ctx.Db.Set<PlanningProfile>().AsNoTracking().FirstOrDefaultAsync(p => !p.IsDeleted, ct);
        if (profile?.Sex is null || profile.HeightCm is null)
        {
            return [];
        }

        var from = ctx.Today.AddDays(-27);
        var readings = (await ctx.Db.Set<HealthRecord>().AsNoTracking().Where(r => !r.IsDeleted && r.Metric == HealthMetric.Weight && r.Date >= from).ToListAsync(ct))
            .GroupBy(r => r.Date).Select(g => (g.Key, g.OrderByDescending(r => r.UpdatedAtUtc).First().Value)).ToList();
        var check = GainFeedback.Evaluate(readings, ctx.Today, profile.GainRateMinGramsPerWeek / 1000m, profile.GainRateMaxGramsPerWeek / 1000m);
        var week = ShiftWork.Week(ctx.Today);
        return check.Advice switch
        {
            GainAdvice.WeighIn => [new InsightCandidate($"weighin:{week}", "life", "Weigh in to check your gain rate",
                $"{check.WeighIns14} weigh-in(s) in the last 14 days – at least {GainFeedback.MinWeighIns} are needed. No calorie change is suggested.", InsightSeverity.Info)],
            GainAdvice.IncreaseKcal => [new InsightCandidate($"gain-slow:{week}", "life", "Gaining slower than planned: +150 kcal",
                $"7-day average {check.MovingAverage:0.00} kg; rate {check.RatePerWeek:0.00} kg/week now and {check.PreviousRatePerWeek:0.00} last week, below {profile.GainRateMinGramsPerWeek / 1000m:0.00}. Approve +150 kcal in the app.",
                InsightSeverity.Suggestion)],
            GainAdvice.DecreaseKcal => [new InsightCandidate($"gain-fast:{week}", "life", "Gaining faster than planned: −100 kcal",
                $"7-day average {check.MovingAverage:0.00} kg; rate {check.RatePerWeek:0.00} kg/week, above {profile.GainRateMaxGramsPerWeek / 1000m:0.00}. Approve −100 kcal in the app.",
                InsightSeverity.Suggestion)],
            _ => [],
        };
    }
}

public sealed class DeloadRule : IInsightRule
{
    public string Key => "life.deload";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var profile = await ctx.Db.Set<PlanningProfile>().AsNoTracking().FirstOrDefaultAsync(p => !p.IsDeleted, ct);
        if (profile?.DeloadUntil is { } until && until >= ctx.Today)
        {
            return [];
        }

        var sessions = await ctx.Db.Set<WorkoutSession>().AsNoTracking()
            .Where(s => !s.IsDeleted && s.Status != WorkoutSessionStatus.Abandoned).Select(s => new { s.Date, s.Rpe }).ToListAsync(ct);
        var reason = Progression.DeloadReason(sessions.Select(s => (s.Date, s.Rpe)), ctx.Today, profile?.DeloadUntil);
        return reason is null ? [] : [new InsightCandidate($"deload:{ShiftWork.Week(ctx.Today)}", "life", "Time for a deload week",
            $"{reason}. A deload week (one fewer set per exercise) helps recovery. Approve it in the app.", InsightSeverity.Suggestion)];
    }
}
