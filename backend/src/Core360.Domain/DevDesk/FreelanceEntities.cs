using Core360.Domain.Common;

namespace Core360.Domain.DevDesk;

/// <summary>A freelance client. Contact details are the user's own records about the client.</summary>
public sealed class Client : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? CompanyName { get; set; }

    public string? Email { get; set; }

    public string? Phone { get; set; }

    public string? Address { get; set; }

    /// <summary>Tax registration (e.g. GSTIN) shown on invoices.</summary>
    public string? TaxId { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    /// <summary>Default payment terms in days for new invoices.</summary>
    public int PaymentTermsDays { get; set; } = 15;

    /// <summary>Maintenance agreement, hosting and renewal responsibilities (who pays / who renews what).</summary>
    public string? MaintenanceTerms { get; set; }

    public bool IsActive { get; set; } = true;

    public string? Notes { get; set; }
}

public enum QuotationStatus { Draft, Sent, Accepted, Rejected }

public sealed class Quotation : UserOwnedEntity
{
    public Guid ClientId { get; set; }

    public Guid? ProjectId { get; set; }

    public string Number { get; set; } = string.Empty;

    public string? Title { get; set; }

    public DateOnly IssuedOn { get; set; }

    public DateOnly? ValidUntil { get; set; }

    public QuotationStatus Status { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    /// <summary>Scope, requirements and terms (Markdown).</summary>
    public string? Terms { get; set; }
}

/// <summary>User-set invoice state; paid / partly paid / overdue are derived from payments and the due date.</summary>
public enum InvoiceStatus { Draft, Sent, Cancelled }

public sealed class Invoice : UserOwnedEntity
{
    public Guid ClientId { get; set; }

    public Guid? ProjectId { get; set; }

    public Guid? QuotationId { get; set; }

    public string Number { get; set; } = string.Empty;

    public DateOnly IssuedOn { get; set; }

    public DateOnly DueOn { get; set; }

    public InvoiceStatus Status { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public string? Notes { get; set; }
}

/// <summary>A line of a quotation or an invoice (exactly one of the two). Quantity in thousandths, tax in basis points.</summary>
public sealed class BillingLine : UserOwnedEntity
{
    public Guid? QuotationId { get; set; }

    public Guid? InvoiceId { get; set; }

    public string Description { get; set; } = string.Empty;

    /// <summary>Quantity × 1000 (1.5 hours = 1500).</summary>
    public long QuantityMilli { get; set; } = 1000;

    public long UnitPriceMinor { get; set; }

    /// <summary>Tax rate in basis points (18 % GST = 1800).</summary>
    public int TaxRateBps { get; set; }

    public double SortOrder { get; set; }
}

public enum MilestoneStatus { Pending, Invoiced, Paid }

/// <summary>A payment milestone agreed with a client (e.g. 30 % on signing). Becomes an invoice when due.</summary>
public sealed class PaymentMilestone : UserOwnedEntity
{
    public Guid ClientId { get; set; }

    public Guid? ProjectId { get; set; }

    public string Title { get; set; } = string.Empty;

    public long AmountMinor { get; set; }

    public DateOnly? DueOn { get; set; }

    public MilestoneStatus Status { get; set; }

    public Guid? InvoiceId { get; set; }
}

/// <summary>
/// Money received against an invoice. Creating one records exactly one FinTrack income transaction (deterministic id,
/// <c>SourceType = "InvoicePayment"</c>), so the income is never entered twice.
/// </summary>
public sealed class InvoicePayment : UserOwnedEntity
{
    public Guid InvoiceId { get; set; }

    public long AmountMinor { get; set; }

    public DateOnly ReceivedOn { get; set; }

    public Guid AccountId { get; set; }

    public string? Method { get; set; }

    public string? Reference { get; set; }
}
