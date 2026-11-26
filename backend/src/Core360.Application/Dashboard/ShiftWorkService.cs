using Core360.Application.Common;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Dashboard;

public sealed record RecoveryGapDto(Guid PreviousShiftId, Guid NextShiftId, DateTime PreviousEndUtc, DateTime NextStartUtc, int GapMinutes, int SleepOpportunityMinutes, int MinSleepMinutes);

public sealed record ShiftForecastDto(Guid ShiftId, DateTime StartUtc, DateTime EndUtc, ForecastLevel Level, int Score, IReadOnlyList<ForecastReason> Reasons);

public sealed record CapacityDto(CapacityResult Capacity, IReadOnlyList<CommitmentWeek> Commitments);

public sealed record EnergyForecastDto(SleepDebtResult SleepDebt, IReadOnlyList<ShiftForecastDto> Shifts);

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

    /// <summary>7-day sleep debt and a rule-based energy forecast for each scheduled shift starting in the next <paramref name="hours"/>.</summary>
    public async Task<EnergyForecastDto> GetEnergyForecastAsync(int hours, CancellationToken ct)
    {
        var zone = await ZoneAsync(ct);
        var now = clock.UtcNow;
        var today = TimeZoneHelper.LocalDate(now, zone);
        var until = now.AddHours(Math.Clamp(hours, 1, 168));
        var target = await db.Set<PlanningProfile>().AsNoTracking().Where(p => !p.IsDeleted).Select(p => (int?)p.SleepTargetMinutes).FirstOrDefaultAsync(ct) ?? 480;

        var historyFrom = now.AddDays(-90);
        var historyDate = today.AddDays(-91);
        var health = await db.Set<HealthRecord>().AsNoTracking()
            .Where(h => !h.IsDeleted && h.Metric == HealthMetric.Sleep && h.Date >= historyDate).ToListAsync(ct);
        var checkIns = await db.Set<EnergyCheckIn>().AsNoTracking().Where(c => !c.IsDeleted && c.AtUtc >= historyFrom).ToListAsync(ct);
        var shifts = await db.Set<WorkShift>().AsNoTracking()
            .Where(s => !s.IsDeleted && s.EndUtc >= now.AddDays(-3) && s.StartUtc < until).ToListAsync(ct);

        var forecasts = shifts.Where(s => s.Status == ShiftStatus.Scheduled && s.EndUtc > now && s.StartUtc < until).OrderBy(s => s.StartUtc)
            .Select(s =>
            {
                var f = EnergyForecast.ForShift(s, shifts, health, checkIns, target, today);
                return new ShiftForecastDto(s.Id, s.StartUtc, s.EndUtc, f.Level, f.Score, f.Reasons);
            }).ToList();
        var debt = SleepDebt.Compute(health.Select(h => (h.Date, (int)Math.Round(h.Value, MidpointRounding.AwayFromZero))), today, target);
        return new EnergyForecastDto(debt, forecasts);
    }

    /// <summary>Free hours vs allocated commitment hours for the (Monday-based) week containing <paramref name="date"/>, with actuals per commitment.</summary>
    public async Task<CapacityDto> GetCapacityAsync(DateOnly? date, CancellationToken ct)
    {
        var zone = await ZoneAsync(ct);
        var weekStart = CapacityCalculator.WeekStart(date ?? TimeZoneHelper.LocalDate(clock.UtcNow, zone));
        var weekEnd = weekStart.AddDays(7);
        var fromUtc = TimeZoneHelper.LocalToUtc(weekStart, TimeOnly.MinValue, zone);
        var toUtc = TimeZoneHelper.LocalToUtc(weekEnd, TimeOnly.MinValue, zone);

        var profile = await db.Set<PlanningProfile>().AsNoTracking().Where(p => !p.IsDeleted).FirstOrDefaultAsync(ct);
        var shifts = (await db.Set<WorkShift>().AsNoTracking()
                .Where(s => !s.IsDeleted && (s.Status == ShiftStatus.Scheduled || s.Status == ShiftStatus.Worked) && s.StartUtc < toUtc && s.EndUtc > fromUtc)
                .ToListAsync(ct))
            .Select(s => (s.StartUtc, s.EndUtc, s.ShiftDate));
        var meals = (await db.Set<CalendarEvent>().AsNoTracking()
                .Where(e => !e.IsDeleted && e.RoutineKind == RoutineItemKind.Meal && e.StartUtc < toUtc && e.EndUtc > fromUtc).ToListAsync(ct))
            .Select(e => (e.StartUtc, e.EndUtc));
        var commitments = await db.Set<Commitment>().AsNoTracking().Where(c => !c.IsDeleted).ToListAsync(ct);
        var allocated = commitments.Where(c => c.IsActive).Sum(c => c.WeeklyMinutes);
        var capacity = CapacityCalculator.Compute(weekStart, fromUtc, toUtc, shifts, meals, profile?.SleepTargetMinutes ?? 480, profile?.CommuteMinutes, allocated);

        var sessions = await db.Set<StudySession>().AsNoTracking().Where(s => !s.IsDeleted && s.StartUtc >= fromUtc && s.StartUtc < toUtc).ToListAsync(ct);
        var logs = await db.Set<RoutineLog>().AsNoTracking().Where(l => !l.IsDeleted && l.Date >= weekStart && l.Date < weekEnd).ToListAsync(ct);
        var items = await db.Set<RoutineItem>().AsNoTracking().Where(i => i.CommitmentId != null).ToListAsync(ct);
        var tasks = await db.Set<TaskItem>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.Status == TaskItemStatus.Done && t.CompletedAtUtc >= fromUtc && t.CompletedAtUtc < toUtc).ToListAsync(ct);
        var workouts = await db.Set<WorkoutSession>().AsNoTracking().Where(w => !w.IsDeleted && w.Date >= weekStart && w.Date < weekEnd).ToListAsync(ct);
        return new CapacityDto(capacity, CapacityCalculator.Actuals(commitments, sessions, logs, items, tasks, weekStart, zone, workouts));
    }

    private async Task<TimeZoneInfo> ZoneAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstAsync(ct);
        return TimeZoneHelper.Resolve(tz);
    }
}
