using Core360.Application.Entities;
using Core360.Domain.CareerOS;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

internal static class Score
{
    public static bool OutOfFive(int? v) => v is < 1 or > 5;
}

public sealed class DecisionEntryValidator : IEntityValidator<DecisionEntry>
{
    public Task ValidateAsync(DecisionEntry e, DecisionEntry? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Choice), nameof(e.Choice), "Write down what you decided.");
        ctx.Errors.When(Score.OutOfFive(e.Confidence), nameof(e.Confidence), "Confidence is 1 to 5.");
        ctx.Errors.When(Score.OutOfFive(e.OutcomeRating), nameof(e.OutcomeRating), "The outcome rating is 1 to 5.");
        ctx.Errors.When(e.ReviewOn < e.DecidedOn, nameof(e.ReviewOn), "The review cannot be before the decision.");
        return Task.CompletedTask;
    }
}

public sealed class PeriodReviewValidator : IEntityValidator<PeriodReview>
{
    public async Task ValidateAsync(PeriodReview e, PeriodReview? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EndDate < e.StartDate, nameof(e.EndDate), "The period ends before it starts.");
        ctx.Errors.When(Score.OutOfFive(e.Rating), nameof(e.Rating), "The rating is 1 to 5.");
        ctx.Errors.When(await ctx.Db.Set<PeriodReview>().AsNoTracking().AnyAsync(r => r.Id != e.Id && !r.IsDeleted && r.Kind == e.Kind && r.StartDate == e.StartDate, ct),
            nameof(e.StartDate), "This period already has a review.");
    }
}

public sealed class LibraryItemValidator : IEntityValidator<LibraryItem>
{
    public Task ValidateAsync(LibraryItem e, LibraryItem? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.TotalUnits is < 1, nameof(e.TotalUnits), "The total must be at least 1.");
        ctx.Errors.When(e.CurrentUnit is < 0 || e.CurrentUnit > e.TotalUnits, nameof(e.CurrentUnit), "Progress must be between 0 and the total.");
        ctx.Errors.When(Score.OutOfFive(e.Rating), nameof(e.Rating), "The rating is 1 to 5.");
        ctx.Errors.When(e.FinishedOn < e.StartedOn, nameof(e.FinishedOn), "Finished before it was started.");
        return Task.CompletedTask;
    }
}

public sealed class RecordLinkValidator : IEntityValidator<RecordLink>
{
    public async Task ValidateAsync(RecordLink e, RecordLink? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(EntityRegistry.FindByEntityType(e.FromType ?? string.Empty) is null, nameof(e.FromType), "Unknown record type.");
        ctx.Errors.When(EntityRegistry.FindByEntityType(e.ToType ?? string.Empty) is null, nameof(e.ToType), "Unknown record type.");
        ctx.Errors.When(e.FromId == Guid.Empty, nameof(e.FromId), "Choose the first record.");
        ctx.Errors.When(e.ToId == Guid.Empty || e.ToId == e.FromId, nameof(e.ToId), "Choose another record to link.");
        ctx.Errors.When(await ctx.Db.Set<RecordLink>().AsNoTracking().AnyAsync(l => l.Id != e.Id && !l.IsDeleted
            && ((l.FromId == e.FromId && l.ToId == e.ToId) || (l.FromId == e.ToId && l.ToId == e.FromId)), ct), nameof(e.ToId), "These records are already linked.");
    }
}

public sealed class LearningTopicValidator : IEntityValidator<LearningTopic>
{
    public Task ValidateAsync(LearningTopic e, LearningTopic? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AssessmentScore is < 0 or > 100, nameof(e.AssessmentScore), "The score is 0 to 100.");
        return Task.CompletedTask;
    }
}

public sealed class LearningEntryValidator : IEntityValidator<LearningEntry>
{
    public Task ValidateAsync(LearningEntry e, LearningEntry? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Topic), nameof(e.Topic), "Name what you learned.");
        ctx.Errors.When(Score.OutOfFive(e.SelfAssessment), nameof(e.SelfAssessment), "The self-assessment is 1 to 5.");
        return Task.CompletedTask;
    }
}

public sealed class AssetItemValidator : IEntityValidator<AssetItem>
{
    public Task ValidateAsync(AssetItem e, AssetItem? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ValueMinor < 0, nameof(e.ValueMinor), "Enter a value of zero or more. Use the liability kind for money you owe.");
        ctx.Errors.When(e.PurchaseCostMinor is < 0, nameof(e.PurchaseCostMinor), "Cost cannot be negative.");
        return Task.CompletedTask;
    }
}

public sealed class SalaryAllocationValidator : IEntityValidator<SalaryAllocation>
{
    public async Task ValidateAsync(SalaryAllocation e, SalaryAllocation? previous, WriteContext ctx, CancellationToken ct)
    {
        long[] parts = [e.CommitmentsMinor, e.EssentialsMinor, e.EmergencyMinor, e.GoalsMinor, e.InvestmentsMinor, e.FlexibleMinor];
        ctx.Errors.When(e.SalaryMinor <= 0, nameof(e.SalaryMinor), "The salary must be greater than zero.");
        ctx.Errors.When(parts.Any(p => p < 0), nameof(e.FlexibleMinor), "A part of the plan cannot be negative.");
        ctx.Errors.When(!parts.Any(p => p < 0) && parts.Aggregate(0m, (a, p) => a + p) != e.SalaryMinor, nameof(e.SalaryMinor), "The parts must add up to the salary.");
        ctx.Errors.When(e.Month.Day != 1, nameof(e.Month), "The month must be its first day.");
        ctx.Errors.When(await ctx.Db.Set<SalaryAllocation>().AsNoTracking().AnyAsync(a => a.Id != e.Id && !a.IsDeleted && a.Month == e.Month, ct),
            nameof(e.Month), "This month already has a salary plan.");
    }
}

public sealed class ArchitectureDiagramValidator : IEntityValidator<ArchitectureDiagram>
{
    public Task ValidateAsync(ArchitectureDiagram e, ArchitectureDiagram? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.DiagramText), nameof(e.DiagramText), "Describe at least one component.");
        string?[] texts = [e.DiagramText, e.Notes];
        ctx.Errors.When(texts.Any(t => DbChecks.HasCredentials(t) || DbChecks.HasPrivateKey(t)), nameof(e.DiagramText), "Remove passwords and keys – keep them in a password manager.");
        return Task.CompletedTask;
    }
}

public sealed class ServiceIncidentValidator : IEntityValidator<ServiceIncident>
{
    public Task ValidateAsync(ServiceIncident e, ServiceIncident? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ResolvedAtUtc < e.StartedAtUtc, nameof(e.ResolvedAtUtc), "Resolved before it started.");
        ctx.Errors.When(e.Status == IncidentStatus.Resolved && e.ResolvedAtUtc is null, nameof(e.ResolvedAtUtc), "When was it resolved?");
        string?[] texts = [e.Impact, e.Timeline, e.RootCause, e.Resolution, e.Prevention];
        ctx.Errors.When(texts.Any(t => DbChecks.HasCredentials(t) || DbChecks.HasPrivateKey(t)), nameof(e.Timeline), "Remove passwords and keys – keep them in a password manager.");
        return Task.CompletedTask;
    }
}

public sealed class ClientInteractionValidator : IEntityValidator<ClientInteraction>
{
    public Task ValidateAsync(ClientInteraction e, ClientInteraction? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Summary), nameof(e.Summary), "Summarise the conversation.");
        return Task.CompletedTask;
    }
}
