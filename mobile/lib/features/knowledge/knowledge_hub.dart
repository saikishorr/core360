import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/knowledge_search.dart';
import '../../core/domain/learning.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../devdesk/knowledge_screens.dart';
import '../search/search_screen.dart';
import 'graph_screen.dart';
import 'learned_screens.dart';
import 'library_screens.dart';

final knowledgeHubRoutes = <RouteBase>[
  GoRoute(path: '/knowledge', builder: (_, _) => const KnowledgeHubScreen()),
  GoRoute(path: '/knowledge/learned', builder: (_, _) => const LearnedScreen()),
  GoRoute(path: '/knowledge/learned/:id', builder: (_, s) => LearnedDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/knowledge/library', builder: (_, _) => const LibraryScreen()),
  GoRoute(path: '/knowledge/library/:id', builder: (_, s) => LibraryItemScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/knowledge/graph', builder: (_, s) => GraphScreen(focus: s.uri.queryParameters['focus'])),
  GoRoute(path: '/knowledge/notes/:id', builder: (_, s) => KnowledgeDetailScreen(id: s.pathParameters['id']!)),
];

IconData knowledgeTypeIcon(EntityType type, [Json? r]) => switch (type) {
      EntityType.note when r?['kind'] == 'journal' => Icons.auto_stories_outlined,
      EntityType.note when r?['kind'] == 'knowledge' => knowledgeIcons[r?['knowledgeType']] ?? Icons.article_outlined,
      EntityType.note => Icons.sticky_note_2_outlined,
      EntityType.learningEntry => Icons.lightbulb_outline_rounded,
      EntityType.learningTopic => Icons.school_outlined,
      EntityType.libraryItem => Icons.local_library_outlined,
      EntityType.codeSnippet => Icons.code_rounded,
      EntityType.decisionEntry => Icons.alt_route_rounded,
      EntityType.architectureDiagram => Icons.account_tree_outlined,
      EntityType.serviceIncident => Icons.crisis_alert_rounded,
      EntityType.workJournalEntry => Icons.edit_note_rounded,
      EntityType.project => Icons.folder_outlined,
      EntityType.skill => Icons.psychology_outlined,
      EntityType.goal => Icons.flag_outlined,
      EntityType.taskItem => Icons.task_alt_rounded,
      EntityType.studySession => Icons.timer_outlined,
      EntityType.learningRoadmap => Icons.route_outlined,
      EntityType.infraAsset => Icons.dns_outlined,
      _ => type.module.icon,
    };

/// The journal note of [day], or null. The newest one when there are several.
Json? dailyNote(DataSnapshot s, DateTime day) {
  final iso = AppTime.isoDate(day);
  final notes = s[EntityType.note].where((n) => n['kind'] == 'journal' && n['entryDate'] == iso).toList()..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
  return notes.firstOrNull;
}

void openDailyNote(BuildContext context, DataSnapshot s) {
  final today = AppTime.today();
  final note = dailyNote(s, today);
  if (note != null) {
    openEditor(context, EntityType.note, id: note.id);
  } else {
    openEditor(context, EntityType.note, initial: {
      'kind': 'journal',
      'entryDate': AppTime.isoDate(today),
      'title': DateFmt.day(today),
      'content': '## Plan\n- [ ] \n\n## Notes\n\n## What I learned\n',
    });
  }
}

/// Everything the user wrote down or wants to remember: one search over all of it, revision, reading and links.
class KnowledgeHubScreen extends ConsumerStatefulWidget {
  const KnowledgeHubScreen({super.key});

  @override
  ConsumerState<KnowledgeHubScreen> createState() => _KnowledgeHubScreenState();
}

class _KnowledgeHubScreenState extends ConsumerState<KnowledgeHubScreen> {
  final _input = TextEditingController();
  Timer? _wait;
  String _query = '';
  String? _tag;
  EntityType? _type;

  @override
  void dispose() {
    _wait?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _search(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = text);
    });
  }

  void _clear() {
    _wait?.cancel();
    _input.clear();
    setState(() => (_query = '', _tag = null, _type = null));
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.trim().isNotEmpty || _tag != null;
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _clear(),
      child: Scaffold(
        appBar: AppBar(title: const Text('Knowledge'), actions: [IconButton(tooltip: 'Knowledge graph', icon: const Icon(Icons.hub_outlined), onPressed: () => context.push('/knowledge/graph'))]),
        floatingActionButton: FloatingActionButton(tooltip: 'New note', onPressed: () => openEditor(context, EntityType.note), child: const Icon(Icons.add_rounded)),
        body: AsyncBody(
          value: ref.watch(snapshotProvider),
          builder: (s) => ListView(padding: pagePadding(context), children: [
            TextField(
              controller: _input,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search notes, learning, decisions, code…',
                suffixIcon: searching ? IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close_rounded), onPressed: _clear) : null,
              ),
              onChanged: _search,
            ),
            const SizedBox(height: Spacing.md),
            if (searching) ..._results(context, s) else ..._overview(context, s),
            const SizedBox(height: 80),
          ]),
        ),
      ),
    );
  }

  List<Widget> _results(BuildContext context, DataSnapshot s) {
    final all = KnowledgeSearch.find(s, _query, tag: _tag);
    final types = {for (final h in all) h.type};
    final shown = _type == null || !types.contains(_type) ? all : all.where((h) => h.type == _type).toList();
    return [
      Wrap(spacing: 6, runSpacing: 6, children: [
        if (_tag != null) InputChip(label: Text('#$_tag'), onDeleted: () => setState(() => _tag = null), deleteButtonTooltipMessage: 'Remove tag'),
        if (types.length > 1)
          for (final t in types) ChoiceChip(label: Text(t.label), selected: _type == t, onSelected: (v) => setState(() => _type = v ? t : null)),
      ]),
      const SizedBox(height: Spacing.sm),
      if (shown.isEmpty) EmptyState(icon: Icons.search_off_rounded, title: 'Nothing found', message: _tag == null ? 'All words must appear in the record. Try fewer words.' : 'No record with this tag contains these words.'),
      for (final h in shown) _tile(context, h.type, h.record, subtitle: h.excerpt.isEmpty ? h.type.label : '${h.type.label} · ${h.excerpt}'),
    ];
  }

  Widget _tile(BuildContext context, EntityType type, Json r, {String? subtitle}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: RecordTile(
          leading: Icon(knowledgeTypeIcon(type, r), color: context.accentOf(type.module)),
          title: recordTitle(type, r),
          subtitle: subtitle ?? type.label,
          onTap: () => openRecord(context, type, r),
        ),
      );

  List<Widget> _overview(BuildContext context, DataSnapshot s) {
    final today = AppTime.today();
    final due = Learning.dueForRevision(s, today);
    final reading = s[EntityType.libraryItem].where((i) => i['status'] == 'inProgress').toList();
    final pinned = s[EntityType.note].where((n) => n.flag('isPinned') || n.flag('isFavorite')).take(6).toList();
    final recent = <(EntityType, Json)>[
      for (final t in KnowledgeSearch.fields.keys)
        for (final r in s[t]) (t, r),
    ]..sort((a, b) => b.$2.str('updatedAtUtc').compareTo(a.$2.str('updatedAtUtc')));
    final tags = KnowledgeSearch.tags(s).take(24).toList();
    final c = context.accentOf(AppModule.platform);
    int count(EntityType t) => s[t].length;
    return [
      Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
        FilledButton.tonalIcon(
          onPressed: () => openDailyNote(context, s),
          icon: const Icon(Icons.today_rounded, size: 18),
          label: Text(dailyNote(s, today) == null ? 'Start today\'s note' : 'Open today\'s note'),
        ),
        OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.learningEntry), icon: const Icon(Icons.lightbulb_outline_rounded, size: 18), label: const Text('What I learned')),
        OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.libraryItem, initial: const {'status': 'later'}), icon: const Icon(Icons.bookmark_add_outlined, size: 18), label: const Text('Read later')),
      ]),
      if (due.isNotEmpty) ...[
        SectionHeader('Due for revision · ${due.length}'),
        for (final (type, r) in due.take(5)) _tile(context, type, r, subtitle: '${type.label} · planned for ${DateFmt.date(r.date('nextRevisionDate')!)}'),
      ],
      if (reading.isNotEmpty) ...[
        const SectionHeader('Reading now'),
        for (final i in reading.take(4)) _tile(context, EntityType.libraryItem, i, subtitle: libraryProgress(i)),
      ],
      const SectionHeader('Collections'),
      StatGrid(children: [
        HubTile(icon: Icons.sticky_note_2_outlined, label: 'Notes & journal', caption: '${s[EntityType.note].where((n) => n['kind'] != 'knowledge').length} notes', color: c, onTap: () => context.push('/life/notes')),
        HubTile(icon: Icons.lightbulb_outline_rounded, label: 'What I learned', caption: '${count(EntityType.learningEntry)} entries', color: c, onTap: () => context.push('/knowledge/learned')),
        HubTile(icon: Icons.school_outlined, label: 'Learning topics', caption: '${count(EntityType.learningTopic)} topics', color: c, onTap: () => context.push('/learning')),
        HubTile(icon: Icons.local_library_outlined, label: 'Library', caption: '${s[EntityType.libraryItem].where((i) => i['status'] == 'later').length} to read', color: c, onTap: () => context.push('/knowledge/library')),
        HubTile(icon: Icons.menu_book_outlined, label: 'Technical notes', caption: '${knowledgeNotes(s).length} entries', color: c, onTap: () => context.push('/dev/knowledge')),
        HubTile(icon: Icons.code_rounded, label: 'Code snippets', caption: '${count(EntityType.codeSnippet)} snippets', color: c, onTap: () => context.push('/dev/snippets')),
        HubTile(icon: Icons.alt_route_rounded, label: 'Decisions', caption: '${count(EntityType.decisionEntry)} decisions', color: c, onTap: () => context.push('/life/decisions')),
        HubTile(icon: Icons.style_outlined, label: 'Revision cards', caption: '${count(EntityType.reviewDeck)} decks', color: c, onTap: () => context.push('/career/revision')),
      ]),
      if (pinned.isNotEmpty) ...[
        const SectionHeader('Pinned and favourites'),
        for (final n in pinned) _tile(context, EntityType.note, n),
      ],
      if (recent.isNotEmpty) ...[
        const SectionHeader('Recently changed'),
        for (final (type, r) in recent.take(8)) _tile(context, type, r, subtitle: '${type.label} · ${DateFmt.relative(r.utc('updatedAtUtc') ?? AppTime.nowUtc())}'),
      ] else
        const EmptyState(icon: Icons.menu_book_outlined, title: 'Your knowledge starts here', message: 'Write notes in Markdown, connect them with [[Note title]] and look everything up in one place. It all stays on this phone unless you turn on sync.'),
      if (tags.isNotEmpty) ...[
        const SectionHeader('Tags and categories'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final (tag, n) in tags) ActionChip(label: Text('$tag · $n'), onPressed: () => setState(() => _tag = tag))]),
      ],
    ];
  }
}
