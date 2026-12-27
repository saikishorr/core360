using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class RoutineTemplateValidator : IEntityValidator<RoutineTemplate>
{
    public Task ValidateAsync(RoutineTemplate e, RoutineTemplate? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.MinSleepMinutes is < 60 or > 960, nameof(e.MinSleepMinutes), "Minimum sleep must be between 1 and 16 hours.");
        ctx.Errors.When(e.RecoveryBufferMinutes is < 0 or > 480, nameof(e.RecoveryBufferMinutes), "Recovery buffer must be between 0 and 8 hours.");
        ctx.Errors.When(e.AppliesTo == RoutineAppliesTo.OffDay && e.ShiftTemplateId is not null, nameof(e.ShiftTemplateId), "Off-day routines cannot be tied to a shift template.");
        return Task.CompletedTask;
    }
}

public sealed class RoutineItemValidator : IEntityValidator<RoutineItem>
{
    public async Task ValidateAsync(RoutineItem e, RoutineItem? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.OffsetMinutes is < -1440 or > 1440, nameof(e.OffsetMinutes), "Offset must be within 24 hours of the anchor.");
        err.When(e.DurationMinutes is < 5 or > 960, nameof(e.DurationMinutes), "Duration must be between 5 minutes and 16 hours.");
        err.When(e.ReminderMinutesBefore is < 0 or > 1440, nameof(e.ReminderMinutesBefore), "Reminder must be within 24 hours before the item.");
        var template = await ctx.Db.Set<RoutineTemplate>().AsNoTracking().FirstOrDefaultAsync(t => t.Id == e.RoutineTemplateId, ct);
        err.When(template?.AppliesTo == RoutineAppliesTo.OffDay && e.Anchor != RoutineAnchor.DayStart, nameof(e.Anchor), "Off-day items are anchored to the start of the day.");
        err.When(template?.AppliesTo == RoutineAppliesTo.ShiftDay && e.Anchor == RoutineAnchor.DayStart, nameof(e.Anchor), "Shift-day items are anchored to the shift start or end.");
    }
}

public sealed class RoutineLogValidator : IEntityValidator<RoutineLog>
{
    public Task ValidateAsync(RoutineLog e, RoutineLog? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.PlannedMinutes is < 0 or > 1440, nameof(e.PlannedMinutes), "Planned minutes must be between 0 and 1440.");
        ctx.Errors.When(e.ActualMinutes is < 0 or > 1440, nameof(e.ActualMinutes), "Actual minutes must be between 0 and 1440.");
        ctx.Errors.When(e.Status == RoutineLogStatus.Skipped && e.ActualMinutes is > 0, nameof(e.ActualMinutes), "A skipped item has no actual time.");
        return Task.CompletedTask;
    }
}

/// <summary>One close-out per day; it is only created when the user completes the close-out.</summary>
public sealed class DayCloseOutValidator : IEntityValidator<DayCloseOut>
{
    public async Task ValidateAsync(DayCloseOut e, DayCloseOut? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ExpensesLogged < 0 || e.DraftsConfirmed < 0, nameof(e.ExpensesLogged), "Counts cannot be negative.");
        var duplicate = await ctx.Db.Set<DayCloseOut>().AsNoTracking().AnyAsync(x => x.Id != e.Id && x.Date == e.Date && !x.IsDeleted, ct);
        ctx.Errors.When(duplicate, nameof(e.Date), "This day is already closed out.");
    }
}

/// <summary>Signal aggregates: plausible ranges only (they are computed on the device).</summary>
public sealed class SignalDayValidator : IEntityValidator<SignalDay>
{
    public Task ValidateAsync(SignalDay e, SignalDay? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        foreach (var (name, value) in new (string, int?)[]
                 {
                     (nameof(e.ScreenOnMinutes), e.ScreenOnMinutes), (nameof(e.LongestFreeMinutes), e.LongestFreeMinutes),
                     (nameof(e.LateNightScreenMinutes), e.LateNightScreenMinutes), (nameof(e.DistractionMinutes), e.DistractionMinutes),
                     (nameof(e.StudyAppMinutes), e.StudyAppMinutes), (nameof(e.DistractionDuringStudyMinutes), e.DistractionDuringStudyMinutes),
                     (nameof(e.StudyAppDuringStudyMinutes), e.StudyAppDuringStudyMinutes), (nameof(e.LongestStillOnShiftMinutes), e.LongestStillOnShiftMinutes),
                 })
        {
            // Longest phone-free stretch may span several days; other minute values are per day.
            var max = name == nameof(e.LongestFreeMinutes) ? 7 * 1440 : 1440;
            err.When(value is < 0 || value > max, name, $"{name} must be between 0 and {max}.");
        }

        err.When(e.UnlockCount is < 0 or > 5000, nameof(e.UnlockCount), "Unlock count is out of range.");
        err.When(e.DoomscrollSessions is < 0 or > 200, nameof(e.DoomscrollSessions), "Session count is out of range.");
        err.When(e.Steps is < 0 or > 200_000, nameof(e.Steps), "Steps are out of range.");
        err.When(e.LongestFreeStartUtc > e.LongestFreeEndUtc, nameof(e.LongestFreeEndUtc), "End must be after start.");
        err.When(e.SleepEstimateStartUtc > e.SleepEstimateEndUtc, nameof(e.SleepEstimateEndUtc), "End must be after start.");
        if (e.NotificationsByHour is { } hours)
        {
            var parts = hours.Split(',');
            err.When(parts.Length != 24 || parts.Any(p => !int.TryParse(p, out var n) || n is < 0 or > 10_000), nameof(e.NotificationsByHour),
                "Notification counts must be 24 comma-separated numbers.");
        }

        return Task.CompletedTask;
    }
}

public sealed class TransactionDraftValidator : IEntityValidator<TransactionDraft>
{
    public async Task ValidateAsync(TransactionDraft e, TransactionDraft? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be greater than zero.");
        ctx.Errors.When(e.Currency.Length != 3, nameof(e.Currency), "Currency must be an ISO 4217 code.");
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.DedupeKey), nameof(e.DedupeKey), "A dedupe key is required.");
        ctx.Errors.When(e.Status == DraftStatus.Confirmed && e.TransactionId is null, nameof(e.TransactionId), "A confirmed draft must reference its transaction.");
        ctx.Errors.When(previous is { Status: not DraftStatus.Pending } && e.Status == DraftStatus.Pending, nameof(e.Status), "A confirmed or dismissed draft cannot be reopened.");
        var duplicate = await ctx.Db.Set<TransactionDraft>().AsNoTracking().AnyAsync(d => d.Id != e.Id && d.DedupeKey == e.DedupeKey && !d.IsDeleted, ct);
        ctx.Errors.When(duplicate, nameof(e.DedupeKey), "This payment was already captured.");
    }
}

/// <summary>A REST edit of a generated block marks it as user-edited so the generator never overwrites it.</summary>
public sealed class GeneratedBlockEditValidator : IEntityValidator<CalendarEvent>
{
    public Task ValidateAsync(CalendarEvent e, CalendarEvent? previous, WriteContext ctx, CancellationToken ct)
    {
        if (!ctx.ClientRunsHooks && previous is { IsUserEdited: false } && (previous.RoutineItemId != null || previous.LinkedEntityType == nameof(WorkShift) || previous.Description == "ShiftSync plan")
            && (previous.StartUtc != e.StartUtc || previous.EndUtc != e.EndUtc || previous.Title != e.Title || previous.ReminderMinutesBefore != e.ReminderMinutesBefore))
        {
            e.IsUserEdited = true;
        }

        return Task.CompletedTask;
    }
}

/// <summary>
/// LifeOS automation: creating, moving, cancelling or deleting a shift regenerates that day's routine blocks.
/// Blocks the user edited are never touched. Mirrors <c>mobile/lib/core/domain/routine.dart</c> (reconcileRoutineForShift).
/// </summary>
public sealed class RoutineShiftHook : IEntityWriteHook<WorkShift>
{
    public async Task OnWritingAsync(WorkShift shift, WorkShift? previous, WriteContext ctx, CancellationToken ct)
    {
        var templates = await ctx.Db.Set<RoutineTemplate>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        var existing = await ctx.Db.Set<CalendarEvent>().IgnoreQueryFilters()
            .Where(e => e.UserId == ctx.UserId && e.RoutineShiftId == shift.Id).ToListAsync(ct);
        var protectedIds = (await ctx.Db.Set<RoutineLog>().AsNoTracking()
            .Where(l => !l.IsDeleted && l.CalendarEventId != null && l.Status != RoutineLogStatus.Skipped)
            .Select(l => l.CalendarEventId!.Value).ToListAsync(ct)).ToHashSet();
        // The next day too: its waking time follows a late or night shift.
        var fitnessDates = new[] { shift.ShiftDate, previous?.ShiftDate ?? shift.ShiftDate }.SelectMany(d => new[] { d, d.AddDays(1) }).Distinct().ToList();
        if (templates.Count == 0 && existing.Count == 0)
        {
            // No shift routine: workouts and meals still move with the shift.
            await FitnessPlanSync.ReplanAsync(ctx, fitnessDates, shift, ct);
            return;
        }

        var user = await ctx.Db.Users.AsNoTracking().FirstAsync(u => u.Id == ctx.UserId, ct);
        var zone = TimeZoneHelper.Resolve(user.TimeZone);
        var items = await ctx.Db.Set<RoutineItem>().AsNoTracking().Where(i => !i.IsDeleted && i.IsActive).ToListAsync(ct);

        var template = RoutinePlanner.IsActiveShift(shift) ? RoutinePlanner.Resolve(templates, shift) : null;
        var desired = template is null ? [] : RoutinePlanner.Generate(template, items, shift, shift.ShiftDate, zone);
        Apply(existing, desired, shift.Id, shift.ShiftDate, template, ctx, protectedIds);

        // Off days: a date with no active shift gets the off-day routine; a date that gains a shift loses it.
        var offTemplate = RoutinePlanner.Resolve(templates, null);
        foreach (var date in new[] { shift.ShiftDate, previous?.ShiftDate ?? shift.ShiftDate }.Distinct())
        {
            var others = await ctx.Db.Set<WorkShift>().Where(s => s.ShiftDate == date && !s.IsDeleted && s.Id != shift.Id).ToListAsync(ct);
            var hasShift = others.Any(s => s.ShiftDate == date && RoutinePlanner.IsActiveShift(s)) || (shift.ShiftDate == date && RoutinePlanner.IsActiveShift(shift));
            var existingOff = await ctx.Db.Set<CalendarEvent>().IgnoreQueryFilters()
                .Where(e => e.UserId == ctx.UserId && e.RoutineShiftId == null && e.RoutineItemId != null && e.LinkedEntityType == null && e.RoutineDate == date).ToListAsync(ct);
            var desiredOff = hasShift || offTemplate is null ? [] : RoutinePlanner.Generate(offTemplate, items, null, date, zone);
            Apply(existingOff, desiredOff, null, date, offTemplate, ctx, protectedIds);
        }

        // Workouts and meals are anchored to the (new) sleep blocks and the shift, so they are planned last.
        await FitnessPlanSync.ReplanAsync(ctx, fitnessDates, shift, ct);
    }

    private static void Apply(List<CalendarEvent> existing, IReadOnlyList<PlannedBlock> desired, Guid? shiftId, DateOnly date, RoutineTemplate? template, WriteContext ctx, HashSet<Guid> protectedIds)
    {
        var wanted = desired.Select(d => d.Id).ToHashSet();
        foreach (var e in existing.Where(e => !e.IsDeleted && !e.IsUserEdited && !protectedIds.Contains(e.Id) && !wanted.Contains(e.Id)))
        {
            e.IsDeleted = true;
            e.DeletedAtUtc = ctx.NowUtc;
            Touch(e, ctx);
        }

        foreach (var block in desired)
        {
            var e = existing.FirstOrDefault(x => x.Id == block.Id);
            if (e is null)
            {
                var created = new CalendarEvent { Id = block.Id };
                Fill(created, block, shiftId, date, template);
                ctx.SideEffects.Add(created);
                continue;
            }

            if (e.IsUserEdited || protectedIds.Contains(e.Id))
            {
                continue;
            }

            var changed = e.IsDeleted || e.Title != block.Title || e.StartUtc != block.StartUtc || e.EndUtc != block.EndUtc
                || e.ReminderMinutesBefore != block.ReminderMinutesBefore || e.RoutineDate != date || e.RoutineKind != block.Kind;
            if (!changed)
            {
                continue;
            }

            e.IsDeleted = false;
            e.DeletedAtUtc = null;
            Fill(e, block, shiftId, date, template);
            Touch(e, ctx);
        }
    }

    private static void Fill(CalendarEvent e, PlannedBlock block, Guid? shiftId, DateOnly date, RoutineTemplate? template)
    {
        e.Title = block.Title;
        e.EventType = EventType.TimeBlock;
        e.StartUtc = block.StartUtc;
        e.EndUtc = block.EndUtc;
        e.ReminderMinutesBefore = block.ReminderMinutesBefore;
        e.RoutineItemId = block.RoutineItemId;
        e.RoutineShiftId = shiftId;
        e.RoutineDate = date;
        e.RoutineKind = block.Kind;
        e.Description = template is null ? null : $"From routine \"{template.Name}\"";
    }

    private static void Touch(CalendarEvent e, WriteContext ctx)
    {
        e.Version++;
        e.UpdatedAtUtc = ctx.NowUtc;
        ctx.Db.SyncChanges.Add(new SyncChange
        {
            UserId = ctx.UserId,
            EntityType = nameof(CalendarEvent),
            EntityId = e.Id,
            Version = e.Version,
            IsDeleted = e.IsDeleted,
            ChangedAtUtc = ctx.NowUtc,
        });
    }
}
