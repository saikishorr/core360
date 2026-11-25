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
import '../documents/documents_screen.dart';
import 'deployment_screens.dart';

final releaseRoutes = <RouteBase>[
  GoRoute(path: '/dev/releases/:id', builder: (_, s) => ReleaseScreen(id: s.pathParameters['id']!)),
];

Color releaseStatusColor(String? s) => switch (s) {
      'planned' => AppColors.info,
      'inProgress' => AppColors.warning,
      'cancelled' => AppColors.mutedLight,
      _ => AppColors.success,
    };

/// "New release" with the next semantic versions after the project's latest release (or its current version).
class NewReleaseButton extends StatelessWidget {
  const NewReleaseButton({super.key, required this.project, required this.releases});

  final Json project;
  final List<Json> releases;

  @override
  Widget build(BuildContext context) {
    final latest = SemVersion.latest(releases.map((r) => r.str('versionName'))) ?? project.strOrNull('currentVersion');
    return PopupMenuButton<String>(
      tooltip: 'New release',
      onSelected: (type) => openEditor(context, EntityType.projectRelease, initial: {
        'projectId': project.id,
        if (type != 'custom') ...{'versionName': SemVersion.next(latest, type), 'releaseType': type},
        'status': 'planned',
      }),
      itemBuilder: (_) => [
        for (final t in const ['patch', 'minor', 'major', 'preRelease']) PopupMenuItem(value: t, child: Text('${releaseTypeLabels[t]} · ${SemVersion.next(latest, t)}')),
        const PopupMenuItem(value: 'custom', child: Text('Other version name…')),
      ],
      child: const Chip(avatar: Icon(Icons.add, size: 18), label: Text('New release')),
    );
  }
}

class ReleaseScreen extends ConsumerWidget {
  const ReleaseScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final release = ref.watch(entityProvider((EntityType.projectRelease, id)));
    final s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(release.value == null ? 'Release' : 'Release ${release.value!.str('versionName')}'), actions: [
        IconButton(tooltip: 'Edit release', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.projectRelease, id: id)),
      ]),
      body: AsyncBody(
        value: release,
        builder: (r) {
          if (r == null) return const EmptyState(icon: Icons.delete_outline, title: 'This release was deleted');
          final text = Theme.of(context).textTheme;
          final project = s?[EntityType.project].where((p) => p.id == r['projectId']).firstOrNull;
          final work = ReleaseWork(r, s?[EntityType.taskItem].where((t) => t['projectId'] == r['projectId']) ?? const [], s?[EntityType.devIssue].where((i) => i['projectId'] == r['projectId']) ?? const []);
          final done = work.linkedTasks.where((t) => t['status'] == 'done').toList();
          final open = work.linkedTasks.where((t) => t['status'] != 'done' && t['status'] != 'archived').toList();
          final status = r['status'] as String? ?? 'released';
          return ListView(padding: Spacing.page, children: [
            Text([r.str('versionName'), if (r.strOrNull('title') != null) r.str('title')].join(' – '), style: text.titleLarge),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(releaseStatusLabels[status] ?? status, color: releaseStatusColor(status)),
              if (r['releaseType'] != null) Pill(releaseTypeLabels[r['releaseType']] ?? ''),
              Pill(r.date('releasedOn') == null ? 'No date' : DateFmt.date(r.date('releasedOn')!), icon: Icons.event_outlined),
              if (project != null) ActionChip(label: Text(project.str('name')), onPressed: () => context.push('/dev/projects/${project.id}?tab=releases')),
            ]),
            if (r.utc('publishedAtUtc') != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Published ${DateFmt.dateTime(AppTime.local(r.utc('publishedAtUtc')!))}', style: text.bodySmall)),
            if (open.isNotEmpty && status != 'released')
              Padding(
                padding: const EdgeInsets.only(top: Spacing.sm),
                child: Text('${open.length} linked task(s) are not finished yet – they are left out of the changelog.', style: text.bodySmall?.copyWith(color: AppColors.warning)),
              ),
            if (r.strOrNull('notes') != null) ...[const SectionHeader('Release notes'), MarkdownView(text: r.str('notes'))],
            SectionHeader('Changelog', action: r.strOrNull('changelog') == null ? 'Generate draft' : 'Regenerate', onAction: () => _reviewDraft(context, store, r, work)),
            if (r.strOrNull('changelog') == null)
              Text('No changelog yet. Generate a draft from the completed tasks and fixed bugs below, review it, then save or publish.', style: text.bodySmall)
            else
              AppCard(child: MarkdownView(text: r.str('changelog'))),
            if (r.strOrNull('changelog') != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy changelog'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: r.str('changelog')));
                    if (context.mounted) showSnack(context, 'Changelog copied');
                  },
                ),
              ),
            SectionHeader('Completed tasks · ${done.length}'),
            if (done.isEmpty) Text('No completed tasks linked yet.', style: text.bodySmall),
            for (final t in done) RecordTile(leading: const Icon(Icons.check_circle_outline, color: AppColors.success), title: t.str('title'), subtitle: t.str('kind').humanized, onTap: () => context.push('/life/tasks/${t.id}')),
            if (open.isNotEmpty) ...[
              SectionHeader('Still open · ${open.length}'),
              for (final t in open) RecordTile(leading: const Icon(Icons.radio_button_unchecked), title: t.str('title'), subtitle: t.str('kind').humanized, onTap: () => context.push('/life/tasks/${t.id}')),
            ],
            if (work.unreleasedCompleted.isNotEmpty && status != 'released' && status != 'cancelled')
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text('Add completed work (${work.unreleasedCompleted.length} not in any release)'),
                  onPressed: () => _addCompleted(context, store, r, work.unreleasedCompleted),
                ),
              ),
            SectionHeader('Bugs fixed · ${work.fixedBugs.length}'),
            if (work.fixedBugs.isEmpty) Text('Set "Fixed in release" on a bug to list it here.', style: text.bodySmall),
            for (final b in work.fixedBugs) RecordTile(leading: const Icon(Icons.bug_report_outlined), title: b.str('title'), subtitle: b.str('status').humanized, onTap: () => context.push('/dev/bugs/${b.id}')),
            if (work.affecting.isNotEmpty) ...[
              SectionHeader('Open bugs affecting ${r.str('versionName')}'),
              for (final b in work.affecting) RecordTile(leading: const Icon(Icons.report_problem_outlined, color: AppColors.warning), title: b.str('title'), subtitle: b.str('status').humanized, onTap: () => context.push('/dev/bugs/${b.id}')),
            ],
            SectionHeader('Deployments', action: 'Plan', onAction: () => openEditor(context, EntityType.deployment, initial: {'projectId': r['projectId'], 'releaseId': id, 'versionName': r.str('versionName')})),
            for (final d in s?[EntityType.deployment].where((d) => d['releaseId'] == id) ?? const <Json>[]) DeploymentTile(deployment: d, snapshot: s),
            if (r.strOrNull('gitHubReleaseUrl') != null) ...[const SectionHeader('GitHub release'), SelectableText(r.str('gitHubReleaseUrl'))],
            AttachmentsSection(entityType: 'ProjectRelease', entityId: id),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }

  /// Shows the generated draft for review and editing. Nothing changes until the user saves or publishes.
  Future<void> _reviewDraft(BuildContext context, LocalStore store, Json release, ReleaseWork work) async {
    final controller = TextEditingController(text: work.draft());
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Review changelog draft'),
        content: SizedBox(
          width: 560,
          child: TextField(controller: controller, maxLines: 16, minLines: 8, style: const TextStyle(fontFamily: 'monospace', fontSize: 13), decoration: const InputDecoration(border: OutlineInputBorder())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, 'save'), child: const Text('Save draft')),
          if (release['status'] != 'released') FilledButton(onPressed: () => Navigator.pop(dialog, 'publish'), child: const Text('Publish release')),
        ],
      ),
    );
    final markdown = controller.text;
    disposeAfterDialog([controller]);
    if (action == null) return;
    await store.save(EntityType.projectRelease, {...release, 'changelog': markdown, if (action == 'publish') 'status': 'released'});
    if (context.mounted) showSnack(context, action == 'publish' ? 'Release published' : 'Changelog saved');
  }

  /// Links chosen completed tasks to this release after the user confirms the selection.
  Future<void> _addCompleted(BuildContext context, LocalStore store, Json release, List<Json> candidates) async {
    final chosen = {for (final t in candidates) t.id};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setState) => AlertDialog(
          title: Text('Add to ${release.str('versionName')}'),
          content: SizedBox(
            width: 480,
            child: ListView(shrinkWrap: true, children: [
              for (final t in candidates)
                CheckboxListTile(
                  value: chosen.contains(t.id),
                  title: Text(t.str('title')),
                  subtitle: Text(t.str('kind').humanized),
                  onChanged: (v) => setState(() => v == true ? chosen.add(t.id) : chosen.remove(t.id)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: chosen.isEmpty ? null : () => Navigator.pop(dialog, true), child: Text('Add ${chosen.length}')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final t in candidates.where((t) => chosen.contains(t.id))) {
      await store.save(EntityType.taskItem, {...t, 'releaseId': release.id});
    }
    if (context.mounted) showSnack(context, '${chosen.length} task(s) added to the release');
  }
}
