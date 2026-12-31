import 'workspace_tools.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/billing.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/infra.dart';
import '../../core/domain/monitoring.dart';
import '../../core/domain/release.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/time_tracking.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../shell/app_shell.dart';
import 'analytics_screen.dart';
import 'architecture_screens.dart';
import 'incident_screens.dart';
import 'api_screens.dart';
import 'db_screens.dart';
import 'freelance_screens.dart';
import 'infra_screens.dart';
import 'monitor_screens.dart';
import 'bug_screens.dart';
import 'career_links_screens.dart';
import 'knowledge_screens.dart';
import 'project_workspace.dart';
import 'deployment_screens.dart';
import 'release_screens.dart';
import 'time_screens.dart';
import 'snippet_screens.dart';

final devDeskRoutes = <RouteBase>[
  GoRoute(path: '/dev/customize', builder: (_, _) => const DevDeskCustomizeScreen()),
  ...workspaceToolRoutes,
  ...projectWorkspaceRoutes,
  ...bugRoutes,
  ...releaseRoutes,
  ...deploymentRoutes,
  ...timeRoutes,
  ...analyticsRoutes,
  ...apiRoutes,
  ...dbRoutes,
  ...infraRoutes,
  ...monitorRoutes,
  ...freelanceRoutes,
  ...careerLinkRoutes,
  ...snippetRoutes,
  ...knowledgeRoutes,
  ...architectureRoutes,
  ...incidentRoutes,
];

enum DevSection {
  timer('Timer & development hours', Icons.timer_outlined),
  overview('Overview', Icons.dashboard_outlined),
  pipeline('Workflow pipeline', Icons.view_kanban_outlined),
  deadlines('Upcoming deadlines', Icons.event_outlined),
  bugs('Bugs', Icons.bug_report_outlined),
  projects('Projects', Icons.folder_copy_outlined),
  releases('Releases', Icons.new_releases_outlined),
  deployments('Deployments', Icons.rocket_launch_outlined),
  health('Website & server health', Icons.monitor_heart_outlined),
  freelance('Freelance payments', Icons.handshake_outlined),
  renewals('Expiring domains, SSL & renewals', Icons.event_repeat_rounded),
  notes('Recent technical notes', Icons.menu_book_outlined),
  quickActions('Quick actions', Icons.bolt_outlined);

  const DevSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// DevDesk dashboard layout (order + visibility), persisted on the device like the home dashboard.
class DevLayoutNotifier extends Notifier<List<(DevSection, bool)>> {
  static const key = 'devdesk.layout';

  @override
  List<(DevSection, bool)> build() {
    unawaited(_load());
    return [for (final s in DevSection.values) (s, true)];
  }

  Future<void> _load() async {
    final raw = await ref.read(databaseProvider).getValue(key);
    if (raw == null) return;
    final byName = DevSection.values.asNameMap();
    final items = [
      for (final s in (jsonDecode(raw) as List).cast<Map>())
        if (byName[s['id']] != null) (byName[s['id']]!, s['visible'] != false),
    ];
    for (final s in DevSection.values) {
      if (!items.any((i) => i.$1 == s)) items.add((s, true));
    }
    state = items;
  }

  Future<void> save(List<(DevSection, bool)> items) async {
    state = items;
    await ref.read(databaseProvider).setValue(key, jsonEncode([for (final i in items) {'id': i.$1.name, 'visible': i.$2}]));
  }
}

final devLayoutProvider = NotifierProvider<DevLayoutNotifier, List<(DevSection, bool)>>(DevLayoutNotifier.new);

const _statusGroups = {
  'active': ('Active', {'active', 'planning'}),
  'paused': ('Paused', {'onHold'}),
  'ideas': ('Ideas', {'idea'}),
  'completed': ('Completed', {'completed'}),
  'archived': ('Archived', {'archived'}),
  'all': ('All', <String>{}),
};

String projectStatusLabel(String? s) => switch (s) { 'onHold' => 'Paused', null => 'Planning', _ => s.humanized };

Color projectColor(BuildContext context, Json p) {
  final hex = p.strOrNull('colorHex');
  if (hex != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  return context.accentOf(AppModule.dev);
}

Color severityColor(String? s) => switch (s) {
      'critical' => AppColors.danger,
      'high' => AppColors.warning,
      'medium' => AppColors.info,
      _ => AppColors.success,
    };

/// Context-aware DevDesk quick actions (shared by the hub and the project workspace).
List<(String, IconData, EntityType, Json)> devQuickActions({String? projectId}) => [
      ('Project', Icons.create_new_folder_outlined, EntityType.project, {'status': 'active'}),
      ('Dev task', Icons.add_task_rounded, EntityType.taskItem, {'kind': 'task', 'devStage': 'backlog', 'projectId': ?projectId}),
      ('Report bug', Icons.bug_report_outlined, EntityType.devIssue, {'projectId': ?projectId}),
      ('Snippet', Icons.code_rounded, EntityType.codeSnippet, {'projectId': ?projectId}),
      ('Tech note', Icons.menu_book_outlined, EntityType.note, {'kind': 'knowledge', 'knowledgeType': 'concept', 'projectId': ?projectId}),
      ('Environment', Icons.dns_outlined, EntityType.projectEnvironment, {'projectId': ?projectId}),
    ];

class DevDeskHubScreen extends ConsumerStatefulWidget {
  const DevDeskHubScreen({super.key});

  @override
  ConsumerState<DevDeskHubScreen> createState() => _DevDeskHubScreenState();
}

class _DevDeskHubScreenState extends ConsumerState<DevDeskHubScreen> {
  String? _projectId;
  String _status = 'active';

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(snapshotProvider);
    final layout = ref.watch(devLayoutProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('DevDesk'), actions: [
        IconButton(tooltip: 'Customise DevDesk', icon: const Icon(Icons.tune_rounded), onPressed: () => context.push('/dev/customize')),
        const TopActions(),
      ]),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          final projects = s[EntityType.project].toList()..sort((a, b) => a.str('name').toLowerCase().compareTo(b.str('name').toLowerCase()));
          if (_projectId != null && !projects.any((p) => p.id == _projectId)) _projectId = null;
          final sum = DevDeskMath.summary(s, AppTime.today(), AppTime.nowUtc(), projectId: _projectId);
          return RefreshIndicator(
            onRefresh: () => ref.read(syncEngineProvider).sync(force: true),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
              const ModuleHeader(module: AppModule.dev, title: 'Developer workspace', subtitle: 'Projects, tasks, bugs, snippets and technical notes'),
              const SizedBox(height: Spacing.md),
              Wrap(spacing: 8, children: [for (final tool in workspaceTools) ActionChip(label: Text(tool), onPressed: () => context.push('/dev/tools/$tool'))]),
              if (projects.isNotEmpty) _projectFilter(projects),
              if (projects.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.lg),
                  child: EmptyState(
                    icon: Icons.terminal_rounded,
                    title: 'Start your developer workspace',
                    message: 'Add a software project to track its tasks, bugs, releases and technical notes. Projects you already created in CareerOS appear here too.',
                    actionLabel: 'Add project',
                    onAction: () => openEditor(context, EntityType.project, initial: {'status': 'active'}),
                  ),
                ),
              for (final (section, visible) in layout)
                if (visible && (projects.isNotEmpty || section == DevSection.quickActions || section == DevSection.notes)) ..._section(context, section, s, sum),
            ]),
          );
        },
      ),
    );
  }

  Widget _projectFilter(List<Json> projects) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('All projects'), selected: _projectId == null, onSelected: (_) => setState(() => _projectId = null))),
          for (final p in projects.where((p) => p['status'] != 'archived'))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(p.str('name')), selected: _projectId == p.id, onSelected: (_) => setState(() => _projectId = _projectId == p.id ? null : p.id)),
            ),
        ]),
      );

  List<Widget> _section(BuildContext context, DevSection section, DataSnapshot s, DevSummary sum) {
    final c = context.accentOf(AppModule.dev);
    final text = Theme.of(context).textTheme;
    final q = _projectId == null ? '' : '?project=$_projectId';
    switch (section) {
      case DevSection.overview:
        final n = sum.counts;
        return [
          const SizedBox(height: Spacing.md),
          StatGrid(children: [
            StatTile(
              label: 'Projects',
              value: '${n.total}',
              icon: Icons.folder_copy_outlined,
              color: c,
              caption: '${n.active} active · ${n.paused} paused · ${n.completed} done · ${n.archived} archived',
              onTap: () => context.push('/dev/projects'),
            ),
            StatTile(
              label: 'Pending tasks',
              value: '${sum.pendingTasks}',
              icon: Icons.task_alt_rounded,
              color: sum.overdueTasks > 0 ? AppColors.warning : c,
              caption: sum.overdueTasks > 0 ? '${sum.overdueTasks} overdue' : 'None overdue',
              onTap: () => context.push('/dev/tasks$q'),
            ),
            StatTile(
              label: 'Open bugs',
              value: '${sum.bugs.open}',
              icon: Icons.bug_report_outlined,
              color: sum.bugs.criticalOpen > 0 ? AppColors.danger : c,
              caption: sum.bugs.criticalOpen > 0 ? '${sum.bugs.criticalOpen} critical' : 'No critical bugs',
              onTap: () => context.push('/dev/bugs$q'),
            ),
            StatTile(label: 'Snippets', value: '${sum.snippets}', icon: Icons.code_rounded, color: c, caption: 'Reusable code', onTap: () => context.push('/dev/snippets')),
          ]),
          const SizedBox(height: Spacing.md),
          StatGrid(children: [
            HubTile(icon: Icons.view_kanban_outlined, label: 'Task board', caption: 'Backlog → Completed', color: c, onTap: () => context.push('/dev/tasks$q')),
            HubTile(icon: Icons.bug_report_outlined, label: 'Bug tracker', caption: '${sum.bugs.total} recorded', color: c, onTap: () => context.push('/dev/bugs$q')),
            HubTile(icon: Icons.code_rounded, label: 'Snippet library', caption: '${s[EntityType.codeSnippet].length} snippets', color: c, onTap: () => context.push('/dev/snippets')),
            HubTile(icon: Icons.api_rounded, label: 'API workspace', caption: '${s[EntityType.apiRequest].length} saved request(s)', color: c, onTap: () => context.push('/dev/api')),
            HubTile(icon: Icons.storage_rounded, label: 'Databases', caption: '${s[EntityType.databaseInstance].length} documented · ${s[EntityType.savedQuery].length} queries', color: c, onTap: () => context.push('/dev/databases')),
            HubTile(icon: Icons.dns_outlined, label: 'Infrastructure', caption: '${s[EntityType.infraAsset].length} item(s)', color: c, onTap: () => context.push('/dev/infra')),
            HubTile(icon: Icons.account_tree_outlined, label: 'Architecture lab', caption: '${s[EntityType.architectureDiagram].length} diagram(s)', color: c, onTap: () => context.push('/dev/architecture')),
            HubTile(icon: Icons.crisis_alert_rounded, label: 'Incidents', caption: '${s[EntityType.serviceIncident].where(incidentOpen).length} open', color: c, onTap: () => context.push('/dev/incidents')),
            HubTile(icon: Icons.monitor_heart_outlined, label: 'Monitoring', caption: '${s[EntityType.monitoredEndpoint].length} monitor(s)', color: c, onTap: () => context.push('/dev/monitors')),
            HubTile(icon: Icons.handshake_outlined, label: 'Freelance', caption: '${s[EntityType.client].length} client(s) · ${s[EntityType.invoice].length} invoice(s)', color: c, onTap: () => context.push('/dev/freelance')),
            HubTile(icon: Icons.insights_outlined, label: 'Analytics', caption: 'Progress, bugs, releases, time', color: c, onTap: () => context.push('/dev/analytics$q')),
            HubTile(icon: Icons.timer_outlined, label: 'Development time', caption: 'Timer and reports', color: c, onTap: () => context.push('/dev/time$q')),
            HubTile(icon: Icons.menu_book_outlined, label: 'Knowledge base', caption: '${s[EntityType.note].where((x) => x['kind'] == 'knowledge').length} entries', color: c, onTap: () => context.push('/dev/knowledge')),
          ]),
        ];
      case DevSection.timer:
        final entries = s[EntityType.devTimeEntry].where((e) => _projectId == null || e['projectId'] == _projectId);
        final today = AppTime.today();
        final weekStart = AppTime.startOfDayUtc(today.subtract(Duration(days: today.weekday - 1)));
        final week = TimeTracking.summarize(entries.where((e) => !(e.utc('startedAtUtc')?.isBefore(weekStart) ?? true)), AppTime.nowUtc());
        return [
          const SizedBox(height: Spacing.md),
          ActiveTimerCard(snapshot: s),
          AppCard(
            onTap: () => context.push('/dev/time$q'),
            child: Row(children: [
              Icon(Icons.timer_outlined, color: c),
              const SizedBox(width: Spacing.md),
              Expanded(child: Text(week.entries == 0 ? 'No development time tracked this week' : '${DateFmt.duration(week.totalMinutes)} this week · ${week.byProject.length} project(s)', style: text.bodyMedium)),
              if (TimeTracking.active(s[EntityType.devTimeEntry]) == null)
                TextButton.icon(onPressed: () => pickAndStartTimer(context, ref.read(localStoreProvider), s), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Start')),
            ]),
          ),
        ];
      case DevSection.pipeline:
        final total = sum.tasksByStage.values.fold(0, (a, b) => a + b);
        return [
          SectionHeader('Workflow pipeline', action: 'Board', onAction: () => context.push('/dev/tasks$q')),
          AppCard(
            onTap: () => context.push('/dev/tasks$q'),
            child: total == 0
                ? Text('No development tasks in progress. Give project tasks a workflow stage to see them here.', style: text.bodySmall)
                : Row(children: [
                    for (final st in devStages.where((x) => x != 'completed'))
                      Expanded(
                        child: Column(children: [
                          Text('${sum.tasksByStage[st]}', style: text.titleLarge?.copyWith(color: (sum.tasksByStage[st] ?? 0) > 0 ? c : context.mutedText)),
                          Text(devStageLabels[st]!, style: text.labelSmall, textAlign: TextAlign.center, maxLines: 2),
                        ]),
                      ),
                  ]),
          ),
        ];
      case DevSection.deadlines:
        return [
          const SectionHeader('Upcoming deadlines'),
          if (sum.deadlines.isEmpty) AppCard(child: Text('Nothing due in the next 14 days.', style: text.bodySmall)),
          for (final d in sum.deadlines) Padding(padding: const EdgeInsets.only(bottom: 6), child: _deadlineTile(context, d, s)),
        ];
      case DevSection.bugs:
        final b = sum.bugs;
        return [
          SectionHeader('Bugs', action: 'All bugs', onAction: () => context.push('/dev/bugs$q')),
          AppCard(
            onTap: () => context.push('/dev/bugs$q'),
            child: b.total == 0
                ? Text('No bugs recorded yet.', style: text.bodySmall)
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final sev in issueSeverities.reversed) Pill('${b.openBySeverity[sev]} ${sev.capitalized}', color: severityColor(sev)),
                    ]),
                    const SizedBox(height: Spacing.sm),
                    Text(
                      [
                        '${b.open} open of ${b.total}',
                        '${b.resolvedInWindow} resolved in 30 days',
                        b.averageResolutionMinutes == null ? 'no resolved bugs yet' : 'average fix time ${DateFmt.duration(b.averageResolutionMinutes!)}',
                        if (b.reopened > 0) '${b.reopened} reopened',
                      ].join(' · '),
                      style: text.bodySmall,
                    ),
                  ]),
          ),
        ];
      case DevSection.projects:
        final group = _statusGroups[_status]!;
        final list = sum.projects.where((p) => _status == 'all' || group.$2.contains(p['status'] ?? 'planning')).toList()
          ..sort((a, b) => TaskCalc.priorityRank(b).compareTo(TaskCalc.priorityRank(a)) != 0 ? TaskCalc.priorityRank(b).compareTo(TaskCalc.priorityRank(a)) : a.str('name').compareTo(b.str('name')));
        return [
          SectionHeader('Projects', action: 'All', onAction: () => context.push('/dev/projects')),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final e in _statusGroups.entries)
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(e.value.$1), selected: _status == e.key, onSelected: (_) => setState(() => _status = e.key))),
            ]),
          ),
          const SizedBox(height: Spacing.sm),
          if (list.isEmpty) AppCard(child: Text('No ${group.$1.toLowerCase()} projects.', style: text.bodySmall)),
          for (final p in list) Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: ProjectCard(project: p, snapshot: s)),
        ];
      case DevSection.releases:
        if (sum.upcomingReleases.isEmpty && sum.recentReleases.isEmpty) return const [];
        String project(Json r) => s[EntityType.project].firstWhere((p) => p.id == r['projectId'], orElse: () => const {}).strOrNull('name') ?? '';
        return [
          const SectionHeader('Releases'),
          for (final (label, list) in [('Upcoming', sum.upcomingReleases), ('Recent', sum.recentReleases)])
            for (final r in list)
              RecordTile(
                leading: Icon(label == 'Upcoming' ? Icons.schedule_rounded : Icons.new_releases_outlined, color: c),
                title: '${project(r)} ${r.str('versionName')}',
                subtitle: '$label · ${DateFmt.date(r.date('releasedOn')!)}',
                onTap: () => context.push('/dev/releases/${r.id}'),
              ),
        ];
      case DevSection.deployments:
        final all = s[EntityType.deployment].where((d) => _projectId == null || d['projectId'] == _projectId).toList();
        if (all.isEmpty) return const [];
        final st = DeploymentStats.compute(all, AppTime.nowUtc());
        final recent = all.where((d) => d.utc('deployedAtUtc') != null).toList()..sort((a, b) => b.str('deployedAtUtc').compareTo(a.str('deployedAtUtc')));
        final scheduled = all.where((d) => (d['status'] ?? 'planned') == 'planned' && d.utc('scheduledAtUtc') != null && d.utc('scheduledAtUtc')!.isAfter(AppTime.nowUtc())).toList()
          ..sort((a, b) => a.str('scheduledAtUtc').compareTo(b.str('scheduledAtUtc')));
        return [
          SectionHeader('Deployments', action: 'History', onAction: () => context.push('/dev/deployments$q')),
          AppCard(
            onTap: () => context.push('/dev/deployments$q'),
            child: Text(
              [
                st.successRatePercent == null ? 'No finished deployments yet' : '${st.successRatePercent}% successful',
                '${st.succeeded} succeeded · ${st.failed} failed · ${st.rolledBack} rolled back',
                if (st.scheduled > 0) '${st.scheduled} scheduled',
              ].join(' · '),
              style: text.bodySmall,
            ),
          ),
          for (final d in [...scheduled.take(3), ...recent.take(3)]) DeploymentTile(deployment: d, snapshot: s),
        ];
      case DevSection.health:
        final monitors = s[EntityType.monitoredEndpoint].where((m) => _projectId == null || m['projectId'] == _projectId).toList();
        if (monitors.isEmpty) return const [];
        final statuses = [for (final m in monitors) (m, monitorStatus(m, s[EntityType.monitorResult], s[EntityType.monitorIncident], AppTime.nowUtc()))];
        final down = statuses.where((x) => x.$2.state == MonitorState.down || x.$2.state == MonitorState.failing).toList();
        return [
          SectionHeader('Website & server health', action: 'Monitors', onAction: () => context.push('/dev/monitors')),
          AppCard(
            accent: down.isNotEmpty ? AppColors.danger : statuses.any((x) => x.$2.state == MonitorState.stale) ? AppColors.mutedLight : AppColors.success,
            onTap: () => context.push('/dev/monitors'),
            child: Text(
              down.isEmpty
                  ? '${statuses.where((x) => x.$2.state == MonitorState.up).length} of ${monitors.length} up${statuses.any((x) => x.$2.state == MonitorState.stale) ? ' · ${statuses.where((x) => x.$2.state == MonitorState.stale).length} without a recent check' : ''}${statuses.any((x) => x.$2.state == MonitorState.noData) ? ' · ${statuses.where((x) => x.$2.state == MonitorState.noData).length} not checked yet' : ''}'
                  : '${down.length} of ${monitors.length} failing: ${down.map((x) => x.$1.str('name')).join(', ')}',
              style: text.bodyMedium,
            ),
          ),
        ];
      case DevSection.freelance:
        if (s[EntityType.invoice].isEmpty) return const [];
        final f = freelanceSummary(s, AppTime.today());
        return [
          SectionHeader('Freelance payments', action: 'Freelance', onAction: () => context.push('/dev/freelance')),
          AppCard(
            accent: f.overdue > 0 ? AppColors.danger : context.accentOf(AppModule.dev),
            onTap: () => context.push('/dev/freelance'),
            child: Text(
              [
                f.outstanding == 0 ? 'Nothing outstanding' : '${MoneyFmt.format(f.outstanding)} outstanding',
                if (f.overdue > 0) '${MoneyFmt.format(f.overdue)} overdue',
                '${MoneyFmt.format(f.receivedThisMonth)} received this month',
              ].join(' · '),
              style: text.bodyMedium,
            ),
          ),
        ];
      case DevSection.renewals:
        final due = upcomingRenewals(s[EntityType.infraAsset].where((a) => _projectId == null || a['projectId'] == _projectId), AppTime.today());
        final backupsDue = s[EntityType.backupSchedule].where((b) => b['isActive'] != false && InfraMath.backupOverdue(b.date('lastSucceededOn'), b.str('frequency', 'daily'), AppTime.today())).length;
        if (due.isEmpty && backupsDue == 0) return const [];
        return [
          SectionHeader('Renewals & backups', action: 'Infrastructure', onAction: () => context.push('/dev/infra')),
          for (final (a, days, state) in due.take(5))
            RecordTile(
              leading: Icon(infraIcon(a['kind'] as String?), color: renewalColor(state)),
              title: a.str('name'),
              subtitle: renewalLabel(days, state, ssl: a['kind'] == 'sslCertificate'),
              onTap: () => context.push('/dev/infra/${a.id}'),
            ),
          if (backupsDue > 0) RecordTile(leading: const Icon(Icons.backup_outlined, color: AppColors.warning), title: '$backupsDue backup(s) overdue', onTap: () => context.push('/dev/infra')),
        ];
      case DevSection.notes:
        return [
          SectionHeader('Recent technical notes', action: 'Knowledge base', onAction: () => context.push('/dev/knowledge')),
          if (sum.recentNotes.isEmpty) AppCard(child: Text('Record fixes, commands and decisions so you never solve the same problem twice.', style: text.bodySmall)),
          for (final n in sum.recentNotes)
            RecordTile(
              leading: Icon(Icons.article_outlined, color: c),
              title: n.str('title'),
              subtitle: [knowledgeTypeLabels[n['knowledgeType']] ?? 'Note', DateFmt.relative(n.utc('updatedAtUtc') ?? AppTime.nowUtc())].join(' · '),
              onTap: () => context.push('/dev/knowledge/${n.id}'),
            ),
        ];
      case DevSection.quickActions:
        return [
          const SectionHeader('Quick actions'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (label, icon, type, initial) in devQuickActions(projectId: _projectId))
              ActionChip(avatar: Icon(icon, size: 18, color: c), label: Text(label), onPressed: () => openEditor(context, type, initial: initial)),
          ]),
        ];
    }
  }

  Widget _deadlineTile(BuildContext context, DeadlineItem d, DataSnapshot s) {
    final today = AppTime.today();
    final days = d.date.difference(today).inDays;
    final overdue = days < 0;
    final project = s[EntityType.project].firstWhere((p) => p.id == d.projectId, orElse: () => const {});
    return RecordTile(
      leading: Icon(switch (d.kind) { 'project' => Icons.flag_outlined, 'milestone' => Icons.outlined_flag_rounded, _ => Icons.task_alt_rounded }, color: overdue ? AppColors.danger : context.accentOf(AppModule.dev)),
      title: d.title,
      subtitle: [
        d.kind.capitalized,
        if (d.kind != 'project' && project.isNotEmpty) project.str('name'),
        overdue ? '${-days} day(s) overdue' : days == 0 ? 'Due today' : days == 1 ? 'Due tomorrow' : 'Due ${DateFmt.shortDate(d.date)}',
      ].join(' · '),
      onTap: () => d.kind == 'task' ? context.push('/life/tasks/${d.id}') : context.push('/dev/projects/${d.projectId}'),
    );
  }
}

/// Project overview card: type, version, progress (or "no tasks yet"), open work and target date.
class ProjectCard extends StatelessWidget {
  const ProjectCard({super.key, required this.project, required this.snapshot});

  final Json project;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final text = Theme.of(context).textTheme;
    final color = projectColor(context, p);
    final tasks = snapshot[EntityType.taskItem].where((t) => t['projectId'] == p.id).toList();
    final percent = DevDeskMath.progressPercent(tasks);
    final bugs = snapshot[EntityType.devIssue].where((i) => i['projectId'] == p.id && IssueRules.isOpen(i['status'] as String?)).toList();
    final critical = bugs.where((b) => b['severity'] == 'critical').length;
    final target = p.date('targetDate');
    return AppCard(
      accent: color,
      onTap: () => context.push('/dev/projects/${p.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(radius: 16, backgroundColor: color.withValues(alpha: 0.15), child: Text(p.str('name').isEmpty ? '?' : p.str('name')[0].toUpperCase(), style: TextStyle(color: color, fontWeight: FontWeight.w700))),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.str('name'), style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text([projectTypeLabels[p['projectType']] ?? 'Project', if (p.strOrNull('currentVersion') != null) 'v${p.str('currentVersion')}'].join(' · '), style: text.bodySmall),
            ]),
          ),
          Pill(projectStatusLabel(p['status'] as String?), color: p['status'] == 'onHold' ? AppColors.warning : p['status'] == 'completed' ? AppColors.success : null),
        ]),
        const SizedBox(height: Spacing.sm),
        if (percent == null)
          Text('No tasks yet', style: text.bodySmall?.copyWith(color: context.mutedText))
        else
          Row(children: [
            Expanded(child: ProgressLine(value: percent / 100, color: color, label: '$percent% complete')),
            const SizedBox(width: Spacing.sm),
            Text('$percent%', style: text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
          ]),
        const SizedBox(height: 4),
        Text(
          [
            '${tasks.where(DevDeskMath.isOpenTask).length} open task(s)',
            '${bugs.length} open bug(s)${critical > 0 ? ' · $critical critical' : ''}',
            if (target != null) 'target ${DateFmt.shortDate(target)}',
          ].join(' · '),
          style: text.bodySmall?.copyWith(color: critical > 0 ? AppColors.danger : null),
        ),
      ]),
    );
  }
}

class DevDeskCustomizeScreen extends ConsumerWidget {
  const DevDeskCustomizeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(devLayoutProvider);
    final notifier = ref.read(devLayoutProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Customise DevDesk'), actions: [
        TextButton(onPressed: () => notifier.save([for (final s in DevSection.values) (s, true)]), child: const Text('Reset')),
      ]),
      body: ReorderableListView(
        padding: Spacing.page,
        onReorderItem: (from, to) {
          final list = [...items];
          final item = list.removeAt(from);
          list.insert(to, item);
          notifier.save(list);
        },
        children: [
          for (final (i, (section, visible)) in items.indexed)
            SwitchListTile(
              key: ValueKey(section),
              secondary: Icon(section.icon),
              title: Text(section.label),
              subtitle: const Text('Drag to reorder'),
              value: visible,
              onChanged: (v) {
                final list = [...items];
                list[i] = (section, v);
                notifier.save(list);
              },
            ),
        ],
      ),
    );
  }
}
