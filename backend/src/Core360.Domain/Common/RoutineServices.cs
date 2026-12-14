using System.Security.Cryptography;
using System.Text;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <summary>
/// RFC 4122 version-5 (SHA-1, URL namespace) ids. Identical to the mobile app's <c>Uuid().v5(Namespace.url.value, name)</c>,
/// so generated records get the same id on every device and on the server and can never be created twice.
/// </summary>
public static class DeterministicId
{
    private static readonly Guid UrlNamespace = Guid.Parse("6ba7b811-9dad-11d1-80b4-00c04fd430c8");

    public static Guid Create(string name)
    {
        Span<byte> ns = stackalloc byte[16];
        UrlNamespace.TryWriteBytes(ns, bigEndian: true, out _);
        var input = new byte[16 + Encoding.UTF8.GetByteCount(name)];
        ns.CopyTo(input);
        Encoding.UTF8.GetBytes(name, input.AsSpan(16));
        var hash = SHA1.HashData(input);
        hash[6] = (byte)((hash[6] & 0x0F) | 0x50);
        hash[8] = (byte)((hash[8] & 0x3F) | 0x80);
        return new Guid(hash.AsSpan(0, 16), bigEndian: true);
    }

    public static Guid RoutineBlock(Guid shiftId, Guid itemId) => Create($"core360:routine:{shiftId}:{itemId}");

    public static Guid OffDayBlock(DateOnly date, Guid itemId) => Create($"core360:routine:{date:yyyy-MM-dd}:{itemId}");
}

/// <summary>A planner block a routine item produces for one shift or off day.</summary>
public sealed record PlannedBlock(Guid Id, Guid RoutineItemId, RoutineItemKind Kind, string Title, DateTime StartUtc, DateTime EndUtc, int? ReminderMinutesBefore);

/// <summary>
/// Shift-anchored routine generation. Mirrors <c>mobile/lib/core/domain/routine.dart</c> (same test vectors).
/// All arithmetic is on UTC instants, so overnight shifts and blocks that cross midnight need no special cases.
/// </summary>
public static class RoutinePlanner
{
    public static bool IsActiveShift(WorkShift s) => !s.IsDeleted && s.Status is ShiftStatus.Scheduled or ShiftStatus.Worked;

    /// <summary>
    /// The template for a shift: one bound to the shift's template, else the default shift-day template.
    /// Null shift = off day. Ties are broken by id (ordinal) so every device and the server pick the same one.
    /// </summary>
    public static RoutineTemplate? Resolve(IEnumerable<RoutineTemplate> templates, WorkShift? shift)
    {
        var active = templates.Where(t => t.IsActive && !t.IsDeleted).OrderBy(t => t.Id.ToString(), StringComparer.Ordinal).ToList();
        if (shift is null)
        {
            return active.FirstOrDefault(t => t.AppliesTo == RoutineAppliesTo.OffDay);
        }

        var shiftDay = active.Where(t => t.AppliesTo == RoutineAppliesTo.ShiftDay).ToList();
        return shiftDay.FirstOrDefault(t => t.ShiftTemplateId != null && t.ShiftTemplateId == shift.ShiftTemplateId)
            ?? shiftDay.FirstOrDefault(t => t.ShiftTemplateId == null);
    }

    /// <summary>Blocks for a shift (anchored to its start/end) or, when <paramref name="shift"/> is null, for the off day <paramref name="date"/>.</summary>
    public static IReadOnlyList<PlannedBlock> Generate(RoutineTemplate template, IEnumerable<RoutineItem> items, WorkShift? shift, DateOnly date, TimeZoneInfo zone)
    {
        var dayStart = TimeZoneHelper.LocalToUtc(date, TimeOnly.MinValue, zone);
        var list = new List<PlannedBlock>();
        foreach (var item in items.Where(i => i.IsActive && !i.IsDeleted && i.RoutineTemplateId == template.Id).OrderBy(i => i.SortOrder).ThenBy(i => i.Id.ToString(), StringComparer.Ordinal))
        {
            var anchor = item.Anchor switch
            {
                RoutineAnchor.ShiftStart when shift is not null => shift.StartUtc,
                RoutineAnchor.ShiftEnd when shift is not null => shift.EndUtc.AddMinutes(shift.OvertimeMinutes),
                RoutineAnchor.DayStart => dayStart,
                _ => (DateTime?)null, // shift-anchored item in an off-day template: nothing to anchor to
            };
            if (anchor is not { } a)
            {
                continue;
            }

            var start = a.AddMinutes(item.OffsetMinutes);
            var id = shift is null ? DeterministicId.OffDayBlock(date, item.Id) : DeterministicId.RoutineBlock(shift.Id, item.Id);
            list.Add(new PlannedBlock(id, item.Id, item.Kind, item.Title, start, start.AddMinutes(item.DurationMinutes), item.ReminderMinutesBefore));
        }

        return list;
    }
}

/// <param name="SleepOpportunityMinutes">Gap between the shifts minus the template's recovery buffer.</param>
public sealed record RecoveryGap(WorkShift Previous, WorkShift Next, int GapMinutes, int SleepOpportunityMinutes, int MinSleepMinutes)
{
    public bool IsShort => SleepOpportunityMinutes < MinSleepMinutes;
}

public static class RecoveryCalculator
{
    /// <summary>
    /// Recovery windows between consecutive active shifts that are less than 24 h apart. The template that applies to the
    /// next shift defines the minimum sleep and the buffer; no routine template means no warnings (feature not set up).
    /// </summary>
    public static IReadOnlyList<RecoveryGap> Gaps(IEnumerable<WorkShift> shifts, IReadOnlyCollection<RoutineTemplate> templates)
    {
        var ordered = shifts.Where(RoutinePlanner.IsActiveShift).OrderBy(s => s.StartUtc).ToList();
        var list = new List<RecoveryGap>();
        for (var i = 1; i < ordered.Count; i++)
        {
            var prev = ordered[i - 1];
            var next = ordered[i];
            var gap = (int)(next.StartUtc - prev.EndUtc).TotalMinutes;
            if (gap >= 24 * 60 || RoutinePlanner.Resolve(templates, next) is not { } template)
            {
                continue;
            }

            list.Add(new RecoveryGap(prev, next, gap, Math.Max(0, gap - template.RecoveryBufferMinutes), template.MinSleepMinutes));
        }

        return list;
    }
}
