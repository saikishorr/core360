using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/project_finance_test.dart.</summary>
public class ProjectFinanceTests
{
    [Fact]
    public void Profit_margin_and_budget()
    {
        Assert.Equal(new ProjectFinanceResult(1000000, 250000, 750000, 750, 500000, 500, false), ProjectFinance.Compute(500000, 1000000, 250000));
        Assert.Equal(new ProjectFinanceResult(300000, 450000, -150000, -500, 400000, 1125, true), ProjectFinance.Compute(400000, 300000, 450000));
        Assert.Equal(new ProjectFinanceResult(0, 12000, -12000, null, null, null, false), ProjectFinance.Compute(null, 0, 12000));
        Assert.Equal(new ProjectFinanceResult(0, 0, 0, null, 0, null, false), ProjectFinance.Compute(0, 0, 0)); // zero budget = no budget
        Assert.Equal(333, ProjectFinance.Compute(null, 300, 200).MarginPermille); // 100/300 → 333
        Assert.Equal(-333, ProjectFinance.Compute(null, 300, 400).MarginPermille); // toward zero
    }
}
