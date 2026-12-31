using Core360.Domain.Common;

namespace Core360.Domain.FinTrack;

public enum AssetKind { Property, Vehicle, Gold, Electronics, Deposit, Receivable, OtherAsset, OtherLiability }

/// <summary>
/// Something owned or owed that is not an account, investment or loan. The value is the user's own estimate and always
/// carries the date it was made.
/// </summary>
public sealed class AssetItem : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public AssetKind Kind { get; set; }

    public long ValueMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public DateOnly ValuedOn { get; set; }

    public long? PurchaseCostMinor { get; set; }

    public DateOnly? PurchasedOn { get; set; }

    /// <summary>The loan that financed it. The loan is counted separately as a liability.</summary>
    public Guid? LoanId { get; set; }

    public bool IncludeInNetWorth { get; set; } = true;

    /// <summary>Sold or settled: kept for history, no longer counted.</summary>
    public bool IsClosed { get; set; }

    public string? Notes { get; set; }
}

/// <summary>
/// A salary plan the user confirmed for one month. It is a plan, not a money movement: no transaction is ever created from it.
/// </summary>
public sealed class SalaryAllocation : UserOwnedEntity
{
    /// <summary>First day of the month the salary is for.</summary>
    public DateOnly Month { get; set; }

    public long SalaryMinor { get; set; }

    public long CommitmentsMinor { get; set; }

    public long EssentialsMinor { get; set; }

    public long EmergencyMinor { get; set; }

    public long GoalsMinor { get; set; }

    public long InvestmentsMinor { get; set; }

    public long FlexibleMinor { get; set; }

    /// <summary>The income transaction the plan started from.</summary>
    public Guid? TransactionId { get; set; }

    public DateTime ConfirmedAtUtc { get; set; }

    public string? Notes { get; set; }
}
