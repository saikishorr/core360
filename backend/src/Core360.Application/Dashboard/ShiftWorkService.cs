using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Dashboard;

public sealed record RecoveryGapDto(Guid PreviousShiftId, Guid NextShiftId, DateTime PreviousEndUtc, DateTime NextStartUtc, int GapMinutes, int SleepOpportunityMinutes, int MinSleepMinutes);

/// <summary>Read models for shift workers: plan adherence and short recovery windows (same maths as the device).</summary>
public sealed class ShiftWorkService(IAppDbContext db, ICurrentUser currentUser, IClock clock)
{
    public async Task<AdherenceSummary> GetAdherenceAsync(DateOnly? from, DateOnly? to, CancellationToken ct)
    {
        var zone = await ZoneAsync(ct);
        var today = TimeZoneHelper.LocalDate(clock.UtcNow, zone);
        var end = to ?? today;
        var start = from ?? end.AddDays(-6);
        if (start > end || end.DayNumber - start.DayNumber > 366)
        {
            throw ValidationAppException.Single("from", "Use a range of at most one year with from <= to.");
        }

        var blocks = (await db.Set<CalendarEvent>().AsNoTracking()
                .Where(e => !e.IsDeleted && e.RoutineItemId != null && e.RoutineDate >= start && e.RoutineDate <= end)
                .Select(e => new { e.Id, e.RoutineDate, e.RoutineKind, e.StartUtc, e.EndUtc }).ToListAsync(ct))
            .Select(e => new AdherenceBlock(e.Id, e.RoutineDate!.Value, e.RoutineKind ?? RoutineItemKind.Custom, (int)(e.EndUtc - e.StartUtc).TotalMinutes));
        var logs = await db.Set<RoutineLog>().AsNoTracking().Where(l => !l.IsDeleted && l.Date >= start && l.Date <= end).ToListAsync(ct);

        // Streaks look back up to a year before the end of the range.
        var lookback = TimeZoneHelper.LocalToUtc(end.AddDays(-366), TimeOnly.MinValue, zone);
        var endUtc = TimeZoneHelper.LocalToUtc(end.AddDays(1), TimeOnly.MinValue, zone);
        var expenseDates = (await db.Set<Transaction>().AsNoTracking()
                .Where(t => !t.IsDeleted && t.TransactionType == TransactionType.Expense && t.Status != TransactionStatus.Expected && t.OccurredAtUtc >= lookback && t.OccurredAtUtc < endUtc)
                .Select(t => t.OccurredAtUtc).ToListAsync(ct))
            .Select(t => TimeZoneHelper.LocalDate(t, zone));
        var closeOuts = await db.Set<DayCloseOut>().AsNoTracking().Where(c => !c.IsDeleted && c.Date <= end).Select(c => c.Date).ToListAsync(ct);

        return AdherenceCalculator.Summarize(blocks, logs, expenseDates, closeOuts, start, end);
    }

    public async Task<IReadOnlyList<RecoveryGapDto>> GetRecoveryGapsAsync(int days, CancellationToken ct)
    {
        var now = clock.UtcNow;
        var until = now.AddDays(Math.Clamp(days, 1, 31));
        var shifts = await db.Set<WorkShift>().AsNoTracking().Where(s => !s.IsDeleted && s.EndUtc >= now.AddDays(-1) && s.StartUtc < until).ToListAsync(ct);
        var templates = await db.Set<RoutineTemplate>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        return RecoveryCalculator.Gaps(shifts, templates).Where(g => g.IsShort && g.Next.StartUtc > now)
            .Select(g => new RecoveryGapDto(g.Previous.Id, g.Next.Id, g.Previous.EndUtc, g.Next.StartUtc, g.GapMinutes, g.SleepOpportunityMinutes, g.MinSleepMinutes)).ToList();
    }

    private async Task<TimeZoneInfo> ZoneAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct);
        return TimeZoneHelper.Resolve(tz);
    }
}
