import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/release.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final deploymentRoutes = <RouteBase>[
  GoRoute(path: '/dev/deployments', builder: (_, s) => DeploymentsScreen(projectId: s.uri.queryParameters['project'])),
  GoRoute(path: '/dev/deployments/:id', builder: (_, s) => DeploymentScreen(id: s.pathParameters['id']!)),
];

Color deploymentStatusColor(String? s) => switch (s) {
      'succeeded' => AppColors.success,
      'failed' => AppColors.danger,
      'rolledBack' => AppColors.warning,
      'inProgress' => AppColors.info,
      'cancelled' => AppColors.mutedLight,
      _ => AppColors.info,
    };

IconData deploymentStatusIcon(String? s) => switch (s) {
      'succeeded' => Icons.check_circle_outline,
      'failed' => Icons.error_outline,
      'rolledBack' => Icons.undo_rounded,
      'inProgress' => Icons.sync_rounded,
      'cancelled' => Icons.block_rounded,
      _ => Icons.schedule_rounded,
    };

/// Newest activity first: started/finished deployments by start time, planned ones by schedule.
int compareDeployments(Json a, Json b) => (b.str('deployedAtUtc').isEmpty ? b.str('scheduledAtUtc') : b.str('deployedAtUtc'))
    .compareTo(a.str('deployedAtUtc').isEmpty ? a.str('scheduledAtUtc') : a.str('deployedAtUtc'));

class DeploymentTile extends StatelessWidget {
  const DeploymentTile({super.key, required this.deployment, this.snapshot, this.showProject = true});

  final Json deployment;
  final DataSnapshot? snapshot;
  final bool showProject;

  @override
  Widget build(BuildContext context) {
    final d = deployment;
    final status = d['status'] as String? ?? 'planned';
    final project = snapshot?[EntityType.project].where((p) => p.id == d['projectId']).firstOrNull;
    final when = d.utc('deployedAtUtc') ?? d.utc('scheduledAtUtc');
    final (done, total) = DeploymentRules.progress([d['preDeployChecklist'], d['migrationChecklist'], d['postDeployChecklist']].whereType<String>().join('\n'));
    return RecordTile(
      leading: Icon(deploymentStatusIcon(status), color: deploymentStatusColor(status)),
      title: [if (showProject && project != null) project.str('name'), d.str('versionName')].join(' '),
      subtitle: [
        deploymentStatusLabels[status] ?? status,
        (d['environmentKind'] as String? ?? 'production').capitalized,
        if (when != null) (status == 'planned' ? 'scheduled ${DateFmt.dateTime(AppTime.local(when))}' : DateFmt.dateTime(AppTime.local(when))),
        if (total > 0) 'checklist $done/$total',
      ].join(' · '),
      onTap: () => context.push('/dev/deployments/${d.id}'),
    );
  }
}

class DeploymentsScreen extends ConsumerWidget {
  const DeploymentsScreen({super.key, this.projectId});

  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Deployment history')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Plan deployment',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.deployment, initial: {'projectId': ?projectId}),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(value: snap, builder: (s) => DeploymentList(snapshot: s, projectId: projectId, showProject: projectId == null)),
    );
  }
}

/// Deployment statistics and history (one project or all), filterable by environment.
class DeploymentList extends StatefulWidget {
  const DeploymentList({super.key, required this.snapshot, this.projectId, this.showProject = false});

  final DataSnapshot snapshot;
  final String? projectId;
  final bool showProject;

  @override
  State<DeploymentList> createState() => _DeploymentListState();
}

class _DeploymentListState extends State<DeploymentList> {
  String? _env;

  @override
  Widget build(BuildContext context) {
    final all = widget.snapshot[EntityType.deployment].where((d) => widget.projectId == null || d['projectId'] == widget.projectId).toList()..sort(compareDeployments);
    if (all.isEmpty) {
      return EmptyState(
        icon: Icons.rocket_launch_outlined,
        title: 'No deployments recorded',
        message: 'Plan a deployment with pre-deployment, migration and verification checklists and rollback steps, then record how it went. Core360 tracks deployments – it never runs them.',
        actionLabel: 'Plan deployment',
        onAction: () => openEditor(context, EntityType.deployment, initial: {'projectId': ?widget.projectId}),
      );
    }
    final st = DeploymentStats.compute(all, AppTime.nowUtc());
    final list = all.where((d) => _env == null || d['environmentKind'] == _env).toList();
    final c = context.accentOf(AppModule.dev);
    return ListView(padding: Spacing.page, children: [
      StatGrid(children: [
        StatTile(
          label: 'Success rate',
          value: st.successRatePercent == null ? '—' : '${st.successRatePercent}%',
          icon: Icons.verified_outlined,
          color: c,
          caption: st.successRatePercent == null ? 'No finished deployments yet' : '${st.succeeded} of ${st.succeeded + st.failed + st.rolledBack} finished',
        ),
        StatTile(label: 'Scheduled', value: '${st.scheduled}', icon: Icons.schedule_rounded, color: c, caption: '${st.failed} failed · ${st.rolledBack} rolled back'),
      ]),
      const SizedBox(height: Spacing.sm),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('All'), selected: _env == null, onSelected: (_) => setState(() => _env = null))),
          for (final e in environmentKinds)
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(e.capitalized), selected: _env == e, onSelected: (v) => setState(() => _env = v ? e : null))),
        ]),
      ),
      const SizedBox(height: Spacing.sm),
      if (list.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.filter_alt_off_outlined, title: 'Nothing for this environment')),
      for (final d in list) DeploymentTile(deployment: d, snapshot: widget.snapshot, showProject: widget.showProject),
      const SizedBox(height: 80),
    ]);
  }
}

class DeploymentScreen extends ConsumerWidget {
  const DeploymentScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dep = ref.watch(entityProvider((EntityType.deployment, id)));
    final s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(dep.value == null ? 'Deployment' : 'Deploy ${dep.value!.str('versionName')}'), actions: [
        IconButton(tooltip: 'Edit deployment', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.deployment, id: id)),
      ]),
      body: AsyncBody(
        value: dep,
        builder: (d) {
          if (d == null) return const EmptyState(icon: Icons.delete_outline, title: 'This deployment was deleted');
          final text = Theme.of(context).textTheme;
          final status = d['status'] as String? ?? 'planned';
          final project = s?[EntityType.project].where((p) => p.id == d['projectId']).firstOrNull;
          final release = s?[EntityType.projectRelease].where((r) => r.id == d['releaseId']).firstOrNull;
          final env = s?[EntityType.projectEnvironment].where((e) => e.id == d['environmentId']).firstOrNull;
          final failed = status == 'failed' || status == 'rolledBack';

          Widget checklist(String title, String key) {
            final items = DeploymentRules.items(d[key] as String?);
            if (items.isEmpty) return const SizedBox.shrink();
            final done = items.where((i) => i.done).length;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionHeader('$title · $done/${items.length}'),
              for (final i in items)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: i.done,
                  title: Text(i.text, style: TextStyle(decoration: i.done ? TextDecoration.lineThrough : null)),
                  onChanged: (v) => store.save(EntityType.deployment, {...d, key: DeploymentRules.toggle(d.str(key), i.line, v == true)}),
                ),
            ]);
          }

          Future<void> setStatus(String next) async {
            if (next == 'succeeded') {
              final (pre, preTotal) = DeploymentRules.progress(d['preDeployChecklist'] as String?);
              final (post, postTotal) = DeploymentRules.progress(d['postDeployChecklist'] as String?);
              final open = (preTotal - pre) + (postTotal - post);
              if (open > 0 &&
                  !await confirmDestructive(context, title: 'Mark as succeeded?', message: '$open checklist item(s) are not ticked yet.', confirm: 'Mark succeeded')) {
                return;
              }
            }
            await store.save(EntityType.deployment, {...d, 'status': next});
          }

          return ListView(padding: Spacing.page, children: [
            Text([if (project != null) project.str('name'), d.str('versionName')].join(' '), style: text.titleLarge),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(deploymentStatusLabels[status] ?? status, color: deploymentStatusColor(status), icon: deploymentStatusIcon(status)),
              Pill((d['environmentKind'] as String? ?? 'production').capitalized, icon: Icons.dns_outlined),
              if (env != null) Pill(env.str('name')),
              if (release != null) ActionChip(label: Text('Release ${release.str('versionName')}'), onPressed: () => context.push('/dev/releases/${release.id}')),
            ]),
            const SizedBox(height: Spacing.sm),
            Text(
              [
                if (d.utc('scheduledAtUtc') != null) 'Scheduled ${DateFmt.dateTime(AppTime.local(d.utc('scheduledAtUtc')!))}',
                if (d.utc('deployedAtUtc') != null) 'started ${DateFmt.dateTime(AppTime.local(d.utc('deployedAtUtc')!))}',
                if (d.utc('finishedAtUtc') != null && d.utc('deployedAtUtc') != null) 'took ${DateFmt.duration(d.utc('finishedAtUtc')!.difference(d.utc('deployedAtUtc')!).inMinutes)}',
              ].join(' · '),
              style: text.bodySmall,
            ),
            if (d.strOrNull('branch') != null || d.strOrNull('commitRef') != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.commit_rounded),
                title: Text([if (d.strOrNull('branch') != null) d.str('branch'), if (d.strOrNull('commitRef') != null) d.str('commitRef')].join(' @ '), style: const TextStyle(fontFamily: 'monospace')),
                trailing: d.strOrNull('commitRef') == null
                    ? null
                    : IconButton(
                        tooltip: 'Copy commit',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: d.str('commitRef')));
                          if (context.mounted) showSnack(context, 'Commit copied');
                        },
                      ),
              ),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (status == 'planned') FilledButton.icon(onPressed: () => setStatus('inProgress'), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Start')),
              if (status == 'planned' || status == 'inProgress') ...[
                FilledButton.tonalIcon(onPressed: () => setStatus('succeeded'), icon: const Icon(Icons.check_rounded), label: const Text('Succeeded')),
                OutlinedButton.icon(onPressed: () => setStatus('failed'), icon: const Icon(Icons.error_outline), label: const Text('Failed')),
              ],
              if (status == 'failed' || status == 'succeeded') OutlinedButton.icon(onPressed: () => setStatus('rolledBack'), icon: const Icon(Icons.undo_rounded), label: const Text('Rolled back')),
              if (status == 'planned') TextButton(onPressed: () => setStatus('cancelled'), child: const Text('Cancel deployment')),
            ]),
            if (failed && d.strOrNull('rollbackInstructions') != null) ...[
              const SectionHeader('Rollback instructions'),
              AppCard(accent: AppColors.warning, child: MarkdownView(text: d.str('rollbackInstructions'))),
            ],
            checklist('Pre-deployment', 'preDeployChecklist'),
            checklist('Migrations', 'migrationChecklist'),
            checklist('Post-deployment verification', 'postDeployChecklist'),
            if (!failed && d.strOrNull('rollbackInstructions') != null) ...[const SectionHeader('Rollback instructions'), MarkdownView(text: d.str('rollbackInstructions'))],
            if (d.strOrNull('releaseNotes') != null) ...[const SectionHeader('Release notes'), MarkdownView(text: d.str('releaseNotes'))],
            if (d.strOrNull('notes') != null) ...[const SectionHeader('Notes'), MarkdownView(text: d.str('notes'))],
            const SizedBox(height: Spacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: context.dangerText),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete deployment record'),
                onPressed: () async {
                  if (await confirmDestructive(context, title: 'Delete this deployment record?', message: 'It is removed from the history on all your devices.')) {
                    await store.remove(EntityType.deployment, id);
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
