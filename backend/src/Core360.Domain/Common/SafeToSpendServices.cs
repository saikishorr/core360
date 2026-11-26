using Core360.Domain.FinTrack;

namespace Core360.Domain.Common;

/// <param name="Kind">income · bill · subscription · recharge · emi · sip · savings.</param>
public sealed record CashItem(string Kind, string Name, DateOnly Date, long AmountMinor);

/// <param name="AvailableMinor">Income this cycle (received + recurring still due) − spending before today − commitments still due.</param>
/// <param name="DailyAllowanceMinor">⌊available ÷ days left (today included)⌋ – may be negative when overspent.</param>
/// <param name="SafeTodayMinor">Allowance − spent today. Negative = over today's allowance.</param>
public sealed record SafeToSpendResult(
    DateOnly CycleStart,
    DateOnly NextPayday,
    int DaysLeft,
    long IncomeMinor,
    long UpcomingIncomeMinor,
    long SpentMinor,
    long SpentTodayMinor,
    long CommittedMinor,
    long AvailableMinor,
    long DailyAllowanceMinor,
    long SafeTodayMinor,
    IReadOnlyList<CashItem> Upcoming);

/// <summary>
/// Safe-to-spend for today within the pay cycle. Mirrors <c>mobile/lib/core/domain/safe_to_spend.dart</c> – same vectors.
/// Transfers and adjustments never count as income or spending; expected transactions are ignored. SIPs and savings-goal
/// contributions are set aside in full every cycle (they are usually transfers, which are not spending).
/// </summary>
public static class SafeToSpend
{
    public static DateOnly PaydayIn(int year, int month, int day) => new(year, month, Math.Min(Math.Max(1, day), DateTime.DaysInMonth(year, month)));

    /// <summary>The cycle containing <paramref name="today"/>: [last payday ≤ today, next payday).</summary>
    public static (DateOnly Start, DateOnly Next) Cycle(int paydayDay, DateOnly today)
    {
        var current = PaydayIn(today.Year, today.Month, paydayDay);
        var nextMonth = today.AddMonths(1);
        var prevMonth = today.AddMonths(-1);
        return today >= current
            ? (current, PaydayIn(nextMonth.Year, nextMonth.Month, paydayDay))
            : (PaydayIn(prevMonth.Year, prevMonth.Month, paydayDay), current);
    }

    public static long FloorDiv(long a, long b) => a / b - (a % b != 0 && (a < 0) != (b < 0) ? 1 : 0);

    private static long CeilDiv(long a, long b) => (a + b - 1) / b;

    /// <summary>Occurrences of a repeating date in [from, until), starting at <paramref name="first"/>.</summary>
    private static IEnumerable<DateOnly> Occurrences(DateOnly first, Func<DateOnly, DateOnly> step, DateOnly from, DateOnly until, DateOnly? end = null)
    {
        var d = first;
        for (var guard = 0; d < until && guard < 400; guard++, d = step(d))
        {
            if (end is { } e && d > e)
            {
                yield break;
            }

            if (d >= from)
            {
                yield return d;
            }
        }
    }

    public static SafeToSpendResult Compute(
        int paydayDay,
        DateOnly today,
        TimeZoneInfo zone,
        IEnumerable<Transaction> transactions,
        IEnumerable<RecurringTransaction> recurring,
        IEnumerable<Subscription> subscriptions,
        IEnumerable<LoanPayment> loanPayments,
        IEnumerable<Investment> investments,
        IEnumerable<SavingsGoal> goals,
        IEnumerable<SavingsContribution> contributions,
        IEnumerable<SipPlan>? sipPlans = null)
    {
        var (start, next) = Cycle(paydayDay, today);
        var daysLeft = next.DayNumber - today.DayNumber;
        var counted = transactions.Where(t => !t.IsDeleted && t.Status != TransactionStatus.Expected)
            .Select(t => (t.TransactionType, t.AmountMinor, Date: TimeZoneHelper.LocalDate(t.OccurredAtUtc, zone)))
            .Where(t => t.Date >= start && t.Date <= today).ToList();
        var income = counted.Where(t => t.TransactionType == TransactionType.Income).Sum(t => t.AmountMinor);
        var spent = counted.Where(t => t.TransactionType == TransactionType.Expense).Sum(t => t.AmountMinor);
        var spentToday = counted.Where(t => t.TransactionType == TransactionType.Expense && t.Date == today).Sum(t => t.AmountMinor);

        var items = new List<CashItem>();
        foreach (var r in recurring.Where(r => !r.IsDeleted && r.IsActive && r.TransactionType is TransactionType.Income or TransactionType.Expense))
        {
            foreach (var d in Occurrences(r.NextDueDate, x => RecurrenceCalculator.Next(x, r.Frequency, r.Interval), today, next, r.EndDate))
            {
                items.Add(new(r.TransactionType == TransactionType.Income ? "income" : "bill", r.Name, d, r.AmountMinor));
            }
        }

        foreach (var s in subscriptions.Where(s => !s.IsDeleted && s.Status == SubscriptionStatus.Active))
        {
            var kind = s.Kind switch { SubscriptionKind.Recharge => "recharge", SubscriptionKind.Bill => "bill", _ => "subscription" };
            var validity = s.ValidityDays ?? 0;
            var cycle = s.BillingCycle;
            Func<DateOnly, DateOnly> step = validity > 0 ? x => x.AddDays(validity) : x => RecurrenceCalculator.NextRenewal(x, cycle);
            foreach (var d in Occurrences(s.NextRenewalDate, step, today, next))
            {
                items.Add(new(kind, s.Name, d, s.AmountMinor));
            }
        }

        // Unpaid EMIs due before the next payday, including overdue ones.
        items.AddRange(loanPayments.Where(p => !p.IsDeleted && p.Status == LoanPaymentStatus.Due && p.DueDate < next)
            .Select(p => new CashItem("emi", "EMI", p.DueDate, p.AmountMinor)));

        items.AddRange(investments.Where(i => !i.IsDeleted && !i.IsClosed && i.SipAmountMinor is > 0)
            .Select(i => new CashItem("sip", i.Name, start, i.SipAmountMinor!.Value)));

        // Invest360 SIPs: every instalment of this pay cycle stays reserved (a SIP purchase is an investment movement, not spending,
        // so it never reduces "spent" – reserving it is what keeps it out of safe-to-spend).
        foreach (var plan in (sipPlans ?? []).Where(p => !p.IsDeleted && p.Status == SipStatus.Active))
        {
            items.AddRange(InvestMath.SipDates(plan.Frequency, plan.DayOfMonth, plan.StartDate, plan.EndDate, start, next.AddDays(-1))
                .Select(d => new CashItem("sip", "SIP instalment", d, InvestMath.SipAmountOn(plan, d))));
        }

        var contributionList = contributions.Where(c => !c.IsDeleted).ToList();
        foreach (var g in goals.Where(g => !g.IsDeleted && g.Status == SavingsGoalStatus.Active && g.TargetDate is { } td && td > today))
        {
            var savedBefore = contributionList.Where(c => c.SavingsGoalId == g.Id && c.Date < start).Sum(c => c.AmountMinor);
            var remaining = g.TargetAmountMinor - savedBefore;
            if (remaining <= 0)
            {
                continue;
            }

            var target = g.TargetDate!.Value;
            var months = Math.Max(1, (target.Year - today.Year) * 12 + target.Month - today.Month);
            items.Add(new("savings", g.Name, start, CeilDiv(remaining, months)));
        }

        var upcomingIncome = items.Where(i => i.Kind == "income").Sum(i => i.AmountMinor);
        var committed = items.Where(i => i.Kind != "income").Sum(i => i.AmountMinor);
        var available = income + upcomingIncome - (spent - spentToday) - committed;
        var allowance = FloorDiv(available, daysLeft);
        var ordered = items.OrderBy(i => i.Date).ThenBy(i => i.Name, StringComparer.Ordinal).ThenBy(i => i.Kind, StringComparer.Ordinal).ToList();
        return new SafeToSpendResult(start, next, daysLeft, income, upcomingIncome, spent, spentToday, committed, available, allowance, allowance - spentToday, ordered);
    }
}

/// <summary>Prepaid recharge prediction: next due = last recharge + plan validity. Same on the device.</summary>
public static class RechargePredictor
{
    public static DateOnly? Next(DateOnly? lastPaidOn, int? validityDays) =>
        lastPaidOn is { } d && validityDays is { } v && v > 0 ? d.AddDays(v) : null;
}
