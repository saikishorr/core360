using Core360.Domain.Common;
using Core360.Domain.DevDesk;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/deployment_test.dart.</summary>
public class DeploymentTests
{
    private static readonly DateTime Now = new(2026, 3, 10, 12, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void Timestamps_follow_status()
    {
        var d = new Deployment { Status = DeploymentStatus.Planned, DeployedAtUtc = Now, FinishedAtUtc = Now };
        DeploymentRules.Normalize(d, Now);
        Assert.Equal(((DateTime?)null, (DateTime?)null), (d.DeployedAtUtc, d.FinishedAtUtc));
        d.Status = DeploymentStatus.InProgress;
        DeploymentRules.Normalize(d, Now);
        Assert.Equal((Now, (DateTime?)null), (d.DeployedAtUtc!.Value, d.FinishedAtUtc));
        d.Status = DeploymentStatus.Succeeded;
        DeploymentRules.Normalize(d, Now.AddMinutes(12));
        Assert.Equal((Now, Now.AddMinutes(12)), (d.DeployedAtUtc!.Value, d.FinishedAtUtc!.Value));
        var backwards = new Deployment { Status = DeploymentStatus.Failed, DeployedAtUtc = Now, FinishedAtUtc = Now.AddHours(-1) };
        DeploymentRules.Normalize(backwards, Now);
        Assert.Equal(Now, backwards.FinishedAtUtc);
        var cancelled = new Deployment { Status = DeploymentStatus.Cancelled, DeployedAtUtc = Now, FinishedAtUtc = Now };
        DeploymentRules.Normalize(cancelled, Now);
        Assert.Equal((Now, (DateTime?)null), (cancelled.DeployedAtUtc!.Value, cancelled.FinishedAtUtc));
    }

    [Fact]
    public void Checklist_progress_counts_task_list_items()
    {
        Assert.Equal((2, 4), DeploymentRules.ChecklistProgress("- [x] Tests pass\n- [ ] Backup taken\n  * [X] Migrations reviewed\nNot an item\n- [ ] Notes\n- [] broken"));
        Assert.Equal((0, 0), DeploymentRules.ChecklistProgress(null));
    }

    [Fact]
    public void Stats_success_rate_and_scheduled()
    {
        var list = new[]
        {
            new Deployment { Status = DeploymentStatus.Succeeded },
            new Deployment { Status = DeploymentStatus.Succeeded },
            new Deployment { Status = DeploymentStatus.Failed },
            new Deployment { Status = DeploymentStatus.RolledBack },
            new Deployment { Status = DeploymentStatus.Planned, ScheduledAtUtc = Now.AddDays(1) },
            new Deployment { Status = DeploymentStatus.Planned, ScheduledAtUtc = Now.AddDays(-1) },
            new Deployment { Status = DeploymentStatus.Cancelled },
            new Deployment { Status = DeploymentStatus.Succeeded, IsDeleted = true },
        };
        Assert.Equal(new DeploymentStatsResult(7, 2, 1, 1, 50, 1), DeploymentStats.Compute(list, Now));
        Assert.Null(DeploymentStats.Compute([new Deployment { Status = DeploymentStatus.Planned }], Now).SuccessRatePercent);
    }
}
