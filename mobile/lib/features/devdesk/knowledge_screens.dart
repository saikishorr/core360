import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/knowledge.dart';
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

final knowledgeRoutes = <RouteBase>[
  GoRoute(path: '/dev/knowledge', builder: (_, _) => const KnowledgeScreen()),
  GoRoute(path: '/dev/knowledge/:id', builder: (_, s) => KnowledgeDetailScreen(id: s.pathParameters['id']!)),
];

const knowledgeIcons = {
  'concept': Icons.lightbulb_outline,
  'troubleshooting': Icons.build_circle_outlined,
  'errorSolution': Icons.error_outline,
  'sqlQuery': Icons.storage_rounded,
  'command': Icons.terminal_rounded,
  'installation': Icons.download_outlined,
  'serverConfig': Icons.dns_outlined,
  'apiDoc': Icons.api_rounded,
  'architectureDecision': Icons.account_tree_outlined,
  'bestPractice': Icons.verified_outlined,
  'resource': Icons.link_rounded,
};

List<Json> knowledgeNotes(DataSnapshot s) => s[EntityType.note].where((n) => n['kind'] == 'knowledge').toList();

/// Full-text filter over title, content, tags and category (all words must match), newest first.
List<Json> searchKnowledge(DataSnapshot s, {String query = '', String? type, String? projectId}) {
  final words = query.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return knowledgeNotes(s).where((n) {
    if (type != null && n['knowledgeType'] != type) return false;
    if (projectId != null && n['projectId'] != projectId) return false;
    final hay = [n['title'], n['content'], n['tags'], n['category']].whereType<String>().join(' ').toLowerCase();
    return words.every(hay.contains);
  }).toList()
    ..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
}

Json _newKnowledge({String? title, String? projectId}) => {'kind': 'knowledge', 'knowledgeType': 'concept', 'title': ?title, 'projectId': ?projectId};

class KnowledgeScreen extends ConsumerStatefulWidget {
  const KnowledgeScreen({super.key});

  @override
  ConsumerState<KnowledgeScreen> createState() => _KnowledgeScreenState();
}

class _KnowledgeScreenState extends ConsumerState<KnowledgeScreen> {
  String _query = '';
  String? _type;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return Scaffold(
      appBar: AppBar(title: const Text('Knowledge base')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add knowledge entry',
        backgroundColor: c,
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.note, initial: _newKnowledge()),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (knowledgeNotes(s).isEmpty) {
            return EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'Your engineering knowledge base',
              message: 'Error messages and their fixes, commands, SQL, setup guides, server configs and architecture decisions – in Markdown, linked with [[Note title]]. Entries live with your other notes.',
              actionLabel: 'Add entry',
              onAction: () => openEditor(context, EntityType.note, initial: _newKnowledge()),
            );
          }
          final projects = {for (final p in s[EntityType.project]) p.id: p.str('name')};
          final list = searchKnowledge(s, query: _query, type: _type);
          return ListView(padding: Spacing.page, children: [
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search errors, commands, fixes…'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: Spacing.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final t in knowledgeTypes.where((t) => knowledgeNotes(s).any((n) => n['knowledgeType'] == t)))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(knowledgeTypeLabels[t]!), selected: _type == t, onSelected: (v) => setState(() => _type = v ? t : null)),
                  ),
              ]),
            ),
            const SizedBox(height: Spacing.sm),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.search_off_rounded, title: 'No matching entries')),
            for (final n in list)
              RecordTile(
                leading: Icon(knowledgeIcons[n['knowledgeType']] ?? Icons.article_outlined, color: c),
                title: n.str('title').isEmpty ? 'Untitled' : n.str('title'),
                subtitle: [
                  knowledgeTypeLabels[n['knowledgeType']] ?? 'Note',
                  if (projects[n['projectId']] != null) projects[n['projectId']]!,
                  if (n.strOrNull('tags') != null) n.str('tags'),
                ].join(' · '),
                trailing: n['isFavorite'] == true ? const Icon(Icons.star_rounded, color: AppColors.warning, size: 18) : null,
                onTap: () => context.push('/dev/knowledge/${n.id}'),
              ),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class KnowledgeDetailScreen extends ConsumerWidget {
  const KnowledgeDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(entityProvider((EntityType.note, id)));
    final s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(note.value?.str('title') ?? 'Note'), actions: [
        if (note.value != null)
          IconButton(
            tooltip: note.value!['isFavorite'] == true ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(note.value!['isFavorite'] == true ? Icons.star_rounded : Icons.star_border_rounded),
            onPressed: () => store.save(EntityType.note, {...note.value!, 'isFavorite': note.value!['isFavorite'] != true}),
          ),
        IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.note, id: id)),
      ]),
      body: AsyncBody(
        value: note,
        builder: (n) {
          if (n == null) return const EmptyState(icon: Icons.delete_outline, title: 'This note was deleted');
          final notes = s?[EntityType.note] ?? const <Json>[];
          final project = s?[EntityType.project].where((p) => p.id == n['projectId']).firstOrNull;
          final backlinks = Knowledge.backlinks(notes, n);
          final unresolved = Knowledge.links(n.str('content')).where((t) => Knowledge.resolve(notes, t) == null).toList();
          void openLink(String title) {
            final target = Knowledge.resolve(notes, title);
            if (target != null) {
              target['kind'] == 'knowledge' ? context.push('/dev/knowledge/${target.id}') : openEditor(context, EntityType.note, id: target.id);
            } else {
              openEditor(context, EntityType.note, initial: _newKnowledge(title: title, projectId: n['projectId'] as String?));
            }
          }

          return ListView(padding: Spacing.page, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (n['knowledgeType'] != null) Pill(knowledgeTypeLabels[n['knowledgeType']] ?? '', icon: knowledgeIcons[n['knowledgeType']], color: context.accentOf(AppModule.dev)),
              if (project != null) ActionChip(label: Text(project.str('name')), onPressed: () => context.push('/dev/projects/${project.id}?tab=docs')),
              for (final t in n.str('tags').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty)) Pill('#$t'),
            ]),
            const SizedBox(height: Spacing.sm),
            Text('Updated ${DateFmt.relative(n.utc('updatedAtUtc') ?? AppTime.nowUtc())}', style: Theme.of(context).textTheme.bodySmall),
            if (n.strOrNull('sourceUrl') != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.link_rounded),
                title: Text(n.str('sourceUrl'), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  tooltip: 'Copy link',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: n.str('sourceUrl')));
                    if (context.mounted) showSnack(context, 'Link copied');
                  },
                ),
              ),
            const SizedBox(height: Spacing.sm),
            SecretWarning(text: n.str('content')),
            MarkdownView(text: n.str('content'), onWikiLink: openLink, resolves: (t) => Knowledge.resolve(notes, t) != null),
            if (unresolved.isNotEmpty) ...[
              const SectionHeader('Missing linked notes'),
              Wrap(spacing: 6, children: [for (final t in unresolved) ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(t), onPressed: () => openLink(t))]),
            ],
            const SectionHeader('Linked from'),
            if (backlinks.isEmpty) Text('No other notes link here yet. Reference this note with [[${n.str('title')}]].', style: Theme.of(context).textTheme.bodySmall),
            for (final b in backlinks)
              RecordTile(
                leading: const Icon(Icons.subdirectory_arrow_left_rounded),
                title: b.str('title').isEmpty ? 'Untitled' : b.str('title'),
                subtitle: knowledgeTypeLabels[b['knowledgeType']] ?? b.str('kind').capitalized,
                onTap: () => b['kind'] == 'knowledge' ? context.push('/dev/knowledge/${b.id}') : openEditor(context, EntityType.note, id: b.id),
              ),
            AttachmentsSection(entityType: 'Note', entityId: id),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}
