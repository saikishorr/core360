import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/secrets.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';
import 'devdesk_hub.dart';

final incidentRoutes = <RouteBase>[
  GoRoute(path: '/dev/incidents', builder: (_, _) => const IncidentsScreen()),
  GoRoute(path: '/dev/incidents/:id', builder: (_, s) => IncidentScreen(id: s.pathParameters['id']!)),
];

bool incidentOpen(Json i) => i['status'] != 'resolved';

/// Time from start to resolution, or until now while the incident is open. Null when a time is missing.
Duration? incidentDuration(Json i, DateTime nowUtc) {
  final from = i.utc('startedAtUtc'), to = incidentOpen(i) ? nowUtc : i.utc('resolvedAtUtc');
  return from == null || to == null || to.isBefore(from) ? null : to.difference(from);
}

/// Average time to resolve of the incidents that started in the last [days] days. Null without a resolved incident.
({Duration average, int count})? resolutionTime(Iterable<Json> incidents, DateTime nowUtc, {int days = 90}) {
  final from = nowUtc.subtract(Duration(days: days));
  final times = [for (final i in incidents) if (!incidentOpen(i) && (i.utc('startedAtUtc')?.isAfter(from) ?? false)) ?incidentDuration(i, nowUtc)];
  return times.isEmpty ? null : (average: Duration(minutes: times.fold(0, (a, d) => a + d.inMinutes) ~/ times.length), count: times.length);
}

/// Green is kept for what works: an open incident is never green, however small it is.
Color incidentColor(BuildContext context, Json i) => !incidentOpen(i) || (i['severity'] ?? 'low') == 'low' ? context.mutedText : severityColor(i['severity'] as String?);

class IncidentTile extends StatelessWidget {
  const IncidentTile(this.incident, {super.key, this.project});

  final Json incident;
  final String? project;

  @override
  Widget build(BuildContext context) {
    final open = incidentOpen(incident);
    final duration = incidentDuration(incident, AppTime.nowUtc());
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RecordTile(
        leading: Icon(open ? Icons.crisis_alert_rounded : Icons.check_circle_outline_rounded, color: incidentColor(context, incident)),
        title: incident.str('title'),
        subtitle: [
          incident.str('status').humanized,
          '${incident.str('severity')} severity',
          ?project,
          if (incident.utc('startedAtUtc') != null) DateFmt.relative(incident.utc('startedAtUtc')!),
          if (duration != null) open ? 'open for ${DateFmt.duration(duration.inMinutes)}' : 'took ${DateFmt.duration(duration.inMinutes)}',
        ].join(' · '),
        onTap: () => context.push('/dev/incidents/${incident.id}'),
      ),
    );
  }
}

/// Incidents the user handled, with cause and prevention. Failed checks of the monitors are listed there.
class IncidentsScreen extends ConsumerWidget {
  const IncidentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(snapshotProvider).value?.index(EntityType.project) ?? const <String, Json>{};
    return EntityListScreen(
      type: EntityType.serviceIncident,
      title: 'Incidents',
      emptyIcon: Icons.crisis_alert_rounded,
      emptyTitle: 'No incidents recorded',
      emptyMessage: 'Write down what broke, what you did and how to prevent it. The next one gets solved faster.',
      filters: [
        ListFilter('All', (_) => true),
        const ListFilter('Open', incidentOpen),
        ListFilter('Resolved', (i) => !incidentOpen(i)),
        ListFilter('Without prevention', (i) => !incidentOpen(i) && i.str('prevention').trim().isEmpty),
      ],
      sort: (a, b) => incidentOpen(a) != incidentOpen(b) ? (incidentOpen(a) ? -1 : 1) : b.str('startedAtUtc').compareTo(a.str('startedAtUtc')),
      header: (context, all) {
        final r = resolutionTime(all, AppTime.nowUtc());
        final open = all.where(incidentOpen).length;
        if (all.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: Spacing.md),
          child: StatGrid(children: [
            StatTile(label: 'Open', value: '$open', icon: Icons.crisis_alert_rounded, color: open > 0 ? AppColors.danger : context.accentOf(AppModule.dev)),
            StatTile(label: 'Time to resolve', value: r == null ? '—' : DateFmt.duration(r.average.inMinutes), icon: Icons.timer_outlined, color: context.accentOf(AppModule.dev), caption: r == null ? 'No resolved incident in 90 days' : 'Average of ${r.count} in 90 days'),
          ]),
        );
      },
      tileBuilder: (context, i) => IncidentTile(i, project: projects[i['projectId']]?.str('name')),
    );
  }
}

class IncidentScreen extends ConsumerWidget {
  const IncidentScreen({super.key, required this.id});

  final String id;

  static const _steps = ['investigating', 'identified', 'monitoring', 'resolved'];

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.serviceIncident,
        id: id,
        builder: (context, i, s) {
          final open = incidentOpen(i);
          final now = AppTime.nowUtc();
          final duration = incidentDuration(i, now);
          final text = Theme.of(context).textTheme;
          final started = i.utc('startedAtUtc');
          final deployment = s?.byId(EntityType.deployment, i.strOrNull('deploymentId'));
          return [
            ReferenceChips(i, const {'projectId': EntityType.project, 'infraAssetId': EntityType.infraAsset}, leading: [
              Pill('${i.str('severity').capitalized} severity', color: incidentColor(context, i)),
              if (deployment != null) ActionChip(label: Text('Deployment ${deployment.str('versionName')}'), onPressed: () => context.push('/dev/deployments/${deployment.id}')),
            ]),
            const SizedBox(height: Spacing.md),
            AppCard(
              accent: open ? incidentColor(context, i) : AppColors.success,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(open ? 'Open${duration == null ? '' : ' for ${DateFmt.duration(duration.inMinutes)}'}' : 'Resolved${duration == null ? '' : ' after ${DateFmt.duration(duration.inMinutes)}'}', style: text.titleMedium),
                if (started != null) Text('Started ${DateFmt.dateTime(AppTime.local(started))}${i.utc('resolvedAtUtc') == null ? '' : ', resolved ${DateFmt.dateTime(AppTime.local(i.utc('resolvedAtUtc')!))}'}', style: text.bodySmall),
                const SizedBox(height: Spacing.sm),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final step in _steps) ChoiceChip(label: Text(step.humanized), selected: i['status'] == step, onSelected: (_) => _setStatus(ref, i, step)),
                ]),
              ]),
            ),
            TextSection('Impact', i.strOrNull('impact'), emptyHint: 'Who could not do what, and for how long?'),
            SectionHeader('Timeline', action: 'Add entry', onAction: () => _addEntry(context, ref, i)),
            if (i.strOrNull('timeline') == null) Text('Note each step while you work on it: what you saw and what you changed.', style: text.bodySmall),
            for (final line in i.str('timeline').split('\n').where((l) => l.trim().isNotEmpty)) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(line.trim())),
            TextSection('Root cause', i.strOrNull('rootCause'), emptyHint: 'Why did it happen? Ask "why" until the answer is something you can change.'),
            TextSection('Resolution', i.strOrNull('resolution'), emptyHint: 'What fixed it?'),
            TextSection('How to prevent it', i.strOrNull('prevention'), emptyHint: 'One change that makes a repeat unlikely or visible earlier.'),
            const SizedBox(height: Spacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => openEditor(context, EntityType.taskItem, initial: {'title': i.strOrNull('prevention')?.split('\n').first ?? 'Prevent: ${i.str('title')}', 'kind': 'task', 'devStage': 'backlog', 'priority': 'high', 'projectId': ?i['projectId']}),
                icon: const Icon(Icons.add_task_rounded, size: 18),
                label: const Text('Plan the prevention as a task'),
              ),
            ),
            RecordLinksSection(type: EntityType.serviceIncident, id: id),
          ];
        },
      );

  Future<void> _setStatus(WidgetRef ref, Json i, String status) async {
    if (i['status'] == status) return;
    await ref.read(localStoreProvider).save(EntityType.serviceIncident, {...i, 'status': status, 'resolvedAtUtc': status == 'resolved' ? AppTime.isoUtc(AppTime.nowUtc()) : null});
  }

  Future<void> _addEntry(BuildContext context, WidgetRef ref, Json i) async {
    final input = TextEditingController();
    var secret = false;
    final entry = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('What happened?'),
          content: TextField(
            controller: input,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            maxLength: 1000,
            decoration: InputDecoration(hintText: 'e.g. Restarted the API, errors stopped', counterText: '', errorText: secret ? 'Remove passwords and keys' : null),
            onChanged: (v) => set(() => secret = SecretScanner.hasSecrets(v)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: secret || input.text.trim().isEmpty ? null : () => Navigator.pop(c, input.text.trim().replaceAll('\n', ' ')), child: const Text('Add')),
          ],
        ),
      ),
    );
    disposeAfterDialog([input]);
    if (entry == null) return;
    final now = AppTime.now();
    final started = i.utc('startedAtUtc') == null ? now : AppTime.local(i.utc('startedAtUtc')!);
    final sameDay = AppTime.dateOnly(started) == AppTime.dateOnly(now);
    final line = '${sameDay ? '' : '${DateFmt.shortDate(now)} '}${DateFmt.time(now)} $entry';
    await ref.read(localStoreProvider).save(EntityType.serviceIncident, {...i, 'timeline': [if (i.strOrNull('timeline') != null) i.str('timeline').trimRight(), line].join('\n')});
  }
}

/// Conversations with a client, newest first, with follow-ups that can be ticked off.
class ClientLog extends ConsumerWidget {
  const ClientLog({super.key, required this.clientId, required this.snapshot, this.projectId});

  final String clientId;
  final DataSnapshot snapshot;
  final String? projectId;

  static const _icons = {'call': Icons.call_outlined, 'email': Icons.mail_outline_rounded, 'meeting': Icons.groups_outlined, 'message': Icons.chat_outlined};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = snapshot[EntityType.clientInteraction].where((i) => i['clientId'] == clientId).toList()..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
    final today = AppTime.today();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('Conversations', action: 'Add', onAction: () => openEditor(context, EntityType.clientInteraction, initial: {'clientId': clientId, 'projectId': ?projectId})),
      if (log.isEmpty) Text('Keep what was said and agreed, so nobody has to remember it.', style: Theme.of(context).textTheme.bodySmall),
      for (final i in log)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AppCard(
            accent: !i.flag('followUpDone') && i.date('followUpOn')?.isAfter(today) == false ? AppColors.warning : null,
            onTap: () => openEditor(context, EntityType.clientInteraction, id: i.id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(_icons[i['channel']] ?? Icons.forum_outlined, size: 18, color: context.mutedText),
                const SizedBox(width: Spacing.sm),
                Expanded(child: Text('${i.str('channel').humanized} · ${DateFmt.dateTime(AppTime.local(i.utc('occurredAtUtc')!))}', style: Theme.of(context).textTheme.bodySmall)),
              ]),
              const SizedBox(height: 4),
              Text(i.str('summary')),
              if (i.strOrNull('agreed') != null) ...[const SizedBox(height: 4), Text('Agreed: ${i.str('agreed')}', style: Theme.of(context).textTheme.bodySmall)],
              if (i.date('followUpOn') != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: i.flag('followUpDone'),
                  title: Text('Follow up on ${DateFmt.date(i.date('followUpOn')!)}'),
                  onChanged: (v) => ref.read(localStoreProvider).save(EntityType.clientInteraction, {...i, 'followUpDone': v == true}),
                ),
            ]),
          ),
        ),
    ]);
  }
}
