using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Finance;

public sealed record AccountBalanceDto(Guid AccountId, string Name, AccountType AccountType, string Currency, long BalanceMinor, bool IncludeInNetWorth);

public sealed record CategoryTotalDto(Guid? CategoryId, string Name, string? ColorHex, long AmountMinor, double Share);

public sealed record BudgetStatusDto(Guid BudgetId, string Name, Guid? CategoryId, long LimitMinor, long SpentMinor, long RemainingMinor, double UsedPercent, bool AlertReached, bool Exceeded);

public sealed record MonthSummaryDto(
    int Year,
    int Month,
    long IncomeMinor,
    long ExpenseMinor,
    long SavingsMinor,
    double SavingsRate,
    IReadOnlyList<CategoryTotalDto> ExpenseByCategory,
    IReadOnlyList<CategoryTotalDto> IncomeByCategory,
    IReadOnlyList<BudgetStatusDto> Budgets);

/// <param name="InvestmentsMinor">Manually valued investments (FDs, gold, PPF… in the Investments list).</param>
/// <param name="PortfolioMinor">Invest360 holdings at their latest recorded price (unpriced holdings at cost – see <c>GET /invest/portfolio</c>).</param>
public sealed record NetWorthDto(long AccountsMinor, long InvestmentsMinor, long LiabilitiesMinor, long ReceivablesMinor, long NetWorthMinor, long PortfolioMinor = 0, long AssetsMinor = 0);

/// <summary>Plain indicators, each with its own definition. There is deliberately no combined score.</summary>
/// <param name="MonthsCounted">Complete months with transactions (at most three) behind the averages.</param>
/// <param name="LiquidMinor">Positive balances of cash, bank and wallet accounts.</param>
/// <param name="EmergencyMonths">Months the liquid money covers at the average monthly expense.</param>
/// <param name="SavingsRateBps">(Income − expenses) ÷ income in basis points.</param>
/// <param name="EmiShareBps">Monthly EMIs of active borrowed loans ÷ average income in basis points.</param>
public sealed record FinancialHealthDto(int MonthsCounted, long LiquidMinor, long AverageIncomeMinor, long AverageExpenseMinor, long MonthlyEmiMinor,
    double? EmergencyMonths, int? SavingsRateBps, int? EmiShareBps);

/// <param name="UsualMinor">Median of the earlier expenses in the category.</param>
public sealed record SpendingAnomalyDto(Guid TransactionId, Guid CategoryId, long AmountMinor, long UsualMinor, long ThresholdMinor, DateTime OccurredAtUtc);

public sealed record TaxComparisonDto(string TaxYear, TaxResult NewRegime, TaxResult OldRegime);

public sealed record CashFlowPointDto(int Year, int Month, long IncomeMinor, long ExpenseMinor, long NetMinor);

/// <summary>
/// Financial read models. Reports count only Income and Expense transactions; transfers and adjustments are
/// excluded so that moving money between own accounts never inflates income or spending.
/// </summary>
/// <param name="Configured">False until a payday is set in the planning profile (then <paramref name="Result"/> is null).</param>
public sealed record SafeToSpendDto(bool Configured, SafeToSpendResult? Result);

public sealed class FinanceService(IAppDbContext db, ICurrentUser currentUser)
{
    public async Task<IReadOnlyList<AccountBalanceDto>> GetBalancesAsync(CancellationToken ct)
    {
        var accounts = await db.Set<FinancialAccount>().AsNoTracking().Where(a => !a.IsDeleted).OrderBy(a => a.SortOrder).ThenBy(a => a.Name).ToListAsync(ct);
        var txs = db.Set<Transaction>().AsNoTracking().Where(t => !t.IsDeleted && t.Status != TransactionStatus.Expected);

        // Aggregate in SQL: credits and debits per account.
        var outgoing = await txs.GroupBy(t => new { t.AccountId, t.TransactionType })
            .Select(g => new { g.Key.AccountId, g.Key.TransactionType, Sum = g.Sum(t => t.AmountMinor) }).ToListAsync(ct);
        var incoming = await txs.Where(t => t.TransactionType == TransactionType.Transfer && t.ToAccountId != null)
            .GroupBy(t => t.ToAccountId!.Value).Select(g => new { AccountId = g.Key, Sum = g.Sum(t => t.AmountMinor) }).ToListAsync(ct);

        return accounts.Select(a =>
        {
            var balance = a.OpeningBalanceMinor;
            foreach (var row in outgoing.Where(o => o.AccountId == a.Id))
            {
                balance += row.TransactionType switch
                {
                    TransactionType.Income or TransactionType.Adjustment or TransactionType.Investment => row.Sum,
                    TransactionType.Expense or TransactionType.Transfer => -row.Sum,
                    _ => 0,
                };
            }

            balance += incoming.Where(i => i.AccountId == a.Id).Sum(i => i.Sum);
            return new AccountBalanceDto(a.Id, a.Name, a.AccountType, a.Currency, balance, a.IncludeInNetWorth);
        }).ToList();
    }

    public async Task<MonthSummaryDto> GetMonthSummaryAsync(int year, int month, CancellationToken ct)
    {
        if (month is < 1 or > 12 || year is < 2000 or > 2100)
        {
            throw ValidationAppException.Single("month", "Invalid month.");
        }

        var (fromUtc, toUtc) = await MonthRangeUtcAsync(year, month, ct);
        var rows = await db.Set<Transaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.Status != TransactionStatus.Expected && t.OccurredAtUtc >= fromUtc && t.OccurredAtUtc < toUtc
                && (t.TransactionType == TransactionType.Income || t.TransactionType == TransactionType.Expense))
            .GroupBy(t => new { t.TransactionType, t.CategoryId })
            .Select(g => new { g.Key.TransactionType, g.Key.CategoryId, Sum = g.Sum(t => t.AmountMinor) })
            .ToListAsync(ct);

        var categories = await db.Set<FinancialCategory>().AsNoTracking().ToDictionaryAsync(c => c.Id, ct);
        var income = rows.Where(r => r.TransactionType == TransactionType.Income).Sum(r => r.Sum);
        var expense = rows.Where(r => r.TransactionType == TransactionType.Expense).Sum(r => r.Sum);

        List<CategoryTotalDto> Breakdown(TransactionType type, long total) => rows.Where(r => r.TransactionType == type)
            .Select(r => r.CategoryId is { } id && categories.TryGetValue(id, out var c)
                ? new CategoryTotalDto(id, c.Name, c.ColorHex, r.Sum, Share(r.Sum, total))
                : new CategoryTotalDto(null, "Uncategorised", null, r.Sum, Share(r.Sum, total)))
            .OrderByDescending(c => c.AmountMinor).ToList();

        var expenseByCategory = Breakdown(TransactionType.Expense, expense);
        var budgets = await GetBudgetStatusAsync(year, month, expenseByCategory, expense, ct);
        var savings = income - expense;
        return new MonthSummaryDto(year, month, income, expense, savings, income == 0 ? 0 : Math.Round(savings / (double)income, 4),
            expenseByCategory, Breakdown(TransactionType.Income, income), budgets);
    }

    public async Task<IReadOnlyList<CashFlowPointDto>> GetCashFlowAsync(int months, CancellationToken ct)
    {
        months = Math.Clamp(months, 1, 36);
        var zone = await ZoneAsync(ct);
        var now = TimeZoneHelper.UtcToLocal(DateTime.UtcNow, zone);
        var start = new DateOnly(now.Year, now.Month, 1).AddMonths(-(months - 1));
        var fromUtc = TimeZoneHelper.LocalToUtc(start, TimeOnly.MinValue, zone);

        var txs = await db.Set<Transaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.Status != TransactionStatus.Expected && t.OccurredAtUtc >= fromUtc
                && (t.TransactionType == TransactionType.Income || t.TransactionType == TransactionType.Expense))
            .Select(t => new { t.OccurredAtUtc, t.TransactionType, t.AmountMinor })
            .ToListAsync(ct);

        return Enumerable.Range(0, months).Select(i =>
        {
            var m = start.AddMonths(i);
            var inMonth = txs.Where(t => TimeZoneHelper.LocalDate(t.OccurredAtUtc, zone) is var d && d.Year == m.Year && d.Month == m.Month).ToList();
            var inc = inMonth.Where(t => t.TransactionType == TransactionType.Income).Sum(t => t.AmountMinor);
            var exp = inMonth.Where(t => t.TransactionType == TransactionType.Expense).Sum(t => t.AmountMinor);
            return new CashFlowPointDto(m.Year, m.Month, inc, exp, inc - exp);
        }).ToList();
    }

    public async Task<NetWorthDto> GetNetWorthAsync(CancellationToken ct)
    {
        var balances = await GetBalancesAsync(ct);
        var accounts = balances.Where(b => b.IncludeInNetWorth).Sum(b => b.BalanceMinor);
        var investments = await db.Set<Investment>().AsNoTracking().Where(i => !i.IsDeleted && !i.IsClosed).SumAsync(i => i.CurrentValueMinor, ct);
        var outstanding = await OutstandingByDirectionAsync(ct);
        var liabilities = outstanding.GetValueOrDefault(LoanDirection.Borrowed);
        var receivables = outstanding.GetValueOrDefault(LoanDirection.Lent);
        var portfolio = await PortfolioValueAsync(ct);
        var items = await db.Set<AssetItem>().AsNoTracking().Where(a => !a.IsDeleted && !a.IsClosed && a.IncludeInNetWorth).Select(a => new { a.Kind, a.ValueMinor }).ToListAsync(ct);
        var assets = items.Where(a => a.Kind != AssetKind.OtherLiability).Sum(a => a.ValueMinor);
        liabilities += items.Where(a => a.Kind == AssetKind.OtherLiability).Sum(a => a.ValueMinor);
        return new NetWorthDto(accounts, investments, liabilities, receivables, accounts + investments + portfolio + assets + receivables - liabilities, portfolio, assets);
    }

    public async Task<FinancialHealthDto> GetHealthAsync(CancellationToken ct)
    {
        var months = (await GetCashFlowAsync(4, ct)).SkipLast(1).Where(m => m.IncomeMinor != 0 || m.ExpenseMinor != 0).ToList();
        var income = months.Count == 0 ? 0 : months.Sum(m => m.IncomeMinor) / months.Count;
        var expense = months.Count == 0 ? 0 : months.Sum(m => m.ExpenseMinor) / months.Count;
        var liquid = (await GetBalancesAsync(ct)).Where(b => b.AccountType is AccountType.Cash or AccountType.Bank or AccountType.DigitalWallet).Sum(b => Math.Max(0, b.BalanceMinor));
        var emi = await db.Set<Loan>().AsNoTracking().Where(l => !l.IsDeleted && l.Status == LoanStatus.Active && l.Direction == LoanDirection.Borrowed).SumAsync(l => l.EmiAmountMinor ?? 0, ct);
        return new FinancialHealthDto(months.Count, liquid, income, expense, emi,
            FinancialHealth.EmergencyMonths(liquid, expense), FinancialHealth.ShareBps(income - expense, income), FinancialHealth.ShareBps(emi, income));
    }

    /// <summary>Expenses of the last 30 days far above the usual amount of their category in the 180 days before.</summary>
    public async Task<IReadOnlyList<SpendingAnomalyDto>> GetAnomaliesAsync(CancellationToken ct)
    {
        var split = DateTime.UtcNow.AddDays(-30);
        var from = split.AddDays(-180);
        var rows = await db.Set<Transaction>().AsNoTracking()
            .Where(t => !t.IsDeleted && t.TransactionType == TransactionType.Expense && t.Status != TransactionStatus.Expected && t.CategoryId != null && t.OccurredAtUtc >= from)
            .Select(t => new { t.Id, CategoryId = t.CategoryId!.Value, t.AmountMinor, t.OccurredAtUtc }).ToListAsync(ct);
        var result = new List<SpendingAnomalyDto>();
        foreach (var group in rows.GroupBy(r => r.CategoryId))
        {
            var history = group.Where(r => r.OccurredAtUtc < split).Select(r => r.AmountMinor).ToList();
            if (SpendingAnomalies.Threshold(history) is not { } threshold) continue;
            result.AddRange(group.Where(r => r.OccurredAtUtc >= split && r.AmountMinor > threshold)
                .Select(r => new SpendingAnomalyDto(r.Id, r.CategoryId, r.AmountMinor, SpendingAnomalies.Median(history), threshold, r.OccurredAtUtc)));
        }

        return result.OrderByDescending(r => r.OccurredAtUtc).ToList();
    }

    public static TaxComparisonDto EstimateTax(long grossSalaryMinor, TaxDeductions deductions)
    {
        if (grossSalaryMinor is < 0 or > 100_000_000_000_00) throw ValidationAppException.Single("grossSalaryMinor", "Enter a yearly salary of zero or more.");
        return new TaxComparisonDto(IndiaTax.TaxYear, IndiaTax.NewRegime(grossSalaryMinor), IndiaTax.OldRegime(grossSalaryMinor, deductions));
    }

    /// <summary>Current value of Invest360 holdings (same rules as the portfolio endpoint).</summary>
    public async Task<long> PortfolioValueAsync(CancellationToken ct)
    {
        var txs = await db.Set<InvestmentTransaction>().AsNoTracking().Where(t => !t.IsDeleted).ToListAsync(ct);
        if (txs.Count == 0) return 0;
        var ids = txs.Select(t => t.InstrumentId).Distinct().ToList();
        var prices = await Invest.InvestService.RecentPricesAsync(db, ids, ct);
        var today = TimeZoneHelper.LocalDate(DateTime.UtcNow, await ZoneAsync(ct));
        return PortfolioMath.Build(txs, prices, today).Totals.ValueMinor;
    }

    /// <summary>Outstanding loan principal = principal minus principal components of paid instalments.</summary>
    public async Task<Dictionary<LoanDirection, long>> OutstandingByDirectionAsync(CancellationToken ct)
    {
        var loans = await db.Set<Loan>().AsNoTracking().Where(l => !l.IsDeleted && l.Status == LoanStatus.Active)
            .Select(l => new { l.Id, l.Direction, l.PrincipalMinor }).ToListAsync(ct);
        var ids = loans.Select(l => l.Id).ToList();
        var repaid = await db.Set<LoanPayment>().AsNoTracking()
            .Where(p => !p.IsDeleted && p.Status == LoanPaymentStatus.Paid && ids.Contains(p.LoanId))
            .GroupBy(p => p.LoanId).Select(g => new { LoanId = g.Key, Sum = g.Sum(p => p.PrincipalComponentMinor) }).ToListAsync(ct);
        return loans.GroupBy(l => l.Direction).ToDictionary(g => g.Key,
            g => g.Sum(l => Math.Max(0, l.PrincipalMinor - (repaid.FirstOrDefault(r => r.LoanId == l.Id)?.Sum ?? 0))));
    }

    private async Task<IReadOnlyList<BudgetStatusDto>> GetBudgetStatusAsync(int year, int month, List<CategoryTotalDto> byCategory, long totalExpense, CancellationToken ct)
    {
        var monthStart = new DateOnly(year, month, 1);
        var budgets = await db.Set<Budget>().AsNoTracking()
            .Where(b => !b.IsDeleted && b.IsActive && (b.Month == null || b.Month == monthStart)).ToListAsync(ct);

        // A month-specific budget overrides the recurring one for the same category.
        var effective = budgets.GroupBy(b => b.CategoryId).Select(g => g.OrderByDescending(b => b.Month.HasValue).First());

        return effective.Select(b =>
        {
            var spent = b.CategoryId is null ? totalExpense : byCategory.Where(c => c.CategoryId == b.CategoryId).Sum(c => c.AmountMinor);
            var used = Math.Round(spent * 100d / b.LimitMinor, 1);
            return new BudgetStatusDto(b.Id, b.Name, b.CategoryId, b.LimitMinor, spent, b.LimitMinor - spent, used, used >= b.AlertThresholdPercent, spent > b.LimitMinor);
        }).OrderByDescending(b => b.UsedPercent).ToList();
    }

    public async Task<(DateTime FromUtc, DateTime ToUtc)> MonthRangeUtcAsync(int year, int month, CancellationToken ct)
    {
        var zone = await ZoneAsync(ct);
        var first = new DateOnly(year, month, 1);
        return (TimeZoneHelper.LocalToUtc(first, TimeOnly.MinValue, zone), TimeZoneHelper.LocalToUtc(first.AddMonths(1), TimeOnly.MinValue, zone));
    }

    /// <summary>Safe-to-spend today in the current pay cycle (same maths as the device).</summary>
    public async Task<SafeToSpendDto> GetSafeToSpendAsync(CancellationToken ct)
    {
        var payday = await db.Set<PlanningProfile>().AsNoTracking().Where(p => !p.IsDeleted).Select(p => p.PaydayDayOfMonth).FirstOrDefaultAsync(ct);
        if (payday is not { } day)
        {
            return new SafeToSpendDto(false, null);
        }

        var zone = await ZoneAsync(ct);
        var today = TimeZoneHelper.LocalDate(DateTime.UtcNow, zone);
        var (start, next) = SafeToSpend.Cycle(day, today);
        var fromUtc = TimeZoneHelper.LocalToUtc(start, TimeOnly.MinValue, zone);
        var toUtc = TimeZoneHelper.LocalToUtc(today.AddDays(1), TimeOnly.MinValue, zone);
        var txs = await db.Set<Transaction>().AsNoTracking().Where(t => !t.IsDeleted && t.OccurredAtUtc >= fromUtc && t.OccurredAtUtc < toUtc).ToListAsync(ct);
        var recurring = await db.Set<RecurringTransaction>().AsNoTracking().Where(r => !r.IsDeleted && r.IsActive && r.NextDueDate < next).ToListAsync(ct);
        var subs = await db.Set<Subscription>().AsNoTracking().Where(s => !s.IsDeleted && s.Status == SubscriptionStatus.Active && s.NextRenewalDate < next).ToListAsync(ct);
        var emis = await db.Set<LoanPayment>().AsNoTracking().Where(p => !p.IsDeleted && p.Status == LoanPaymentStatus.Due && p.DueDate < next).ToListAsync(ct);
        var investments = await db.Set<Investment>().AsNoTracking().Where(i => !i.IsDeleted && !i.IsClosed && i.SipAmountMinor > 0).ToListAsync(ct);
        var goals = await db.Set<SavingsGoal>().AsNoTracking().Where(g => !g.IsDeleted && g.Status == SavingsGoalStatus.Active && g.TargetDate > today).ToListAsync(ct);
        var goalIds = goals.Select(g => g.Id).ToList();
        var contributions = await db.Set<SavingsContribution>().AsNoTracking().Where(c => !c.IsDeleted && goalIds.Contains(c.SavingsGoalId)).ToListAsync(ct);
        var sipPlans = await db.Set<SipPlan>().AsNoTracking().Where(p => !p.IsDeleted && p.Status == SipStatus.Active).ToListAsync(ct);
        return new SafeToSpendDto(true, SafeToSpend.Compute(day, today, zone, txs, recurring, subs, emis, investments, goals, contributions, sipPlans));
    }

    private async Task<TimeZoneInfo> ZoneAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var tz = await db.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.TimeZone).FirstOrDefaultAsync(ct);
        return TimeZoneHelper.Resolve(tz);
    }

    private static double Share(long part, long total) => total == 0 ? 0 : Math.Round(part / (double)total, 4);
}
