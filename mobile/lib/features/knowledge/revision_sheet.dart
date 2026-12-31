import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/learning.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';

/// Answers to "How well could you explain it?", 20 points each.
const _levels = ['Forgot it', 'Only with help', 'With gaps', 'Well', 'Could teach it'];

/// Knowledge assessment of a learning topic: 0, 10 or 20 points per question.
const assessmentQuestions = [
  'Can you explain it without your notes?',
  'Can you draw how the parts work together?',
  'Can you set it up or use it on your own?',
  'Do you know what usually goes wrong and how to find the cause?',
  'Can you say when you would choose something else?',
];

/// What a revision with [score] (0-100) changes in a learning topic or a "What I learned" entry.
Json revised(EntityType type, Json r, int score, DateTime today) {
  final last = r.date('revisedOn') ?? r.date(type == EntityType.learningTopic ? 'explainedOn' : 'learnedOn');
  return {
    ...r,
    'revisedOn': AppTime.isoDate(today),
    'nextRevisionDate': AppTime.isoDate(Learning.nextRevision(today, last, score)),
    if (type == EntityType.learningTopic) ...{'assessmentScore': score, 'assessedOn': AppTime.isoDate(today)} else 'selfAssessment': (score / 20).round().clamp(1, 5),
  };
}

/// Asks how well the topic was recalled and plans the next revision from the answer.
Future<void> reviseRecord(BuildContext context, WidgetRef ref, EntityType type, Json r) async {
  final today = AppTime.today();
  final score = await showModalBottomSheet<int>(context: context, isScrollControlled: true, builder: (_) => type == EntityType.learningTopic ? _Assessment(r, today) : _Recall(type, r, today));
  if (score == null) return;
  final next = revised(type, r, score, today);
  await ref.read(localStoreProvider).save(type, next);
  if (context.mounted) showSnack(context, 'Next revision on ${DateFmt.date(next.date('nextRevisionDate')!)}');
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.hint, required this.children});

  final String title;
  final String hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(hint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: Spacing.sm),
            ...children,
          ]),
        ),
      );
}

class _Recall extends StatelessWidget {
  const _Recall(this.type, this.record, this.today);

  final EntityType type;
  final Json record;
  final DateTime today;

  @override
  Widget build(BuildContext context) => _Sheet(title: 'How well could you explain it?', hint: 'Try it from memory first: say or write it in your own words.', children: [
        for (final (i, label) in _levels.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(backgroundColor: context.accentOf(AppModule.career).withValues(alpha: 0.14), child: Text('${i + 1}', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
            title: Text(label),
            subtitle: Text('Revise again on ${DateFmt.date(revised(type, record, (i + 1) * 20, today).date('nextRevisionDate')!)}'),
            onTap: () => Navigator.pop(context, (i + 1) * 20),
          ),
      ]);
}

class _Assessment extends StatefulWidget {
  const _Assessment(this.topic, this.today);

  final Json topic;
  final DateTime today;

  @override
  State<_Assessment> createState() => _AssessmentState();
}

class _AssessmentState extends State<_Assessment> {
  final _points = List<int?>.filled(assessmentQuestions.length, null);

  @override
  Widget build(BuildContext context) {
    final complete = !_points.contains(null);
    final score = _points.fold(0, (a, p) => a + (p ?? 0));
    return _Sheet(title: 'Test yourself', hint: 'Answer from memory, then check your notes. Be strict: only you see the result.', children: [
      for (final (i, question) in assessmentQuestions.indexed) ...[
        const SizedBox(height: Spacing.sm),
        Text(question),
        Wrap(spacing: 6, children: [
          for (final (points, label) in const [(0, 'No'), (10, 'Partly'), (20, 'Yes')])
            ChoiceChip(label: Text(label), selected: _points[i] == points, onSelected: (_) => setState(() => _points[i] = points)),
        ]),
      ],
      const SizedBox(height: Spacing.md),
      if (complete) Text('$score%. Revise again on ${DateFmt.date(revised(EntityType.learningTopic, widget.topic, score, widget.today).date('nextRevisionDate')!)}.', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: Spacing.sm),
      FilledButton(onPressed: complete ? () => Navigator.pop(context, score) : null, child: const Text('Save result')),
    ]);
  }
}

/// "Revise on …" with the button that records a revision.
class RevisionCard extends ConsumerWidget {
  const RevisionCard(this.type, this.record, {super.key});

  final EntityType type;
  final Json record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = record.date('nextRevisionDate');
    final due = next != null && !next.isAfter(AppTime.today());
    final last = record.date('revisedOn');
    return AppCard(
      accent: due ? AppColors.warning : null,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(next == null ? 'No revision planned' : due ? 'Time to revise' : 'Revise on ${DateFmt.date(next)}', style: Theme.of(context).textTheme.titleSmall),
            Text(last == null ? 'Not revised yet' : 'Last revised on ${DateFmt.date(last)}', style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        const SizedBox(width: Spacing.sm),
        FilledButton.tonal(onPressed: () => reviseRecord(context, ref, type, record), child: Text(type == EntityType.learningTopic ? 'Test yourself' : 'Revise')),
      ]),
    );
  }
}
