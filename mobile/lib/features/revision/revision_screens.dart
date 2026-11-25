import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/revision.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'revision_import.dart';

final revisionRoutes = <RouteBase>[
  GoRoute(path: '/career/revision', builder: (_, _) => const RevisionHubScreen()),
  GoRoute(path: '/career/revision/deck/:id', builder: (_, s) => DeckScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/revision/exam/:id', builder: (_, s) => ExamScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/revision/review', builder: (_, s) => ReviewSessionScreen(deckId: s.uri.queryParameters['deck'])),
];

const _modeLabels = {'general': 'General', 'exam': 'Exam', 'interview': 'Interview'};

String _daysLeft(int d) => d == 0 ? 'Today' : d == 1 ? '1 day left' : '$d days left';

/// Planner / dashboard card: cards due today with the estimated time. Hidden when nothing is due.
class DueReviewsCard extends StatelessWidget {
  const DueReviewsCard({super.key, required this.snapshot, required this.day});

  final DataSnapshot snapshot;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final count = Revision.dueCount(snapshot, day);
    if (count == 0) return const SizedBox.shrink();
    return AppCard(
      accent: context.accentOf(AppModule.career),
      onTap: () => context.push('/career/revision/review'),
      child: Row(children: [
        const Icon(Icons.style_outlined),
        const SizedBox(width: Spacing.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$count review${count == 1 ? '' : 's'} due', style: Theme.of(context).textTheme.titleSmall),
            Text('About ${Sm2.estimatedMinutes(count)} min – best in a high-energy slot', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText)),
          ]),
        ),
        FilledButton.tonal(onPressed: () => context.push('/career/revision/review'), child: const Text('Review')),
      ]),
    );
  }
}

/// Decks, exams, due count and import.
class RevisionHubScreen extends ConsumerWidget {
  const RevisionHubScreen({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['json', 'txt']);
    if (picked.isEmpty) return;
    try {
      final report = await RevisionImport.run(ref.read(localStoreProvider), utf8.decode(await picked.first.readAsBytes(), allowMalformed: true));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Revision file imported'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(report.summary()),
              if (report.added.isNotEmpty) ...[const SizedBox(height: 8), Text(report.added.entries.map((e) => '${e.key}: ${e.value}').join('\n'))],
              if (report.problems.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Not imported (fix and import again):', style: TextStyle(fontWeight: FontWeight.w600)),
                Text(report.problems.join('\n'), style: const TextStyle(color: AppColors.danger)),
              ],
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Revision'), actions: [
        IconButton(tooltip: 'Import decks and syllabi (JSON)', icon: const Icon(Icons.upload_file), onPressed: () => _import(context, ref)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.style_outlined), title: const Text('New deck'), onTap: () {
                Navigator.pop(c);
                openEditor(context, EntityType.reviewDeck);
              }),
              ListTile(leading: const Icon(Icons.event_note_outlined), title: const Text('New exam'), onTap: () {
                Navigator.pop(c);
                openEditor(context, EntityType.exam);
              }),
            ]),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final today = AppTime.today();
          final decks = Revision.due(s, today);
          final exams = s[EntityType.exam].where((e) => e['status'] != 'dropped').toList()..sort((a, b) => a.str('examDate').compareTo(b.str('examDate')));
          if (decks.isEmpty && exams.isEmpty) {
            return EmptyState(
              icon: Icons.style_outlined,
              title: 'Spaced-repetition revision',
              message: 'Create a deck of questions, or an exam with its syllabus, and review what is due each day. You can also import a JSON file.',
              actionLabel: 'Import JSON',
              onAction: () => _import(context, ref),
            );
          }
          return ListView(padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.sm, Spacing.lg, 96), children: [
            DueReviewsCard(snapshot: s, day: today),
            if (exams.isNotEmpty) const SectionHeader('Exams'),
            for (final e in exams)
              () {
                final p = ExamMath.of(s, e, today);
                return Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.sm),
                  child: AppCard(
                    onTap: () => context.push('/career/revision/exam/${e.id}'),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(e.str('name'), style: Theme.of(context).textTheme.titleSmall)),
                        Pill(_daysLeft(p.daysLeft), icon: Icons.timer_outlined),
                      ]),
                      const SizedBox(height: Spacing.sm),
                      ProgressLine(value: p.coveragePercent / 100, label: 'Syllabus coverage'),
                      const SizedBox(height: 4),
                      Text('${p.coveragePercent}% covered${p.onTrack == null ? '' : p.onTrack! ? ' · on pace' : ' · behind pace'}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.onTrack == false ? AppColors.warning : context.mutedText)),
                    ]),
                  ),
                );
              }(),
            if (decks.isNotEmpty) const SectionHeader('Decks'),
            for (final d in decks)
              Card(
                child: ListTile(
                  leading: Icon(d.deck['kind'] == 'interview' ? Icons.record_voice_over_outlined : d.deck['kind'] == 'exam' ? Icons.school_outlined : Icons.style_outlined),
                  title: Text(d.deck.str('name')),
                  subtitle: Text([
                    _modeLabels[d.deck['kind']] ?? 'General',
                    if (s.byId(EntityType.jobApplication, d.deck['jobApplicationId'] as String?) case final app?) app.str('jobTitle'),
                    if (s.byId(EntityType.skill, d.deck['skillId'] as String?) case final skill?) skill.str('name'),
                    '${d.total} card(s)',
                  ].join(' · ')),
                  trailing: d.due.isEmpty ? null : Pill('${d.due.length} due', color: context.accentOf(AppModule.career)),
                  onTap: () => context.push('/career/revision/deck/${d.deck.id}'),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class DeckScreen extends ConsumerWidget {
  const DeckScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final deck = snap.value?.byId(EntityType.reviewDeck, id);
    return Scaffold(
      appBar: AppBar(title: Text(deck?.str('name') ?? 'Deck'), actions: [
        IconButton(tooltip: 'Edit deck', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.reviewDeck, id: id)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEditor(context, EntityType.reviewCard, initial: Revision.newCard(id, question: '')..remove('question')),
        icon: const Icon(Icons.add),
        label: const Text('Card'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (deck == null) return const EmptyState(icon: Icons.style_outlined, title: 'Deck not found');
          final today = AppTime.today();
          final cards = s[EntityType.reviewCard].where((c) => c['deckId'] == id).toList()..sort((a, b) => a.str('dueDate').compareTo(b.str('dueDate')));
          final due = cards.where((c) => Sm2.isDue(c, today)).length;
          return ListView(padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.sm, Spacing.lg, 96), children: [
            AppCard(
              child: Row(children: [
                Expanded(child: Text(due == 0 ? 'Nothing due today' : '$due due · about ${Sm2.estimatedMinutes(due)} min', style: Theme.of(context).textTheme.titleSmall)),
                FilledButton(onPressed: due == 0 ? null : () => context.push('/career/revision/review?deck=$id'), child: const Text('Review now')),
              ]),
            ),
            const SectionHeader('Cards'),
            if (cards.isEmpty) const EmptyState(icon: Icons.note_add_outlined, title: 'No cards yet', message: 'Add a question with its answer or a note.'),
            for (final c in cards)
              Card(
                child: ListTile(
                  title: Text(c.str('question'), maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text([
                    if (c.strOrNull('topic') != null) c.str('topic'),
                    if (c['source'] == 'previousYear') 'PYQ${c['year'] == null ? '' : ' ${c['year']}'}',
                    if (c['isSuspended'] == true) 'suspended' else Sm2.isDue(c, today) ? 'due' : 'next ${DateFmt.shortDate(c.date('dueDate')!)}',
                  ].join(' · ')),
                  onTap: () => openEditor(context, EntityType.reviewCard, id: c.id),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// Question → show answer → Again / Hard / Good / Easy. Each grade saves a review (works offline) and moves on.
class ReviewSessionScreen extends ConsumerStatefulWidget {
  const ReviewSessionScreen({super.key, this.deckId});

  final String? deckId;

  @override
  ConsumerState<ReviewSessionScreen> createState() => _ReviewSessionScreenState();
}

class _ReviewSessionScreenState extends ConsumerState<ReviewSessionScreen> {
  List<Json>? _queue;
  var _index = 0;
  var _revealed = false;
  var _reviewed = 0;
  final _started = DateTime.now();
  DateTime _shownAt = DateTime.now();

  /// The queue is fixed when the session starts, so reviewed cards (now due later) do not reshuffle it.
  List<Json> _buildQueue(DataSnapshot s) => [
        for (final d in Revision.due(s, AppTime.today()))
          if (widget.deckId == null || d.deck.id == widget.deckId) ...d.due,
      ];

  Future<void> _grade(int grade) async {
    final card = _queue![_index];
    await ref.read(localStoreProvider).save(EntityType.cardReview, Revision.reviewOf(card, grade, durationSeconds: DateTime.now().difference(_shownAt).inSeconds));
    if (!mounted) return;
    setState(() {
      _reviewed++;
      _index++;
      _revealed = false;
      _shownAt = DateTime.now();
    });
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    if (_queue == null && snap.value != null) _queue = _buildQueue(snap.value!);
    final queue = _queue;
    return Scaffold(
      appBar: AppBar(title: Text(queue == null || _index >= queue.length ? 'Review' : 'Review ${_index + 1} of ${queue.length}')),
      body: queue == null
          ? (snap.hasError ? ErrorState(error: snap.error!) : const Center(child: CircularProgressIndicator()))
          : _index >= queue.length
              ? EmptyState(
                  icon: Icons.check_circle_outline,
                  title: _reviewed == 0 ? 'Nothing due' : 'Done – $_reviewed reviewed',
                  message: _reviewed == 0 ? 'Come back tomorrow or add cards.' : 'That took ${DateFmt.duration(DateTime.now().difference(_started).inMinutes)}.',
                  actionLabel: 'Close',
                  onAction: () => context.pop(),
                )
              : _card(context, queue[_index]),
    );
  }

  Widget _card(BuildContext context, Json card) {
    final today = AppTime.today();
    final schedule = CardSchedule.of(card);
    String next(int g) {
      final n = Sm2.review(schedule, g, today).intervalDays;
      return n == 1 ? '1 day' : '$n days';
    }

    return ListView(padding: Spacing.page, children: [
      if (card.strOrNull('topic') != null) Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: Pill(card.str('topic'))),
      AppCard(child: Text(card.str('question'), style: Theme.of(context).textTheme.titleMedium)),
      const SizedBox(height: Spacing.md),
      if (!_revealed)
        FilledButton(onPressed: () => setState(() => _revealed = true), child: const Text('Show answer'))
      else ...[
        AppCard(child: Text(card.strOrNull('answer') ?? '(no answer – grade how well you recalled it)', style: Theme.of(context).textTheme.bodyLarge)),
        const SizedBox(height: Spacing.md),
        Row(children: [
          for (final (key, label, color) in [
            ('again', 'Again', AppColors.danger),
            ('hard', 'Hard', AppColors.warning),
            ('good', 'Good', AppColors.success),
            ('easy', 'Easy', AppColors.info),
          ])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(vertical: Spacing.md)),
                  onPressed: () => _grade(reviewGrades[key]!),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [Text(label), Text(next(reviewGrades[key]!), style: Theme.of(context).textTheme.labelSmall)]),
                ),
              ),
            ),
        ]),
      ],
    ]);
  }
}

/// Countdown, coverage, required vs actual pace, accuracy per subject and topic, mock tests and the syllabus tree.
class ExamScreen extends ConsumerWidget {
  const ExamScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final exam = snap.value?.byId(EntityType.exam, id);
    return Scaffold(
      appBar: AppBar(title: Text(exam?.str('name') ?? 'Exam'), actions: [
        IconButton(tooltip: 'Edit exam', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.exam, id: id)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.account_tree_outlined), title: const Text('Subject or topic'), onTap: () {
                Navigator.pop(c);
                openEditor(context, EntityType.syllabusTopic, initial: {'examId': id});
              }),
              ListTile(leading: const Icon(Icons.assignment_outlined), title: const Text('Mock test result'), onTap: () {
                Navigator.pop(c);
                openEditor(context, EntityType.mockTest, initial: {'examId': id, if (exam?['maxScore'] != null) 'maxScore': exam!['maxScore']});
              }),
              ListTile(leading: const Icon(Icons.style_outlined), title: const Text('Deck for this exam'), onTap: () {
                Navigator.pop(c);
                openEditor(context, EntityType.reviewDeck, initial: {'kind': 'exam', 'examId': id, 'name': '${exam?.str('name') ?? ''} questions'});
              }),
            ]),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (exam == null) return const EmptyState(icon: Icons.event_note_outlined, title: 'Exam not found');
          final p = ExamMath.of(s, exam, AppTime.today());
          final topics = s[EntityType.syllabusTopic].where((t) => t['examId'] == id).toList()..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
          final mocks = s[EntityType.mockTest].where((m) => m['examId'] == id).toList()..sort((a, b) => b.str('takenOn').compareTo(a.str('takenOn')));
          final req = p.requiredPerWeekTenths;
          return ListView(padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.sm, Spacing.lg, 96), children: [
            StatGrid(children: [
              StatTile(label: 'Exam day', value: _daysLeft(p.daysLeft), caption: DateFmt.date(exam.date('examDate')!), icon: Icons.timer_outlined),
              StatTile(label: 'Coverage', value: '${p.coveragePercent}%', caption: '${p.coveredWeight} of ${p.totalWeight} marks', icon: Icons.donut_large_outlined),
              StatTile(
                label: 'Pace per week',
                value: '${tenths(p.actualPerWeekTenths)} / ${req == null ? '–' : tenths(req)}',
                caption: 'actual / required marks',
                icon: Icons.speed,
                color: p.onTrack == false ? AppColors.warning : null,
              ),
              StatTile(label: 'Mock tests', value: p.latestMockPercent == null ? '–' : '${p.latestMockPercent}%', caption: p.mockAveragePercent == null ? 'none yet' : 'last 3 avg ${p.mockAveragePercent}%', icon: Icons.assignment_outlined),
            ]),
            if (req != null && p.remainingWeight > 0)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.sm),
                child: Text(
                  p.onTrack == true
                      ? 'On pace: you covered ${tenths(p.actualPerWeekTenths)} marks/week over the last 14 days; ${tenths(req)} are needed.'
                      : 'Behind pace: ${p.remainingWeight} marks left in ${p.daysLeft} days needs ${tenths(req)}/week; the last 14 days averaged ${tenths(p.actualPerWeekTenths)}/week.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.onTrack == true ? context.mutedText : AppColors.warning),
                ),
              ),
            if (p.subjects.any((a) => a.reviews > 0)) ...[
              const SectionHeader('Accuracy by subject'),
              AppCard(
                child: Column(children: [
                  for (final a in p.subjects.where((a) => a.reviews > 0)) _accuracyRow(context, a),
                ]),
              ),
            ],
            if (p.topics.isNotEmpty) ...[
              const SectionHeader('Weakest topics'),
              AppCard(child: Column(children: [for (final a in p.topics.take(5)) _accuracyRow(context, a)])),
            ],
            const SectionHeader('Syllabus'),
            if (topics.isEmpty) const EmptyState(icon: Icons.account_tree_outlined, title: 'No syllabus yet', message: 'Add subjects, then topics with their marks weight.'),
            for (final subject in topics.where((t) => t['parentTopicId'] == null)) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(subject.str('title'), style: Theme.of(context).textTheme.titleSmall),
                onTap: () => openEditor(context, EntityType.syllabusTopic, id: subject.id),
              ),
              for (final t in topics.where((t) => t['parentTopicId'] == subject.id)) _TopicTile(topic: t),
            ],
            if (mocks.isNotEmpty) ...[
              const SectionHeader('Mock tests'),
              for (final m in mocks)
                Card(
                  child: ListTile(
                    title: Text('${ExamMath.mockPercent(m)}% · ${m['score']} / ${m['maxScore']}'),
                    subtitle: Text([
                      DateFmt.date(m.date('takenOn')!),
                      if (m['durationMinutes'] != null) DateFmt.duration(m.integer('durationMinutes')),
                      if (m.strOrNull('weakTopics') != null) 'weak: ${m.str('weakTopics')}',
                    ].join(' · ')),
                    onTap: () => openEditor(context, EntityType.mockTest, id: m.id),
                  ),
                ),
            ],
          ]);
        },
      ),
    );
  }

  Widget _accuracyRow(BuildContext context, TopicAccuracy a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(a.title)),
          SizedBox(width: 90, child: ProgressLine(value: (a.percent ?? 0) / 100, color: (a.percent ?? 0) < 60 ? AppColors.warning : AppColors.success, label: '${a.title} accuracy')),
          SizedBox(width: 72, child: Text('${a.percent}% (${a.reviews})', textAlign: TextAlign.end, style: Theme.of(context).textTheme.labelMedium)),
        ]),
      );
}

/// A syllabus topic; tapping the status chip advances it (not started → in progress → covered → revised).
class _TopicTile extends ConsumerWidget {
  const _TopicTile({required this.topic});

  final Json topic;

  static const _next = {'notStarted': 'inProgress', 'inProgress': 'covered', 'covered': 'revised', 'revised': 'notStarted'};
  static const _labels = {'notStarted': 'Not started', 'inProgress': 'In progress', 'covered': 'Covered', 'revised': 'Revised'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = topic.str('status', 'notStarted');
    final color = switch (status) {
      'covered' => AppColors.success,
      'revised' => AppColors.info,
      'inProgress' => AppColors.warning,
      _ => context.mutedText,
    };
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: Spacing.lg),
      title: Text(topic.str('title')),
      subtitle: Text('${topic.integer('marksWeight')} marks'),
      onTap: () => openEditor(context, EntityType.syllabusTopic, id: topic.id),
      trailing: ActionChip(
        label: Text(_labels[status] ?? status),
        labelStyle: TextStyle(color: color),
        tooltip: 'Change status',
        onPressed: () {
          final next = _next[status]!;
          final covered = next == 'covered' || next == 'revised';
          ref.read(localStoreProvider).save(EntityType.syllabusTopic, {
            ...topic,
            'status': next,
            if (covered && topic['coveredOn'] == null) 'coveredOn': AppTime.isoDate(AppTime.today()),
            if (next == 'notStarted') 'coveredOn': null,
          });
        },
      ),
    );
  }
}
