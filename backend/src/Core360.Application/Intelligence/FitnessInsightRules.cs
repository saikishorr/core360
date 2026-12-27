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
        var check = FitnessFeedback.Evaluate(readings, ctx.Today, profile.FitnessGoal ?? FitnessGoal.Gain, profile.GainRateMinGramsPerWeek / 1000m, profile.GainRateMaxGramsPerWeek / 1000m);
        var week = ShiftWork.Week(ctx.Today);
        if (check.Advice == GainAdvice.WeighIn)
            return [new InsightCandidate($"weighin:{week}", "life", "Weigh in to check your trend", $"{check.WeighIns14} weigh-ins in 14 days; at least 4 needed.", InsightSeverity.Info)];
        return check.KcalChange == 0 ? [] : [new InsightCandidate($"fitness:{profile.FitnessGoal}:{week}", "life", $"Weight trend: {check.KcalChange:+0;-0} kcal",
            $"Rate {check.RatePerWeek:0.00} kg/week. Approve this change in the app; loss targets never fall below BMR.", InsightSeverity.Suggestion)];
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

/// <summary>Average logged calories or protein more than 10 % below target over the last 7 finished days (gain goal, at least 3 logged days).</summary>
public sealed partial class GainIntakeRule : IInsightRule
{
    public string Key => "life.gain_intake";

    [System.Text.RegularExpressions.GeneratedRegex(@"([\d.]+) g protein")]
    private static partial System.Text.RegularExpressions.Regex ProteinNote();

    /// <summary>Meal logs carry protein in their notes ("… · 12.6 g protein (estimate)").</summary>
    public static decimal Protein(string? notes) =>
        ProteinNote().Match(notes ?? string.Empty) is { Success: true } m
        && decimal.TryParse(m.Groups[1].Value, System.Globalization.NumberStyles.AllowDecimalPoint, System.Globalization.CultureInfo.InvariantCulture, out var g) ? g : 0m;

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var profile = await ctx.Db.Set<PlanningProfile>().AsNoTracking().FirstOrDefaultAsync(p => !p.IsDeleted, ct);
        if (profile is not { Sex: { } sex, HeightCm: { } height, BirthYear: { } born } || profile.FitnessGoal == FitnessGoal.Lose)
        {
            return [];
        }

        var weight = await ctx.Db.Set<HealthRecord>().AsNoTracking().Where(r => !r.IsDeleted && r.Metric == HealthMetric.Weight && r.Date <= ctx.Today)
            .OrderByDescending(r => r.Date).ThenByDescending(r => r.UpdatedAtUtc).Select(r => (decimal?)r.Value).FirstOrDefaultAsync(ct);
        if (weight is null)
        {
            return [];
        }

        var from = ctx.Today.AddDays(-7);
        var meals = await ctx.Db.Set<HealthRecord>().AsNoTracking().Where(r => !r.IsDeleted && r.Metric == HealthMetric.Meal && r.Date >= from && r.Date < ctx.Today).ToListAsync(ct);
        var days = meals.GroupBy(r => r.Date).Select(g => (g.Sum(r => r.Value), g.Sum(r => Protein(r.Notes)))).ToList();
        var target = DietMath.Compute(sex, weight.Value, height, ctx.Today.Year - born, profile.ActivityLevel ?? ActivityLevel.Moderate, profile.CalorieSurplusKcal, profile.CalorieAdjustmentKcal, profile.ProteinPerKg, profile.FatPercent);
        if (GainPlanMath.Intake(days, target.TargetKcal, target.ProteinG) is not { } check)
        {
            return [];
        }

        var week = ShiftWork.Week(ctx.Today);
        var list = new List<InsightCandidate>();
        if (check.LowKcal)
        {
            list.Add(new InsightCandidate($"intake-kcal:{week}", "life", $"Eating about {target.TargetKcal - check.AvgKcal} kcal a day below target",
                $"Average ≈ {check.AvgKcal} of {target.TargetKcal} kcal over {check.Days} logged days (estimates). Milk, bananas, peanuts and extra roti or rice are affordable ways to add energy.", InsightSeverity.Warning));
        }

        if (check.LowProtein)
        {
            list.Add(new InsightCandidate($"intake-protein:{week}", "life", $"Protein is about {target.ProteinG - check.AvgProteinG} g a day short",
                $"Average ≈ {check.AvgProteinG} of {target.ProteinG} g over {check.Days} logged days (estimates). Soya chunks, dal, eggs and curd are budget options.", InsightSeverity.Suggestion));
        }

        return list;
    }
}

/// <summary>Fewer than 75 % of the planned strength sessions done in the last 14 finished days (optional sessions excluded).</summary>
public sealed class TrainingConsistencyRule : IInsightRule
{
    public string Key => "life.training_consistency";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var profile = await ctx.Db.Set<PlanningProfile>().AsNoTracking().FirstOrDefaultAsync(p => !p.IsDeleted, ct);
        if (profile is null || profile.FitnessGoal == FitnessGoal.Lose)
        {
            return [];
        }

        var from = ctx.Today.AddDays(-14);
        var planned = await ctx.Db.Set<CalendarEvent>().AsNoTracking().CountAsync(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Workout && e.LinkedEntityType == nameof(WorkoutRoutine)
            && e.RoutineDate >= from && e.RoutineDate < ctx.Today && !e.Title.EndsWith("(optional)"), ct);
        var done = await ctx.Db.Set<WorkoutSession>().AsNoTracking().Where(w => !w.IsDeleted && w.Status != WorkoutSessionStatus.Abandoned && w.Date >= from && w.Date < ctx.Today)
            .CountAsync(w => !ctx.Db.Set<WorkoutRoutine>().Any(r => r.Id == w.WorkoutRoutineId && r.Goal == WorkoutGoal.Conditioning), ct);
        return GainPlanMath.IsInconsistent(planned, done)
            ? [new InsightCandidate($"consistency:{ShiftWork.Week(ctx.Today)}", "life", $"Workouts are irregular: {done} of {planned} done",
                "In the last 14 days. Move sessions to days that suit your shifts, or plan fewer and complete them.", InsightSeverity.Suggestion)]
            : [];
    }
}
