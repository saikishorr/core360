using Core360.Domain.FinTrack;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

public sealed class FinancialAccountValidator : IEntityValidator<FinancialAccount>
{
    public Task ValidateAsync(FinancialAccount e, FinancialAccount? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.Currency is not { Length: 3 } || !e.Currency.All(char.IsAsciiLetterUpper), nameof(e.Currency), "Currency must be a 3-letter ISO code.");
        err.When(e.AccountNumberLast4 is not null && (e.AccountNumberLast4.Length != 4 || !e.AccountNumberLast4.All(char.IsAsciiDigit)),
            nameof(e.AccountNumberLast4), "Only the last 4 digits of an account number may be stored.");
        err.When(e.CreditLimitMinor is < 0, nameof(e.CreditLimitMinor), "Credit limit cannot be negative.");
        err.When(previous is not null && previous.Currency != e.Currency, nameof(e.Currency), "The currency of an existing account cannot be changed.");
        return Task.CompletedTask;
    }
}

public sealed class FinancialCategoryValidator : IEntityValidator<FinancialCategory>
{
    public async Task ValidateAsync(FinancialCategory e, FinancialCategory? previous, WriteContext ctx, CancellationToken ct)
    {
        if (e.ParentCategoryId is { } parentId)
        {
            var parent = await ctx.Db.Set<FinancialCategory>().AsNoTracking().FirstOrDefaultAsync(c => c.Id == parentId, ct);
            ctx.Errors.When(parent is not null && parent.Kind != e.Kind, nameof(e.ParentCategoryId), "Parent category must be of the same kind.");
            ctx.Errors.When(parent?.ParentCategoryId is not null, nameof(e.ParentCategoryId), "Categories support one level of nesting.");
        }

        if (previous is not null && previous.Kind != e.Kind)
        {
            var used = await ctx.Db.Set<Transaction>().AnyAsync(t => t.CategoryId == e.Id && !t.IsDeleted, ct);
            ctx.Errors.When(used, nameof(e.Kind), "The kind of a category with transactions cannot be changed.");
        }
    }
}

/// <summary>
/// Core money rules. Transfers must move between two distinct accounts in the same currency and never carry an
/// income/expense category, so they can never be counted as income or spending.
/// </summary>
public sealed class TransactionValidator : IEntityValidator<Transaction>
{
    public const long MaxAmountMinor = 1_000_000_000_000_00; // ₹1 lakh crore

    public async Task ValidateAsync(Transaction e, Transaction? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        if (e.TransactionType is TransactionType.Adjustment or TransactionType.Investment)
        {
            err.When(e.AmountMinor == 0, nameof(e.AmountMinor), "Amount cannot be zero.");
        }
        else
        {
            err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be greater than zero.");
        }

        err.When(Math.Abs(e.AmountMinor) > MaxAmountMinor, nameof(e.AmountMinor), "Amount is too large.");
        err.When(e.OccurredAtUtc == default, nameof(e.OccurredAtUtc), "Date is required.");

        var accounts = ctx.Db.Set<FinancialAccount>().AsNoTracking();
        var account = await accounts.FirstOrDefaultAsync(a => a.Id == e.AccountId && !a.IsDeleted, ct);
        if (account is not null)
        {
            err.When(account.Currency != e.Currency, nameof(e.Currency), "Transaction currency must match the account currency.");
        }

        switch (e.TransactionType)
        {
            case TransactionType.Transfer:
                if (e.ToAccountId is not { } toId)
                {
                    err.Add(nameof(e.ToAccountId), "A destination account is required for transfers.");
                }
                else if (toId == e.AccountId)
                {
                    err.Add(nameof(e.ToAccountId), "Source and destination accounts must be different.");
                }
                else
                {
                    var to = await accounts.FirstOrDefaultAsync(a => a.Id == toId && !a.IsDeleted, ct);
                    err.When(to is not null && account is not null && to.Currency != account.Currency, nameof(e.ToAccountId), "Transfers between different currencies are not supported yet.");
                }

                err.When(e.CategoryId is not null, nameof(e.CategoryId), "Transfers cannot have an income or expense category.");
                break;

            case TransactionType.Investment:
                err.When(e.SourceType != nameof(InvestmentTransaction) || e.SourceId is null, nameof(e.TransactionType),
                    "Investment cash movements are created from Invest360 transactions only.");
                err.When(e.ToAccountId is not null, nameof(e.ToAccountId), "Only transfers have a destination account.");
                err.When(e.CategoryId is not null, nameof(e.CategoryId), "Investment cash movements cannot have a category.");
                break;

            case TransactionType.Adjustment:
                err.When(e.ToAccountId is not null, nameof(e.ToAccountId), "Only transfers have a destination account.");
                err.When(e.CategoryId is not null, nameof(e.CategoryId), "Balance adjustments cannot have a category.");
                break;

            default:
                err.When(e.ToAccountId is not null, nameof(e.ToAccountId), "Only transfers have a destination account.");
                if (e.CategoryId is { } categoryId)
                {
                    var category = await ctx.Db.Set<FinancialCategory>().AsNoTracking().FirstOrDefaultAsync(c => c.Id == categoryId, ct);
                    var expected = e.TransactionType == TransactionType.Income ? CategoryKind.Income : CategoryKind.Expense;
                    err.When(category is not null && category.Kind != expected, nameof(e.CategoryId), $"Category must be an {expected.ToString().ToLowerInvariant()} category.");
                }

                break;
        }

        // A source record (salary payout, subscription renewal, EMI) may generate at most one live transaction.
        if (e.SourceId is { } sourceId)
        {
            err.When(string.IsNullOrWhiteSpace(e.SourceType), nameof(e.SourceType), "Source type is required when a source id is set.");
            var duplicate = await ctx.Db.Set<Transaction>().AsNoTracking()
                .AnyAsync(t => t.Id != e.Id && t.SourceType == e.SourceType && t.SourceId == sourceId && !t.IsDeleted, ct);
            err.When(duplicate, nameof(e.SourceId), "A transaction already exists for this source record.");
        }
    }
}

public sealed class RecurringTransactionValidator : IEntityValidator<RecurringTransaction>
{
    public Task ValidateAsync(RecurringTransaction e, RecurringTransaction? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be greater than zero.");
        err.When(e.Interval is < 1 or > 365, nameof(e.Interval), "Interval must be between 1 and 365.");
        err.When(e.EndDate is { } end && end < e.StartDate, nameof(e.EndDate), "End date must be after the start date.");
        err.When(e.TransactionType is TransactionType.Adjustment or TransactionType.Investment, nameof(e.TransactionType), "Adjustments and investment movements cannot recur.");
        err.When(e.TransactionType == TransactionType.Transfer && (e.ToAccountId is null || e.ToAccountId == e.AccountId), nameof(e.ToAccountId), "A different destination account is required for transfers.");
        return Task.CompletedTask;
    }
}

public sealed class BudgetValidator : IEntityValidator<Budget>
{
    public async Task ValidateAsync(Budget e, Budget? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.LimitMinor <= 0, nameof(e.LimitMinor), "Budget limit must be greater than zero.");
        err.When(e.AlertThresholdPercent is < 1 or > 100, nameof(e.AlertThresholdPercent), "Alert threshold must be between 1 and 100.");
        err.When(e.Month is { Day: not 1 }, nameof(e.Month), "Month must be the first day of a month.");
        if (e.CategoryId is { } categoryId)
        {
            var category = await ctx.Db.Set<FinancialCategory>().AsNoTracking().FirstOrDefaultAsync(c => c.Id == categoryId, ct);
            err.When(category is not null && category.Kind != CategoryKind.Expense, nameof(e.CategoryId), "Budgets can only track expense categories.");
        }

        var duplicate = await ctx.Db.Set<Budget>().AsNoTracking().AnyAsync(b =>
            b.Id != e.Id && !b.IsDeleted && b.IsActive && b.CategoryId == e.CategoryId && b.Month == e.Month, ct);
        err.When(e.IsActive && duplicate, nameof(e.CategoryId), "An active budget already exists for this category and month.");
    }
}

public sealed class SavingsGoalValidator : IEntityValidator<SavingsGoal>
{
    public Task ValidateAsync(SavingsGoal e, SavingsGoal? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.TargetAmountMinor <= 0, nameof(e.TargetAmountMinor), "Target amount must be greater than zero.");
        return Task.CompletedTask;
    }
}

public sealed class SavingsContributionValidator : IEntityValidator<SavingsContribution>
{
    public Task ValidateAsync(SavingsContribution e, SavingsContribution? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.AmountMinor == 0, nameof(e.AmountMinor), "Contribution amount cannot be zero.");
        return Task.CompletedTask;
    }
}

public sealed class InvestmentValidator : IEntityValidator<Investment>
{
    public Task ValidateAsync(Investment e, Investment? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.InvestedAmountMinor < 0, nameof(e.InvestedAmountMinor), "Invested amount cannot be negative.");
        err.When(e.CurrentValueMinor < 0, nameof(e.CurrentValueMinor), "Current value cannot be negative.");
        err.When(e.Units is < 0, nameof(e.Units), "Units cannot be negative.");
        err.When(e.InterestRateBps is < 0 or > 10000, nameof(e.InterestRateBps), "Interest rate must be between 0% and 100%.");
        err.When(e.MaturityDate is { } m && m < e.StartDate, nameof(e.MaturityDate), "Maturity date must be after the start date.");
        return Task.CompletedTask;
    }
}

public sealed class LoanValidator : IEntityValidator<Loan>
{
    public Task ValidateAsync(Loan e, Loan? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.PrincipalMinor <= 0, nameof(e.PrincipalMinor), "Principal must be greater than zero.");
        err.When(e.InterestRateBps is < 0 or > 10000, nameof(e.InterestRateBps), "Interest rate must be between 0% and 100%.");
        err.When(e.TenureMonths is < 1 or > 600, nameof(e.TenureMonths), "Tenure must be between 1 and 600 months.");
        err.When(e.EmiDayOfMonth is < 1 or > 31, nameof(e.EmiDayOfMonth), "EMI day must be between 1 and 31.");
        err.When(e.EmiAmountMinor is <= 0, nameof(e.EmiAmountMinor), "EMI amount must be greater than zero.");
        return Task.CompletedTask;
    }
}

public sealed class LoanPaymentValidator : IEntityValidator<LoanPayment>
{
    public Task ValidateAsync(LoanPayment e, LoanPayment? previous, WriteContext ctx, CancellationToken ct)
    {
        var err = ctx.Errors;
        err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Payment amount must be greater than zero.");
        err.When(e.PrincipalComponentMinor < 0 || e.InterestComponentMinor < 0, nameof(e.PrincipalComponentMinor), "Components cannot be negative.");
        err.When(e.PrincipalComponentMinor + e.InterestComponentMinor > e.AmountMinor, nameof(e.PrincipalComponentMinor), "Principal and interest cannot exceed the payment amount.");
        err.When(e.Status == LoanPaymentStatus.Paid && e.PaidDate is null, nameof(e.PaidDate), "Paid date is required for paid instalments.");
        return Task.CompletedTask;
    }
}

public sealed class SubscriptionValidator : IEntityValidator<Subscription>
{
    public Task ValidateAsync(Subscription e, Subscription? previous, WriteContext ctx, CancellationToken ct)
    {
        ctx.Errors.When(e.ValidityDays is < 1 or > 3650, nameof(e.ValidityDays), "Validity must be between 1 and 3650 days.");
        var err = ctx.Errors;
        err.When(e.AmountMinor <= 0, nameof(e.AmountMinor), "Amount must be greater than zero.");
        err.When(e.ReminderDaysBefore is < 0 or > 60, nameof(e.ReminderDaysBefore), "Reminder must be 0-60 days before renewal.");
        if (e.Status == SubscriptionStatus.Cancelled && e.CancelledOn is null)
        {
            e.CancelledOn = DateOnly.FromDateTime(ctx.NowUtc);
        }

        return Task.CompletedTask;
    }
}
