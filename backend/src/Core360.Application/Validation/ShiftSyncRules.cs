using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

/// <summary>Cab preparation and travel appear in the existing calendar, offline sync and planner.</summary>
public sealed class ShiftSyncCabHook : IEntityWriteHook<WorkShift>
{
    public async Task OnWritingAsync(WorkShift shift, WorkShift? previous, WriteContext ctx, CancellationToken ct)
    {
        var desired = ShiftSyncCalculator.Protected(shift).Where(b => b.Id != "shift")
            .ToDictionary(b => DeterministicId.Create($"core360:cab:{shift.Id}:{b.Id}"));
        var ids = new[] { "preparation", "outbound", "return" }.Select(k => DeterministicId.Create($"core360:cab:{shift.Id}:{k}")).ToArray();
        var existing = await ctx.Db.Set<CalendarEvent>().IgnoreQueryFilters()
            .Where(e => e.UserId == ctx.UserId && ids.Contains(e.Id)).ToListAsync(ct);
        foreach (var id in ids)
        {
            var e = existing.FirstOrDefault(e => e.Id == id);
            if (e?.IsUserEdited == true) continue;
            if (!desired.TryGetValue(id, out var block))
            {
                if (e is null || e.IsDeleted) continue;
                e.IsDeleted = true;
                e.DeletedAtUtc = ctx.NowUtc;
            }
            else
            {
                if (e is not null && !e.IsDeleted && e.StartUtc == block.StartUtc && e.EndUtc == block.EndUtc) continue;
                var isNew = e is null;
                e ??= new CalendarEvent { Id = id };
                e.Title = block.Title;
                e.StartUtc = block.StartUtc;
                e.EndUtc = block.EndUtc;
                e.EventType = EventType.TimeBlock;
                e.LinkedEntityType = nameof(WorkShift);
                e.LinkedEntityId = shift.Id;
                e.IsDeleted = false;
                e.DeletedAtUtc = null;
                if (isNew) { ctx.SideEffects.Add(e); continue; }
            }
            e.Version++;
            e.UpdatedAtUtc = ctx.NowUtc;
            ctx.Db.SyncChanges.Add(new SyncChange { UserId = ctx.UserId, EntityType = nameof(CalendarEvent), EntityId = e.Id,
                Version = e.Version, IsDeleted = e.IsDeleted, ChangedAtUtc = ctx.NowUtc });
        }
    }
}
