using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/release_test.dart.</summary>
public class ReleaseTests
{
    [Theory]
    [InlineData("1.2.3", 1, 2, 3, null)]
    [InlineData("v2.0.0-beta.1", 2, 0, 0, "beta.1")]
    [InlineData("0.9.12+build.7", 0, 9, 12, null)]
    public void Parses_semantic_versions(string text, int major, int minor, int patch, string? pre)
    {
        Assert.Equal(new SemVersion(major, minor, patch, pre), SemVersion.Parse(text));
    }

    [Theory]
    [InlineData("1.2")]
    [InlineData("01.2.3")]
    [InlineData("1.2.3-")]
    [InlineData("release one")]
    [InlineData("")]
    public void Rejects_invalid_versions(string text) => Assert.Null(SemVersion.Parse(text));

    [Fact]
    public void Orders_by_semver_precedence()
    {
        string[] sorted = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0"];
        for (var i = 0; i < sorted.Length - 1; i++)
        {
            Assert.Equal(-1, SemVersion.Compare(SemVersion.Parse(sorted[i])!, SemVersion.Parse(sorted[i + 1])!));
            Assert.Equal(1, SemVersion.Compare(SemVersion.Parse(sorted[i + 1])!, SemVersion.Parse(sorted[i])!));
        }

        Assert.Equal(0, SemVersion.Compare(SemVersion.Parse("1.0.0+a")!, SemVersion.Parse("1.0.0+b")!));
    }

    [Theory]
    [InlineData("1.4.2", ReleaseType.Major, "2.0.0")]
    [InlineData("1.4.2", ReleaseType.Minor, "1.5.0")]
    [InlineData("1.4.2", ReleaseType.Patch, "1.4.3")]
    [InlineData("1.4.2", ReleaseType.Hotfix, "1.4.3")]
    [InlineData("1.4.2", ReleaseType.PreRelease, "1.5.0-beta.1")]
    [InlineData("2.0.0-beta.9", ReleaseType.PreRelease, "2.0.0-beta.10")]
    [InlineData("2.0.0-rc", ReleaseType.PreRelease, "2.0.0-rc.1")]
    [InlineData("2.0.0-rc.2", ReleaseType.Patch, "2.0.0")]
    [InlineData(null, ReleaseType.Minor, "0.1.0")]
    [InlineData("first", ReleaseType.Major, "1.0.0")]
    [InlineData(null, ReleaseType.PreRelease, "0.1.0-beta.1")]
    public void Suggests_next_version(string? current, ReleaseType type, string expected) => Assert.Equal(expected, SemVersion.Next(current, type));

    [Fact]
    public void Changelog_groups_completed_work_and_known_issues()
    {
        var tasks = new[]
        {
            new TaskItem { Title = "Seat map", Kind = TaskKind.Feature, Status = TaskItemStatus.Done },
            new TaskItem { Title = "Booking history", Kind = TaskKind.UserStory, Status = TaskItemStatus.Done },
            new TaskItem { Title = "Faster search", Kind = TaskKind.Improvement, Status = TaskItemStatus.Done },
            new TaskItem { Title = "Upgrade EF Core", Kind = TaskKind.TechDebt, Status = TaskItemStatus.Done },
            new TaskItem { Title = "Fix timezone on tickets", Kind = TaskKind.Bug, Status = TaskItemStatus.Done },
            new TaskItem { Title = "Not finished", Kind = TaskKind.Feature, Status = TaskItemStatus.InProgress },
            new TaskItem { Title = "Deleted", Kind = TaskKind.Feature, Status = TaskItemStatus.Done, IsDeleted = true },
        };
        var fixedBugs = new[]
        {
            new DevIssue { Title = "Double booking", Status = IssueStatus.Resolved },
            new DevIssue { Title = "Still open", Status = IssueStatus.InProgress },
        };
        var affecting = new[] { new DevIssue { Title = "Slow on Android 9", Status = IssueStatus.Open }, new DevIssue { Title = "Old, fixed", Status = IssueStatus.Closed } };
        var md = ChangelogBuilder.Build(new ChangelogInput("2.1.0", "Seats", new DateOnly(2026, 3, 20), "- Removed v1 API\n\n* Node 18 required", "Dark mode flicker"), tasks, fixedBugs, affecting);
        Assert.Equal(
            "## 2.1.0 – Seats (2026-03-20)\n" +
            "\n### New features\n- Booking history\n- Seat map\n" +
            "\n### Improvements\n- Faster search\n- Upgrade EF Core\n" +
            "\n### Bug fixes\n- Double booking\n- Fix timezone on tickets\n" +
            "\n### Breaking changes\n- Node 18 required\n- Removed v1 API\n" +
            "\n### Known issues\n- Dark mode flicker\n- Slow on Android 9\n",
            md);

        Assert.Equal("## 0.1.0 (2026-01-02)\n\n_No completed tasks or resolved bugs are linked to this release yet._\n",
            ChangelogBuilder.Build(new ChangelogInput(" 0.1.0 ", " ", new DateOnly(2026, 1, 2), null, null), [], [], []));
    }
}
