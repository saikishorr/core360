import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/code_view.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../documents/documents_screen.dart';
import 'devdesk_hub.dart';

final bugRoutes = <RouteBase>[
  GoRoute(path: '/dev/bugs', builder: (_, s) => BugsScreen(projectId: s.uri.queryParameters['project'])),
  GoRoute(path: '/dev/bugs/:id', builder: (_, s) => BugDetailScreen(id: s.pathParameters['id']!)),
];

const _severityRank = {'critical': 3, 'high': 2, 'medium': 1, 'low': 0};

String issueStatusLabel(String? s) => switch (s) { 'inProgress' => 'In progress', null => 'Open', _ => s.capitalized };

Color issueStatusColor(String? s) => switch (s) {
      'resolved' || 'verified' || 'closed' => AppColors.success,
      'reopened' => AppColors.danger,
      'investigating' || 'inProgress' => AppColors.info,
      _ => AppColors.warning,
    };

/// Open bugs first, then by severity and newest report.
int compareIssues(Json a, Json b) {
  final open = (IssueRules.isOpen(b['status'] as String?) ? 1 : 0).compareTo(IssueRules.isOpen(a['status'] as String?) ? 1 : 0);
  if (open != 0) return open;
  final sev = (_severityRank[b['severity']] ?? 1).compareTo(_severityRank[a['severity']] ?? 1);
  if (sev != 0) return sev;
  return b.str('reportedAtUtc').compareTo(a.str('reportedAtUtc'));
}

/// Records a fix task in the planner for a bug (one task per bug – the bug keeps the link).
Future<void> planBugFix(BuildContext context, LocalStore store, Json bug) async {
  final task = await store.save(EntityType.taskItem, {
    'title': 'Fix: ${bug.str('title')}',
    'kind': 'bug',
    'projectId': bug['projectId'],
    'devStage': 'planned',
    'status': 'todo',
    'priority': switch (bug['severity']) { 'critical' => 'urgent', 'high' => 'high', 'low' => 'low', _ => 'medium' },
    'sortOrder': 0,
  });
  await store.save(EntityType.devIssue, {...bug, 'taskItemId': task['id']});
  if (context.mounted) showSnack(context, 'Fix task added to your planner');
}

class BugsScreen extends ConsumerWidget {
  const BugsScreen({super.key, this.projectId});

  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Bugs & issues')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Report bug',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.devIssue, initial: {'projectId': ?projectId}),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(value: snap, builder: (s) => BugList(snapshot: s, projectId: projectId)),
    );
  }
}

/// Bug statistics and a filterable list (all projects or one). Used by the bug tracker and the project workspace.
class BugList extends StatefulWidget {
  const BugList({super.key, required this.snapshot, this.projectId, this.embedded = false});

  final DataSnapshot snapshot;
  final String? projectId;
  final bool embedded;

  @override
  State<BugList> createState() => _BugListState();
}

class _BugListState extends State<BugList> {
  String _filter = 'open';
  String? _severity;

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final projects = {for (final p in s[EntityType.project]) p.id: p};
    final all = s[EntityType.devIssue].where((i) => widget.projectId == null || i['projectId'] == widget.projectId).toList();
    final stats = BugStats.compute(all, AppTime.nowUtc());
    final text = Theme.of(context).textTheme;
    if (all.isEmpty) {
      return EmptyState(
        icon: Icons.bug_report_outlined,
        title: 'No bugs recorded',
        message: 'Capture steps to reproduce, expected vs actual behaviour, logs and screenshots – then track the fix to a release.',
        actionLabel: 'Report bug',
        onAction: () => openEditor(context, EntityType.devIssue, initial: {'projectId': ?widget.projectId}),
      );
    }
    final list = all.where((i) {
      final open = IssueRules.isOpen(i['status'] as String?);
      final statusOk = switch (_filter) { 'open' => open, 'resolved' => !open, _ => true };
      return statusOk && (_severity == null || i['severity'] == _severity);
    }).toList()
      ..sort(compareIssues);

    final resolvedTimes = all.where((i) => !IssueRules.isOpen(i['status'] as String?) && i.utc('resolvedAtUtc') != null).toList()
      ..sort((a, b) => b.str('resolvedAtUtc').compareTo(a.str('resolvedAtUtc')));

    return ListView(padding: Spacing.page, children: [
      StatGrid(children: [
        StatTile(label: 'Open', value: '${stats.open}', icon: Icons.bug_report_outlined, color: stats.criticalOpen > 0 ? AppColors.danger : context.accentOf(AppModule.dev), caption: '${stats.criticalOpen} critical · ${stats.reopened} reopened'),
        StatTile(
          label: 'Average fix time',
          value: stats.averageResolutionMinutes == null ? '—' : DateFmt.duration(stats.averageResolutionMinutes!),
          icon: Icons.timer_outlined,
          color: context.accentOf(AppModule.dev),
          caption: stats.averageResolutionMinutes == null ? 'No resolved bugs yet' : '${stats.resolvedInWindow} resolved in 30 days',
        ),
      ]),
      const SizedBox(height: Spacing.md),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Open bugs by severity', style: text.titleSmall),
          const SizedBox(height: Spacing.sm),
          for (final sev in issueSeverities.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                SizedBox(width: 72, child: Text(sev.capitalized, style: text.bodySmall)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      value: stats.open == 0 ? 0 : stats.openBySeverity[sev]! / stats.open,
                      color: severityColor(sev),
                      backgroundColor: severityColor(sev).withValues(alpha: 0.12),
                    ),
                  ),
                ),
                SizedBox(width: 32, child: Text('${stats.openBySeverity[sev]}', textAlign: TextAlign.end, style: text.bodySmall)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: Spacing.sm),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in const ['open', 'resolved', 'all'])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(f.capitalized), selected: _filter == f, onSelected: (_) => setState(() => _filter = f))),
          const SizedBox(width: 8),
          for (final sev in issueSeverities.reversed)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(label: Text(sev.capitalized), selected: _severity == sev, onSelected: (v) => setState(() => _severity = v ? sev : null)),
            ),
        ]),
      ),
      const SizedBox(height: Spacing.sm),
      if (list.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.done_all, title: 'Nothing here')),
      for (final i in list)
        Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: AppCard(
            accent: severityColor(i['severity'] as String?),
            onTap: () => context.push('/dev/bugs/${i.id}'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(i.str('title'), style: text.titleSmall)),
                Pill(issueStatusLabel(i['status'] as String?), color: issueStatusColor(i['status'] as String?)),
              ]),
              Text(
                [
                  (i['severity'] as String? ?? 'medium').capitalized,
                  if (widget.projectId == null && projects[i['projectId']] != null) projects[i['projectId']]!.str('name'),
                  if (i.strOrNull('affectedVersion') != null) 'v${i.str('affectedVersion')}',
                  if (i.utc('reportedAtUtc') != null) 'reported ${DateFmt.relative(i.utc('reportedAtUtc')!)}',
                ].join(' · '),
                style: text.bodySmall,
              ),
            ]),
          ),
        ),
      if (!widget.embedded && resolvedTimes.isNotEmpty) ...[
        const SectionHeader('Resolution history'),
        for (final i in resolvedTimes.take(10))
          RecordTile(
            leading: const Icon(Icons.check_circle_outline, color: AppColors.success),
            title: i.str('title'),
            subtitle: [
              'Resolved ${DateFmt.dateTime(AppTime.local(i.utc('resolvedAtUtc')!))}',
              if (i.utc('reportedAtUtc') != null) 'after ${DateFmt.duration(i.utc('resolvedAtUtc')!.difference(i.utc('reportedAtUtc')!).inMinutes.clamp(0, 1 << 31))}',
              if (i.strOrNull('fixedVersion') != null) 'fixed in ${i.str('fixedVersion')}',
            ].join(' · '),
            onTap: () => context.push('/dev/bugs/${i.id}'),
          ),
      ],
      const SizedBox(height: 80),
    ]);
  }
}

class BugDetailScreen extends ConsumerWidget {
  const BugDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bug = ref.watch(entityProvider((EntityType.devIssue, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Bug'), actions: [
        IconButton(tooltip: 'Edit bug', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.devIssue, id: id)),
      ]),
      body: AsyncBody(
        value: bug,
        builder: (b) {
          if (b == null) return const EmptyState(icon: Icons.delete_outline, title: 'This bug was deleted');
          final text = Theme.of(context).textTheme;
          final project = s?[EntityType.project].where((p) => p.id == b['projectId']).firstOrNull;
          final env = s?[EntityType.projectEnvironment].where((e) => e.id == b['environmentId']).firstOrNull;
          final task = s?[EntityType.taskItem].where((t) => t.id == b['taskItemId']).firstOrNull;
          final release = s?[EntityType.projectRelease].where((r) => r.id == b['fixedInReleaseId']).firstOrNull;
          final store = ref.read(localStoreProvider);
          Widget section(String title, String key, {bool code = false}) => b.strOrNull(key) == null
              ? const SizedBox.shrink()
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SectionHeader(title),
                  code ? CodeBlock(code: b.str(key), language: 'text', title: title, maxHeight: 320) : MarkdownView(text: b.str(key)),
                ]);
          return ListView(padding: Spacing.page, children: [
            Text(b.str('title'), style: text.titleLarge),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill('${(b['severity'] as String? ?? 'medium').capitalized} severity', color: severityColor(b['severity'] as String?)),
              Pill('${(b['priority'] as String? ?? 'medium').capitalized} priority', color: priorityColor(b['priority'] as String?)),
              if (project != null) ActionChip(label: Text(project.str('name')), onPressed: () => context.push('/dev/projects/${project.id}?tab=bugs')),
            ]),
            const SizedBox(height: Spacing.md),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: b['status'] as String? ?? 'open',
              decoration: const InputDecoration(labelText: 'Status'),
              items: [for (final st in issueStatuses) DropdownMenuItem(value: st, child: Text(issueStatusLabel(st)))],
              onChanged: (v) => v == null ? null : store.save(EntityType.devIssue, {...b, 'status': v}),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              [
                if (b.utc('reportedAtUtc') != null) 'Reported ${DateFmt.dateTime(AppTime.local(b.utc('reportedAtUtc')!))}',
                if (b.utc('resolvedAtUtc') != null) 'resolved ${DateFmt.dateTime(AppTime.local(b.utc('resolvedAtUtc')!))}',
                if (b.utc('closedAtUtc') != null) 'closed ${DateFmt.dateTime(AppTime.local(b.utc('closedAtUtc')!))}',
              ].join(' · '),
              style: text.bodySmall,
            ),
            if (b.strOrNull('description') != null) ...[const SizedBox(height: Spacing.md), MarkdownView(text: b.str('description'))],
            if (env != null || b.strOrNull('environmentText') != null || b.strOrNull('affectedVersion') != null || b.strOrNull('fixedVersion') != null) ...[
              const SectionHeader('Environment & versions'),
              Text(
                [
                  if (env != null) '${env.str('name')} (${env.str('kind')})',
                  if (b.strOrNull('environmentText') != null) b.str('environmentText'),
                  if (b.strOrNull('affectedVersion') != null) 'affects ${b.str('affectedVersion')}',
                  if (b.strOrNull('fixedVersion') != null) 'fixed in ${b.str('fixedVersion')}',
                  if (release != null) 'release ${release.str('versionName')}',
                ].join(' · '),
              ),
            ],
            section('Steps to reproduce', 'stepsToReproduce'),
            section('Expected behaviour', 'expectedBehavior'),
            section('Actual behaviour', 'actualBehavior'),
            section('Error log', 'errorLog', code: true),
            section('Root cause', 'rootCause'),
            section('Resolution', 'resolution'),
            if (b.strOrNull('relatedRefs') != null) ...[
              const SectionHeader('Related commits & pull requests'),
              for (final r in b.str('relatedRefs').split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty)) Text('• $r', style: const TextStyle(fontFamily: 'monospace')),
            ],
            const SectionHeader('Planner'),
            if (task != null)
              RecordTile(
                leading: Icon(task['status'] == 'done' ? Icons.check_circle : Icons.task_alt_rounded, color: context.accentOf(AppModule.life)),
                title: task.str('title'),
                subtitle: task['status'] == 'done' ? 'Done' : task.utc('dueAtUtc') == null ? 'Not scheduled' : 'Due ${DateFmt.relative(task.utc('dueAtUtc')!)}',
                onTap: () => context.push('/life/tasks/${task.id}'),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(onPressed: () => planBugFix(context, store, b), icon: const Icon(Icons.add_task_rounded), label: const Text('Plan a fix task')),
              ),
            AttachmentsSection(entityType: 'DevIssue', entityId: id, category: 'attachment'),
            const SizedBox(height: Spacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: context.dangerText),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete bug'),
                onPressed: () async {
                  if (await confirmDestructive(context, title: 'Delete this bug?', message: 'The bug record is removed on all your devices. Linked tasks and files stay.')) {
                    await store.remove(EntityType.devIssue, id);
                    if (context.mounted) context.pop();
                  }
                },
              ),
            ),
          ]);
        },
      ),
    );
  }
}
