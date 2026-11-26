using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/safe_to_spend_test.dart.</summary>
public class SafeToSpendTests
{
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");

    private static DateTime U(string s) => DateTime.Parse(s, null, System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal);

    private static Transaction Tx(TransactionType type, long amount, string atUtc, TransactionStatus status = TransactionStatus.Cleared) =>
        new() { TransactionType = type, AmountMinor = amount, OccurredAtUtc = U(atUtc), Status = status };

    private static readonly Guid Goal = Guid.Parse("ffffffff-0000-0000-0000-000000000001");

    private static List<Transaction> Transactions(bool salary = true) =>
    [
        .. salary ? new[] { Tx(TransactionType.Income, 6_000_000, "2026-03-01T04:30:00Z") } : [],
        Tx(TransactionType.Expense, 1_500_000, "2026-03-02T05:00:00Z"),
        Tx(TransactionType.Expense, 250_000, "2026-03-05T12:00:00Z"),
        Tx(TransactionType.Expense, 30_000, "2026-03-11T07:00:00Z"), // today
        Tx(TransactionType.Transfer, 1_000_000, "2026-03-03T05:00:00Z"), // never spending
        Tx(TransactionType.Expense, 99_999, "2026-03-20T05:00:00Z", TransactionStatus.Expected),
        Tx(TransactionType.Expense, 500_000, "2026-02-28T05:00:00Z"), // previous cycle
    ];

    private static readonly RecurringTransaction[] Recurring =
    [
        new() { Name = "Internet", TransactionType = TransactionType.Expense, AmountMinor = 99_900, Frequency = RecurrenceFrequency.Monthly, NextDueDate = new(2026, 3, 15) },
        new() { Name = "Freelance", TransactionType = TransactionType.Income, AmountMinor = 1_000_000, Frequency = RecurrenceFrequency.Monthly, NextDueDate = new(2026, 3, 25) },
        new() { Name = "Old plan", TransactionType = TransactionType.Expense, AmountMinor = 50_000, Frequency = RecurrenceFrequency.Monthly, NextDueDate = new(2026, 3, 12), IsActive = false },
    ];

    private static readonly Subscription[] Subscriptions =
    [
        new() { Name = "Netflix", AmountMinor = 64_900, BillingCycle = BillingCycle.Monthly, NextRenewalDate = new(2026, 3, 20) },
        new() { Name = "Mobile", Kind = SubscriptionKind.Recharge, AmountMinor = 29_900, ValidityDays = 28, LastPaidOn = new(2026, 3, 1), NextRenewalDate = new(2026, 3, 29) },
        new() { Name = "Cancelled", AmountMinor = 40_000, BillingCycle = BillingCycle.Monthly, NextRenewalDate = new(2026, 3, 15), Status = SubscriptionStatus.Cancelled },
        new() { Name = "Tiffin", AmountMinor = 10_000, BillingCycle = BillingCycle.Weekly, NextRenewalDate = new(2026, 3, 12) },
    ];

    private static readonly LoanPayment[] Emis =
    [
        new() { DueDate = new(2026, 3, 5), AmountMinor = 1_200_000, Status = LoanPaymentStatus.Due }, // overdue, still owed
        new() { DueDate = new(2026, 4, 5), AmountMinor = 1_200_000, Status = LoanPaymentStatus.Due },
        new() { DueDate = new(2026, 2, 5), AmountMinor = 1_200_000, Status = LoanPaymentStatus.Paid },
    ];

    private static readonly Investment[] Investments =
    [
        new() { Name = "Index SIP", SipAmountMinor = 500_000 },
        new() { Name = "Closed SIP", SipAmountMinor = 300_000, IsClosed = true },
    ];

    private static readonly SavingsGoal[] Goals = [new() { Id = Goal, Name = "Bike", TargetAmountMinor = 12_000_000, TargetDate = new(2026, 8, 31) }];

    private static readonly SavingsContribution[] Contributions =
    [
        new() { SavingsGoalId = Goal, AmountMinor = 2_000_000, Date = new(2026, 2, 10) },
        new() { SavingsGoalId = Goal, AmountMinor = 500_000, Date = new(2026, 3, 5) },
    ];

    private static SafeToSpendResult Run(DateOnly today, List<Transaction> tx, int payday = 1) =>
        SafeToSpend.Compute(payday, today, Ist, tx, Recurring, Subscriptions, Emis, Investments, Goals, Contributions);

    [Fact]
    public void Invest360_sip_instalments_of_the_cycle_stay_reserved_and_purchases_are_not_spending()
    {
        var tx = Transactions();
        tx.Add(new Transaction { TransactionType = TransactionType.Investment, AmountMinor = -400_000, OccurredAtUtc = U("2026-03-05T06:30:00Z"), Status = TransactionStatus.Cleared });
        var plans = new[]
        {
            new SipPlan { AmountMinor = 400_000, Frequency = SipFrequency.Monthly, DayOfMonth = 5, StartDate = new(2025, 3, 5), StepUpBps = 1000, Status = SipStatus.Active }, // stepped up once: 440,000
            new SipPlan { AmountMinor = 100_000, Frequency = SipFrequency.Weekly, StartDate = new(2026, 3, 2), Status = SipStatus.Active }, // 2, 9, 16, 23, 30 March
            new SipPlan { AmountMinor = 999_999, Frequency = SipFrequency.Monthly, DayOfMonth = 10, StartDate = new(2026, 1, 1), Status = SipStatus.Paused },
        };
        var baseline = Run(new(2026, 3, 11), Transactions());
        var r = SafeToSpend.Compute(1, new(2026, 3, 11), Ist, tx, Recurring, Subscriptions, Emis, Investments, Goals, Contributions, plans);
        Assert.Equal(baseline.SpentMinor, r.SpentMinor); // the SIP debit is an investment movement, not spending
        Assert.Equal(baseline.CommittedMinor + 440_000 + 5 * 100_000, r.CommittedMinor);
        Assert.Equal(6, r.Upcoming.Count(i => i.Kind == "sip" && i.Name == "SIP instalment"));
    }

    [Fact]
    public void Mid_cycle()
    {
        var r = Run(new(2026, 3, 11), Transactions());
        Assert.Equal((new DateOnly(2026, 3, 1), new DateOnly(2026, 4, 1), 21), (r.CycleStart, r.NextPayday, r.DaysLeft));
        Assert.Equal((6_000_000L, 1_000_000L, 1_780_000L, 30_000L), (r.IncomeMinor, r.UpcomingIncomeMinor, r.SpentMinor, r.SpentTodayMinor));
        Assert.Equal(3_924_700, r.CommittedMinor); // internet, Netflix, recharge, 3 × tiffin, overdue EMI, SIP, ₹20,000 savings
        Assert.Equal(1_325_300, r.AvailableMinor);
        Assert.Equal((63_109L, 33_109L), (r.DailyAllowanceMinor, r.SafeTodayMinor));
        Assert.Equal(
            ["savings:Bike:2026-03-01:2000000", "sip:Index SIP:2026-03-01:500000", "emi:EMI:2026-03-05:1200000", "subscription:Tiffin:2026-03-12:10000", "bill:Internet:2026-03-15:99900",
             "subscription:Tiffin:2026-03-19:10000", "subscription:Netflix:2026-03-20:64900", "income:Freelance:2026-03-25:1000000", "subscription:Tiffin:2026-03-26:10000", "recharge:Mobile:2026-03-29:29900"],
            r.Upcoming.Select(i => $"{i.Kind}:{i.Name}:{i.Date:yyyy-MM-dd}:{i.AmountMinor}"));
    }

    [Fact]
    public void Overspent_values_go_negative_and_round_down()
    {
        var bigToday = Transactions();
        bigToday.Add(Tx(TransactionType.Expense, 2_000_000, "2026-03-11T10:00:00Z"));
        Assert.Equal(-1_966_891, Run(new(2026, 3, 11), bigToday).SafeTodayMinor);

        var noSalary = Run(new(2026, 3, 11), Transactions(salary: false));
        Assert.Equal(-4_674_700, noSalary.AvailableMinor);
        Assert.Equal((-222_605L, -252_605L), (noSalary.DailyAllowanceMinor, noSalary.SafeTodayMinor)); // ⌊−222 604.76⌋
    }

    [Fact]
    public void Payday_rolls_the_cycle_over()
    {
        var tx = Transactions();
        tx.Add(Tx(TransactionType.Income, 6_000_000, "2026-04-01T04:30:00Z"));
        var r = Run(new(2026, 4, 1), tx);
        Assert.Equal((new DateOnly(2026, 4, 1), new DateOnly(2026, 5, 1), 30), (r.CycleStart, r.NextPayday, r.DaysLeft));
        Assert.Equal((6_000_000L, 1_000_000L, 0L), (r.IncomeMinor, r.UpcomingIncomeMinor, r.SpentMinor)); // March spending does not carry over; freelance recurs on 25 April
        Assert.Equal(5_519_700, r.CommittedMinor); // 2 EMIs, 5 × tiffin, savings now ₹23,750 for 4 months
        Assert.Equal((1_480_300L, 49_343L, 49_343L), (r.AvailableMinor, r.DailyAllowanceMinor, r.SafeTodayMinor));
    }

    [Fact]
    public void Payday_is_clamped_to_the_end_of_short_months()
    {
        Assert.Equal((new DateOnly(2026, 1, 31), new DateOnly(2026, 2, 28)), SafeToSpend.Cycle(31, new DateOnly(2026, 2, 15)));
        Assert.Equal((new DateOnly(2026, 2, 28), new DateOnly(2026, 3, 31)), SafeToSpend.Cycle(31, new DateOnly(2026, 2, 28)));
        Assert.Equal((new DateOnly(2026, 3, 31), new DateOnly(2026, 4, 30)), SafeToSpend.Cycle(31, new DateOnly(2026, 3, 31)));
        Assert.Equal((new DateOnly(2026, 3, 25), new DateOnly(2026, 4, 25)), SafeToSpend.Cycle(25, new DateOnly(2026, 4, 24)));
        Assert.Equal(13, Run(new(2026, 2, 15), [], 31).DaysLeft);
    }

    [Fact]
    public void Floor_division_and_recharge_prediction()
    {
        Assert.Equal((3L, -4L, -3L, 0L), (SafeToSpend.FloorDiv(7, 2), SafeToSpend.FloorDiv(-7, 2), SafeToSpend.FloorDiv(-6, 2), SafeToSpend.FloorDiv(0, 5)));
        Assert.Equal(new DateOnly(2026, 3, 29), RechargePredictor.Next(new DateOnly(2026, 3, 1), 28));
        Assert.Equal(new DateOnly(2026, 5, 24), RechargePredictor.Next(new DateOnly(2026, 3, 1), 84));
        Assert.Null(RechargePredictor.Next(null, 28));
        Assert.Null(RechargePredictor.Next(new DateOnly(2026, 3, 1), null));
    }
}
