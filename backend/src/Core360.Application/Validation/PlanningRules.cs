using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

/// <summary>One live planning profile per user, with plausible ranges.</summary>
public sealed class PlanningProfileValidator : IEntityValidator<PlanningProfile>
{
    public async Task ValidateAsync(PlanningProfile e, PlanningProfile? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.SleepTargetMinutes is < 180 or > 960, nameof(e.SleepTargetMinutes), "Sleep target must be between 3 and 16 hours.");
        ctx.Errors.When(e.CommuteMinutes is < 0 or > 600, nameof(e.CommuteMinutes), "Commute must be between 0 and 10 hours.");
        ctx.Errors.When(e.PaydayDayOfMonth is < 1 or > 31, nameof(e.PaydayDayOfMonth), "Payday must be a day of the month (1–31).");
        var duplicate = await ctx.Db.Set<PlanningProfile>().AsNoTracking().AnyAsync(x => x.Id != e.Id && !x.IsDeleted, ct);
        ctx.Errors.When(duplicate && !e.IsDeleted, "id", "A planning profile already exists – update it instead.");
    }
}

/// <summary>Weekly allocation within one week; linked roadmap/skill/project (plain ids) must be the user's live records.</summary>
public sealed class CommitmentValidator : IEntityValidator<Commitment>
{
    public async Task ValidateAsync(Commitment e, Commitment? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.WeeklyMinutes is < 0 or > 10080, nameof(e.WeeklyMinutes), "Weekly hours must be between 0 and 168.");
        if (e.RoadmapId is { } r)
        {
            ctx.Errors.When(!await ctx.Db.Set<LearningRoadmap>().AnyAsync(x => x.Id == r && !x.IsDeleted, ct), nameof(e.RoadmapId), "Roadmap not found.");
        }

        if (e.SkillId is { } s)
        {
            ctx.Errors.When(!await ctx.Db.Set<Skill>().AnyAsync(x => x.Id == s && !x.IsDeleted, ct), nameof(e.SkillId), "Skill not found.");
        }

        if (e.ProjectId is { } p)
        {
            ctx.Errors.When(!await ctx.Db.Set<Project>().AnyAsync(x => x.Id == p && !x.IsDeleted, ct), nameof(e.ProjectId), "Project not found.");
        }
    }
}

/// <summary>Recharges: the next due date follows from the last recharge and the plan validity (REST; the device does the same in the editor).</summary>
public sealed class RechargeDueHook : IEntityWriteHook<Subscription>
{
    public Task OnWritingAsync(Subscription e, Subscription? previous, WriteContext ctx, CancellationToken ct)
    {
        if (RechargePredictor.Next(e.LastPaidOn, e.ValidityDays) is { } next)
        {
            e.NextRenewalDate = next;
        }

        return Task.CompletedTask;
    }
}
