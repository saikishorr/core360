import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'devdesk.dart';
import 'infra.dart';
import 'insights.dart';
import 'project_finance.dart';
import 'release.dart';
import 'snapshot.dart';
import 'time_tracking.dart';

/// DevDesk rules. Mirrors backend `Intelligence/DevDeskInsightRules.cs` (same thresholds and conditions).
/// Rules only read; any change is a [SuggestedAction] applied after the user approves it.
abstract final class DevInsightThresholds {
  static const staleDays = 21;
  static const criticalBugAgeDays = 2;
  static const budgetWarnPermille = 900;
  static const unreleasedMinItems = 3;
  static const unreleasedAgeDays = 30;
  static const longTaskMinutes = 120;
  static const conflictHorizonDays = 7;
}

/// Estimate after an overrun: actual + 25 %, rounded up to 15 minutes.
int reEstimate(int actualMinutes) => (((actualMinutes * 125 + 99) ~/ 100) + 14) ~/ 15 * 15;

List<LocalInsight> devInsights(DataSnapshot s, DateTime nowUtc) {
  final out = <LocalInsight>[];
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  final entries = s[EntityType.devTimeEntry];
  final byTask = TimeTracking.minutesByTask(entries, nowUtc);
  // Latest activity per project in one pass over each table.
  final latestByProject = <String, DateTime>{};
  void bump(Iterable<Json> rows, String field) {
    for (final r in rows) {
      final p = r['projectId'] as String?;
      final at = r.utc(field);
      if (p == null || at == null) continue;
      final cur = latestByProject[p];
      if (cur == null || at.isAfter(cur)) latestByProject[p] = at;
    }
  }

  bump(s[EntityType.taskItem], 'updatedAtUtc');
  bump(s[EntityType.devIssue], 'updatedAtUtc');
  bump(entries, 'startedAtUtc');
  bump(s[EntityType.deployment], 'updatedAtUtc');

  // Stale active projects.
  final cutoff = nowUtc.subtract(const Duration(days: DevInsightThresholds.staleDays));
  for (final p in s[EntityType.project].where((p) => p['status'] == 'active' && (p.utc('createdAtUtc')?.isBefore(cutoff) ?? false))) {
    final own = p.utc('updatedAtUtc') ?? DateTime.utc(1);
    final other = latestByProject[p.id];
    final latest = other != null && other.isAfter(own) ? other : own;
    if (!latest.isBefore(cutoff)) continue;
    out.add(LocalInsight(
      key: 'dev-stale-${p.id}-${AppTime.isoDate(latest)}',
      module: AppModule.dev,
      level: InsightLevel.suggestion,
      title: 'No activity on ${p.str('name')} for ${nowUtc.difference(latest).inDays} days',
      explanation: 'Nothing was recorded for this active project (tasks, bugs, time or deployments) since ${DateFmt.date(AppTime.local(latest))}. Pause it or plan the next step.',
      route: '/dev/projects/${p.id}',
      action: SuggestedAction('Pause ${p.str('name')}', EntityType.project, {...p, 'status': 'onHold'}),
    ));
  }

  // Critical bugs open for more than two days.
  for (final b in s[EntityType.devIssue].where((i) => i['severity'] == 'critical' && IssueRules.isOpen(i['status'] as String?))) {
    final reported = b.utc('reportedAtUtc');
    if (reported == null || !reported.isBefore(nowUtc.subtract(const Duration(days: DevInsightThresholds.criticalBugAgeDays)))) continue;
    out.add(LocalInsight(
      key: 'dev-critical-${b.id}',
      module: AppModule.dev,
      level: InsightLevel.warning,
      title: 'Critical bug still open: ${b.str('title')}',
      explanation: 'Reported ${nowUtc.difference(reported).inDays} days ago and not resolved${b['taskItemId'] == null ? ' – no fix task is planned' : ''}.',
      route: '/dev/bugs/${b.id}',
      action: b['taskItemId'] != null
          ? null
          : SuggestedAction('Plan a fix task', EntityType.taskItem, {'title': 'Fix: ${b.str('title')}', 'kind': 'bug', 'projectId': b['projectId'], 'devStage': 'planned', 'status': 'todo', 'priority': 'urgent', 'sortOrder': 0}),
    ));
  }

  // Budget at 90 % or more.
  for (final p in s[EntityType.project].where((p) => (p.intOrNull('budgetMinor') ?? 0) > 0 && p['status'] != 'archived')) {
    final f = projectMoney(s, p).finance;
    final used = f.budgetUsedPermille;
    if (used == null || used < DevInsightThresholds.budgetWarnPermille) continue;
    out.add(LocalInsight(
      key: 'dev-budget-${p.id}-${f.overBudget ? 'over' : 'near'}',
      module: AppModule.dev,
      level: f.overBudget ? InsightLevel.warning : InsightLevel.suggestion,
      title: f.overBudget ? '${p.str('name')} is over budget' : '${p.str('name')} has used ${used ~/ 10}% of its budget',
      explanation: 'Expenses tagged to the project: ${MoneyFmt.format(f.expenseMinor)} of the ${MoneyFmt.format(f.budgetMinor!)} budget.',
      route: '/dev/projects/${p.id}',
    ));
  }

  // Renewals in the window (not auto-renewing) or overdue.
  for (final (a, days, state) in upcomingRenewals(s[EntityType.infraAsset], today)) {
    if (state == RenewalState.dueSoon && a['autoRenew'] == true) continue;
    final ssl = a['kind'] == 'sslCertificate';
    out.add(LocalInsight(
      key: 'dev-renewal-${a.id}-${a.str('renewalDate')}',
      module: AppModule.dev,
      level: state == RenewalState.overdue ? InsightLevel.warning : InsightLevel.suggestion,
      title: state == RenewalState.overdue ? '${a.str('name')} ${ssl ? 'has expired' : 'renewal is overdue'}' : '${a.str('name')} renews in $days day(s)',
      explanation: '${ssl ? 'Certificate expiry' : 'Renewal date'} ${DateFmt.date(a.date('renewalDate')!)}${a['autoRenew'] == true ? ' (set to auto-renew – check the payment method)' : ' and it does not auto-renew'}.',
      route: '/dev/infra/${a.id}',
    ));
  }

  // Open tasks over their estimate.
  for (final t in s[EntityType.taskItem].where((t) => t['projectId'] != null && (t.intOrNull('estimatedMinutes') ?? 0) > 0 && DevDeskMath.isOpenTask(t))) {
    final actual = TimeTracking.actualFrom(t, byTask);
    final est = t.integer('estimatedMinutes');
    if (actual == null || actual <= est) continue;
    final next = reEstimate(actual);
    out.add(LocalInsight(
      key: 'dev-estimate-${t.id}-$est',
      module: AppModule.dev,
      level: InsightLevel.suggestion,
      title: '${t.str('title')} is over its estimate',
      explanation: '$actual min spent against an estimate of $est min. Re-estimate it so plans stay realistic.',
      route: '/life/tasks/${t.id}',
      action: SuggestedAction('Re-estimate to $next min', EntityType.taskItem, {...t, 'estimatedMinutes': next}),
    ));
  }

  // Backups.
  final schedules = s[EntityType.backupSchedule].where((b) => b['isActive'] != false).toList();
  for (final b in schedules.where((b) => InfraMath.backupOverdue(b.date('lastSucceededOn'), b.str('frequency', 'daily'), today))) {
    out.add(LocalInsight(
      key: 'dev-backup-${b.id}-${b.str('lastSucceededOn')}',
      module: AppModule.dev,
      level: InsightLevel.warning,
      title: 'Backup overdue: ${b.str('name')}',
      explanation: b.date('lastSucceededOn') == null ? 'No successful backup has been recorded yet.' : 'Last successful ${b.str('frequency', 'daily')} backup on ${DateFmt.date(b.date('lastSucceededOn')!)}.',
      route: '/dev/infra',
    ));
  }
  final covered = {for (final b in schedules) if (b['databaseId'] != null) b['databaseId']};
  for (final d in s[EntityType.databaseInstance].where((d) => d['environmentKind'] == 'production' && !covered.contains(d.id))) {
    out.add(LocalInsight(
      key: 'dev-nobackup-${d.id}',
      module: AppModule.dev,
      level: InsightLevel.suggestion,
      title: 'No backup schedule for ${d.str('name')}',
      explanation: 'This production database has no backup schedule recorded.',
      route: '/dev/databases/${d.id}',
      action: SuggestedAction('Add a daily backup schedule', EntityType.backupSchedule, {'name': 'Daily backup – ${d.str('name')}', 'databaseId': d.id, 'frequency': 'daily', 'retentionDays': 14, 'isActive': true}),
    ));
  }

  // Finished work waiting for a release.
  for (final p in s[EntityType.project].where((p) => p['status'] == 'active' || p['status'] == 'planning')) {
    final done = s[EntityType.taskItem].where((t) => t['projectId'] == p.id && t['status'] == 'done' && t['releaseId'] == null && const {'feature', 'userStory', 'improvement', 'bug'}.contains(t['kind'])).length;
    if (done < DevInsightThresholds.unreleasedMinItems) continue;
    final released = s[EntityType.projectRelease].where((r) => r['projectId'] == p.id && (r['status'] ?? 'released') == 'released' && r.date('releasedOn') != null).toList()
      ..sort((a, b) => b.str('releasedOn').compareTo(a.str('releasedOn')));
    final last = released.firstOrNull?.date('releasedOn');
    if (last != null && today.difference(last).inDays < DevInsightThresholds.unreleasedAgeDays) continue;
    final version = SemVersion.next(SemVersion.latest(s[EntityType.projectRelease].where((r) => r['projectId'] == p.id).map((r) => r.str('versionName'))) ?? p.strOrNull('currentVersion'), 'minor');
    out.add(LocalInsight(
      key: 'dev-unreleased-${p.id}-$done',
      module: AppModule.dev,
      level: InsightLevel.suggestion,
      title: '$done finished item(s) in ${p.str('name')} are not released',
      explanation: last == null ? 'Completed features and fixes are not in any release yet.' : 'The last release was on ${DateFmt.date(last)}. Plan a release to ship the finished work.',
      route: '/dev/projects/${p.id}?tab=releases',
      action: SuggestedAction('Plan release $version', EntityType.projectRelease, {'projectId': p.id, 'versionName': version, 'releaseType': 'minor', 'status': 'planned', 'releasedOn': AppTime.isoDate(today.add(const Duration(days: 7)))}),
    ));
  }

  // Long tasks due on a shift day.
  final shiftDays = {
    for (final sh in s[EntityType.workShift])
      if (sh['status'] == 'scheduled' && sh.date('shiftDate') != null) AppTime.isoDate(sh.date('shiftDate')!),
  };
  final horizon = nowUtc.add(const Duration(days: DevInsightThresholds.conflictHorizonDays));
  for (final t in s[EntityType.taskItem].where((t) => t['projectId'] != null && DevDeskMath.isOpenTask(t) && (t.intOrNull('estimatedMinutes') ?? 0) >= DevInsightThresholds.longTaskMinutes)) {
    final due = t.utc('dueAtUtc');
    if (due == null || due.isBefore(nowUtc) || due.isAfter(horizon)) continue;
    final local = AppTime.local(due);
    if (!shiftDays.contains(AppTime.isoDate(AppTime.dateOnly(local)))) continue;
    DateTime? free;
    for (final delta in [1, -1, 2, -2, 3, -3]) {
      final candidate = local.add(Duration(days: delta));
      if (AppTime.toUtc(candidate).isBefore(nowUtc)) continue;
      if (!shiftDays.contains(AppTime.isoDate(AppTime.dateOnly(candidate)))) {
        free = candidate;
        break;
      }
    }
    out.add(LocalInsight(
      key: 'dev-conflict-${t.id}-${t.str('dueAtUtc')}',
      module: AppModule.dev,
      level: InsightLevel.suggestion,
      title: '${t.str('title')} is due on a shift day',
      explanation: 'About ${t.integer('estimatedMinutes')} min of work is due ${DateFmt.day(local)}, when you are working a shift. Consider moving it to a free day.',
      route: '/life/tasks/${t.id}',
      action: free == null ? null : SuggestedAction('Move to ${DateFmt.day(free)}', EntityType.taskItem, {...t, 'dueAtUtc': AppTime.isoUtc(AppTime.toUtc(free))}),
    ));
  }
  return out;
}
