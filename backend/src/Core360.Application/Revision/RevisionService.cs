using Core360.Application.Common;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Revision;

public sealed record DeckDueDto(Guid DeckId, string Name, DeckKind Kind, int Due, int Total);

public sealed record DueReviewsDto(DateOnly Today, int DueCount, int EstimatedMinutes, IReadOnlyList<DeckDueDto> Decks);

/// <summary>Revision read models (same maths as the device): due reviews and exam progress.</summary>
public sealed class RevisionService(IAppDbContext db, ICurrentUser currentUser, IClock clock)
{
    public async Task<DueReviewsDto> GetDueAsync(CancellationToken ct)
    {
        var today = await TodayAsync(ct);
        var decks = await db.Set<ReviewDeck>().AsNoTracking().Where(d => !d.IsDeleted && !d.IsArchived).ToListAsync(ct);
        var cards = await db.Set<ReviewCard>().AsNoTracking().Where(c => !c.IsDeleted && !c.IsSuspended)
            .Select(c => new { c.DeckId, c.DueDate }).ToListAsync(ct);
        var rows = decks.Select(d => new DeckDueDto(d.Id, d.Name, d.Kind, cards.Count(c => c.DeckId == d.Id && c.DueDate <= today), cards.Count(c => c.DeckId == d.Id)))
            .OrderByDescending(d => d.Due).ThenBy(d => d.Name, StringComparer.Ordinal).ToList();
        var due = rows.Sum(r => r.Due);
        return new DueReviewsDto(today, due, Sm2.EstimatedMinutes(due), rows);
    }

    public async Task<ExamProgress> GetExamProgressAsync(Guid examId, CancellationToken ct)
    {
        var exam = await db.Set<Exam>().AsNoTracking().FirstOrDefaultAsync(e => e.Id == examId && !e.IsDeleted, ct) ?? throw new NotFoundException();
        var topics = await db.Set<SyllabusTopic>().AsNoTracking().Where(t => t.ExamId == examId && !t.IsDeleted).ToListAsync(ct);
        var topicIds = topics.Select(t => t.Id).ToList();
        var reviews = await db.Set<CardReview>().AsNoTracking().Where(r => !r.IsDeleted && r.SyllabusTopicId != null && topicIds.Contains(r.SyllabusTopicId.Value)).ToListAsync(ct);
        var mocks = await db.Set<MockTest>().AsNoTracking().Where(m => m.ExamId == examId && !m.IsDeleted).ToListAsync(ct);
        return ExamMath.Progress(exam, topics, reviews, mocks, await TodayAsync(ct));
    }

    private async Task<DateOnly> TodayAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct);
        return TimeZoneHelper.LocalDate(clock.UtcNow, TimeZoneHelper.Resolve(tz));
    }
}
