namespace Core360.Domain.Common;

/// <param name="BudgetUsedPermille">Expenses as a share of the budget (permille, rounded down); null without a budget.</param>
/// <param name="MarginPermille">Profit as a share of income (permille, rounded toward zero); null without income.</param>
public sealed record ProjectFinanceResult(long IncomeMinor, long ExpenseMinor, long ProfitMinor, int? MarginPermille, long? BudgetMinor, int? BudgetUsedPermille, bool OverBudget);

/// <summary>Project profitability. Mirrors <c>mobile/lib/core/domain/project_finance.dart</c> – keep the vectors identical.</summary>
public static class ProjectFinance
{
    public static ProjectFinanceResult Compute(long? budgetMinor, long incomeMinor, long expenseMinor)
    {
        var profit = incomeMinor - expenseMinor;
        int? margin = incomeMinor <= 0 ? null : (int)(profit * 1000 / incomeMinor);
        int? used = budgetMinor is > 0 ? (int)Math.Min(int.MaxValue, expenseMinor * 1000 / budgetMinor.Value) : null;
        return new ProjectFinanceResult(incomeMinor, expenseMinor, profit, margin, budgetMinor, used, budgetMinor is > 0 && expenseMinor > budgetMinor);
    }
}
