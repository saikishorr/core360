import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/infra.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import 'architecture_screens.dart';
import 'incident_screens.dart';
import 'monitor_screens.dart';

final infraRoutes = <RouteBase>[
  GoRoute(path: '/dev/infra', builder: (_, _) => const InfraScreen()),
  GoRoute(path: '/dev/infra/:id', builder: (_, s) => InfraAssetScreen(id: s.pathParameters['id']!)),
];

IconData infraIcon(String? kind) => switch (kind) {
      'domain' => Icons.language_rounded,
      'subdomain' => Icons.subdirectory_arrow_right_rounded,
      'hosting' => Icons.cloud_outlined,
      'server' => Icons.dns_outlined,
      'databaseServer' => Icons.storage_rounded,
      'sslCertificate' => Icons.lock_outline_rounded,
      'cloudAccount' => Icons.cloud_circle_outlined,
      _ => Icons.widgets_outlined,
    };

Color renewalColor(RenewalState s) => switch (s) { RenewalState.overdue => AppColors.danger, RenewalState.dueSoon => AppColors.warning, RenewalState.ok => AppColors.success };

String renewalLabel(int days, RenewalState s, {bool ssl = false}) => switch (s) {
      RenewalState.overdue => ssl ? 'Expired ${-days} day(s) ago' : 'Renewal ${-days} day(s) overdue',
      _ when days == 0 => ssl ? 'Expires today' : 'Renews today',
      _ => ssl ? 'Expires in $days day(s)' : 'Renews in $days day(s)',
    };

Future<void> confirmTrackInFinTrack(BuildContext context, LocalStore store, Json asset) async {
  if (asset['costMinor'] == null) {
    showSnack(context, 'Add the cost first');
    return;
  }
  if (asset['cycle'] == 'oneTime') {
    showSnack(context, 'One-time costs are recorded as an expense in FinTrack, not a subscription');
    return;
  }
  final sub = subscriptionFor(asset);
  final ok = await confirmDestructive(
    context,
    title: asset['subscriptionId'] == null ? 'Track this cost in FinTrack?' : 'Update the FinTrack subscription?',
    message: '${sub['name']}\n${MoneyFmt.format(sub['amountMinor'] as int)} ${sub['billingCycle']}, next ${sub['nextRenewalDate']}.\n\nIt appears in FinTrack subscriptions, bills and safe-to-spend. One subscription per item – nothing is duplicated.',
    confirm: asset['subscriptionId'] == null ? 'Track' : 'Update',
  );
  if (!ok) return;
  await trackInFinTrack(store, asset);
  if (context.mounted) showSnack(context, 'Tracked in FinTrack');
}

class InfraScreen extends ConsumerStatefulWidget {
  const InfraScreen({super.key});

  @override
  ConsumerState<InfraScreen> createState() => _InfraScreenState();
}

class _InfraScreenState extends ConsumerState<InfraScreen> {
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return Scaffold(
      appBar: AppBar(title: const Text('Infrastructure')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add item',
        backgroundColor: c,
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.infraAsset, initial: {'kind': ?_kind}),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final all = s[EntityType.infraAsset].toList();
          if (all.isEmpty && s[EntityType.backupSchedule].isEmpty) {
            return EmptyState(
              icon: Icons.dns_outlined,
              title: 'Track your infrastructure',
              message: 'Domains, subdomains, hosting, servers, SSL certificates, DNS records and backup schedules – with renewal reminders and costs in FinTrack. Never store passwords or SSH keys here.',
              actionLabel: 'Add domain',
              onAction: () => openEditor(context, EntityType.infraAsset, initial: const {'kind': 'domain'}),
            );
          }
          final today = AppTime.today();
          final due = upcomingRenewals(all, today);
          final list = all.where((a) => _kind == null || a['kind'] == _kind).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
          final monthly = all.where((a) => (a['status'] ?? 'active') == 'active').map((a) => InfraMath.monthlyCostMinor(a.intOrNull('costMinor'), a['cycle'] as String?)).whereType<int>().toList();
          final backups = s[EntityType.backupSchedule].where((b) => b['isActive'] != false).toList();
          final overdueBackups = backups.where((b) => InfraMath.backupOverdue(b.date('lastSucceededOn'), b.str('frequency', 'daily'), today)).length;
          return ListView(padding: Spacing.page, children: [
            StatGrid(children: [
              StatTile(label: 'Renewals due', value: '${due.length}', icon: Icons.event_repeat_rounded, color: due.any((d) => d.$3 == RenewalState.overdue) ? AppColors.danger : c, caption: due.isEmpty ? 'Nothing due soon' : renewalLabel(due.first.$2, due.first.$3)),
              StatTile(label: 'Monthly cost', value: monthly.isEmpty ? '—' : MoneyFmt.format(monthly.fold(0, (a, b) => a + b)), icon: Icons.payments_outlined, color: c, caption: monthly.isEmpty ? 'No costs entered' : '${monthly.length} item(s) with a cost'),
            ]),
            if (due.isNotEmpty) ...[
              const SectionHeader('Due soon'),
              for (final (a, days, state) in due)
                RecordTile(
                  leading: Icon(infraIcon(a['kind'] as String?), color: renewalColor(state)),
                  title: a.str('name'),
                  subtitle: '${renewalLabel(days, state, ssl: a['kind'] == 'sslCertificate')}${a['autoRenew'] == true ? ' · auto-renews' : ''}',
                  onTap: () => context.push('/dev/infra/${a.id}'),
                ),
            ],
            SectionHeader('Backups', action: 'Add', onAction: () => openEditor(context, EntityType.backupSchedule)),
            if (backups.isEmpty) Text('No backup schedules yet.', style: Theme.of(context).textTheme.bodySmall),
            for (final b in backups) BackupTile(b),
            if (overdueBackups > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('$overdueBackups backup(s) overdue.', style: const TextStyle(color: AppColors.warning))),
            const SectionHeader('All items'),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('All'), selected: _kind == null, onSelected: (_) => setState(() => _kind = null))),
                for (final k in infraKinds.where((k) => all.any((a) => a['kind'] == k)))
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(infraKindLabels[k]!.split(' (').first), selected: _kind == k, onSelected: (v) => setState(() => _kind = v ? k : null))),
              ]),
            ),
            const SizedBox(height: Spacing.sm),
            for (final a in list) InfraTile(asset: a, today: today),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

/// Status of one backup schedule: green while the last success is recent enough for its frequency.
class BackupTile extends ConsumerWidget {
  const BackupTile(this.b, {super.key});

  final Json b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = AppTime.today();
    final overdue = InfraMath.backupOverdue(b.date('lastSucceededOn'), b.str('frequency', 'daily'), today);
    final next = InfraMath.nextBackupDue(b.date('lastSucceededOn'), b.str('frequency', 'daily'));
    return RecordTile(
      leading: Icon(Icons.backup_outlined, color: overdue ? AppColors.warning : AppColors.success),
      title: b.str('name'),
      subtitle: [b.str('frequency', 'daily').capitalized, b.date('lastSucceededOn') == null ? 'never ran' : 'last ${DateFmt.date(b.date('lastSucceededOn')!)}', if (next != null) 'next ${DateFmt.shortDate(next)}', if (overdue) 'overdue'].join(' · '),
      trailing: TextButton(
        onPressed: () => ref.read(localStoreProvider).save(EntityType.backupSchedule, {...b, 'lastSucceededOn': AppTime.isoDate(today)}),
        child: const Text('Done today'),
      ),
      onTap: () => openEditor(context, EntityType.backupSchedule, id: b.id),
    );
  }
}

class InfraTile extends StatelessWidget {
  const InfraTile({super.key, required this.asset, required this.today});

  final Json asset;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final a = asset;
    final renewal = a.date('renewalDate') == null ? null : InfraMath.renewal(a.date('renewalDate')!, a.intOrNull('reminderDaysBefore') ?? 30, today);
    return RecordTile(
      leading: Icon(infraIcon(a['kind'] as String?), color: renewal == null ? context.accentOf(AppModule.dev) : renewalColor(renewal.$2)),
      title: a.str('name'),
      subtitle: [
        infraKindLabels[a['kind']]?.split(' (').first ?? '',
        if (a.strOrNull('provider') != null) a.str('provider'),
        if ((a['status'] ?? 'active') != 'active') (a['status'] as String).capitalized,
        if (renewal != null) renewalLabel(renewal.$1, renewal.$2, ssl: a['kind'] == 'sslCertificate'),
        if (a['costMinor'] != null) '${MoneyFmt.format(a.integer('costMinor'))} ${renewalCycleLabels[a['cycle']]?.toLowerCase() ?? ''}',
        if (a['subscriptionId'] != null) 'in FinTrack',
      ].where((x) => x.isNotEmpty).join(' · '),
      onTap: () => context.push('/dev/infra/${a.id}'),
    );
  }
}

class InfraAssetScreen extends ConsumerWidget {
  const InfraAssetScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asset = ref.watch(entityProvider((EntityType.infraAsset, id)));
    final DataSnapshot? s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(asset.value?.str('name') ?? 'Infrastructure'), actions: [
        IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.infraAsset, id: id)),
      ]),
      body: AsyncBody(
        value: asset,
        builder: (a) {
          if (a == null) return const EmptyState(icon: Icons.delete_outline, title: 'This item was deleted');
          final text = Theme.of(context).textTheme;
          final today = AppTime.today();
          final renewal = a.date('renewalDate') == null ? null : InfraMath.renewal(a.date('renewalDate')!, a.intOrNull('reminderDaysBefore') ?? 30, today);
          final parent = s?[EntityType.infraAsset].where((x) => x.id == a['parentAssetId']).firstOrNull;
          final children = s?[EntityType.infraAsset].where((x) => x['parentAssetId'] == id).toList() ?? [];
          final dns = s?[EntityType.dnsRecord].where((r) => r['domainAssetId'] == id).toList() ?? [];
          final sub = s?[EntityType.subscription].where((x) => x.id == a['subscriptionId']).firstOrNull;
          final project = s?[EntityType.project].where((p) => p.id == a['projectId']).firstOrNull;
          final isDomain = a['kind'] == 'domain' || a['kind'] == 'subdomain';
          final hasBackups = !isDomain && a['kind'] != 'sslCertificate';
          final backups = s?[EntityType.backupSchedule].where((b) => b['assetId'] == id && b['isActive'] != false).toList() ?? const <Json>[];
          final monitors = s?[EntityType.monitoredEndpoint].where((m) => m['infraAssetId'] == id).toList() ?? const <Json>[];
          return ListView(padding: Spacing.page, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(infraKindLabels[a['kind']] ?? '', icon: infraIcon(a['kind'] as String?), color: context.accentOf(AppModule.dev)),
              Pill(((a['status'] as String?) ?? 'active').capitalized),
              if (a['environmentKind'] != null) Pill((a['environmentKind'] as String).capitalized),
              if (project != null) ActionChip(label: Text(project.str('name')), onPressed: () => context.push('/dev/projects/${project.id}')),
              if (parent != null) ActionChip(label: Text('Part of ${parent.str('name')}'), onPressed: () => context.push('/dev/infra/${parent.id}')),
            ]),
            const SizedBox(height: Spacing.md),
            if (renewal != null)
              AppCard(
                accent: renewalColor(renewal.$2),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${renewalLabel(renewal.$1, renewal.$2, ssl: a['kind'] == 'sslCertificate')} · ${DateFmt.date(a.date('renewalDate')!)}${a['autoRenew'] == true ? ' · auto-renews' : ''}',
                    ),
                  ),
                  if (a['cycle'] != null && a['cycle'] != 'oneTime')
                    TextButton(
                      onPressed: () async {
                        if (await confirmDestructive(context, title: 'Mark as renewed?', message: 'Moves the renewal date one cycle on${sub == null ? '' : ' and updates the FinTrack subscription'}.', confirm: 'Renewed')) {
                          await markRenewed(store, a);
                        }
                      },
                      child: const Text('Renewed'),
                    ),
                ]),
              ),
            const SizedBox(height: Spacing.sm),
            for (final (label, key) in const [('Provider', 'provider'), ('Plan', 'plan'), ('Region', 'region'), ('IP address', 'ipAddress'), ('Operating system', 'operatingSystem'), ('Web server and runtime', 'webServer'), ('Endpoint', 'endpoint')])
              if (a.strOrNull(key) != null) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(label), subtitle: SelectableText(a.str(key))),
            const SectionHeader('Cost'),
            if (a['costMinor'] == null)
              Text('No cost entered.', style: text.bodySmall)
            else
              Text('${MoneyFmt.format(a.integer('costMinor'))} ${renewalCycleLabels[a['cycle']]?.toLowerCase() ?? ''}${InfraMath.monthlyCostMinor(a.intOrNull('costMinor'), a['cycle'] as String?) == null ? '' : ' · about ${MoneyFmt.format(InfraMath.monthlyCostMinor(a.intOrNull('costMinor'), a['cycle'] as String?)!)} a month'}'),
            Align(
              alignment: Alignment.centerLeft,
              child: sub == null
                  ? OutlinedButton.icon(onPressed: () => confirmTrackInFinTrack(context, store, a), icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('Track cost in FinTrack'))
                  : TextButton.icon(onPressed: () => confirmTrackInFinTrack(context, store, a), icon: const Icon(Icons.sync_rounded), label: Text('In FinTrack: ${sub.str('name')} · update')),
            ),
            if (isDomain) ...[
              SectionHeader('DNS records · ${dns.length}', action: 'Add', onAction: () => openEditor(context, EntityType.dnsRecord, initial: {'domainAssetId': id})),
              for (final r in dns)
                RecordTile(
                  leading: SizedBox(width: 52, child: Text((r['type'] as String? ?? 'a').toUpperCase(), style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700))),
                  title: '${r.str('name', '@')} → ${r.str('value')}',
                  subtitle: [if (r['ttl'] != null) 'TTL ${r['ttl']}', if (r['priority'] != null) 'priority ${r['priority']}', if (r.strOrNull('notes') != null) r.str('notes')].join(' · '),
                  onTap: () => openEditor(context, EntityType.dnsRecord, id: r.id),
                ),
            ],
            if (s != null && hasBackups) ...[
              SectionHeader('Backups', action: 'Add', onAction: () => openEditor(context, EntityType.backupSchedule, initial: {'assetId': id})),
              if (backups.isEmpty) Text('No backup recorded for this item.', style: text.bodySmall),
              for (final b in backups) BackupTile(b),
            ],
            if (s != null) ...[
              SectionHeader('Monitoring', action: 'Add', onAction: () => openEditor(context, EntityType.monitoredEndpoint, initial: {'infraAssetId': id, 'projectId': ?a['projectId'], if (isDomain) 'targetUrl': 'https://${a.str('name')}'})),
              if (monitors.isEmpty) Text('Nothing of this item is checked by the server.', style: text.bodySmall),
              for (final m in monitors) MonitorTile(endpoint: m, snapshot: s),
            ],
            if (children.isNotEmpty) ...[
              const SectionHeader('Related'),
              for (final x in children) InfraTile(asset: x, today: today),
            ],
            if (s != null) ...[
              SectionHeader('Diagrams', action: 'Add', onAction: () => newDiagram(context, s, initial: {'infraAssetId': id, 'projectId': ?a['projectId']})),
              for (final d in s[EntityType.architectureDiagram].where((d) => d['infraAssetId'] == id)) DiagramTile(d, s),
              SectionHeader('Incidents', action: 'Add', onAction: () => openEditor(context, EntityType.serviceIncident, initial: {'infraAssetId': id, 'projectId': ?a['projectId']})),
              for (final i in s[EntityType.serviceIncident].where((i) => i['infraAssetId'] == id).toList()..sort((x, y) => y.str('startedAtUtc').compareTo(x.str('startedAtUtc')))) IncidentTile(i),
            ],
            if (a.strOrNull('notes') != null) ...[const SectionHeader('Notes'), Text(a.str('notes'))],
            RecordLinksSection(type: EntityType.infraAsset, id: id),
            const SizedBox(height: Spacing.lg),
            Text('Keep passwords and SSH keys in a password manager – Core360 rejects them here.', style: text.bodySmall?.copyWith(color: context.mutedText)),
          ]);
        },
      ),
    );
  }
}
