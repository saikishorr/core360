using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class ClientValidator : IEntityValidator<Client>
{
    public Task ValidateAsync(Client e, Client? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Name), nameof(e.Name), "A client needs a name.");
        ctx.Errors.When(e.PaymentTermsDays is < 0 or > 365, nameof(e.PaymentTermsDays), "Payment terms must be 0–365 days.");
        ctx.Errors.When(e.Email is { Length: > 0 } m && !m.Contains('@'), nameof(e.Email), "Enter a valid e-mail address.");
        return Task.CompletedTask;
    }
}

public sealed class QuotationValidator : IEntityValidator<Quotation>
{
    public async Task ValidateAsync(Quotation e, Quotation? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Number), nameof(e.Number), "A quotation needs a number.");
        ctx.Errors.When(e.ValidUntil is { } v && v < e.IssuedOn, nameof(e.ValidUntil), "Valid-until must be on or after the issue date.");
        var number = e.Number.Trim();
        ctx.Errors.When(await ctx.Db.Set<Quotation>().AsNoTracking().AnyAsync(q => q.Id != e.Id && !q.IsDeleted && q.Number == number, ct), nameof(e.Number), "This quotation number is already used.");
    }
}

public sealed class InvoiceValidator : IEntityValidator<Invoice>
{
    public async Task ValidateAsync(Invoice e, Invoice? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Number), nameof(e.Number), "An invoice needs a number.");
        ctx.Errors.When(e.DueOn < e.IssuedOn, nameof(e.DueOn), "The due date must be on or after the issue date.");
        var number = e.Number.Trim();
        ctx.Errors.When(await ctx.Db.Set<Invoice>().AsNoTracking().AnyAsync(i => i.Id != e.Id && !i.IsDeleted && i.Number == number, ct), nameof(e.Number), "This invoice number is already used.");
        if (e.Status == InvoiceStatus.Cancelled && previous?.Status != InvoiceStatus.Cancelled)
        {
            var paid = await ctx.Db.Set<InvoicePayment>().AsNoTracking().AnyAsync(p => p.InvoiceId == e.Id && !p.IsDeleted, ct);
            ctx.Errors.When(paid, nameof(e.Status), "An invoice with payments cannot be cancelled – remove the payments first.");
        }
    }
}

public sealed class BillingLineValidator : IEntityValidator<BillingLine>
{
    public Task ValidateAsync(BillingLine e, BillingLine? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When((e.QuotationId is null) == (e.InvoiceId is null), nameof(e.InvoiceId), "A line belongs to exactly one quotation or invoice.");
        err.When(string.IsNullOrWhiteSpace(e.Description), nameof(e.Description), "Describe the line.");
        err.When(e.QuantityMilli is <= 0 or > 1_000_000_000, nameof(e.QuantityMilli), "Quantity must be positive.");
        err.When(Math.Abs(e.UnitPriceMinor) > 100_000_000_000, nameof(e.UnitPriceMinor), "Unit price is out of range.");
        err.When(e.TaxRateBps is < 0 or > 10_000, nameof(e.TaxRateBps), "Tax rate must be between 0 and 100 %.");
        return Task.CompletedTask;
    }
}

public sealed class PaymentMilestoneValidator : IEntityValidator<PaymentMilestone>
{
    public Task ValidateAsync(PaymentMilestone e, PaymentMilestone? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(string.IsNullOrWhiteSpace(e.Title), nameof(e.Title), "A milestone needs a title.");
        ctx.Errors.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be positive.");
        return Task.CompletedTask;
    }
}

/// <summary>Payments: positive, not more than what is still owed, on a live invoice that is not cancelled or a draft.</summary>
public sealed class InvoicePaymentValidator : IEntityValidator<InvoicePayment>
{
    public async Task ValidateAsync(InvoicePayment e, InvoicePayment? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be positive.");
        err.When(previous is not null && previous.InvoiceId != e.InvoiceId, nameof(e.InvoiceId), "A payment cannot move to another invoice.");
        var invoice = await ctx.Db.Set<Invoice>().AsNoTracking().FirstOrDefaultAsync(i => i.Id == e.InvoiceId && !i.IsDeleted, ct);
        if (invoice is null || e.IsDeleted) return;
        err.When(invoice.Status == InvoiceStatus.Cancelled, nameof(e.InvoiceId), "The invoice is cancelled.");
        var lines = await ctx.Db.Set<BillingLine>().AsNoTracking().Where(l => l.InvoiceId == invoice.Id && !l.IsDeleted).ToListAsync(ct);
        var total = BillingMath.Totals(lines).TotalMinor;
        var paid = await ctx.Db.Set<InvoicePayment>().AsNoTracking().Where(p => p.InvoiceId == invoice.Id && p.Id != e.Id && !p.IsDeleted).SumAsync(p => (long?)p.AmountMinor, ct) ?? 0;
        err.When(paid + e.AmountMinor > total, nameof(e.AmountMinor), $"More than the amount still due ({Money.ToMajor(Math.Max(0, total - paid)):0.00}).");
    }
}

/// <summary>
/// A new payment records its FinTrack income once (deterministic id + <c>SourceType = InvoicePayment</c>); a deleted payment
/// removes it. REST only – sync clients do the same locally (<c>local_hooks.dart</c>) with the same id.
/// </summary>
public sealed class InvoicePaymentHook : IEntityWriteHook<InvoicePayment>
{
    public async Task OnWritingAsync(InvoicePayment e, InvoicePayment? previous, WriteContext ctx, CancellationToken ct)
    {
        var txId = BillingMath.PaymentTransactionId(e.Id);
        var existing = await ctx.Db.Set<Transaction>().FirstOrDefaultAsync(t => t.Id == txId, ct);
        if (e.IsDeleted)
        {
            if (existing is { IsDeleted: false })
            {
                existing.IsDeleted = true;
                existing.DeletedAtUtc = ctx.NowUtc;
                existing.Version++;
                existing.UpdatedAtUtc = ctx.NowUtc;
                ctx.Db.SyncChanges.Add(new Core360.Domain.Platform.SyncChange { UserId = ctx.UserId, EntityType = nameof(Transaction), EntityId = existing.Id, Version = existing.Version, IsDeleted = true, ChangedAtUtc = ctx.NowUtc });
            }

            return;
        }

        if (existing is not null)
        {
            return; // already recorded – never a second income entry
        }

        var invoice = await ctx.Db.Set<Invoice>().AsNoTracking().FirstAsync(i => i.Id == e.InvoiceId, ct);
        var client = await ctx.Db.Set<Client>().AsNoTracking().Where(c => c.Id == invoice.ClientId).Select(c => c.Name).FirstOrDefaultAsync(ct);
        ctx.SideEffects.Add(new Transaction
        {
            Id = txId,
            TransactionType = TransactionType.Income,
            Status = TransactionStatus.Cleared,
            AmountMinor = e.AmountMinor,
            Currency = invoice.Currency,
            AccountId = e.AccountId,
            Merchant = client,
            OccurredAtUtc = e.ReceivedOn.ToDateTime(new TimeOnly(12, 0), DateTimeKind.Utc),
            Notes = $"Payment for invoice {invoice.Number}",
            SourceType = nameof(InvoicePayment),
            SourceId = e.Id,
        });
    }
}
