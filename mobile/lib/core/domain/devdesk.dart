import '../db/local_store.dart';
import '../domain/snapshot.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// DevDesk maths. Mirrors backend `Core360.Domain/Common/DevDeskServices.cs` – keep the test vectors identical.

const devStages = ['backlog', 'planned', 'inProgress', 'codeReview', 'testing', 'completed'];
const devStageLabels = {
  'backlog': 'Backlog',
  'planned': 'Planned',
  'inProgress': 'In progress',
  'codeReview': 'Code review',
  'testing': 'Testing',
  'completed': 'Completed',
};
const devTaskKinds = ['epic', 'feature', 'userStory', 'task', 'improvement', 'techDebt', 'bug', 'chore'];
const issueSeverities = ['low', 'medium', 'high', 'critical'];
const issueStatuses = ['open', 'investigating', 'inProgress', 'resolved', 'verified', 'reopened', 'closed'];
const projectTypes = ['website', 'mobileApp', 'api', 'saas', 'desktop', 'openSource', 'freelance', 'library', 'other'];
const projectTypeLabels = {
  'website': 'Website',
  'mobileApp': 'Mobile app',
  'api': 'API',
  'saas': 'SaaS',
  'desktop': 'Desktop app',
  'openSource': 'Open source',
  'freelance': 'Freelance',
  'library': 'Library',
  'other': 'Other',
};
const knowledgeTypes = ['concept', 'troubleshooting', 'errorSolution', 'sqlQuery', 'command', 'installation', 'serverConfig', 'apiDoc', 'architectureDecision', 'bestPractice', 'resource'];
const knowledgeTypeLabels = {
  'concept': 'Concept',
  'troubleshooting': 'Troubleshooting',
  'errorSolution': 'Error & fix',
  'sqlQuery': 'SQL query',
  'command': 'Command',
  'installation': 'Installation',
  'serverConfig': 'Server config',
  'apiDoc': 'API docs',
  'architectureDecision': 'Architecture decision',
  'bestPractice': 'Best practice',
  'resource': 'Resource',
};

abstract final class DevWorkflow {
  static String statusFor(String stage) => switch (stage) {
        'backlog' || 'planned' => 'todo',
        'completed' => 'done',
        _ => 'inProgress',
      };

  static String stageFor(String status, String current) => switch (status) {
        'done' => 'completed',
        'todo' => current == 'backlog' || current == 'planned' ? current : 'planned',
        'inProgress' => const {'inProgress', 'codeReview', 'testing'}.contains(current) ? current : 'inProgress',
        _ => current,
      };

  /// A changed (or new) stage decides the status; otherwise a changed status moves the stage. Blocked and archived
  /// tasks keep their status.
  static (String?, String) normalize(String? previousStage, String? previousStatus, String? stage, String status) {
    if (stage == null || status == 'archived') return (stage, status);
    final stageChanged = previousStatus == null || previousStage != stage;
    if (stageChanged) return status == 'blocked' && stage != 'completed' ? (stage, status) : (stage, statusFor(stage));
    if (status != previousStatus) return (stageFor(status, stage), status);
    return status == 'blocked' ? (stage, status) : (stage, statusFor(stage));
  }

  /// Applies [normalize] to a task record about to be saved (device side of the server's TaskItemValidator).
  static void apply(Json? previous, Json task) {
    final status = task['status'] as String? ?? 'todo';
    final (stage, newStatus) = normalize(previous?['devStage'] as String?, previous?['status'] as String?, task['devStage'] as String?, status);
    task['devStage'] = stage;
    task['status'] = newStatus;
    if (newStatus == 'done') {
      task['completedAtUtc'] ??= AppTime.isoUtc(AppTime.nowUtc());
    } else if (newStatus != 'archived') {
      task['completedAtUtc'] = null;
    }
  }
}

abstract final class IssueRules {
  static bool isOpen(String? status) => const {'open', 'investigating', 'inProgress', 'reopened'}.contains(status ?? 'open');

  /// Stamps resolved/closed times when an issue reaches those states and clears them when it is reopened.
  static void normalize(Json issue, DateTime nowUtc) {
    final now = AppTime.isoUtc(nowUtc);
    issue['reportedAtUtc'] ??= now;
    if (isOpen(issue['status'] as String?)) {
      issue['resolvedAtUtc'] = null;
      issue['closedAtUtc'] = null;
      return;
    }
    issue['resolvedAtUtc'] ??= now;
    if (issue['status'] == 'closed') {
      issue['closedAtUtc'] ??= now;
    } else {
      issue['closedAtUtc'] = null;
    }
  }
}

final class BugStatsResult {
  const BugStatsResult(this.total, this.open, this.criticalOpen, this.openBySeverity, this.resolvedInWindow, this.averageResolutionMinutes, this.reopened);

  final int total;
  final int open;
  final int criticalOpen;
  final Map<String, int> openBySeverity;
  final int resolvedInWindow;

  /// Null when nothing has been resolved yet ("no data", not zero).
  final int? averageResolutionMinutes;
  final int reopened;
}

abstract final class BugStats {
  static BugStatsResult compute(Iterable<Json> issues, DateTime nowUtc, {int windowDays = 30}) {
    final list = issues.where((i) => i['isDeleted'] != true).toList();
    final open = list.where((i) => IssueRules.isOpen(i['status'] as String?)).toList();
    final bySeverity = {for (final s in issueSeverities) s: open.where((i) => (i['severity'] ?? 'medium') == s).length};
    final since = nowUtc.subtract(Duration(days: windowDays));
    final resolved = list.where((i) => !IssueRules.isOpen(i['status'] as String?) && i.utc('resolvedAtUtc') != null).toList();
    var totalMinutes = 0;
    for (final i in resolved) {
      final reported = i.utc('reportedAtUtc') ?? i.utc('createdAtUtc') ?? i.utc('resolvedAtUtc')!;
      final m = i.utc('resolvedAtUtc')!.difference(reported).inMinutes;
      totalMinutes += m < 0 ? 0 : m;
    }
    return BugStatsResult(
      list.length,
      open.length,
      bySeverity['critical']!,
      bySeverity,
      resolved.where((i) => !i.utc('resolvedAtUtc')!.isBefore(since)).length,
      resolved.isEmpty ? null : totalMinutes ~/ resolved.length,
      list.where((i) => i['status'] == 'reopened').length,
    );
  }
}

final class DeadlineItem {
  const DeadlineItem(this.kind, this.id, this.title, this.projectId, this.date);

  final String kind;
  final String id;
  final String title;
  final String? projectId;
  final DateTime date;
}

final class ProjectCounts {
  const ProjectCounts(this.total, this.active, this.paused, this.completed, this.archived, this.ideas);

  final int total;
  final int active;
  final int paused;
  final int completed;
  final int archived;
  final int ideas;
}

final class DevSummary {
  const DevSummary({
    required this.projects,
    required this.counts,
    required this.pendingTasks,
    required this.overdueTasks,
    required this.tasksByStage,
    required this.bugs,
    required this.deadlines,
    required this.upcomingReleases,
    required this.recentReleases,
    required this.recentNotes,
    required this.snippets,
  });

  final List<Json> projects;
  final ProjectCounts counts;
  final int pendingTasks;
  final int overdueTasks;
  final Map<String, int> tasksByStage;
  final BugStatsResult bugs;
  final List<DeadlineItem> deadlines;
  final List<Json> upcomingReleases;
  final List<Json> recentReleases;
  final List<Json> recentNotes;
  final int snippets;
}

abstract final class DevDeskMath {
  static bool isOpenTask(Json t) => t['status'] != 'done' && t['status'] != 'archived';

  /// Completed share of a project's tasks (epics excluded, archived ignored), 0-100 rounded down; null without tasks.
  static int? progressPercent(Iterable<Json> tasks) {
    final relevant = tasks.where((t) => t['isDeleted'] != true && t['status'] != 'archived' && t['kind'] != 'epic').toList();
    if (relevant.isEmpty) return null;
    return relevant.where((t) => t['status'] == 'done').length * 100 ~/ relevant.length;
  }

  /// Overdue items and items due within [horizonDays], soonest first (ties by title, then kind).
  static List<DeadlineItem> deadlines(Iterable<DeadlineItem> items, DateTime today, {int horizonDays = 14, int limit = 10}) {
    final cutoff = today.add(Duration(days: horizonDays));
    final list = items.where((i) => !i.date.isAfter(cutoff)).toList()
      ..sort((a, b) {
        final d = a.date.compareTo(b.date);
        if (d != 0) return d;
        final t = a.title.compareTo(b.title);
        return t != 0 ? t : a.kind.compareTo(b.kind);
      });
    return list.take(limit).toList();
  }

  /// The DevDesk dashboard figures (same as `GET /devdesk/summary`), optionally for one project.
  static DevSummary summary(DataSnapshot s, DateTime today, DateTime nowUtc, {String? projectId}) {
    final projects = s[EntityType.project].where((p) => projectId == null || p.id == projectId).toList();
    final ids = projects.map((p) => p.id).toSet();
    final tasks = s[EntityType.taskItem].where((t) => ids.contains(t['projectId'])).toList();
    final open = tasks.where(isOpenTask).toList();
    final issues = s[EntityType.devIssue].where((i) => ids.contains(i['projectId'])).toList();
    final startOfToday = AppTime.startOfDayUtc(today);
    final items = <DeadlineItem>[
      for (final p in projects)
        if (p.date('targetDate') != null && p['status'] != 'completed' && p['status'] != 'archived') DeadlineItem('project', p.id, p.str('name'), p.id, p.date('targetDate')!),
      for (final m in s[EntityType.projectMilestone])
        if (ids.contains(m['projectId']) && m['isCompleted'] != true && m.date('dueDate') != null) DeadlineItem('milestone', m.id, m.str('title'), m['projectId'] as String?, m.date('dueDate')!),
      for (final t in open)
        if (t.utc('dueAtUtc') != null) DeadlineItem('task', t.id, t.str('title'), t['projectId'] as String?, AppTime.dateOnly(AppTime.local(t.utc('dueAtUtc')!))),
    ];
    final releases = s[EntityType.projectRelease].where((r) => ids.contains(r['projectId']) && r.date('releasedOn') != null).toList();
    final upcoming = releases.where((r) => r.date('releasedOn')!.isAfter(today)).toList()..sort((a, b) => a.date('releasedOn')!.compareTo(b.date('releasedOn')!));
    final recent = releases.where((r) => !r.date('releasedOn')!.isAfter(today)).toList()..sort((a, b) => b.date('releasedOn')!.compareTo(a.date('releasedOn')!));
    final notes = s[EntityType.note].where((n) => n['kind'] == 'knowledge' && (projectId == null || n['projectId'] == projectId)).toList()
      ..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
    int count(String status) => projects.where((p) => p['status'] == status).length;
    return DevSummary(
      projects: projects,
      counts: ProjectCounts(projects.length, count('active') + count('planning'), count('onHold'), count('completed'), count('archived'), count('idea')),
      pendingTasks: open.length,
      overdueTasks: open.where((t) => t.utc('dueAtUtc')?.isBefore(startOfToday) ?? false).length,
      tasksByStage: {for (final st in devStages.where((x) => x != 'completed')) st: open.where((t) => t['devStage'] == st).length},
      bugs: BugStats.compute(issues, nowUtc),
      deadlines: deadlines(items, today),
      upcomingReleases: upcoming.take(5).toList(),
      recentReleases: recent.take(5).toList(),
      recentNotes: notes.take(5).toList(),
      snippets: s[EntityType.codeSnippet].where((x) => projectId == null || x['projectId'] == projectId).length,
    );
  }
}
