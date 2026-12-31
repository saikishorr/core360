using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/personal_finance_test.dart.</summary>
public class PersonalFinanceTests
{
    [Fact]
    public void Unusual_spending_threshold()
    {
        Assert.Equal(0, SpendingAnomalies.Median([]));
        Assert.Equal(25, SpendingAnomalies.Median([40, 10, 30, 20]));
        Assert.Null(SpendingAnomalies.Threshold([100, 100, 100, 100]));
        Assert.Equal(60_000, SpendingAnomalies.Threshold([10_000, 10_000, 10_000, 10_000, 10_000]));
        Assert.Equal(300_000, SpendingAnomalies.Threshold([100_000, 90_000, 110_000, 100_000, 105_000]));
        Assert.Equal(700_000, SpendingAnomalies.Threshold([100_000, 200_000, 300_000, 50_000, 200_000, 100_000, 400_000]));
    }

    [Theory]
    [InlineData(600_000, 100_000, 6.0)]
    [InlineData(199_999, 100_000, 1.9)]
    [InlineData(-5, 100_000, 0.0)]
    [InlineData(5, 0, null)]
    public void Emergency_months(long liquid, long expense, double? months) => Assert.Equal(months, FinancialHealth.EmergencyMonths(liquid, expense));

    [Fact]
    public void Shares_and_gap()
    {
        Assert.Equal(3_333, FinancialHealth.ShareBps(1, 3));
        Assert.Equal(-2_500, FinancialHealth.ShareBps(-25, 100));
        Assert.Null(FinancialHealth.ShareBps(1, 0));
        Assert.Equal(400_000, FinancialHealth.EmergencyGap(200_000, 100_000, 6));
        Assert.Equal(0, FinancialHealth.EmergencyGap(900_000, 100_000, 6));
        Assert.Equal(600_000, FinancialHealth.EmergencyGap(-1, 100_000, 6));
    }

    [Fact]
    public void Salary_plan_suggestion()
    {
        Assert.Equal(new SalaryPlanResult(20_000, 30_000, 25_000, 10_000, 15_000, 0), SalaryPlan.Suggest(100_000, 20_000, 30_000, 300_000, 10_000));
        Assert.Equal(new SalaryPlanResult(20_000, 30_000, 5_000, 10_000, 35_000, 0), SalaryPlan.Suggest(100_000, 20_000, 30_000, 5_000, 10_000));
        Assert.Equal(new SalaryPlanResult(80_000, 20_000, 0, 0, 0, 10_000), SalaryPlan.Suggest(100_000, 80_000, 30_000, 5_000, 10_000));
        Assert.Equal(new SalaryPlanResult(0, 0, 0, 0, 0, 0), SalaryPlan.Suggest(0, 0, 0, 5, 5));
    }

    // Rupees: gross, new-regime total, old-regime total (150000 under 80C).
    [Theory]
    [InlineData(400_000, 0, 0)]
    [InlineData(1_275_000, 0, 140_400)]
    [InlineData(1_285_000, 10_400, 143_520)]
    [InlineData(1_500_000, 97_500, 210_600)]
    [InlineData(2_500_000, 319_800, 522_600)]
    public void Income_tax_2026_27(long gross, long newTotal, long oldTotal)
    {
        Assert.Equal(newTotal * 100, IndiaTax.NewRegime(gross * 100).TotalMinor);
        Assert.Equal(oldTotal * 100, IndiaTax.OldRegime(gross * 100, new TaxDeductions(Section80CMinor: 200_000_00)).TotalMinor);
    }

    [Fact]
    public void Income_tax_surcharge_is_flagged_not_calculated()
    {
        Assert.False(IndiaTax.NewRegime(5_075_000_00).SurchargeApplies);
        Assert.True(IndiaTax.NewRegime(5_075_001_00).SurchargeApplies);
    }
}
