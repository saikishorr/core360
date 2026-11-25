import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'devdesk.dart';
import 'project_finance.dart';
import 'release.dart';
import 'snapshot.dart';
import 'time_tracking.dart';

/// Engineering analytics from the user's own records. Every figure that has no underlying data is `null`
/// ("no data"), never 0. Commit counts or hours alone are never presented as productivity.

final class ProjectAnalytics {
  const ProjectAnalytics(this.project, this.progressPercent, this.done, this.pending, this.openBugs, this.trackedMinutes, [this.money]);

  final Json project;
  final int? progressPercent;
  final int done;
  final int pending;
  final int openBugs;
  final int? trackedMinutes;

  /// Income, expenses and budget (null when nothing is recorded).
  final ProjectMoney? money;
}

final class EstimateAccuracy {
  const EstimateAccuracy(this.tasks, this.estimatedMinutes, this.actualMinutes, this.overruns);

  /// Completed tasks that have both an estimate and an actual.
  final int tasks;
  final int estimatedMinutes;
  final int actualMinutes;
  final int overruns;

  /// Actual as a share of estimate (100 = on target), rounded down.
  int? get ratioPercent => estimatedMinutes == 0 ? null : actualMinutes * 100 ~/ estimatedMinutes;
}

final class MonthlyAchievements {
  const MonthlyAchievements(this.milestones, this.releases, this.majorBugsFixed, this.featuresShipped);

  final List<String> milestones;
  final List<String> releases;
  final List<String> majorBugsFixed;
  final List<String> featuresShipped;

  bool get isEmpty => milestones.isEmpty && releases.isEmpty && majorBugsFixed.isEmpty && featuresShipped.isEmpty;
}

final class DevAnalyticsResult {
  const DevAnalyticsResult({
    required this.projects,
    required this.tasksDone,
    required this.tasksPending,
    required this.bugs,
    required this.severityAll,
    required this.medianResolutionMinutes,
    required this.estimates,
    required this.releasesByMonth,
    required this.deployments,
    required this.minutesByMonth,
    required this.techDebtOpen,
    required this.techDebtEstimateMinutes,
    required this.achievements,
  });

  final List<ProjectAnalytics> projects;
  final int tasksDone;
  final int tasksPending;
  final BugStatsResult bugs;

  /// All recorded bugs per severity (open and closed).
  final Map<String, int> severityAll;
  final int? medianResolutionMinutes;
  final EstimateAccuracy estimates;

  /// Last N months (oldest first); null when no release was ever recorded.
  final Map<DateTime, int>? releasesByMonth;
  final DeploymentStatsResult deployments;

  /// Last N months (oldest first); null when no time was ever tracked.
  final Map<DateTime, int>? minutesByMonth;
  final int techDebtOpen;

  /// Estimate of open tech-debt tasks; null when none of them has an estimate.
  final int? techDebtEstimateMinutes;
  final MonthlyAchievements achievements;
}

abstract final class DevAnalytics {
  /// Median of a list of ints (lower middle for even counts, so results stay whole minutes); null when empty.
  static int? median(List<int> values) {
    if (values.isEmpty) return null;
    final sorted = [...values]..sort();
    return sorted[(sorted.length - 1) ~/ 2];
  }

  static List<DateTime> lastMonths(DateTime today, int months) => [for (var i = months - 1; i >= 0; i--) DateTime(today.year, today.month - i, 1)];

  static DevAnalyticsResult compute(DataSnapshot s, DateTime today, DateTime nowUtc, {String? projectId, int months = 6}) {
    final projects = s[EntityType.project].where((p) => projectId == null || p.id == projectId).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
    final ids = projects.map((p) => p.id).toSet();
    final tasks = s[EntityType.taskItem].where((t) => ids.contains(t['projectId']) && t['status'] != 'archived').toList();
    final issues = s[EntityType.devIssue].where((i) => ids.contains(i['projectId'])).toList();
    final entries = s[EntityType.devTimeEntry].where((e) => ids.contains(e['projectId'])).toList();
    final releases = s[EntityType.projectRelease].where((r) => ids.contains(r['projectId'])).toList();
    final time = TimeTracking.summarize(entries, nowUtc);

    final perProject = [
      for (final p in projects.where((p) => p['status'] != 'archived'))
        ProjectAnalytics(
          p,
          DevDeskMath.progressPercent(tasks.where((t) => t['projectId'] == p.id)),
          tasks.where((t) => t['projectId'] == p.id && t['status'] == 'done').length,
          tasks.where((t) => t['projectId'] == p.id && DevDeskMath.isOpenTask(t)).length,
          issues.where((i) => i['projectId'] == p.id && IssueRules.isOpen(i['status'] as String?)).length,
          entries.any((e) => e['projectId'] == p.id) ? time.byProject[p.id] ?? 0 : null,
          () {
            final m = projectMoney(s, p);
            return m.isEmpty ? null : m;
          }(),
        ),
    ];

    final resolutionMinutes = [
      for (final i in issues)
        if (!IssueRules.isOpen(i['status'] as String?) && i.utc('resolvedAtUtc') != null && i.utc('reportedAtUtc') != null)
          i.utc('resolvedAtUtc')!.difference(i.utc('reportedAtUtc')!).inMinutes.clamp(0, 1 << 31),
    ];

    final byTask = TimeTracking.minutesByTask(entries, nowUtc);
    var est = 0, act = 0, n = 0, over = 0;
    for (final t in tasks.where((t) => t['status'] == 'done' && t['estimatedMinutes'] != null)) {
      final a = TimeTracking.actualFrom(t, byTask);
      if (a == null) continue;
      n++;
      est += t.integer('estimatedMinutes');
      act += a;
      if (a > t.integer('estimatedMinutes')) over++;
    }

    final monthKeys = lastMonths(today, months);
    DateTime monthOf(DateTime d) => DateTime(d.year, d.month, 1);
    final released = releases.where((r) => (r['status'] ?? 'released') == 'released' && r.date('releasedOn') != null).toList();
    final releasesByMonth = released.isEmpty
        ? null
        : {for (final m in monthKeys) m: released.where((r) => monthOf(r.date('releasedOn')!) == m).length};
    final minutesByMonth = entries.isEmpty
        ? null
        : {
            for (final m in monthKeys)
              m: time.byDay.entries.where((e) => monthOf(e.key) == m).fold<int>(0, (a, e) => a + e.value),
          };

    final debt = tasks.where((t) => t['kind'] == 'techDebt' && DevDeskMath.isOpenTask(t)).toList();
    final debtEstimated = debt.where((t) => t['estimatedMinutes'] != null).toList();

    final monthStart = DateTime(today.year, today.month, 1);
    final monthStartUtc = AppTime.startOfDayUtc(monthStart);
    bool thisMonthUtc(DateTime? utc) => utc != null && !utc.isBefore(monthStartUtc);
    bool thisMonthDate(DateTime? d) => d != null && !d.isBefore(monthStart) && !d.isAfter(today);
    final achievements = MonthlyAchievements(
      [for (final m in s[EntityType.projectMilestone]) if (ids.contains(m['projectId']) && m['isCompleted'] == true && thisMonthUtc(m.utc('completedAtUtc'))) m.str('title')],
      [for (final r in released) if (thisMonthDate(r.date('releasedOn'))) r.str('versionName')],
      [
        for (final i in issues)
          if (!IssueRules.isOpen(i['status'] as String?) && (i['severity'] == 'critical' || i['severity'] == 'high') && thisMonthUtc(i.utc('resolvedAtUtc'))) i.str('title'),
      ],
      [for (final t in tasks) if (const {'feature', 'epic', 'userStory'}.contains(t['kind']) && t['status'] == 'done' && thisMonthUtc(t.utc('completedAtUtc'))) t.str('title')],
    );

    return DevAnalyticsResult(
      projects: perProject,
      tasksDone: tasks.where((t) => t['status'] == 'done').length,
      tasksPending: tasks.where(DevDeskMath.isOpenTask).length,
      bugs: BugStats.compute(issues, nowUtc),
      severityAll: {for (final sev in issueSeverities) sev: issues.where((i) => (i['severity'] ?? 'medium') == sev).length},
      medianResolutionMinutes: median(resolutionMinutes),
      estimates: EstimateAccuracy(n, est, act, over),
      releasesByMonth: releasesByMonth,
      deployments: DeploymentStats.compute(s[EntityType.deployment].where((d) => ids.contains(d['projectId'])), nowUtc),
      minutesByMonth: minutesByMonth,
      techDebtOpen: debt.length,
      techDebtEstimateMinutes: debtEstimated.isEmpty ? null : debtEstimated.fold<int>(0, (a, t) => a + t.integer('estimatedMinutes')),
      achievements: achievements,
    );
  }
}
