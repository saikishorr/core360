import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/release.dart';
import '../../core/domain/project_finance.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/time_tracking.dart';
import '../../core/entities/entity_types.dart';
import '../../core/integrations/github.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../documents/documents_screen.dart';
import '../search/search_screen.dart';
import '../life/life_screens.dart';
import 'architecture_screens.dart';
import 'bug_screens.dart';
import 'incident_screens.dart';
import 'career_links_screens.dart';
import 'deployment_screens.dart';
import 'github_section.dart';
import 'time_screens.dart';
import 'release_screens.dart';
import 'devdesk_hub.dart';

final projectWorkspaceRoutes = <RouteBase>[
  GoRoute(path: '/dev/projects', builder: (_, _) => const DevProjectsScreen()),
  GoRoute(path: '/dev/projects/:id', builder: (_, s) => ProjectWorkspaceScreen(id: s.pathParameters['id']!, initialTab: s.uri.queryParameters['tab'])),
  GoRoute(path: '/dev/tasks', builder: (_, s) => DevTasksScreen(projectId: s.uri.queryParameters['project'])),
];

/// A project task's stage for the board: its own stage, or one derived from its status for tasks created elsewhere.
String boardStage(Json t) => t['devStage'] as String? ?? DevWorkflow.stageFor(t['status'] as String? ?? 'todo', 'backlog');

const _kindIcons = {
  'epic': Icons.auto_awesome_motion_outlined,
  'feature': Icons.star_outline_rounded,
  'userStory': Icons.person_outline_rounded,
  'improvement': Icons.trending_up_rounded,
  'techDebt': Icons.construction_rounded,
  'bug': Icons.bug_report_outlined,
  'chore': Icons.cleaning_services_outlined,
};

String kindLabel(String? k) => switch (k) { 'userStory' => 'User story', 'techDebt' => 'Tech debt', null => 'Task', _ => k.capitalized };

class DevProjectsScreen extends ConsumerWidget {
  const DevProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    return EntityListScreen(
      type: EntityType.project,
      title: 'Software projects',
      emptyIcon: Icons.folder_copy_outlined,
      emptyMessage: 'Websites, apps, APIs, SaaS, open-source and freelance work – each with its own workspace.',
      initialValues: const {'status': 'active'},
      filters: [
        ListFilter('Active', (p) => const {'active', 'planning'}.contains(p['status'] ?? 'planning')),
        ListFilter('Paused', (p) => p['status'] == 'onHold'),
        ListFilter('Ideas', (p) => p['status'] == 'idea'),
        ListFilter('Completed', (p) => p['status'] == 'completed'),
        ListFilter('Archived', (p) => p['status'] == 'archived'),
        ListFilter('All', (p) => true),
      ],
      sort: (a, b) => a.str('name').toLowerCase().compareTo(b.str('name').toLowerCase()),
      tileBuilder: (context, p) => s == null ? RecordTile(title: p.str('name')) : ProjectCard(project: p, snapshot: s),
    );
  }
}

class ProjectWorkspaceScreen extends ConsumerWidget {
  const ProjectWorkspaceScreen({super.key, required this.id, this.initialTab});

  final String id;
  final String? initialTab;

  static const tabs = ['overview', 'tasks', 'bugs', 'releases', 'deploys', 'docs'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(entityProvider((EntityType.project, id)));
    final snap = ref.watch(snapshotProvider);
    return DefaultTabController(
      length: tabs.length,
      initialIndex: tabs.indexOf(initialTab ?? '').clamp(0, tabs.length - 1),
      child: Scaffold(
        appBar: AppBar(
          title: Text(project.value?.str('name') ?? 'Project'),
          actions: [
            PopupMenuButton<String>(
              tooltip: 'Add',
              icon: const Icon(Icons.add_rounded),
              onSelected: (v) {
                final p = project.value;
                switch (v) {
                  case 'bug':
                    openEditor(context, EntityType.devIssue, initial: {'projectId': id});
                  case 'release':
                    openEditor(context, EntityType.projectRelease, initial: {'projectId': id, 'versionName': p?.strOrNull('currentVersion') ?? ''});
                  case 'deployment':
                    openEditor(context, EntityType.deployment, initial: {'projectId': id, 'versionName': p?.strOrNull('currentVersion') ?? ''});
                  case 'milestone':
                    openEditor(context, EntityType.projectMilestone, initial: {'projectId': id});
                  case 'environment':
                    openEditor(context, EntityType.projectEnvironment, initial: {'projectId': id});
                  case 'diagram':
                    newDiagram(context, snap.value, initial: {'projectId': id});
                  case 'incident':
                    openEditor(context, EntityType.serviceIncident, initial: {'projectId': id});
                  case 'conversation':
                    openEditor(context, EntityType.clientInteraction, initial: {'clientId': p?['clientId'], 'projectId': id});
                  case 'note':
                    openEditor(context, EntityType.note, initial: {'kind': 'knowledge', 'knowledgeType': 'concept', 'projectId': id});
                  default:
                    openEditor(context, EntityType.taskItem, initial: {'projectId': id, 'kind': v, 'devStage': 'backlog', 'category': p?.str('name')});
                }
              },
              itemBuilder: (_) => [
                for (final k in const ['epic', 'feature', 'userStory', 'task', 'improvement', 'techDebt']) PopupMenuItem(value: k, child: Text(kindLabel(k))),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'bug', child: Text('Bug')),
                const PopupMenuItem(value: 'milestone', child: Text('Milestone')),
                const PopupMenuItem(value: 'release', child: Text('Release')),
                const PopupMenuItem(value: 'deployment', child: Text('Deployment')),
                const PopupMenuItem(value: 'environment', child: Text('Environment')),
                const PopupMenuItem(value: 'note', child: Text('Technical note')),
                const PopupMenuItem(value: 'diagram', child: Text('Diagram')),
                const PopupMenuItem(value: 'incident', child: Text('Incident')),
                if (project.value?['clientId'] != null) const PopupMenuItem(value: 'conversation', child: Text('Client conversation')),
              ],
            ),
            IconButton(tooltip: 'Edit project', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.project, id: id)),
          ],
          bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Overview'), Tab(text: 'Tasks'), Tab(text: 'Bugs'), Tab(text: 'Releases'), Tab(text: 'Deploys'), Tab(text: 'Docs')]),
        ),
        body: AsyncBody(
          value: project,
          builder: (p) {
            if (p == null) return const EmptyState(icon: Icons.delete_outline, title: 'This project was deleted');
            return AsyncBody(
              value: snap,
              builder: (s) => TabBarView(children: [
                _Overview(project: p, s: s),
                DevTaskBoard(projectId: id, snapshot: s),
                BugList(snapshot: s, projectId: id, embedded: true),
                _Releases(project: p, s: s),
                DeploymentList(snapshot: s, projectId: id),
                _Docs(project: p, s: s),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview({required this.project, required this.s});

  final Json project;
  final DataSnapshot s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = project;
    final text = Theme.of(context).textTheme;
    final color = projectColor(context, p);
    final tasks = s[EntityType.taskItem].where((t) => t['projectId'] == p.id).toList();
    final percent = DevDeskMath.progressPercent(tasks);
    final bugs = BugStats.compute(s[EntityType.devIssue].where((i) => i['projectId'] == p.id), AppTime.nowUtc());
    final milestones = s[EntityType.projectMilestone].where((m) => m['projectId'] == p.id).toList()
      ..sort((a, b) => (a['dueDate'] as String? ?? '9').compareTo(b['dueDate'] as String? ?? '9'));
    final envs = s[EntityType.projectEnvironment].where((e) => e['projectId'] == p.id).toList()
      ..sort((a, b) => const ['development', 'testing', 'staging', 'production'].indexOf(a.str('kind')).compareTo(const ['development', 'testing', 'staging', 'production'].indexOf(b.str('kind'))));
    final goal = s[EntityType.goal].where((g) => g.id == p['goalId']).firstOrNull;
    final now = AppTime.nowUtc();
    final entries = s[EntityType.devTimeEntry].where((e) => e['projectId'] == p.id).toList();
    final estimated = tasks.fold<int>(0, (a, t) => a + t.integer('estimatedMinutes'));
    final hasEstimates = tasks.any((t) => t['estimatedMinutes'] != null);
    // Tracked sessions (incl. ones without a task) plus manual actuals of tasks that have no tracked time.
    final tracked = TimeTracking.summarize(entries, now).totalMinutes;
    final manualOnly = tasks.where((t) => !entries.any((e) => e['taskItemId'] == t.id)).fold<int>(0, (a, t) => a + t.integer('actualMinutes'));
    final actual = tracked + manualOnly;
    final hasActuals = entries.isNotEmpty || tasks.any((t) => t['actualMinutes'] != null);

    Widget link(String label, String key) => ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label),
          subtitle: Text(p.str(key), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: p.str(key)));
              if (context.mounted) showSnack(context, '$label copied');
            },
          ),
        );

    return ListView(padding: Spacing.page, children: [
      ActiveTimerCard(snapshot: s),
      Wrap(spacing: 8, children: [
        ActionChip(avatar: const Icon(Icons.play_arrow_rounded, size: 18), label: const Text('Start timer'), onPressed: () => startTimerFlow(context, ref.read(localStoreProvider), p.id)),
        ActionChip(avatar: const Icon(Icons.timer_outlined, size: 18), label: const Text('Time report'), onPressed: () => context.push('/dev/time?project=${p.id}')),
        ActionChip(avatar: const Icon(Icons.insights_outlined, size: 18), label: const Text('Analytics'), onPressed: () => context.push('/dev/analytics?project=${p.id}')),
      ]),
      const SizedBox(height: Spacing.sm),
      for (final i in s[EntityType.serviceIncident].where((i) => i['projectId'] == p.id && incidentOpen(i))) IncidentTile(i),
      AppCard(
        accent: color,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill(projectTypeLabels[p['projectType']] ?? 'Project', color: color),
            Pill(projectStatusLabel(p['status'] as String?)),
            if (p['priority'] != null) Pill('${(p['priority'] as String).capitalized} priority', color: priorityColor(p['priority'] as String?)),
            if (p.strOrNull('currentVersion') != null) Pill('v${p.str('currentVersion')}', icon: Icons.sell_outlined),
            if (p.strOrNull('category') != null) Pill(p.str('category')),
          ]),
          if (p.strOrNull('description') != null) ...[const SizedBox(height: Spacing.sm), Text(p.str('description'))],
          const SizedBox(height: Spacing.md),
          if (percent == null)
            Text('No tasks yet – add features and tasks to track progress.', style: text.bodySmall?.copyWith(color: context.mutedText))
          else
            ProgressLine(value: percent / 100, color: color, label: '$percent% of ${tasks.where((t) => t['kind'] != 'epic' && t['status'] != 'archived').length} task(s) complete'),
          const SizedBox(height: Spacing.sm),
          Text(
            [
              if (p.date('startDate') != null) 'Started ${DateFmt.date(p.date('startDate')!)}',
              if (p.date('targetDate') != null) 'Target ${DateFmt.date(p.date('targetDate')!)}',
              hasEstimates ? 'Estimated ${DateFmt.duration(estimated)}' : 'No estimates',
              hasActuals ? 'Spent ${DateFmt.duration(actual)}' : 'No time recorded',
            ].join(' · '),
            style: text.bodySmall,
          ),
        ]),
      ),
      const SizedBox(height: Spacing.md),
      StatGrid(children: [
        StatTile(label: 'Open tasks', value: '${tasks.where(DevDeskMath.isOpenTask).length}', icon: Icons.task_alt_rounded, color: color),
        StatTile(label: 'Open bugs', value: '${bugs.open}', icon: Icons.bug_report_outlined, color: bugs.criticalOpen > 0 ? AppColors.danger : color, caption: bugs.criticalOpen > 0 ? '${bugs.criticalOpen} critical' : null),
      ]),
      Builder(builder: (context) {
        final money = projectMoney(s, p);
        final f = money.finance;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionHeader('Money', action: 'Add expense', onAction: () => openEditor(context, EntityType.transaction, initial: {'transactionType': 'expense', 'projectId': p.id})),
          if (money.isEmpty)
            Text('No income, expenses or budget recorded. Tag FinTrack transactions with this project, or invoice a client.', style: text.bodySmall)
          else
            AppCard(
              accent: f.overBudget ? AppColors.danger : color,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  '${MoneyFmt.format(f.incomeMinor)} income · ${MoneyFmt.format(f.expenseMinor)} expenses · ${f.profitMinor < 0 ? 'loss' : 'profit'} ${MoneyFmt.format(f.profitMinor.abs())}${f.marginPermille == null ? '' : ' (${f.marginPermille! / 10}% margin)'}',
                ),
                if (f.budgetMinor != null && f.budgetUsedPermille != null) ...[
                  const SizedBox(height: Spacing.sm),
                  ProgressLine(value: f.budgetUsedPermille! / 1000, color: f.overBudget ? AppColors.danger : color, label: 'Budget used'),
                  Text('${f.budgetUsedPermille! ~/ 10}% of the ${MoneyFmt.format(f.budgetMinor!)} budget${f.overBudget ? ' – over budget' : ''}', style: text.bodySmall?.copyWith(color: f.overBudget ? AppColors.danger : null)),
                ],
                if (money.invoicedIncomeMinor > 0) Text('${MoneyFmt.format(money.invoicedIncomeMinor)} from invoice payments', style: text.bodySmall),
                if (money.recurringInfraMonthlyMinor > 0) Text('Infrastructure commitments about ${MoneyFmt.format(money.recurringInfraMonthlyMinor)} a month (paid bills appear as expenses)', style: text.bodySmall),
              ]),
            ),
        ]);
      }),
      if (p.strOrNull('techStack') != null) ...[
        const SectionHeader('Technology stack'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final t in p.str('techStack').split(',').map((x) => x.trim()).where((x) => x.isNotEmpty)) Chip(label: Text(t), visualDensity: VisualDensity.compact)]),
      ],
      if (p.strOrNull('repositoryUrl') != null || p.strOrNull('deploymentUrl') != null) ...[
        const SectionHeader('Links'),
        if (p.strOrNull('repositoryUrl') != null) link('Repository', 'repositoryUrl'),
        if (p.strOrNull('deploymentUrl') != null) link('Live application', 'deploymentUrl'),
      ],
      if (gitHubRepoOf(p.strOrNull('repositoryUrl')) case final repo?) GitHubSection(repo: repo),
      SectionHeader('Environments', action: 'Add', onAction: () => openEditor(context, EntityType.projectEnvironment, initial: {'projectId': p.id})),
      if (envs.isEmpty) Text('Development, staging and production URLs and branches. No passwords or keys here.', style: text.bodySmall),
      for (final e in envs)
        RecordTile(
          leading: Icon(e['kind'] == 'production' ? Icons.public_rounded : Icons.dns_outlined, color: e['kind'] == 'production' ? AppColors.success : color),
          title: e.str('name'),
          subtitle: [e.str('kind').capitalized, if (e.strOrNull('branch') != null) 'branch ${e.str('branch')}', if (e.strOrNull('url') != null) e.str('url')].join(' · '),
          onTap: () => openEditor(context, EntityType.projectEnvironment, id: e.id),
        ),
      SectionHeader('Milestones', action: 'Add', onAction: () => openEditor(context, EntityType.projectMilestone, initial: {'projectId': p.id})),
      if (milestones.isEmpty) Text('No milestones yet.', style: text.bodySmall),
      for (final m in milestones)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: m.flag('isCompleted'),
          title: Text(m.str('title')),
          subtitle: m.date('dueDate') == null ? null : Text(DateFmt.date(m.date('dueDate')!), style: TextStyle(color: !m.flag('isCompleted') && m.date('dueDate')!.isBefore(AppTime.today()) ? AppColors.danger : null)),
          onChanged: (v) => ref.read(localStoreProvider).save(EntityType.projectMilestone, {...m, 'isCompleted': v == true, 'completedAtUtc': v == true ? AppTime.isoUtc(AppTime.nowUtc()) : null}),
          secondary: IconButton(tooltip: 'Edit milestone', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => openEditor(context, EntityType.projectMilestone, id: m.id)),
        ),
      CareerSuggestionsSection(project: p, snapshot: s),
      if (goal != null) ...[
        const SectionHeader('Personal goal'),
        RecordTile(leading: Icon(Icons.emoji_events_outlined, color: context.accentOf(AppModule.life)), title: goal.str('title'), onTap: () => context.push('/life/goals/${goal.id}')),
      ],
      if (p.strOrNull('requirements') != null) ...[const SectionHeader('Features & requirements'), MarkdownView(text: p.str('requirements'))],
      if (p.strOrNull('developmentNotes') != null) ...[const SectionHeader('Development notes'), MarkdownView(text: p.str('developmentNotes'))],
      const SizedBox(height: 80),
    ]);
  }
}

class _Releases extends StatelessWidget {
  const _Releases({required this.project, required this.s});

  final Json project;
  final DataSnapshot s;

  @override
  Widget build(BuildContext context) {
    final releases = s[EntityType.projectRelease].where((r) => r['projectId'] == project.id && r.date('releasedOn') != null).toList()
      ..sort((a, b) => b.date('releasedOn')!.compareTo(a.date('releasedOn')!));
    final today = AppTime.today();
    final color = projectColor(context, project);
    if (releases.isEmpty) {
      return EmptyState(
        icon: Icons.new_releases_outlined,
        title: 'No releases yet',
        message: 'Record versions you ship – tasks and bug fixes can be linked to a release.',
        actionLabel: 'Add release',
        onAction: () => openEditor(context, EntityType.projectRelease, initial: {'projectId': project.id, 'versionName': SemVersion.next(project.strOrNull('currentVersion'), 'minor'), 'releaseType': 'minor'}),
      );
    }
    return ListView(padding: Spacing.page, children: [
      Align(alignment: Alignment.centerLeft, child: NewReleaseButton(project: project, releases: releases)),
      const SizedBox(height: Spacing.sm),
      for (final (i, r) in releases.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 28,
              child: Column(children: [
                Icon(r.date('releasedOn')!.isAfter(today) ? Icons.radio_button_unchecked : Icons.circle, size: 14, color: color),
                if (i < releases.length - 1) Expanded(child: Container(width: 2, color: color.withValues(alpha: 0.3))),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: Spacing.md),
                child: AppCard(
                  onTap: () => context.push('/dev/releases/${r.id}'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text([r.str('versionName'), if (r.strOrNull('title') != null) r.str('title')].join(' – '), style: Theme.of(context).textTheme.titleSmall)),
                      Pill(releaseStatusLabels[r['status'] ?? 'released'] ?? '', color: releaseStatusColor(r['status'] as String?)),
                      const SizedBox(width: Spacing.sm),
                      Text(r.date('releasedOn')!.isAfter(today) ? 'Planned ${DateFmt.date(r.date('releasedOn')!)}' : DateFmt.date(r.date('releasedOn')!), style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    Text(
                      '${s[EntityType.taskItem].where((t) => t['releaseId'] == r.id).length} task(s) · ${s[EntityType.devIssue].where((b) => b['fixedInReleaseId'] == r.id).length} bug fix(es)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (r.strOrNull('notes') != null) ...[const SizedBox(height: Spacing.sm), Text(r.str('notes'), maxLines: 3, overflow: TextOverflow.ellipsis)],
                  ]),
                ),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _Docs extends StatelessWidget {
  const _Docs({required this.project, required this.s});

  final Json project;
  final DataSnapshot s;

  @override
  Widget build(BuildContext context) {
    final notes = s[EntityType.note].where((n) => n['projectId'] == project.id).toList()..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
    final snippets = s[EntityType.codeSnippet].where((x) => x['projectId'] == project.id).toList();
    final incidents = s[EntityType.serviceIncident].where((i) => i['projectId'] == project.id).toList()..sort((a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc')));
    final c = context.accentOf(AppModule.dev);
    return ListView(padding: Spacing.page, children: [
      SectionHeader('Diagrams', action: 'Add', onAction: () => newDiagram(context, s, initial: {'projectId': project.id})),
      if (!s[EntityType.architectureDiagram].any((d) => d['projectId'] == project.id)) Text('Draw the system, its deployment or a request from start to end.', style: Theme.of(context).textTheme.bodySmall),
      for (final d in s[EntityType.architectureDiagram].where((d) => d['projectId'] == project.id)) DiagramTile(d, s),
      SectionHeader('Technical notes', action: 'Add', onAction: () => openEditor(context, EntityType.note, initial: {'kind': 'knowledge', 'knowledgeType': 'concept', 'projectId': project.id})),
      if (notes.isEmpty) Text('Architecture decisions, setup steps and fixes for this project.', style: Theme.of(context).textTheme.bodySmall),
      for (final n in notes)
        RecordTile(
          leading: Icon(Icons.article_outlined, color: c),
          title: n.str('title').isEmpty ? 'Untitled' : n.str('title'),
          subtitle: knowledgeTypeLabels[n['knowledgeType']] ?? n.str('kind').capitalized,
          onTap: () => openRecord(context, EntityType.note, n),
        ),
      SectionHeader('Snippets', action: 'Add', onAction: () => openEditor(context, EntityType.codeSnippet, initial: {'projectId': project.id})),
      if (snippets.isEmpty) Text('No snippets linked to this project.', style: Theme.of(context).textTheme.bodySmall),
      for (final x in snippets) RecordTile(leading: Icon(Icons.code_rounded, color: c), title: x.str('title'), subtitle: x.str('language'), onTap: () => context.push('/dev/snippets/${x.id}')),
      if (incidents.isNotEmpty) const SectionHeader('Incidents'),
      for (final i in incidents) IncidentTile(i),
      RecordLinksSection(type: EntityType.project, id: project.id),
      AttachmentsSection(entityType: 'Project', entityId: project.id),
      const SizedBox(height: 80),
    ]);
  }
}

class DevTasksScreen extends ConsumerWidget {
  const DevTasksScreen({super.key, this.projectId});

  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final name = snap.value?[EntityType.project].where((p) => p.id == projectId).firstOrNull?.str('name');
    return Scaffold(
      appBar: AppBar(title: Text(name == null ? 'Development tasks' : '$name tasks')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add dev task',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.taskItem, initial: {'kind': 'task', 'devStage': 'backlog', 'projectId': ?projectId}),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(value: snap, builder: (s) => DevTaskBoard(projectId: projectId, snapshot: s, showProject: projectId == null)),
    );
  }
}

enum _BoardView { kanban, list, calendar }

/// Development tasks of one project (or all projects): Kanban by workflow stage, list grouped by stage, or a 14-day agenda.
class DevTaskBoard extends ConsumerStatefulWidget {
  const DevTaskBoard({super.key, required this.snapshot, this.projectId, this.showProject = false});

  final DataSnapshot snapshot;
  final String? projectId;
  final bool showProject;

  @override
  ConsumerState<DevTaskBoard> createState() => _DevTaskBoardState();
}

class _DevTaskBoardState extends ConsumerState<DevTaskBoard> {
  _BoardView _view = _BoardView.kanban;
  String _kind = 'all';

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final projects = {for (final p in s[EntityType.project]) p.id: p};
    final all = s[EntityType.taskItem].where((t) => t['projectId'] != null && projects.containsKey(t['projectId']) && (widget.projectId == null || t['projectId'] == widget.projectId)).toList();
    final tasks = all.where((t) => t['status'] != 'archived' && (_kind == 'all' || t['kind'] == _kind)).toList()..sort(TaskCalc.compare);
    final text = Theme.of(context).textTheme;

    final byTask = TimeTracking.minutesByTask(s[EntityType.devTimeEntry], AppTime.nowUtc());
    int? actualOf(Json t) => TimeTracking.actualFrom(t, byTask);

    Widget card(Json t) {
      final p = projects[t['projectId']];
      final subs = all.where((x) => x['parentTaskId'] == t.id).toList();
      final meta = [
        kindLabel(t['kind'] as String?),
        if (widget.showProject && p != null) p.str('name'),
        if (t.utc('dueAtUtc') != null) DateFmt.relative(t.utc('dueAtUtc')!),
        if (subs.isNotEmpty) '${subs.where((x) => x['status'] == 'done').length}/${subs.length} subtasks',
        if (t['estimatedMinutes'] != null) 'est ${DateFmt.duration(t.integer('estimatedMinutes'))}${actualOf(t) != null ? ' / ${DateFmt.duration(actualOf(t)!)}' : ''}',
      ].join(' · ');
      final over = t['estimatedMinutes'] != null && (actualOf(t) ?? 0) > t.integer('estimatedMinutes');
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(_kindIcons[t['kind']] ?? Icons.task_alt_rounded, size: 16, color: context.mutedText),
          const SizedBox(width: 6),
          Expanded(child: Text(t.str('title'), style: text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (t['status'] == 'blocked') const Pill('Blocked', color: AppColors.warning),
        ]),
        Text(meta, style: text.bodySmall?.copyWith(color: over ? AppColors.warning : null)),
      ]);
    }

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final k in ['all', ...devTaskKinds])
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(k == 'all' ? 'All' : kindLabel(k)), selected: _kind == k, onSelected: (_) => setState(() => _kind = k))),
            ]),
          ),
        ),
        SegmentedButton<_BoardView>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _BoardView.kanban, icon: Icon(Icons.view_kanban_outlined, size: 18), tooltip: 'Kanban'),
            ButtonSegment(value: _BoardView.list, icon: Icon(Icons.view_list_rounded, size: 18), tooltip: 'List'),
            ButtonSegment(value: _BoardView.calendar, icon: Icon(Icons.calendar_view_week_outlined, size: 18), tooltip: 'Calendar'),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() => _view = v.first),
        ),
      ]),
    );

    if (all.isEmpty) {
      return EmptyState(
        icon: Icons.view_kanban_outlined,
        title: 'No development tasks yet',
        message: 'Epics, features, stories, tasks, improvements and technical debt move Backlog → Planned → In progress → Code review → Testing → Completed. They also appear in your daily planner.',
        actionLabel: 'Add task',
        onAction: () => openEditor(context, EntityType.taskItem, initial: {'kind': 'task', 'devStage': 'backlog', 'projectId': ?widget.projectId}),
      );
    }

    void open(Json t) => context.push('/life/tasks/${t.id}');
    final body = switch (_view) {
      _BoardView.kanban => KanbanBoard(
          columns: [for (final st in devStages) KanbanColumn(st, devStageLabels[st]!, tasks.where((t) => boardStage(t) == st).toList())],
          cardBuilder: card,
          accentFor: (t) => priorityColor(t['priority'] as String?),
          columnOf: boardStage,
          onTap: open,
          onMove: (t, stage) => ref.read(localStoreProvider).save(EntityType.taskItem, {...t, 'devStage': stage}),
        ),
      _BoardView.list => ListView(padding: Spacing.page, children: [
          for (final st in devStages)
            if (tasks.any((t) => boardStage(t) == st)) ...[
              SectionHeader('${devStageLabels[st]} · ${tasks.where((t) => boardStage(t) == st).length}'),
              for (final t in tasks.where((t) => boardStage(t) == st))
                Padding(padding: const EdgeInsets.only(bottom: 6), child: AppCard(accent: priorityColor(t['priority'] as String?), onTap: () => open(t), child: card(t))),
            ],
          const SizedBox(height: 80),
        ]),
      _BoardView.calendar => ListView(padding: Spacing.page, children: [
          for (var i = -1; i < 14; i++)
            Builder(builder: (context) {
              final today = AppTime.today();
              final open = tasks.where(DevDeskMath.isOpenTask).where((t) => t.utc('dueAtUtc') != null).toList();
              final list = i < 0
                  ? open.where((t) => AppTime.dateOnly(AppTime.local(t.utc('dueAtUtc')!)).isBefore(today)).toList()
                  : open.where((t) => AppTime.sameDay(AppTime.local(t.utc('dueAtUtc')!), today.add(Duration(days: i)))).toList();
              if (i < 0 && list.isEmpty) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SectionHeader(i < 0 ? 'Overdue' : i == 0 ? 'Today' : DateFmt.day(today.add(Duration(days: i)))),
                if (list.isEmpty) Padding(padding: const EdgeInsets.only(left: 4, bottom: 4), child: Text('Nothing due', style: text.bodySmall)),
                for (final t in list) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t, overdue: i < 0)),
              ]);
            }),
          const SizedBox(height: 80),
        ]),
    };
    return Column(children: [header, Expanded(child: body)]);
  }
}
