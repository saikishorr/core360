import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/knowledge.dart';
import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../search/search_screen.dart';
import 'entity_list_screen.dart';

/// Opens the note with this title, or a new note of that name when there is none.
void openNoteTitled(BuildContext context, DataSnapshot? s, String title, {Json? from}) {
  final note = Knowledge.resolve(s?[EntityType.note] ?? const [], title);
  if (note != null) return openRecord(context, EntityType.note, note);
  final knowledge = from?['kind'] == 'knowledge';
  openEditor(context, EntityType.note, initial: {'kind': knowledge ? 'knowledge' : 'note', if (knowledge) 'knowledgeType': 'concept', 'title': title, if (knowledge) 'projectId': ?from?['projectId']});
}

/// Markdown whose `[[links]]` open notes.
class NoteText extends ConsumerWidget {
  const NoteText(this.text, {super.key, this.from, this.onCheck});

  final String text;

  /// The record the text belongs to; a missing note is created like it.
  final Json? from;
  final void Function(int index)? onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final notes = s?[EntityType.note] ?? const <Json>[];
    return MarkdownView(text: text, onCheck: onCheck, onWikiLink: (t) => openNoteTitled(context, s, t, from: from), resolves: (t) => Knowledge.resolve(notes, t) != null);
  }
}

/// A heading with Markdown below it. Shows nothing while the text is empty, unless [emptyHint] says what belongs here.
class TextSection extends StatelessWidget {
  const TextSection(this.title, this.text, {super.key, this.emptyHint});

  final String title;
  final String? text;
  final String? emptyHint;

  @override
  Widget build(BuildContext context) {
    final empty = text == null || text!.trim().isEmpty;
    if (empty && emptyHint == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(title),
      empty ? Text(emptyHint!, style: Theme.of(context).textTheme.bodySmall) : NoteText(text!),
    ]);
  }
}

/// Chips that open the records a record refers to, e.g. its project and skill.
class ReferenceChips extends ConsumerWidget {
  const ReferenceChips(this.record, this.fields, {super.key, this.leading = const []});

  final Json record;

  /// Reference field → type of the record it names.
  final Map<String, EntityType> fields;
  final List<Widget> leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final chips = <Widget>[
      ...leading,
      for (final MapEntry(key: field, value: type) in fields.entries)
        if (s?.byId(type, record.strOrNull(field)) case final Json target)
          ActionChip(avatar: Icon(type.module.icon, size: 16, color: context.accentOf(type.module)), label: Text(recordTitle(type, target)), onPressed: () => openRecord(context, type, target)),
    ];
    return chips.isEmpty ? const SizedBox.shrink() : Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: chips);
  }
}

/// A web address that can be copied (the app opens no browser).
class LinkRow extends StatelessWidget {
  const LinkRow(this.url, {super.key});

  final String url;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: const Icon(Icons.link_rounded),
        title: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          tooltip: 'Copy link',
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) showSnack(context, 'Link copied');
          },
        ),
      );
}

/// Frame of a detail screen: loading, deleted, edit button and graph.
class RecordScaffold extends ConsumerWidget {
  const RecordScaffold({super.key, required this.type, required this.id, required this.builder, this.actions, this.showGraph = false});

  final EntityType type;
  final String id;
  final List<Widget> Function(BuildContext context, Json record, DataSnapshot? s) builder;
  final List<Widget> Function(BuildContext context, Json record)? actions;
  final bool showGraph;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(entityProvider((type, id)));
    final r = value.value;
    return Scaffold(
      appBar: AppBar(title: Text(r == null ? type.label : recordTitle(type, r)), actions: [
        if (r != null) ...?actions?.call(context, r),
        if (r != null && showGraph) IconButton(tooltip: 'Show in graph', icon: const Icon(Icons.hub_outlined), onPressed: () => context.push('/knowledge/graph?focus=$id')),
        if (r != null) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, type, id: id)),
      ]),
      body: AsyncBody(
        value: value,
        builder: (r) => r == null
            ? EmptyState(icon: Icons.delete_outline, title: 'This ${type.label.toLowerCase()} was deleted')
            : ListView(padding: pagePadding(context), children: [...builder(context, r, ref.watch(snapshotProvider).value), const SizedBox(height: 80)]),
      ),
    );
  }
}
