import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/monitoring.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final monitorRoutes = <RouteBase>[
  GoRoute(path: '/dev/monitors', builder: (_, _) => const MonitorsScreen()),
  GoRoute(path: '/dev/monitors/:id', builder: (_, s) => MonitorScreen(id: s.pathParameters['id']!)),
];

(Color, String, IconData) monitorLook(MonitorState s) => switch (s) {
      MonitorState.up => (AppColors.success, 'Up', Icons.check_circle_outline),
      MonitorState.down => (AppColors.danger, 'Down', Icons.error_outline),
      MonitorState.failing => (AppColors.warning, 'Failing', Icons.warning_amber_rounded),
      MonitorState.paused => (AppColors.mutedLight, 'Paused', Icons.pause_circle_outline),
      MonitorState.noData => (AppColors.mutedLight, 'No checks yet', Icons.hourglass_empty_rounded),
      MonitorState.stale => (AppColors.mutedLight, 'No recent check', Icons.cloud_off_rounded),
    };

class MonitorTile extends StatelessWidget {
  const MonitorTile({super.key, required this.endpoint, required this.snapshot});

  final Json endpoint;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final st = monitorStatus(endpoint, snapshot[EntityType.monitorResult], snapshot[EntityType.monitorIncident], AppTime.nowUtc());
    final (color, label, icon) = monitorLook(st.state);
    return RecordTile(
      leading: Icon(icon, color: color),
      title: endpoint.str('name'),
      subtitle: [
        label,
        if (st.state == MonitorState.stale) 'last result: ${monitorLook(st.lastKnown!).$2.toLowerCase()}',
        if (st.latest != null) 'checked ${DateFmt.relative(st.latest!.utc('checkedAtUtc')!)}',
        if (st.uptime24hPermille != null) '24 h ${uptimeLabel(st.uptime24hPermille)}',
        if (st.averageMs != null) '${st.averageMs} ms',
        if (st.sslDaysLeft != null && st.sslDaysLeft! <= 30) 'SSL ${st.sslDaysLeft! < 0 ? 'expired' : 'expires in ${st.sslDaysLeft} d'}',
      ].join(' · '),
      onTap: () => context.push('/dev/monitors/${endpoint.id}'),
    );
  }
}

class MonitorsScreen extends ConsumerWidget {
  const MonitorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final signedIn = ref.watch(sessionProvider).mode == SessionMode.signedIn;
    return Scaffold(
      appBar: AppBar(title: const Text('Website & API monitoring')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add monitor',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.monitoredEndpoint),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final list = s[EntityType.monitoredEndpoint].toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
          return ListView(padding: Spacing.page, children: [
            if (!signedIn)
              const AppCard(
                accent: AppColors.warning,
                child: Text('Checks run on the Core360 server, so monitoring needs a signed-in account with sync. In local-only mode monitors are saved but never checked.'),
              ),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(Spacing.lg),
                child: EmptyState(
                  icon: Icons.monitor_heart_outlined,
                  title: 'No monitors yet',
                  message: 'The server checks your public websites and API endpoints on a schedule, records response codes, times and SSL expiry, and opens an incident after repeated failures. Results shown here are always real checks.',
                ),
              ),
            for (final e in list) MonitorTile(endpoint: e, snapshot: s),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class MonitorScreen extends ConsumerStatefulWidget {
  const MonitorScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends ConsumerState<MonitorScreen> {
  bool _checking = false;

  Future<void> _checkNow() async {
    final api = ref.read(apiClientProvider);
    if (api == null) {
      showSnack(context, 'Sign in to run checks – they run on the server', error: true);
      return;
    }
    setState(() => _checking = true);
    try {
      await api.post('/api/v1/devdesk/monitors/${widget.id}/check-now', null);
      await ref.read(syncEngineProvider).sync(force: true);
      if (mounted) showSnack(context, 'Checked');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.fieldError('endpoint') ?? e.message, error: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ep = ref.watch(entityProvider((EntityType.monitoredEndpoint, widget.id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(ep.value?.str('name') ?? 'Monitor'), actions: [
        IconButton(tooltip: 'Edit monitor', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.monitoredEndpoint, id: widget.id)),
      ]),
      body: AsyncBody(
        value: ep,
        builder: (e) {
          if (e == null) return const EmptyState(icon: Icons.delete_outline, title: 'This monitor was deleted');
          final text = Theme.of(context).textTheme;
          final st = monitorStatus(e, s?[EntityType.monitorResult] ?? const [], s?[EntityType.monitorIncident] ?? const [], AppTime.nowUtc());
          final (color, label, icon) = monitorLook(st.state);
          final incidents = (s?[EntityType.monitorIncident].where((i) => i['endpointId'] == e.id).toList() ?? [])..sort((a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc')));
          final maxMs = st.recent.fold<int>(1, (m, r) => r.integer('durationMs') > m ? r.integer('durationMs') : m);
          return ListView(padding: Spacing.page, children: [
            AppCard(
              accent: color,
              child: Row(children: [
                Icon(icon, color: color, size: 32),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: text.titleLarge?.copyWith(color: color)),
                    Text(e.str('targetUrl'), style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (st.state == MonitorState.stale) Text('Saved result, not the current state. It was ${monitorLook(st.lastKnown!).$2.toLowerCase()} at the last check.', style: text.bodySmall),
                    if (st.latest != null)
                      Text(
                        'Last check ${DateFmt.relative(st.latest!.utc('checkedAtUtc')!)} · ${st.latest!['statusCode'] ?? st.latest!.str('error')}${st.latest!['isManual'] == true ? ' · manual' : ''}',
                        style: text.bodySmall,
                      ),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: Spacing.sm),
            Row(children: [
              FilledButton.icon(onPressed: _checking ? null : _checkNow, icon: const Icon(Icons.refresh_rounded), label: Text(_checking ? 'Checking…' : 'Check now')),
              const SizedBox(width: Spacing.sm),
              Expanded(child: Text('Every ${e.integer('intervalMinutes', 15)} min · incident after ${e.integer('failureThreshold', 3)} failure(s)', style: text.bodySmall)),
            ]),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Uptime 24 h', value: uptimeLabel(st.uptime24hPermille), icon: Icons.timeline_rounded, color: context.accentOf(AppModule.dev), caption: '${st.longWindowLabel(AppTime.nowUtc())} ${uptimeLabel(st.uptime7dPermille)}'),
              StatTile(
                label: 'Response time',
                value: st.averageMs == null ? '—' : '${st.averageMs} ms',
                icon: Icons.speed_rounded,
                color: context.accentOf(AppModule.dev),
                caption: st.sslDaysLeft == null ? 'No certificate seen' : st.sslDaysLeft! < 0 ? 'SSL certificate expired' : 'SSL expires in ${st.sslDaysLeft} day(s)',
              ),
            ]),
            if (st.recent.isNotEmpty) ...[
              const SectionHeader('Recent checks'),
              for (final r in st.recent.take(15))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(children: [
                    Icon(r['isUp'] == true ? Icons.circle : Icons.cancel, size: 10, color: r['isUp'] == true ? AppColors.success : AppColors.danger),
                    const SizedBox(width: 6),
                    SizedBox(width: 92, child: Text(DateFmt.time(AppTime.local(r.utc('checkedAtUtc')!)), style: text.bodySmall)),
                    Expanded(child: ProgressLine(value: r.integer('durationMs') / maxMs, color: r['isUp'] == true ? AppColors.success : AppColors.danger, label: '${r['durationMs']} ms')),
                    SizedBox(width: 96, child: Text(r['isUp'] == true ? '${r['statusCode']} · ${r['durationMs']} ms' : (r.strOrNull('error') ?? '${r['statusCode']}'), textAlign: TextAlign.end, style: text.bodySmall, overflow: TextOverflow.ellipsis)),
                  ]),
                ),
            ],
            const SectionHeader('Incidents'),
            if (incidents.isEmpty) Text('No incidents recorded.', style: text.bodySmall),
            for (final i in incidents)
              RecordTile(
                leading: Icon(i['resolvedAtUtc'] == null ? Icons.error_outline : Icons.check_circle_outline, color: i['resolvedAtUtc'] == null ? AppColors.danger : AppColors.success),
                title: i['resolvedAtUtc'] == null ? 'Ongoing since ${DateFmt.dateTime(AppTime.local(i.utc('startedAtUtc')!))}' : 'Down ${DateFmt.duration(i.utc('resolvedAtUtc')!.difference(i.utc('startedAtUtc')!).inMinutes)}',
                subtitle: [DateFmt.dateTime(AppTime.local(i.utc('startedAtUtc')!)), '${i['failedChecks']} failed check(s)', if (i.strOrNull('reason') != null) i.str('reason')].join(' · '),
              ),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}
