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
        var duplicate = await ctx.Db.Set<PlanningProfile>().AsNoTracking().AnyAsync(x => x.Id != e.Id && !x.IsDeleted, ct);
        ctx.Errors.When(duplicate && !e.IsDeleted, "id", "A planning profile already exists – update it instead.");
    }
}
