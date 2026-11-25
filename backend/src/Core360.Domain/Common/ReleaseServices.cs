using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Core360.Domain.DevDesk;
using Core360.Domain.LifeOS;

namespace Core360.Domain.Common;

/// <summary>Semantic Versioning 2.0 parsing, precedence and next-version suggestions. Mirrors <c>devdesk.dart</c> (SemVer).</summary>
public sealed partial record SemVersion(int Major, int Minor, int Patch, string? PreRelease)
{
    [GeneratedRegex(@"^[vV]?(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$")]
    private static partial Regex Pattern();

    public static SemVersion? Parse(string? text)
    {
        var m = Pattern().Match(text?.Trim() ?? string.Empty);
        return m.Success
            ? new SemVersion(int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture), int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture), int.Parse(m.Groups[3].Value, CultureInfo.InvariantCulture), m.Groups[4].Success ? m.Groups[4].Value : null)
            : null;
    }

    private static bool IsNumeric(string s) => s.Length > 0 && s.All(char.IsAsciiDigit);

    /// <summary>SemVer precedence: numbers first; a pre-release sorts before its release; identifiers compare numerically, else ordinally.</summary>
    public static int Compare(SemVersion a, SemVersion b)
    {
        var c = a.Major.CompareTo(b.Major);
        if (c == 0) c = a.Minor.CompareTo(b.Minor);
        if (c == 0) c = a.Patch.CompareTo(b.Patch);
        if (c != 0) return Math.Sign(c);
        if (a.PreRelease is null || b.PreRelease is null) return (a.PreRelease is null ? 1 : 0) - (b.PreRelease is null ? 1 : 0);
        var x = a.PreRelease.Split('.');
        var y = b.PreRelease.Split('.');
        for (var i = 0; i < Math.Min(x.Length, y.Length); i++)
        {
            var (xn, yn) = (IsNumeric(x[i]), IsNumeric(y[i]));
            var d = xn && yn ? long.Parse(x[i], CultureInfo.InvariantCulture).CompareTo(long.Parse(y[i], CultureInfo.InvariantCulture)) : xn ? -1 : yn ? 1 : string.CompareOrdinal(x[i], y[i]);
            if (d != 0) return Math.Sign(d);
        }

        return Math.Sign(x.Length.CompareTo(y.Length));
    }

    /// <summary>Suggested version after <paramref name="current"/>; without a valid current version: 1.0.0 (major), 0.1.0-beta.1 (pre-release) or 0.1.0.</summary>
    public static string Next(string? current, ReleaseType type)
    {
        if (Parse(current) is not { } v)
        {
            return type switch { ReleaseType.Major => "1.0.0", ReleaseType.PreRelease => "0.1.0-beta.1", _ => "0.1.0" };
        }

        return type switch
        {
            ReleaseType.Major => $"{v.Major + 1}.0.0",
            ReleaseType.Minor => $"{v.Major}.{v.Minor + 1}.0",
            ReleaseType.PreRelease when v.PreRelease is { } pre => $"{v.Major}.{v.Minor}.{v.Patch}-{BumpPre(pre)}",
            ReleaseType.PreRelease => $"{v.Major}.{v.Minor + 1}.0-beta.1",
            _ => v.PreRelease is null ? $"{v.Major}.{v.Minor}.{v.Patch + 1}" : $"{v.Major}.{v.Minor}.{v.Patch}",
        };
    }

    private static string BumpPre(string pre)
    {
        var parts = pre.Split('.');
        return IsNumeric(parts[^1]) ? string.Join('.', parts[..^1].Append((long.Parse(parts[^1], CultureInfo.InvariantCulture) + 1).ToString(CultureInfo.InvariantCulture))) : pre + ".1";
    }

    public override string ToString() => $"{Major}.{Minor}.{Patch}" + (PreRelease is null ? string.Empty : "-" + PreRelease);
}

/// <summary>Deployment lifecycle timestamps. Mirrors <c>release.dart</c> (DeploymentRules).</summary>
public static class DeploymentRules
{
    public static bool IsFinished(DeploymentStatus s) => s is DeploymentStatus.Succeeded or DeploymentStatus.Failed or DeploymentStatus.RolledBack;

    /// <summary>Planned/cancelled: no start or finish time. In progress: started now (if not set), not finished. Finished: both set.</summary>
    public static void Normalize(Deployment d, DateTime nowUtc)
    {
        switch (d.Status)
        {
            case DeploymentStatus.Planned:
            case DeploymentStatus.Cancelled:
                d.DeployedAtUtc = d.Status == DeploymentStatus.Cancelled ? d.DeployedAtUtc : null;
                d.FinishedAtUtc = null;
                break;
            case DeploymentStatus.InProgress:
                d.DeployedAtUtc ??= nowUtc;
                d.FinishedAtUtc = null;
                break;
            default:
                d.DeployedAtUtc ??= nowUtc;
                d.FinishedAtUtc ??= nowUtc;
                if (d.FinishedAtUtc < d.DeployedAtUtc)
                {
                    d.FinishedAtUtc = d.DeployedAtUtc;
                }

                break;
        }
    }

    /// <summary>(done, total) items of a Markdown task list.</summary>
    public static (int Done, int Total) ChecklistProgress(string? checklist)
    {
        var done = 0;
        var total = 0;
        foreach (var raw in (checklist ?? string.Empty).Split('\n'))
        {
            var line = raw.Trim();
            if (line.StartsWith("- [ ]", StringComparison.Ordinal) || line.StartsWith("* [ ]", StringComparison.Ordinal))
            {
                total++;
            }
            else if (line.StartsWith("- [x]", StringComparison.OrdinalIgnoreCase) || line.StartsWith("* [x]", StringComparison.OrdinalIgnoreCase))
            {
                total++;
                done++;
            }
        }

        return (done, total);
    }
}

/// <param name="SuccessRatePercent">Succeeded share of finished deployments (rounded down); null when none has finished.</param>
public sealed record DeploymentStatsResult(int Total, int Succeeded, int Failed, int RolledBack, int? SuccessRatePercent, int Scheduled);

public static class DeploymentStats
{
    public static DeploymentStatsResult Compute(IEnumerable<Deployment> deployments, DateTime nowUtc)
    {
        var list = deployments.Where(d => !d.IsDeleted).ToList();
        var ok = list.Count(d => d.Status == DeploymentStatus.Succeeded);
        var failed = list.Count(d => d.Status == DeploymentStatus.Failed);
        var rolledBack = list.Count(d => d.Status == DeploymentStatus.RolledBack);
        var finished = ok + failed + rolledBack;
        return new DeploymentStatsResult(list.Count, ok, failed, rolledBack, finished == 0 ? null : ok * 100 / finished,
            list.Count(d => d.Status == DeploymentStatus.Planned && d.ScheduledAtUtc >= nowUtc));
    }
}

public sealed record ChangelogInput(string VersionName, string? Title, DateOnly Date, string? BreakingChanges, string? KnownIssues);

/// <summary>
/// Draft changelog (Markdown) from the completed tasks linked to a release, the bugs fixed in it and open bugs affecting the
/// version. Deterministic; mirrors <c>devdesk.dart</c> (ChangelogBuilder) – keep the vectors identical. A draft is only a
/// suggestion: the user edits it and saves it explicitly.
/// </summary>
public static class ChangelogBuilder
{
    private static List<string> Sorted(IEnumerable<string> items) =>
        items.Select(t => t.Trim()).Where(t => t.Length > 0).Distinct(StringComparer.Ordinal).Order(StringComparer.Ordinal).ToList();

    private static IEnumerable<string> Lines(string? text) =>
        (text ?? string.Empty).Replace("\r", string.Empty, StringComparison.Ordinal).Split('\n').Select(l => l.Trim().TrimStart('-', '*').Trim());

    public static string Build(ChangelogInput release, IEnumerable<TaskItem> tasks, IEnumerable<DevIssue> fixedBugs, IEnumerable<DevIssue> openBugsAffecting)
    {
        var done = tasks.Where(t => !t.IsDeleted && t.Status == TaskItemStatus.Done).ToList();
        var sections = new (string Heading, List<string> Items)[]
        {
            ("New features", Sorted(done.Where(t => t.Kind is TaskKind.Feature or TaskKind.UserStory or TaskKind.Epic).Select(t => t.Title))),
            ("Improvements", Sorted(done.Where(t => t.Kind is TaskKind.Improvement or TaskKind.TechDebt or TaskKind.Task or TaskKind.Chore).Select(t => t.Title))),
            ("Bug fixes", Sorted(done.Where(t => t.Kind == TaskKind.Bug).Select(t => t.Title).Concat(fixedBugs.Where(b => !b.IsDeleted && !IssueRules.IsOpen(b.Status)).Select(b => b.Title)))),
            ("Breaking changes", Sorted(Lines(release.BreakingChanges))),
            ("Known issues", Sorted(Lines(release.KnownIssues).Concat(openBugsAffecting.Where(b => !b.IsDeleted && IssueRules.IsOpen(b.Status)).Select(b => b.Title)))),
        };

        var sb = new StringBuilder("## ").Append(release.VersionName.Trim());
        if (!string.IsNullOrWhiteSpace(release.Title))
        {
            sb.Append(" – ").Append(release.Title.Trim());
        }

        sb.Append(" (").Append(release.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)).Append(")\n");
        var any = false;
        foreach (var (heading, items) in sections)
        {
            if (items.Count == 0)
            {
                continue;
            }

            any = true;
            sb.Append("\n### ").Append(heading).Append('\n');
            foreach (var item in items)
            {
                sb.Append("- ").Append(item).Append('\n');
            }
        }

        if (!any)
        {
            sb.Append("\n_No completed tasks or resolved bugs are linked to this release yet._\n");
        }

        return sb.ToString();
    }
}
