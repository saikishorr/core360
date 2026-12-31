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

const _levels = ['Forgot it', 'Only with help', 'With gaps', 'Well', 'Could teach it'];

/// What a revision with [level] (1-5) changes in a learning topic or a "What I learned" entry.
Json revised(EntityType type, Json r, int level, DateTime today) {
  final last = r.date('revisedOn') ?? r.date(type == EntityType.learningTopic ? 'explainedOn' : 'learnedOn');
  return {
    ...r,
    'revisedOn': AppTime.isoDate(today),
    'nextRevisionDate': AppTime.isoDate(Learning.nextRevision(today, last, level * 20)),
    if (type == EntityType.learningTopic) ...{'assessmentScore': level * 20, 'assessedOn': AppTime.isoDate(today)} else 'selfAssessment': level,
  };
}

/// Asks how well the topic was recalled and plans the next revision from the answer.
Future<void> reviseRecord(BuildContext context, WidgetRef ref, EntityType type, Json r) async {
  final today = AppTime.today();
  final level = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('How well could you explain it?', style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Try it from memory first: say or write it in your own words.', style: Theme.of(c).textTheme.bodySmall),
          const SizedBox(height: Spacing.sm),
          for (final (i, label) in _levels.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: c.accentOf(AppModule.career).withValues(alpha: 0.14), child: Text('${i + 1}', style: TextStyle(color: Theme.of(c).colorScheme.onSurface))),
              title: Text(label),
              subtitle: Text('Revise again on ${DateFmt.date(revised(type, r, i + 1, today).date('nextRevisionDate')!)}'),
              onTap: () => Navigator.pop(c, i + 1),
            ),
        ]),
      ),
    ),
  );
  if (level == null) return;
  final next = revised(type, r, level, today);
  await ref.read(localStoreProvider).save(type, next);
  if (context.mounted) showSnack(context, 'Next revision on ${DateFmt.date(next.date('nextRevisionDate')!)}');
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
        FilledButton.tonal(onPressed: () => reviseRecord(context, ref, type, record), child: const Text('Revise')),
      ]),
    );
  }
}
