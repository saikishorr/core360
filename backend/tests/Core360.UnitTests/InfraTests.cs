using Core360.Domain.Common;
using Core360.Domain.DevDesk;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/infra_test.dart.</summary>
public class InfraTests
{
    private static readonly DateOnly Today = new(2026, 3, 10);

    [Theory]
    [InlineData("2026-03-10", 30, 0, RenewalState.DueSoon)]
    [InlineData("2026-04-09", 30, 30, RenewalState.DueSoon)]
    [InlineData("2026-04-10", 30, 31, RenewalState.Ok)]
    [InlineData("2026-03-09", 30, -1, RenewalState.Overdue)]
    [InlineData("2026-03-11", 0, 1, RenewalState.Ok)]
    [InlineData("2026-03-10", -5, 0, RenewalState.DueSoon)]
    public void Renewal_state(string date, int reminder, int days, RenewalState state) =>
        Assert.Equal((days, state), InfraMath.Renewal(DateOnly.Parse(date), reminder, Today));

    [Fact]
    public void Backups_and_renewal_cycles()
    {
        Assert.Null(InfraMath.NextBackupDue(null, BackupFrequency.Daily));
        Assert.Equal(new DateOnly(2026, 3, 11), InfraMath.NextBackupDue(Today, BackupFrequency.Daily));
        Assert.Equal(new DateOnly(2026, 2, 28), InfraMath.NextBackupDue(new DateOnly(2026, 1, 31), BackupFrequency.Monthly));
        Assert.True(InfraMath.BackupOverdue(null, BackupFrequency.Weekly, Today));
        Assert.False(InfraMath.BackupOverdue(new DateOnly(2026, 3, 9), BackupFrequency.Daily, Today)); // due today
        Assert.True(InfraMath.BackupOverdue(new DateOnly(2026, 3, 8), BackupFrequency.Daily, Today));
        Assert.False(InfraMath.BackupOverdue(new DateOnly(2026, 3, 3), BackupFrequency.Weekly, Today));
        Assert.Equal(new DateOnly(2028, 2, 28), InfraMath.NextRenewal(new DateOnly(2027, 2, 28), RenewalCycle.Yearly));
        Assert.Equal(new DateOnly(2029, 2, 28), InfraMath.NextRenewal(new DateOnly(2028, 2, 29), RenewalCycle.Yearly));
        Assert.Null(InfraMath.NextRenewal(Today, RenewalCycle.OneTime));
        Assert.Equal([99900L, 33300L, 8325L, null, null], new long?[]
        {
            InfraMath.MonthlyCostMinor(99900, RenewalCycle.Monthly), InfraMath.MonthlyCostMinor(99900, RenewalCycle.Quarterly), InfraMath.MonthlyCostMinor(99900, RenewalCycle.Yearly),
            InfraMath.MonthlyCostMinor(null, RenewalCycle.Yearly), InfraMath.MonthlyCostMinor(500, RenewalCycle.OneTime),
        });
    }
}
