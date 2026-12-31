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

bool _reviewed(Json d) => d.str('actualOutcome').trim().isNotEmpty;
bool _reviewDue(Json d) => !_reviewed(d) && d.date('reviewOn')?.isAfter(AppTime.today()) == false;

/// How reviewed decisions turned out, all of them and the confident ones (4-5). Null below three rated decisions.
({int rated, double all, double? confident})? decisionOutcomes(Iterable<Json> decisions) {
  final rated = decisions.where((d) => _reviewed(d) && d['outcomeRating'] != null).toList();
  if (rated.length < 3) return null;
  double mean(List<Json> l) => l.fold(0, (a, d) => a + d.integer('outcomeRating')) / l.length;
  final sure = rated.where((d) => d.integer('confidence') >= 4).toList();
  return (rated: rated.length, all: mean(rated), confident: sure.length < 3 ? null : mean(sure));
}

/// Important decisions with their reasons, so they can be judged later by what was known at the time.
class DecisionsScreen extends StatelessWidget {
  const DecisionsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.decisionEntry,
        title: 'Decision journal',
        emptyIcon: Icons.alt_route_rounded,
        emptyTitle: 'No decisions yet',
        emptyMessage: 'Write down an important decision, why you made it and what you expect. Look back later to see how your judgement holds up.',
        filters: [
          ListFilter('All', (_) => true),
          const ListFilter('To review', _reviewDue),
          const ListFilter('Reviewed', _reviewed),
        ],
        sort: (a, b) => b.str('decidedOn').compareTo(a.str('decidedOn')),
        groupBy: (d) => '${(d.date('decidedOn') ?? AppTime.today()).year}',
        header: (context, all) {
          final o = decisionOutcomes(all);
          if (o == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: Spacing.md),
            child: AppCard(
              child: Text(
                'Outcomes of ${o.rated} reviewed decisions: ${o.all.toStringAsFixed(1)} of 5 on average'
                '${o.confident == null ? '.' : ', and ${o.confident!.toStringAsFixed(1)} when you were confident (4–5).'}',
              ),
            ),
          );
        },
        tileBuilder: (context, d) => RecordTile(
          leading: Icon(Icons.alt_route_rounded, color: context.accentOf(AppModule.life)),
          title: d.str('title'),
          subtitle: '${DateFmt.date(d.date('decidedOn')!)} · ${d.str('choice').split('\n').first}',
          trailing: _reviewDue(d) ? const Pill('Review', color: AppColors.warning) : d['outcomeRating'] == null ? null : Pill('${d['outcomeRating']}/5'),
          onTap: () => context.push('/life/decisions/${d.id}'),
        ),
      );
}

class DecisionScreen extends ConsumerWidget {
  const DecisionScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.decisionEntry,
        id: id,
        showGraph: true,
        builder: (context, d, s) {
          final options = [for (final o in d.str('options').split('\n')) if (o.trim().isNotEmpty) o.trim()];
          return [
            ReferenceChips(d, const {'projectId': EntityType.project, 'goalId': EntityType.goal}, leading: [
              Pill(DateFmt.date(d.date('decidedOn')!), icon: Icons.event_outlined),
              if (d['confidence'] != null) Pill('Confidence ${d['confidence']}/5', icon: Icons.speed_rounded),
              for (final t in d.str('tags').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty)) Pill('#$t'),
            ]),
            const SizedBox(height: Spacing.md),
            _ReviewCard(d),
            TextSection('Decision', d.strOrNull('choice')),
            TextSection('Situation', d.strOrNull('context')),
            if (options.isNotEmpty) TextSection('Options considered', options.map((o) => o.startsWith('-') ? o : '- $o').join('\n')),
            TextSection('Why', d.strOrNull('reasoning'), emptyHint: 'Add your reasons while you still remember them.'),
            TextSection('What I expect to happen', d.strOrNull('expectedOutcome'), emptyHint: 'Without an expectation it is hard to judge the decision later.'),
            TextSection('What actually happened', d.strOrNull('actualOutcome')),
            RecordLinksSection(type: EntityType.decisionEntry, id: id),
          ];
        },
      );
}

class _ReviewCard extends ConsumerWidget {
  const _ReviewCard(this.decision);

  final Json decision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = _reviewDue(decision), done = _reviewed(decision);
    final on = decision.date('reviewOn'), reviewed = decision.date('reviewedOn');
    return AppCard(
      accent: due ? AppColors.warning : null,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              done ? 'Reviewed${reviewed == null ? '' : ' on ${DateFmt.date(reviewed)}'}' : due ? 'Time to look back' : on == null ? 'No review planned' : 'Look back on ${DateFmt.date(on)}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              done ? (decision['outcomeRating'] == null ? 'Not rated' : 'Outcome ${decision['outcomeRating']} of 5') : 'Compare what happened with what you expected.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
        ),
        const SizedBox(width: Spacing.sm),
        FilledButton.tonal(
          onPressed: () async {
            final next = await showModalBottomSheet<Json>(context: context, isScrollControlled: true, builder: (_) => _ReviewSheet(decision));
            if (next != null) await ref.read(localStoreProvider).save(EntityType.decisionEntry, next);
          },
          child: Text(done ? 'Change' : 'Review'),
        ),
      ]),
    );
  }
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet(this.decision);

  final Json decision;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late final _outcome = TextEditingController(text: widget.decision.str('actualOutcome'));
  late int? _rating = widget.decision.intOrNull('outcomeRating');

  @override
  void dispose() {
    _outcome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expected = widget.decision.strOrNull('expectedOutcome');
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Look back', style: text.titleLarge),
          if (expected != null) ...[
            const SizedBox(height: Spacing.sm),
            Text('You expected', style: text.labelMedium),
            Text(expected),
          ],
          const SizedBox(height: Spacing.md),
          TextField(
            controller: _outcome,
            minLines: 3,
            maxLines: 8,
            maxLength: 20000,
            decoration: const InputDecoration(labelText: 'What actually happened?', alignLabelWithHint: true, counterText: ''),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Spacing.md),
          Text('Compared with your expectation', style: text.labelMedium),
          const SizedBox(height: Spacing.xs),
          Wrap(spacing: 6, children: [
            for (final (i, label) in const ['Much worse', 'Worse', 'As expected', 'Better', 'Much better'].indexed)
              ChoiceChip(label: Text(label), selected: _rating == i + 1, onSelected: (v) => setState(() => _rating = v ? i + 1 : null)),
          ]),
          const SizedBox(height: Spacing.md),
          FilledButton(
            onPressed: _outcome.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, {...widget.decision, 'actualOutcome': _outcome.text.trim(), 'outcomeRating': _rating, 'reviewedOn': AppTime.isoDate(AppTime.today())}),
            child: const Text('Save review'),
          ),
        ]),
      ),
    );
  }
}
