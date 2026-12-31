namespace Core360.Domain.Common;

/// <summary>Unusual-spending checks. Mirrored in mobile/lib/core/domain/personal_finance.dart with the same test vectors.</summary>
public static class SpendingAnomalies
{
    public const int MinHistory = 5;

    /// <summary>Middle value; the mean of the two middle values (rounded down) for an even count.</summary>
    public static long Median(IEnumerable<long> values)
    {
        var s = values.Order().ToList();
        return s.Count == 0 ? 0 : s.Count % 2 == 1 ? s[s.Count / 2] : (s[s.Count / 2 - 1] + s[s.Count / 2]) / 2;
    }

    /// <summary>
    /// The amount above which an expense is unusual for its category: the larger of 3 × median and median + 5 × the median
    /// absolute deviation, but at least <paramref name="floorMinor"/> above the median. Null with fewer than five earlier expenses.
    /// </summary>
    public static long? Threshold(IReadOnlyCollection<long> history, long floorMinor = 50_000)
    {
        if (history.Count < MinHistory) return null;
        var median = Median(history);
        var mad = Median(history.Select(v => Math.Abs(v - median)));
        return Math.Max(Math.Max(3 * median, median + 5 * mad), median + floorMinor);
    }
}

public static class FinancialHealth
{
    /// <summary>Months the liquid money would last at the average monthly expense, one decimal (rounded down). Null without expenses.</summary>
    public static double? EmergencyMonths(long liquidMinor, long monthlyExpenseMinor) =>
        monthlyExpenseMinor <= 0 ? null : Math.Max(0, liquidMinor) * 10 / monthlyExpenseMinor / 10d;

    /// <summary>Share of income in basis points (3500 = 35 %), rounded down towards zero. Null without income.</summary>
    public static int? ShareBps(long partMinor, long incomeMinor) => incomeMinor <= 0 ? null : (int)(partMinor * 10_000 / incomeMinor);

    /// <summary>Money still missing to a fund of <paramref name="targetMonths"/> months of expenses.</summary>
    public static long EmergencyGap(long liquidMinor, long monthlyExpenseMinor, int targetMonths) =>
        Math.Max(0, monthlyExpenseMinor * targetMonths - Math.Max(0, liquidMinor));
}

public sealed record SalaryPlanResult(long CommitmentsMinor, long EssentialsMinor, long EmergencyMinor, long GoalsMinor, long FlexibleMinor, long ShortfallMinor);

/// <summary>
/// A starting point for splitting a salary: commitments first, then usual essentials, then up to half of what is left for the
/// emergency fund until it is full, then what the savings goals need. The rest is flexible. The user changes and confirms it.
/// </summary>
public static class SalaryPlan
{
    public static SalaryPlanResult Suggest(long salaryMinor, long commitmentsMinor, long essentialsMinor, long emergencyGapMinor, long goalsMinor)
    {
        var left = Math.Max(0, salaryMinor);
        long Take(long want)
        {
            var got = Math.Min(left, Math.Max(0, want));
            left -= got;
            return got;
        }

        var commitments = Take(commitmentsMinor);
        var essentials = Take(essentialsMinor);
        var emergency = Take(Math.Min(emergencyGapMinor, left / 2));
        var goals = Take(goalsMinor);
        var shortfall = Math.Max(0, commitmentsMinor) + Math.Max(0, essentialsMinor) - commitments - essentials;
        return new(commitments, essentials, emergency, goals, left, shortfall);
    }
}

public sealed record TaxDeductions(long Section80CMinor = 0, long Section80DMinor = 0, long HomeLoanInterestMinor = 0, long HraExemptMinor = 0, long OtherMinor = 0);

/// <param name="SurchargeApplies">Income above ₹50 lakh: the surcharge is not included in <paramref name="TotalMinor"/>.</param>
public sealed record TaxResult(long TaxableMinor, long SlabTaxMinor, long RebateMinor, long CessMinor, long TotalMinor, bool SurchargeApplies);

/// <summary>
/// Income tax estimate for a salaried resident below 60 in tax year 2026-27 (Income-tax Act 2025, sections 19, 156 and 202).
/// Only salary at slab rates: no capital gains, other special-rate income or surcharge. An estimate, not tax advice.
/// </summary>
public static class IndiaTax
{
    public const string TaxYear = "2026-27";
    private const long Lakh = 10_000_000; // ₹1,00,000 in paise

    private static readonly (long Upper, int Rate)[] NewSlabs =
        [(4 * Lakh, 0), (8 * Lakh, 5), (12 * Lakh, 10), (16 * Lakh, 15), (20 * Lakh, 20), (24 * Lakh, 25), (long.MaxValue, 30)];

    private static readonly (long Upper, int Rate)[] OldSlabs = [(Lakh * 5 / 2, 0), (5 * Lakh, 5), (10 * Lakh, 20), (long.MaxValue, 30)];

    public static TaxResult NewRegime(long grossSalaryMinor)
    {
        var taxable = Math.Max(0, grossSalaryMinor - 75_000_00);
        var tax = SlabTax(taxable, NewSlabs);
        var rebate = taxable <= 12 * Lakh ? Math.Min(tax, 60_000_00) : Math.Max(0, tax - (taxable - 12 * Lakh));
        return Finish(taxable, tax, rebate);
    }

    public static TaxResult OldRegime(long grossSalaryMinor, TaxDeductions d)
    {
        var deductions = 50_000_00 + Math.Clamp(d.Section80CMinor, 0, 150_000_00) + Math.Max(0, d.Section80DMinor)
            + Math.Clamp(d.HomeLoanInterestMinor, 0, 200_000_00) + Math.Max(0, d.HraExemptMinor) + Math.Max(0, d.OtherMinor);
        var taxable = Math.Max(0, grossSalaryMinor - deductions);
        var tax = SlabTax(taxable, OldSlabs);
        return Finish(taxable, tax, taxable <= 5 * Lakh ? Math.Min(tax, 12_500_00) : 0);
    }

    private static TaxResult Finish(long taxable, long tax, long rebate)
    {
        var cess = (tax - rebate) * 4 / 100;
        return new(taxable, tax, rebate, cess, tax - rebate + cess, taxable > 50 * Lakh);
    }

    private static long SlabTax(long taxable, (long Upper, int Rate)[] slabs)
    {
        long tax = 0, lower = 0;
        foreach (var (upper, rate) in slabs)
        {
            if (taxable <= lower) break;
            tax += (Math.Min(taxable, upper) - lower) * rate / 100;
            lower = upper;
        }

        return tax;
    }
}
