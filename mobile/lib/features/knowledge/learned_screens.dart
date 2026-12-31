import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';
import '../search/search_screen.dart';
import 'revision_sheet.dart';

bool _due(Json r) => r.date('nextRevisionDate')?.isAfter(AppTime.today()) == false;

/// The "What I learned" log.
class LearnedScreen extends StatelessWidget {
  const LearnedScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.learningEntry,
        title: 'What I learned',
        emptyIcon: Icons.lightbulb_outline_rounded,
        emptyTitle: 'Nothing noted yet',
        emptyMessage: 'Write down one thing you learned: what it is, why it matters and where you can use it.',
        filters: [
          ListFilter('All', (_) => true),
          const ListFilter('Due for revision', _due),
          ListFilter('Shaky', (r) => r.integer('selfAssessment', 5) <= 2),
        ],
        sort: (a, b) => b.str('learnedOn').compareTo(a.str('learnedOn')),
        groupBy: (r) => DateFmt.month(r.date('learnedOn') ?? AppTime.today()),
        tileBuilder: (context, r) => RecordTile(
          leading: Icon(Icons.lightbulb_outline_rounded, color: context.accentOf(AppModule.career)),
          title: r.str('topic'),
          subtitle: [
            DateFmt.date(r.date('learnedOn')!),
            if (r['selfAssessment'] != null) 'know it ${r['selfAssessment']}/5',
          ].join(' · '),
          trailing: _due(r) ? const Pill('Revise', color: AppColors.warning) : null,
          onTap: () => context.push('/knowledge/learned/${r.id}'),
        ),
      );
}

class LearnedDetailScreen extends ConsumerWidget {
  const LearnedDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.learningEntry,
        id: id,
        showGraph: true,
        builder: (context, r, s) => [
          ReferenceChips(r, const {'learningTopicId': EntityType.learningTopic, 'skillId': EntityType.skill, 'projectId': EntityType.project}, leading: [
            Pill(DateFmt.date(r.date('learnedOn')!), icon: Icons.event_outlined),
            if (r['selfAssessment'] != null) Pill('Know it ${r['selfAssessment']}/5', icon: Icons.speed_rounded),
          ]),
          const SizedBox(height: Spacing.md),
          RevisionCard(EntityType.learningEntry, r),
          TextSection('Explanation', r.strOrNull('details'), emptyHint: 'Explain it in your own words. That shows quickly what is still unclear.'),
          TextSection('Why it matters', r.strOrNull('whyItMatters')),
          TextSection('Where I can use it', r.strOrNull('practicalUse'), emptyHint: 'Name one real place where you can use this.'),
          TextSection('Examples', r.strOrNull('examples')),
          ..._related(context, s, r),
          RecordLinksSection(type: EntityType.learningEntry, id: id),
        ],
      );

  /// Related concepts open the entry, topic or note of that name.
  List<Widget> _related(BuildContext context, DataSnapshot? s, Json r) {
    final names = [for (final n in r.str('relatedConcepts').split(',')) if (n.trim().isNotEmpty) n.trim()];
    if (names.isEmpty) return const [];
    return [
      const SectionHeader('Related concepts'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final n in names)
          ActionChip(
            label: Text(n),
            onPressed: () {
              for (final (type, field) in const [(EntityType.learningTopic, 'title'), (EntityType.learningEntry, 'topic')]) {
                final match = s?[type].where((x) => x.id != r.id && x.str(field).trim().toLowerCase() == n.toLowerCase()).firstOrNull;
                if (match != null) return openRecord(context, type, match);
              }
              openNoteTitled(context, s, n);
            },
          ),
      ]),
    ];
  }
}
