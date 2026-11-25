import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/secrets.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/snippets.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/code_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final snippetRoutes = <RouteBase>[
  GoRoute(path: '/dev/snippets', builder: (_, _) => const SnippetsScreen()),
  GoRoute(path: '/dev/snippets/:id', builder: (_, s) => SnippetDetailScreen(id: s.pathParameters['id']!)),
];

/// A file's language: its own, else from its extension, else the snippet's.
String fileLanguage(Json file, Json snippet) {
  final own = file.strOrNull('language');
  if (own != null) return own;
  final byName = languageFor(file.str('fileName'));
  return byName == 'text' ? snippet.str('language') : byName;
}

List<Json> snippetFiles(DataSnapshot s, String snippetId) =>
    s[EntityType.snippetFile].where((f) => f['snippetId'] == snippetId).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));

/// Filters snippets by free text (title, description, tags, category, language and file contents), language and favourites.
List<Json> filterSnippets(DataSnapshot s, {String query = '', String? language, bool favouritesOnly = false}) {
  final q = query.trim().toLowerCase();
  final list = s[EntityType.codeSnippet].where((x) {
    if (favouritesOnly && x['isFavorite'] != true) return false;
    if (language != null && x['language'] != language && !snippetFiles(s, x.id).any((f) => f['language'] == language)) return false;
    if (q.isEmpty) return true;
    final hay = [x['title'], x['description'], x['tags'], x['category'], x['language'], x['usageExample'], for (final f in snippetFiles(s, x.id)) ...[f['fileName'], f['content']]]
        .whereType<String>()
        .join(' ')
        .toLowerCase();
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }).toList()
    ..sort((a, b) {
      final fav = (b['isFavorite'] == true ? 1 : 0).compareTo(a['isFavorite'] == true ? 1 : 0);
      return fav != 0 ? fav : a.str('title').toLowerCase().compareTo(b.str('title').toLowerCase());
    });
  return list;
}

class SnippetsScreen extends ConsumerStatefulWidget {
  const SnippetsScreen({super.key});

  @override
  ConsumerState<SnippetsScreen> createState() => _SnippetsScreenState();
}

class _SnippetsScreenState extends ConsumerState<SnippetsScreen> {
  String _query = '';
  String? _language;
  bool _favourites = false;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return Scaffold(
      appBar: AppBar(title: const Text('Snippet library')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add snippet',
        backgroundColor: c,
        foregroundColor: Colors.white,
        onPressed: () => openEditor(context, EntityType.codeSnippet),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s[EntityType.codeSnippet].isEmpty) {
            return EmptyState(
              icon: Icons.code_rounded,
              title: 'No snippets yet',
              message: 'Keep reusable code – queries, helpers, configs and commands – searchable and one tap from your clipboard. Snippets are stored as text and never run.',
              actionLabel: 'Add snippet',
              onAction: () => openEditor(context, EntityType.codeSnippet),
            );
          }
          final used = {for (final x in s[EntityType.codeSnippet]) x.str('language')};
          final list = filterSnippets(s, query: _query, language: _language, favouritesOnly: _favourites);
          return ListView(padding: Spacing.page, children: [
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search title, tags or code'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: Spacing.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(avatar: const Icon(Icons.star_rounded, size: 16), label: const Text('Favourites'), selected: _favourites, onSelected: (v) => setState(() => _favourites = v)),
                ),
                for (final l in snippetLanguages.where(used.contains))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(snippetLanguageLabels[l]!), selected: _language == l, onSelected: (v) => setState(() => _language = v ? l : null)),
                  ),
              ]),
            ),
            const SizedBox(height: Spacing.sm),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.search_off_rounded, title: 'No matching snippets')),
            for (final x in list) Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: _SnippetCard(snippet: x, files: snippetFiles(s, x.id))),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class _SnippetCard extends ConsumerWidget {
  const _SnippetCard({required this.snippet, required this.files});

  final Json snippet;
  final List<Json> files;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final x = snippet;
    final text = Theme.of(context).textTheme;
    final first = files.firstOrNull;
    final preview = first?.str('content').split('\n').take(4).join('\n');
    return AppCard(
      onTap: () => context.push('/dev/snippets/${x.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(x.str('title'), style: text.titleSmall)),
          Pill(snippetLanguageLabels[x['language']] ?? x.str('language'), color: context.accentOf(AppModule.dev)),
          IconButton(
            tooltip: x['isFavorite'] == true ? 'Remove from favourites' : 'Add to favourites',
            visualDensity: VisualDensity.compact,
            icon: Icon(x['isFavorite'] == true ? Icons.star_rounded : Icons.star_border_rounded, color: x['isFavorite'] == true ? AppColors.warning : null),
            onPressed: () => ref.read(localStoreProvider).save(EntityType.codeSnippet, {...x, 'isFavorite': x['isFavorite'] != true}),
          ),
        ]),
        if (x.strOrNull('description') != null) Text(x.str('description'), style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (preview != null && preview.trim().isNotEmpty) ...[
          const SizedBox(height: Spacing.sm),
          Text.rich(
            highlightedSpan(SecretScanner.mask(preview), first!.strOrNull('language') ?? x.str('language'), Theme.of(context).brightness, TextStyle(fontFamily: 'monospace', fontSize: 12, color: Theme.of(context).colorScheme.onSurface)),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const SizedBox(height: 4),
        Text([
          '${files.length} file(s)',
          if (x.strOrNull('category') != null) x.str('category'),
          if (x.strOrNull('tags') != null) x.str('tags'),
        ].join(' · '), style: text.bodySmall?.copyWith(color: context.mutedText)),
      ]),
    );
  }
}

class SnippetDetailScreen extends ConsumerWidget {
  const SnippetDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snippet = ref.watch(entityProvider((EntityType.codeSnippet, id)));
    final s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(snippet.value?.str('title') ?? 'Snippet'), actions: [
        if (snippet.value != null)
          IconButton(
            tooltip: snippet.value!['isFavorite'] == true ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(snippet.value!['isFavorite'] == true ? Icons.star_rounded : Icons.star_border_rounded),
            onPressed: () => store.save(EntityType.codeSnippet, {...snippet.value!, 'isFavorite': snippet.value!['isFavorite'] != true}),
          ),
        IconButton(tooltip: 'Edit snippet', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.codeSnippet, id: id)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: Colors.white,
        onPressed: () {
          final files = s == null ? const <Json>[] : snippetFiles(s, id);
          final lang = snippet.value?.str('language') ?? 'text';
          openEditor(context, EntityType.snippetFile, initial: {'snippetId': id, 'sortOrder': files.length, 'fileName': files.isEmpty ? 'main${_extension(lang)}' : ''});
        },
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('Add file'),
      ),
      body: AsyncBody(
        value: snippet,
        builder: (x) {
          if (x == null) return const EmptyState(icon: Icons.delete_outline, title: 'This snippet was deleted');
          final text = Theme.of(context).textTheme;
          final files = s == null ? const <Json>[] : snippetFiles(s, id);
          final project = s?[EntityType.project].where((p) => p.id == x['projectId']).firstOrNull;
          final all = [x.str('usageExample'), for (final f in files) f.str('content')].join('\n');
          return ListView(padding: Spacing.page, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(snippetLanguageLabels[x['language']] ?? x.str('language'), color: context.accentOf(AppModule.dev)),
              if (x.strOrNull('category') != null) Pill(x.str('category')),
              for (final t in x.str('tags').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty)) Pill('#$t'),
              if (project != null) ActionChip(label: Text(project.str('name')), onPressed: () => context.push('/dev/projects/${project.id}?tab=docs')),
            ]),
            if (x.strOrNull('description') != null) ...[const SizedBox(height: Spacing.sm), Text(x.str('description'))],
            const SizedBox(height: Spacing.sm),
            SecretWarning(text: all),
            if (files.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.note_add_outlined, title: 'No code yet', message: 'Add one or more files to this snippet.')),
            for (final f in files) ...[
              Row(children: [
                Expanded(child: Text(f.str('fileName'), style: text.titleSmall)),
                IconButton(tooltip: 'Version history', icon: const Icon(Icons.history_rounded, size: 20), onPressed: () => _showHistory(context, store, f, s)),
                IconButton(tooltip: 'Edit file', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => openEditor(context, EntityType.snippetFile, id: f.id)),
                IconButton(
                  tooltip: 'Delete file',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () async {
                    if (await confirmDestructive(context, title: 'Delete ${f.str('fileName')}?', message: 'The file and its version history are removed from this snippet.')) {
                      await store.remove(EntityType.snippetFile, f.id);
                    }
                  },
                ),
              ]),
              CodeBlock(code: f.str('content'), language: fileLanguage(f, x), title: f.str('fileName')),
              const SizedBox(height: Spacing.md),
            ],
            if (x.strOrNull('usageExample') != null) ...[
              const SectionHeader('Usage example'),
              CodeBlock(code: x.str('usageExample'), language: x.str('language'), title: 'Usage'),
            ],
            const SizedBox(height: Spacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete snippet'),
                onPressed: () async {
                  if (await confirmDestructive(context, title: 'Delete this snippet?', message: 'The snippet and all its files are removed on all your devices.')) {
                    for (final f in files) {
                      await store.remove(EntityType.snippetFile, f.id);
                    }
                    await store.remove(EntityType.codeSnippet, id);
                    if (context.mounted) context.pop();
                  }
                },
              ),
            ),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }

  static String _extension(String language) => switch (language) {
        'csharp' => '.cs',
        'javascript' => '.js',
        'typescript' => '.ts',
        'python' => '.py',
        'powershell' => '.ps1',
        'bash' => '.sh',
        'yaml' => '.yml',
        'text' => '.txt',
        _ => '.$language',
      };

  void _showHistory(BuildContext context, LocalStore store, Json file, DataSnapshot? s) {
    final revisions = (s?[EntityType.snippetRevision].where((r) => r['snippetFileId'] == file.id).toList() ?? [])..sort((a, b) => b.str('capturedAtUtc').compareTo(a.str('capturedAtUtc')));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, controller) => ListView(controller: controller, padding: Spacing.page, children: [
          Text('Version history · ${file.str('fileName')}', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: Spacing.sm),
          if (revisions.isEmpty) const Text('No earlier versions. A version is kept automatically each time the code changes.'),
          for (final r in revisions) ...[
            Row(children: [
              Expanded(child: Text(DateFmt.dateTime(AppTime.local(r.utc('capturedAtUtc') ?? AppTime.nowUtc())), style: Theme.of(sheet).textTheme.titleSmall)),
              TextButton(
                onPressed: () async {
                  await store.save(EntityType.snippetFile, {...file, 'content': r.str('content')});
                  if (sheet.mounted) Navigator.pop(sheet);
                  if (context.mounted) showSnack(context, 'Restored – the replaced code was kept as a version');
                },
                child: const Text('Restore'),
              ),
            ]),
            CodeBlock(code: r.str('content'), language: file.strOrNull('language') ?? languageFor(r.str('fileName')), title: r.str('fileName'), maxHeight: 220),
            const SizedBox(height: Spacing.md),
          ],
        ]),
      ),
    );
  }
}
