using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class ExamValidator : IEntityValidator<Exam>
{
    public Task ValidateAsync(Exam e, Exam? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.MaxScore is <= 0, nameof(e.MaxScore), "Maximum score must be positive.");
        ctx.Errors.When(e.TargetScore is < 0, nameof(e.TargetScore), "Target score cannot be negative.");
        ctx.Errors.When(e.TargetScore is { } t && e.MaxScore is { } m && t > m, nameof(e.TargetScore), "Target score cannot exceed the maximum score.");
        return Task.CompletedTask;
    }
}

/// <summary>Topics stay inside one exam's tree: the parent must be a topic of the same exam and no cycles are allowed.</summary>
public sealed class SyllabusTopicValidator : IEntityValidator<SyllabusTopic>
{
    public async Task ValidateAsync(SyllabusTopic e, SyllabusTopic? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.MarksWeight is < 0 or > 10000, nameof(e.MarksWeight), "Marks weight must be between 0 and 10 000.");
        if (e.ParentTopicId is not { } parentId)
        {
            return;
        }

        ctx.Errors.When(parentId == e.Id, nameof(e.ParentTopicId), "A topic cannot be its own parent.");
        var topics = await ctx.Db.Set<SyllabusTopic>().AsNoTracking().Where(t => t.ExamId == e.ExamId && !t.IsDeleted)
            .Select(t => new { t.Id, t.ParentTopicId }).ToListAsync(ct);
        var parents = topics.ToDictionary(t => t.Id, t => t.ParentTopicId);
        if (!parents.ContainsKey(parentId) && !ctx.SideEffects.Any(s => s.Id == parentId))
        {
            ctx.Errors.Add(nameof(e.ParentTopicId), "The parent topic must belong to the same exam.");
            return;
        }

        Guid? cursor = parentId;
        for (var depth = 0; cursor is { } c && depth < 64; depth++)
        {
            if (c == e.Id)
            {
                ctx.Errors.Add(nameof(e.ParentTopicId), "This would create a cycle in the syllabus.");
                return;
            }

            cursor = parents.GetValueOrDefault(c);
        }
    }
}

public sealed class MockTestValidator : IEntityValidator<MockTest>
{
    public Task ValidateAsync(MockTest e, MockTest? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.MaxScore <= 0, nameof(e.MaxScore), "Maximum score must be positive.");
        ctx.Errors.When(e.Score < 0 || e.Score > e.MaxScore, nameof(e.Score), "Score must be between 0 and the maximum score.");
        ctx.Errors.When(e.DurationMinutes is < 0 or > 1440, nameof(e.DurationMinutes), "Duration must be between 0 and 1440 minutes.");
        return Task.CompletedTask;
    }
}

public sealed class ReviewCardValidator : IEntityValidator<ReviewCard>
{
    public async Task ValidateAsync(ReviewCard e, ReviewCard? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.EasePermille is < Sm2.MinEase or > 5000, nameof(e.EasePermille), "Ease must be between 1300 and 5000.");
        ctx.Errors.When(e.IntervalDays is < 0 or > 36500 || e.Repetitions < 0 || e.Lapses < 0, nameof(e.IntervalDays), "Schedule values are out of range.");
        ctx.Errors.When(e.Year is < 1900 or > 2100, nameof(e.Year), "Year must be between 1900 and 2100.");
        if (e.SyllabusTopicId is { } topicId)
        {
            var deckExam = await ctx.Db.Set<ReviewDeck>().AsNoTracking().Where(d => d.Id == e.DeckId).Select(d => d.ExamId).FirstOrDefaultAsync(ct);
            var topicExam = await ctx.Db.Set<SyllabusTopic>().AsNoTracking().Where(t => t.Id == topicId).Select(t => (Guid?)t.ExamId).FirstOrDefaultAsync(ct);
            ctx.Errors.When(deckExam is not null && topicExam is not null && deckExam != topicExam, nameof(e.SyllabusTopicId), "The topic belongs to a different exam than the deck.");
        }
    }
}

public sealed class CardReviewValidator : IEntityValidator<CardReview>
{
    public Task ValidateAsync(CardReview e, CardReview? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.Grade is < 0 or > 5, nameof(e.Grade), "Grade must be between 0 and 5.");
        ctx.Errors.When(e.ReviewedAtUtc > ctx.NowUtc.AddHours(1), nameof(e.ReviewedAtUtc), "A review cannot be in the future.");
        ctx.Errors.When(e.DurationSeconds is < 0 or > 86400, nameof(e.DurationSeconds), "Duration is out of range.");
        return Task.CompletedTask;
    }
}

/// <summary>
/// A new review reschedules its card (SM-2) and copies the deck/topic for accuracy statistics. REST clients only:
/// sync clients run the same step locally (<c>local_hooks.dart</c>) and push both records.
/// </summary>
public sealed class CardReviewHook : IEntityWriteHook<CardReview>
{
    public async Task OnWritingAsync(CardReview e, CardReview? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is not null || e.IsDeleted)
        {
            return;
        }

        var card = await ctx.Db.Set<ReviewCard>().FirstOrDefaultAsync(c => c.Id == e.CardId && !c.IsDeleted, ct);
        if (card is null)
        {
            return;
        }

        e.DeckId ??= card.DeckId;
        e.SyllabusTopicId ??= card.SyllabusTopicId;
        var tz = await ctx.Db.Users.AsNoTracking().Where(u => u.Id == ctx.UserId).Select(u => u.TimeZone).FirstAsync(ct);
        var today = TimeZoneHelper.LocalDate(e.ReviewedAtUtc, TimeZoneHelper.Resolve(tz));
        Sm2.Apply(card, Sm2.Review(Sm2.Of(card), e.Grade, today), today);
        card.Version++;
        card.UpdatedAtUtc = ctx.NowUtc;
        ctx.Db.SyncChanges.Add(new SyncChange
        {
            UserId = ctx.UserId, EntityType = nameof(ReviewCard), EntityId = card.Id, Version = card.Version, IsDeleted = false, ChangedAtUtc = ctx.NowUtc,
        });
    }
}
