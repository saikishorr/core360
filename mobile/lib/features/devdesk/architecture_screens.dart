import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/architecture.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/diagram_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';

final architectureRoutes = <RouteBase>[
  GoRoute(path: '/dev/architecture', builder: (_, _) => const ArchitectureLabScreen()),
  GoRoute(path: '/dev/architecture/:id', builder: (_, s) => DiagramScreen(id: s.pathParameters['id']!)),
];

String diagramKindLabel(String? kind) => diagramKindLabels[kind] ?? (kind ?? 'other').humanized;

IconData diagramKindIcon(String? kind) => switch (kind) {
      'deployment' => Icons.rocket_launch_outlined,
      'network' => Icons.lan_outlined,
      'database' => Icons.storage_rounded,
      'dataFlow' => Icons.moving_rounded,
      'cloud' => Icons.cloud_outlined,
      'requestLifecycle' => Icons.swap_vert_rounded,
      'authFlow' => Icons.key_outlined,
      _ => Icons.account_tree_outlined,
    };

/// Tables of a documented database and their foreign keys as diagram text.
String databaseDiagram(DataSnapshot s, String databaseId) {
  final tables = s[EntityType.dbTable].where((t) => t['databaseId'] == databaseId).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
  // Names with characters of the diagram syntax would be read as something else.
  String clean(Json t) => t.str('name').replaceAll(RegExp(r'[\[\]:>#\n]'), '_').trim();
  final names = {for (final t in tables.take(Diagram.maxNodes)) t.id: clean(t)};
  return [
    for (final name in names.values) '$name [database]',
    for (final c in s[EntityType.dbColumn])
      if (names[c['tableId']] != null && names[c['referencesTableId']] != null) '${names[c['tableId']]} -> ${names[c['referencesTableId']]}: ${c.str('name').replaceAll('\n', ' ')}',
  ].join('\n');
}

/// Opens the diagram editor after a template was chosen.
Future<void> newDiagram(BuildContext context, DataSnapshot? s, {Json initial = const {}}) async {
  final databases = [for (final d in s?[EntityType.databaseInstance] ?? const <Json>[]) if (s![EntityType.dbTable].any((t) => t['databaseId'] == d.id)) d];
  final picked = await showModalBottomSheet<Json>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(c).height * 0.8,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text('What do you want to draw?', style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: Spacing.sm),
          for (final kind in diagramKinds)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(diagramKindIcon(kind)),
              title: Text(diagramKindLabel(kind)),
              subtitle: kind == 'other' ? const Text('Start with an empty drawing') : Text(Diagram.parse(diagramTemplates[kind]!).nodes.values.map((n) => n.label).take(5).join(', ')),
              onTap: () => Navigator.pop(c, {'kind': kind, 'diagramText': diagramTemplates[kind]}),
            ),
          if (databases.isNotEmpty) const SectionHeader('From your documented databases'),
          for (final d in databases)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.storage_rounded),
              title: Text(d.str('name')),
              subtitle: const Text('Tables and foreign keys'),
              onTap: () => Navigator.pop(c, {'kind': 'database', 'title': '${d.str('name')} tables', 'diagramText': databaseDiagram(s!, d.id), 'projectId': ?d['projectId']}),
            ),
        ]),
      ),
    ),
  );
  if (picked != null && context.mounted) await openEditor(context, EntityType.architectureDiagram, initial: {...picked, ...initial});
}

class ArchitectureLabScreen extends ConsumerStatefulWidget {
  const ArchitectureLabScreen({super.key});

  @override
  ConsumerState<ArchitectureLabScreen> createState() => _ArchitectureLabScreenState();
}

class _ArchitectureLabScreenState extends ConsumerState<ArchitectureLabScreen> {
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Architecture lab')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New diagram',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => newDiagram(context, snap.value),
        child: const Icon(Icons.add_rounded),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final all = s[EntityType.architectureDiagram].toList()..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
          if (all.isEmpty) {
            return EmptyState(
              icon: Icons.account_tree_outlined,
              title: 'Draw how your systems work',
              message: 'Describe the parts as text, e.g. "web -> api: HTTPS", and the drawing appears. Start from a template for servers, networks, databases, deployments or sign-in.',
              actionLabel: 'New diagram',
              onAction: () => newDiagram(context, s),
            );
          }
          final kinds = [for (final k in diagramKinds) if (all.any((d) => d['kind'] == k)) k];
          final shown = _kind == null || !kinds.contains(_kind) ? all : all.where((d) => d['kind'] == _kind).toList();
          return ListView(padding: pagePadding(context), children: [
            if (kinds.length > 1)
              Wrap(spacing: 6, runSpacing: 6, children: [for (final k in kinds) ChoiceChip(label: Text(diagramKindLabel(k)), selected: _kind == k, onSelected: (v) => setState(() => _kind = v ? k : null))]),
            const SizedBox(height: Spacing.sm),
            for (final d in shown) DiagramTile(d, s),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class DiagramTile extends StatelessWidget {
  const DiagramTile(this.diagram, this.snapshot, {super.key});

  final Json diagram;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final d = Diagram.parse(diagram.str('diagramText'));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RecordTile(
        leading: Icon(diagramKindIcon(diagram['kind'] as String?), color: context.accentOf(AppModule.dev)),
        title: diagram.str('title'),
        subtitle: [
          diagramKindLabel(diagram['kind'] as String?),
          if (snapshot.byId(EntityType.project, diagram.strOrNull('projectId')) case final Json p) p.str('name'),
          if (snapshot.byId(EntityType.infraAsset, diagram.strOrNull('infraAssetId')) case final Json a) a.str('name'),
          '${d.nodes.length} parts',
        ].join(' · '),
        onTap: () => context.push('/dev/architecture/${diagram.id}'),
      ),
    );
  }
}

class DiagramScreen extends ConsumerWidget {
  const DiagramScreen({super.key, required this.id});

  final String id;

  Future<void> _copy(BuildContext context, String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) showSnack(context, '$what copied');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.architectureDiagram,
        id: id,
        showGraph: true,
        builder: (context, r, s) {
          final source = r.str('diagramText');
          final d = Diagram.parse(source);
          return [
            ReferenceChips(r, const {'projectId': EntityType.project, 'infraAssetId': EntityType.infraAsset}, leading: [Pill(diagramKindLabel(r['kind'] as String?), icon: diagramKindIcon(r['kind'] as String?))]),
            const SizedBox(height: Spacing.md),
            DiagramView(source, height: 460),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(r.str('title'))), body: SafeArea(child: DiagramView(source, height: null))))),
                icon: const Icon(Icons.fullscreen_rounded, size: 18),
                label: const Text('Full screen'),
              ),
              OutlinedButton.icon(onPressed: () => _copy(context, d.toMermaid(), 'Mermaid text'), icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Copy as Mermaid')),
            ]),
            TextSection('Notes', r.strOrNull('notes'), emptyHint: 'Write down decisions, limits and what happens when a part fails.'),
            const SectionHeader('In words'),
            for (final e in d.edges.take(60)) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${d.nodes[e.from]!.label} → ${d.nodes[e.to]!.label}${e.label == null ? '' : ': ${e.label}'}')),
            if (d.edges.isEmpty) Text(d.nodes.values.map((n) => n.label).join(', ')),
            RecordLinksSection(type: EntityType.architectureDiagram, id: id),
          ];
        },
      );
}
