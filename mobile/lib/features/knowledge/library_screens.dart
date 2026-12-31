import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';
import '../forms/personal_forms.dart';

String _unit(Json i) => switch (i['kind']) { 'book' || 'paper' => 'pages', 'course' || 'video' => 'lessons', _ => 'parts' };

String libraryProgress(Json i) {
  final total = i.intOrNull('totalUnits');
  final done = i.integer('currentUnit');
  return [
    if (i.strOrNull('author') != null) i.str('author'),
    if (total != null) '$done of $total ${_unit(i)} (${(done * 100 / total).floor()}%)' else if (done > 0) '$done ${_unit(i)} done',
  ].join(' · ');
}

const _icons = {
  'book': Icons.menu_book_outlined,
  'article': Icons.article_outlined,
  'video': Icons.ondemand_video_outlined,
  'course': Icons.school_outlined,
  'paper': Icons.description_outlined,
  'documentation': Icons.integration_instructions_outlined,
};

/// Books, articles and courses: what to read later, what is in progress and what is finished.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.libraryItem,
        title: 'Library',
        emptyIcon: Icons.local_library_outlined,
        emptyTitle: 'Your library is empty',
        emptyMessage: 'Keep links to read later and follow your progress through books, courses and articles.',
        filters: [
          ListFilter('All', (_) => true),
          for (final e in libraryStatusLabels.entries) ListFilter(e.value, (i) => i['status'] == e.key),
        ],
        sort: (a, b) {
          int rank(Json i) => const ['inProgress', 'later', 'finished', 'dropped'].indexOf(i.str('status'));
          final c = rank(a).compareTo(rank(b));
          return c != 0 ? c : b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc'));
        },
        groupBy: (i) => libraryStatusLabels[i['status']] ?? 'Other',
        tileBuilder: (context, i) => RecordTile(
          leading: Icon(_icons[i['kind']] ?? Icons.bookmark_outline_rounded, color: context.accentOf(AppModule.career)),
          title: i.str('title'),
          subtitle: libraryProgress(i).isEmpty ? i.str('kind').humanized : libraryProgress(i),
          trailing: i['rating'] == null ? null : Pill('${i['rating']}/5'),
          onTap: () => context.push('/knowledge/library/${i.id}'),
        ),
      );
}

class LibraryItemScreen extends ConsumerWidget {
  const LibraryItemScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.libraryItem,
        id: id,
        showGraph: true,
        builder: (context, i, s) {
          final total = i.intOrNull('totalUnits');
          final done = i.integer('currentUnit');
          final status = i.str('status');
          return [
            ReferenceChips(i, const {'skillId': EntityType.skill}, leading: [
              Pill(libraryStatusLabels[status] ?? status),
              Pill(i.str('kind').humanized, icon: _icons[i['kind']]),
              if (i['rating'] != null) Pill('Rated ${i['rating']}/5', icon: Icons.star_outline_rounded),
              for (final t in i.str('tags').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty)) Pill('#$t'),
            ]),
            const SizedBox(height: Spacing.md),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (i.strOrNull('author') != null) Text(i.str('author'), style: Theme.of(context).textTheme.bodySmall),
                Text(total == null ? '$done ${_unit(i)} done' : '$done of $total ${_unit(i)}', style: Theme.of(context).textTheme.titleMedium),
                if (total != null) ...[
                  const SizedBox(height: Spacing.sm),
                  ProgressLine(value: done / total, color: context.accentOf(AppModule.career), label: 'Progress'),
                ],
                const SizedBox(height: 4),
                Text(
                  [
                    if (i.date('startedOn') != null) 'Started ${DateFmt.date(i.date('startedOn')!)}',
                    if (i.date('finishedOn') != null) 'finished ${DateFmt.date(i.date('finishedOn')!)}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Spacing.sm),
                Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
                  if (status != 'finished') FilledButton.tonal(onPressed: () => _progress(context, ref, i), child: const Text('Update progress')),
                  if (status == 'later' || status == 'dropped') OutlinedButton(onPressed: () => _set(ref, i, 'inProgress'), child: const Text('Start')),
                  if (status == 'inProgress') OutlinedButton(onPressed: () => _set(ref, i, 'finished'), child: const Text('Finished')),
                  if (status == 'inProgress' || status == 'later') TextButton(onPressed: () => _set(ref, i, 'dropped'), child: const Text('Drop it')),
                  if (status == 'finished') OutlinedButton(onPressed: () => openEditor(context, EntityType.learningEntry, initial: {'topic': '', 'details': 'From "${i.str('title')}": ', 'skillId': ?i['skillId']}), child: const Text('What did I learn?')),
                ]),
              ]),
            ),
            if (i.strOrNull('url') != null) LinkRow(i.str('url')),
            TextSection('Notes and takeaways', i.strOrNull('notes'), emptyHint: 'Write down what you want to remember.'),
            RecordLinksSection(type: EntityType.libraryItem, id: id),
          ];
        },
      );

  Future<void> _set(WidgetRef ref, Json i, String status) {
    final today = AppTime.isoDate(AppTime.today());
    return ref.read(localStoreProvider).save(EntityType.libraryItem, {
      ...i,
      'status': status,
      if (status == 'inProgress') ...{'startedOn': i['startedOn'] ?? today, 'finishedOn': null},
      if (status == 'finished') ...{'finishedOn': today, 'currentUnit': i['totalUnits'] ?? i['currentUnit']},
    });
  }

  Future<void> _progress(BuildContext context, WidgetRef ref, Json i) async {
    final total = i.intOrNull('totalUnits');
    final input = TextEditingController(text: '${i.integer('currentUnit')}');
    int? value() {
      final n = int.tryParse(input.text.trim());
      return n == null || n < 0 || (total != null && n > total) ? null : n;
    }

    final done = await showDialog<int>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('How far are you?'),
          content: TextField(
            controller: input,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: '${_unit(i).capitalized} done', helperText: total == null ? null : 'of $total', errorText: value() == null ? 'Enter a number${total == null ? '' : ' up to $total'}' : null),
            onChanged: (_) => set(() {}),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: value() == null ? null : () => Navigator.pop(c, value()), child: const Text('Save')),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
    if (done == null) return;
    final today = AppTime.isoDate(AppTime.today());
    final finished = total != null && done == total;
    await ref.read(localStoreProvider).save(EntityType.libraryItem, {
      ...i,
      'currentUnit': done,
      'status': finished ? 'finished' : 'inProgress',
      'startedOn': i['startedOn'] ?? today,
      'finishedOn': finished ? today : null,
    });
    if (finished && context.mounted) showSnack(context, 'Finished "${i.str('title')}"');
  }
}
