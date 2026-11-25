using Core360.Application.Validation;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

public class ShiftCalculatorTests
{
    private static readonly TimeZoneInfo Ist = TimeZoneHelper.Resolve("Asia/Kolkata");

    [Fact]
    public void Overnight_shift_ends_on_following_date()
    {
        var (start, end) = ShiftCalculator.ToUtcInterval(new DateOnly(2026, 3, 10), new TimeOnly(22, 0), new TimeOnly(6, 0), Ist);

        Assert.Equal(new DateTime(2026, 3, 10, 16, 30, 0, DateTimeKind.Utc), start);
        Assert.Equal(new DateTime(2026, 3, 11, 0, 30, 0, DateTimeKind.Utc), end);
        Assert.Equal(8, (end - start).TotalHours);
    }

    [Fact]
    public void Day_shift_stays_on_same_date()
    {
        var (start, end) = ShiftCalculator.ToUtcInterval(new DateOnly(2026, 3, 10), new TimeOnly(9, 0), new TimeOnly(18, 0), Ist);
        Assert.Equal(9, (end - start).TotalHours);
        Assert.Equal(new DateOnly(2026, 3, 10), TimeZoneHelper.LocalDate(end, Ist));
    }

    [Fact]
    public void Overnight_minutes_are_split_across_local_dates()
    {
        var (start, end) = ShiftCalculator.ToUtcInterval(new DateOnly(2026, 3, 10), new TimeOnly(22, 0), new TimeOnly(6, 0), Ist);
        var shift = new WorkShift { StartUtc = start, EndUtc = end, BreakMinutes = 30, Status = ShiftStatus.Worked };

        Assert.Equal(120, ShiftCalculator.MinutesOnLocalDate(shift, new DateOnly(2026, 3, 10), Ist));
        Assert.Equal(360, ShiftCalculator.MinutesOnLocalDate(shift, new DateOnly(2026, 3, 11), Ist));
        Assert.Equal(450, ShiftCalculator.WorkedMinutes(shift));
    }

    [Fact]
    public void Leave_counts_zero_worked_minutes()
    {
        var shift = new WorkShift { StartUtc = DateTime.UtcNow, EndUtc = DateTime.UtcNow.AddHours(8), Status = ShiftStatus.Leave };
        Assert.Equal(0, ShiftCalculator.WorkedMinutes(shift));
    }
}

public class BalanceCalculatorTests
{
    [Fact]
    public void Transfers_move_money_without_changing_total()
    {
        var bank = new FinancialAccount { OpeningBalanceMinor = 100_000_00 };
        var cash = new FinancialAccount { OpeningBalanceMinor = 0 };
        var txs = new[]
        {
            new Transaction { TransactionType = TransactionType.Transfer, AccountId = bank.Id, ToAccountId = cash.Id, AmountMinor = 5_000_00 },
            new Transaction { TransactionType = TransactionType.Expense, AccountId = cash.Id, AmountMinor = 1_250_50 },
            new Transaction { TransactionType = TransactionType.Income, AccountId = bank.Id, AmountMinor = 50_000_00 },
            new Transaction { TransactionType = TransactionType.Adjustment, AccountId = bank.Id, AmountMinor = -100 },
            new Transaction { TransactionType = TransactionType.Expense, AccountId = bank.Id, AmountMinor = 999_00, IsDeleted = true },
            new Transaction { TransactionType = TransactionType.Expense, AccountId = bank.Id, AmountMinor = 10_00, Status = TransactionStatus.Expected },
        };

        Assert.Equal(144_999_00, BalanceCalculator.Balance(bank, txs));
        Assert.Equal(3_749_50, BalanceCalculator.Balance(cash, txs));
    }
}

public class EmiCalculatorTests
{
    [Fact]
    public void Emi_matches_standard_formula()
    {
        // ₹10,00,000 at 9% for 5 years -> ₹20,758.36 per month.
        Assert.Equal(20_758_36, EmiCalculator.MonthlyEmi(10_00_000_00, 900, 60));
    }

    [Fact]
    public void Schedule_repays_exact_principal()
    {
        var schedule = EmiCalculator.Schedule(5_00_000_00, 1050, 24, new DateOnly(2026, 1, 5));
        Assert.Equal(24, schedule.Count);
        Assert.Equal(5_00_000_00, schedule.Sum(i => i.PrincipalMinor));
        Assert.Equal(0, schedule[^1].ClosingBalanceMinor);
        Assert.Equal(new DateOnly(2027, 12, 5), schedule[^1].DueDate);
    }

    [Fact]
    public void Zero_interest_divides_principal()
    {
        Assert.Equal(10_000_00, EmiCalculator.MonthlyEmi(1_20_000_00, 0, 12));
    }
}

public class HabitCalculatorTests
{
    [Fact]
    public void Streak_counts_consecutive_days_and_tolerates_incomplete_today()
    {
        var habit = new Habit { StartDate = new DateOnly(2026, 1, 1), TargetCount = 1 };
        var today = new DateOnly(2026, 1, 10);
        var logs = Enumerable.Range(5, 5).Select(d => new HabitLog { HabitId = habit.Id, Date = new DateOnly(2026, 1, d), Count = 1 }).ToList();

        Assert.Equal(5, HabitCalculator.CurrentDailyStreak(habit, logs, today));
        logs.Add(new HabitLog { Date = today, Count = 1 });
        Assert.Equal(6, HabitCalculator.CurrentDailyStreak(habit, logs, today));
    }

    [Fact]
    public void Unscheduled_days_do_not_break_streak()
    {
        // Weekdays only: Mon..Fri = bits 0..4
        var habit = new Habit { StartDate = new DateOnly(2026, 1, 1), DaysOfWeekMask = 0b0011111 };
        var friday = new DateOnly(2026, 1, 9);
        var monday = new DateOnly(2026, 1, 12);
        var logs = new[] { new HabitLog { Date = friday, Count = 1 }, new HabitLog { Date = monday, Count = 1 } };

        Assert.Equal(2, HabitCalculator.CurrentDailyStreak(habit, logs, monday));
    }
}

public class RecurrenceTests
{
    [Theory]
    [InlineData("FREQ=DAILY", true)]
    [InlineData("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE,FR", true)]
    [InlineData("FREQ=MONTHLY;BYMONTHDAY=1,15", true)]
    [InlineData("INTERVAL=2", false)]
    [InlineData("FREQ=HOURLY", false)]
    [InlineData("FREQ=WEEKLY;BYDAY=XX", false)]
    public void Validates_supported_rrule_subset(string rule, bool expected) => Assert.Equal(expected, RecurrenceRules.IsValid(rule));

    [Fact]
    public void Next_occurrence_follows_rule()
    {
        var friday = new DateTime(2026, 1, 9, 9, 0, 0, DateTimeKind.Utc);
        Assert.Equal(new DateTime(2026, 1, 12, 9, 0, 0, DateTimeKind.Utc), RecurrenceRules.Next("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", friday));
        Assert.Equal(friday.AddDays(2), RecurrenceRules.Next("FREQ=DAILY;INTERVAL=2", friday));
        Assert.Null(RecurrenceRules.Next("FREQ=DAILY;UNTIL=20260109", friday.AddDays(1)));
    }

    [Fact]
    public void Monthly_cost_normalises_billing_cycles()
    {
        Assert.Equal(100_00, RecurrenceCalculator.MonthlyCost(1_200_00, BillingCycle.Yearly));
        Assert.Equal(433_33, RecurrenceCalculator.MonthlyCost(100_00, BillingCycle.Weekly));
        Assert.Equal(new DateOnly(2026, 2, 28), RecurrenceCalculator.NextRenewal(new DateOnly(2026, 1, 31), BillingCycle.Monthly));
    }

    [Fact]
    public void Savings_pace_spreads_the_remaining_amount_until_the_target_date()
    {
        // Rs 1,50,000 to save before 1 Feb 2027, starting 24 Nov 2026 (69 days).
        var pace = SavingsPlanCalculator.Pace(150_000_00, new DateOnly(2026, 11, 24), new DateOnly(2027, 2, 1))!;
        Assert.Equal(69, pace.DaysLeft);
        Assert.Equal(2_173_92, pace.PerDayMinor);
        Assert.Equal(15_217_40, pace.PerWeekMinor);
        Assert.Equal(66_123_19, pace.PerMonthMinor);
        Assert.Equal(1_000_00, SavingsPlanCalculator.Pace(1_000_00, new DateOnly(2026, 1, 1), new DateOnly(2026, 1, 3))!.PerWeekMinor);
        Assert.Null(SavingsPlanCalculator.Pace(0, new DateOnly(2026, 1, 1), new DateOnly(2026, 2, 1)));
        Assert.Null(SavingsPlanCalculator.Pace(100, new DateOnly(2026, 2, 1), new DateOnly(2026, 2, 1)));
    }

    [Fact]
    public void Money_conversion_is_exact()
    {
        Assert.Equal(1999, Money.FromMajor(19.99m));
        Assert.Equal(0.1m + 0.2m, Money.ToMajor(Money.FromMajor(0.1m) + Money.FromMajor(0.2m)));
    }
}
