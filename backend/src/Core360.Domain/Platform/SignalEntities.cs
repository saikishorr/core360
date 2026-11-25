using Core360.Domain.Common;

namespace Core360.Domain.Platform;

/// <summary>
/// Daily aggregates from the opt-in Passive Signals module on Android. Only aggregates are ever stored or synced –
/// never raw usage events, app names, URLs, notification text or locations (only workplace arrival/departure times).
/// Synced only when the user turns on "Sync signal data" (device-only by default). One record per local date.
/// </summary>
public sealed class SignalDay : UserOwnedEntity
{
    public DateOnly Date { get; set; }

    /// <summary>True on Android 7–8.1, where screen sessions are inferred from app activity.</summary>
    public bool IsApproximate { get; set; }

    public int? ScreenOnMinutes { get; set; }

    public int? UnlockCount { get; set; }

    /// <summary>Longest phone-free stretch ending on this date.</summary>
    public DateTime? LongestFreeStartUtc { get; set; }

    public DateTime? LongestFreeEndUtc { get; set; }

    public int? LongestFreeMinutes { get; set; }

    public DateTime? FirstUnlockAfterFreeUtc { get; set; }

    /// <summary>Phone-free stretch overlapping the planned sleep window (an estimate the user may confirm).</summary>
    public DateTime? SleepEstimateStartUtc { get; set; }

    public DateTime? SleepEstimateEndUtc { get; set; }

    public DateTime? WakeUnlockUtc { get; set; }

    /// <summary>Screen-on minutes in the hour before the planned sleep window that ended on this date.</summary>
    public int? LateNightScreenMinutes { get; set; }

    public int? DistractionMinutes { get; set; }

    public int? StudyAppMinutes { get; set; }

    public int? DistractionDuringStudyMinutes { get; set; }

    public int? StudyAppDuringStudyMinutes { get; set; }

    public int? DoomscrollSessions { get; set; }

    public int? Steps { get; set; }

    public int? LongestStillOnShiftMinutes { get; set; }

    public DateTime? WorkplaceArrivalUtc { get; set; }

    public DateTime? WorkplaceDepartureUtc { get; set; }

    /// <summary>24 comma-separated notification counts (local hours 0–23). Counts only, never content.</summary>
    public string? NotificationsByHour { get; set; }
}

public enum DraftStatus { Pending, Confirmed, Dismissed }

public enum DraftDirection { Debit, Credit }

public enum TransactionDraftKind { Payment, FoodDelivery, Income, Refund }

/// <summary>
/// A payment parsed from an allow-listed payment/bank/UPI/food-delivery notification. Only the parsed fields are kept –
/// never the notification text. It never affects balances or reports: confirming it creates a real transaction linked
/// by <c>SourceType = "TransactionDraft"</c> (unique, so a draft can be posted only once). Device-only unless the user
/// opted in to syncing signal data.
/// </summary>
public sealed class TransactionDraft : UserOwnedEntity
{
    public DraftStatus Status { get; set; }

    public DraftDirection Direction { get; set; }

    public TransactionDraftKind Kind { get; set; }

    public long AmountMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public string? Merchant { get; set; }

    public DateTime OccurredAtUtc { get; set; }

    /// <summary>Android package that posted the notification (e.g. a UPI app).</summary>
    public string? SourceApp { get; set; }

    /// <summary>Identifies one payment across duplicate notifications.</summary>
    public string DedupeKey { get; set; } = string.Empty;

    /// <summary>The transaction created on confirmation (not a foreign key: the user may delete it later).</summary>
    public Guid? TransactionId { get; set; }
}
