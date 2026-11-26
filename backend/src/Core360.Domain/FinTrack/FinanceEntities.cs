using Core360.Domain.Common;

namespace Core360.Domain.FinTrack;

public enum AccountType { Cash, Bank, CreditCard, DigitalWallet, Investment, Loan, Custom }

public sealed class FinancialAccount : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public AccountType AccountType { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    /// <summary>Opening balance in minor units. Credit cards normally open at zero or negative (amount owed).</summary>
    public long OpeningBalanceMinor { get; set; }

    public DateOnly OpeningDate { get; set; }

    public string? Institution { get; set; }

    /// <summary>Only the last four digits are ever stored.</summary>
    public string? AccountNumberLast4 { get; set; }

    public long? CreditLimitMinor { get; set; }

    public string? ColorHex { get; set; }

    public string? Icon { get; set; }

    public bool IncludeInNetWorth { get; set; } = true;

    public bool IsArchived { get; set; }

    public double SortOrder { get; set; }
}

public enum CategoryKind { Income, Expense }

public sealed class FinancialCategory : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public CategoryKind Kind { get; set; }

    public Guid? ParentCategoryId { get; set; }

    public string? Icon { get; set; }

    public string? ColorHex { get; set; }

    public bool IsArchived { get; set; }
}

/// <summary>
/// Income and Expense change one account. Transfer moves money between two of the user's accounts and is
/// never counted as income or expense. Adjustment corrects a balance (signed amount) and is excluded from reports.
/// </summary>
/// Investment = cash moved into (negative) or out of (positive) Invest360 holdings: signed like an adjustment, never income or
/// expense, generated only from an InvestmentTransaction (SourceType "InvestmentTransaction").
public enum TransactionType { Income, Expense, Transfer, Adjustment, Investment }

public enum TransactionStatus { Cleared, Pending, Expected }

public enum PaymentMethod { Cash, Upi, DebitCard, CreditCard, NetBanking, Cheque, Wallet, AutoDebit, Other }

public sealed class Transaction : UserOwnedEntity
{
    public TransactionType TransactionType { get; set; }

    public TransactionStatus Status { get; set; }

    /// <summary>Positive amount in minor units. Only adjustments may be negative.</summary>
    public long AmountMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public Guid AccountId { get; set; }

    /// <summary>Destination account for transfers.</summary>
    public Guid? ToAccountId { get; set; }

    public Guid? CategoryId { get; set; }

    public DateTime OccurredAtUtc { get; set; }

    public string? Merchant { get; set; }

    public PaymentMethod? PaymentMethod { get; set; }

    public string? Notes { get; set; }

    public string? Tags { get; set; }

    public Guid? RecurringTransactionId { get; set; }

    /// <summary>Record that generated this transaction (e.g. SalaryRecord, Subscription, LoanPayment). Unique per user to prevent duplicates.</summary>
    /// <summary>DevDesk project this income or expense belongs to (project profitability).</summary>
    public Guid? ProjectId { get; set; }

    public string? SourceType { get; set; }

    public Guid? SourceId { get; set; }
}

public enum RecurrenceFrequency { Daily, Weekly, Monthly, Quarterly, Yearly }

public sealed class RecurringTransaction : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public TransactionType TransactionType { get; set; }

    public long AmountMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public Guid AccountId { get; set; }

    public Guid? ToAccountId { get; set; }

    public Guid? CategoryId { get; set; }

    public RecurrenceFrequency Frequency { get; set; }

    public int Interval { get; set; } = 1;

    public DateOnly StartDate { get; set; }

    public DateOnly NextDueDate { get; set; }

    public DateOnly? EndDate { get; set; }

    public bool AutoPost { get; set; }

    public string? Merchant { get; set; }

    public string? Notes { get; set; }

    public bool IsActive { get; set; } = true;
}

public sealed class Budget : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    /// <summary>Null = overall monthly budget across all expense categories.</summary>
    public Guid? CategoryId { get; set; }

    public long LimitMinor { get; set; }

    /// <summary>First day of the month the budget applies to. Null = recurring every month.</summary>
    public DateOnly? Month { get; set; }

    /// <summary>Percentage of the limit at which an alert is raised (1-100).</summary>
    public int AlertThresholdPercent { get; set; } = 80;

    public bool IsActive { get; set; } = true;
}

public enum SavingsGoalStatus { Active, Achieved, Paused, Cancelled }

public sealed class SavingsGoal : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public string? Description { get; set; }

    public long TargetAmountMinor { get; set; }

    public DateOnly? TargetDate { get; set; }

    public Guid? LinkedAccountId { get; set; }

    public SavingsGoalStatus Status { get; set; }

    public string? Icon { get; set; }

    public string? ColorHex { get; set; }
}

public sealed class SavingsContribution : UserOwnedEntity
{
    public Guid SavingsGoalId { get; set; }

    /// <summary>Positive = contribution, negative = withdrawal.</summary>
    public long AmountMinor { get; set; }

    public DateOnly Date { get; set; }

    public Guid? TransactionId { get; set; }

    public string? Notes { get; set; }
}

public enum InvestmentType { MutualFund, Sip, Stock, FixedDeposit, RecurringDeposit, Gold, Ppf, Nps, Bond, RealEstate, Other }

public sealed class Investment : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public InvestmentType InvestmentType { get; set; }

    public string? Institution { get; set; }

    public long InvestedAmountMinor { get; set; }

    /// <summary>Manually recorded current valuation. No live market data in the MVP.</summary>
    public long CurrentValueMinor { get; set; }

    public DateOnly? ValuationDate { get; set; }

    public decimal? Units { get; set; }

    /// <summary>Annual rate in basis points for fixed-income instruments (725 = 7.25%).</summary>
    public int? InterestRateBps { get; set; }

    /// <summary>Monthly SIP instalment, if any.</summary>
    public long? SipAmountMinor { get; set; }

    public DateOnly StartDate { get; set; }

    public DateOnly? MaturityDate { get; set; }

    public Guid? AccountId { get; set; }

    public string? Notes { get; set; }

    public bool IsClosed { get; set; }
}

public enum LoanDirection { Borrowed, Lent }

public enum LoanKind { HomeLoan, VehicleLoan, PersonalLoan, EducationLoan, CreditCardEmi, Informal, Other }

public enum LoanStatus { Active, Closed, Defaulted }

public sealed class Loan : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public LoanDirection Direction { get; set; }

    public LoanKind LoanKind { get; set; }

    public string? Counterparty { get; set; }

    public long PrincipalMinor { get; set; }

    /// <summary>Annual interest rate in basis points.</summary>
    public int InterestRateBps { get; set; }

    public int? TenureMonths { get; set; }

    public DateOnly StartDate { get; set; }

    public long? EmiAmountMinor { get; set; }

    public int? EmiDayOfMonth { get; set; }

    public Guid? AccountId { get; set; }

    public LoanStatus Status { get; set; }

    public string? Notes { get; set; }
}

public enum LoanPaymentStatus { Due, Paid, Missed, Skipped }

public sealed class LoanPayment : UserOwnedEntity
{
    public Guid LoanId { get; set; }

    public DateOnly DueDate { get; set; }

    public DateOnly? PaidDate { get; set; }

    public long AmountMinor { get; set; }

    public long PrincipalComponentMinor { get; set; }

    public long InterestComponentMinor { get; set; }

    public LoanPaymentStatus Status { get; set; }

    public Guid? TransactionId { get; set; }

    public string? Notes { get; set; }
}

public enum BillingCycle { Weekly, Monthly, Quarterly, HalfYearly, Yearly }

public enum SubscriptionStatus { Active, Paused, Cancelled }

/// <summary>Recharge = prepaid plan with a validity in days (mobile, DTH, data); Bill = postpaid/utility.</summary>
public enum SubscriptionKind { Subscription, Recharge, Bill }

public sealed class Subscription : UserOwnedEntity
{
    public string Name { get; set; } = string.Empty;

    public long AmountMinor { get; set; }

    public string Currency { get; set; } = Money.DefaultCurrency;

    public BillingCycle BillingCycle { get; set; }

    public DateOnly NextRenewalDate { get; set; }

    public Guid? AccountId { get; set; }

    public Guid? CategoryId { get; set; }

    public SubscriptionStatus Status { get; set; }

    public DateOnly? CancelledOn { get; set; }

    public int ReminderDaysBefore { get; set; } = 3;

    public SubscriptionKind Kind { get; set; }

    /// <summary>Recharges: plan validity in days (e.g. 28, 84). With <see cref="LastPaidOn"/> it predicts the next due date.</summary>
    public int? ValidityDays { get; set; }

    public DateOnly? LastPaidOn { get; set; }

    public string? Url { get; set; }

    public string? Notes { get; set; }
}
