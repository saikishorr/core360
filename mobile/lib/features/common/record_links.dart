import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../search/search_screen.dart';
import 'entity_list_screen.dart';

/// Records connected to this one by hand. A link is shown on both sides.
class RecordLinksSection extends ConsumerWidget {
  const RecordLinksSection({super.key, required this.type, required this.id});

  final EntityType type;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    if (s == null) return const SizedBox.shrink();
    final links = <(Json, EntityType, Json)>[
      for (final l in s[EntityType.recordLink])
        if (l['fromId'] == id || l['toId'] == id)
          if (_other(s, l) case final (EntityType, Json) other) (l, other.$1, other.$2),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('Linked records', action: 'Link', onAction: () => _add(context, ref, {id, for (final l in links) l.$3.id})),
      if (links.isEmpty) Text('Connect this to a note, project, skill, goal, task or study session.', style: Theme.of(context).textTheme.bodySmall),
      for (final (link, otherType, other) in links)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: RecordTile(
            leading: Icon(otherType.module.icon, color: context.accentOf(otherType.module)),
            title: recordTitle(otherType, other),
            subtitle: otherType.label,
            trailing: IconButton(tooltip: 'Remove link', icon: const Icon(Icons.link_off_rounded), onPressed: () => _remove(context, ref, link)),
            onTap: () => openRecord(context, otherType, other),
          ),
        ),
    ]);
  }

  /// The record on the other side; null when it was deleted.
  (EntityType, Json)? _other(DataSnapshot s, Json link) {
    final outgoing = link['fromId'] == id;
    final otherType = EntityType.fromName(link.str(outgoing ? 'toType' : 'fromType'));
    final other = otherType == null ? null : s.byId(otherType, link.strOrNull(outgoing ? 'toId' : 'fromId'));
    return other == null ? null : (otherType!, other);
  }

  Future<void> _add(BuildContext context, WidgetRef ref, Set<String> exclude) async {
    final picked = await showModalBottomSheet<(EntityType, Json)>(context: context, isScrollControlled: true, builder: (_) => _RecordPicker(exclude: exclude));
    if (picked == null) return;
    await ref.read(localStoreProvider).save(EntityType.recordLink, {'fromType': type.typeName, 'fromId': id, 'toType': picked.$1.typeName, 'toId': picked.$2.id});
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Json link) async {
    if (!await confirmDestructive(context, title: 'Remove this link?', message: 'Both records stay as they are.', confirm: 'Remove')) return;
    await ref.read(localStoreProvider).remove(EntityType.recordLink, link.id);
  }
}

class _RecordPicker extends ConsumerStatefulWidget {
  const _RecordPicker({required this.exclude});

  final Set<String> exclude;

  @override
  ConsumerState<_RecordPicker> createState() => _RecordPickerState();
}

class _RecordPickerState extends ConsumerState<_RecordPicker> {
  String _query = '';
  List<SearchResult> _results = const [];

  Future<void> _search(String term) async {
    _query = term;
    final found = await ref.read(localStoreProvider).search(term, perType: 6);
    if (mounted && _query == term) setState(() => _results = found);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(snapshotProvider).value;
    final searching = _query.trim().length >= 2;
    final items = <(EntityType, Json)>[
      if (searching)
        for (final r in _results)
          if (linkableTypes.contains(r.type)) (r.type, r.record),
      if (!searching && s != null)
        for (final t in linkableTypes)
          for (final r in s[t]) (t, r),
    ].where((x) => !widget.exclude.contains(x.$2.id)).toList();
    if (!searching) items.sort((a, b) => b.$2.str('updatedAtUtc').compareTo(a.$2.str('updatedAtUtc')));
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Link a record', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Spacing.md),
            TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search notes, projects, skills, tasks…'), onChanged: _search),
            const SizedBox(height: Spacing.sm),
            Expanded(
              child: items.isEmpty
                  ? EmptyState(icon: Icons.search_off_rounded, title: searching ? 'No results' : 'Nothing to link yet', message: searching ? 'Try another word.' : 'Add a note, project or skill first.')
                  : ListView.builder(
                      itemCount: items.length > 40 ? 40 : items.length,
                      itemBuilder: (context, i) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(items[i].$1.module.icon, color: context.accentOf(items[i].$1.module)),
                        title: Text(recordTitle(items[i].$1, items[i].$2), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(items[i].$1.label),
                        onTap: () => Navigator.pop(context, items[i]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
