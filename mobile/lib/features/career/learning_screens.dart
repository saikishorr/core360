import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/learning.dart';
import '../../core/domain/learning_plan.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/diagram_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';
import '../knowledge/revision_sheet.dart';
import '../search/search_screen.dart';

final learningRoutes = <RouteBase>[
  GoRoute(path: '/learning', builder: (_, _) => const LearningScreen()),
  GoRoute(path: '/learning/:id', builder: (_, s) => LearningTopicScreen(id: s.pathParameters['id']!)),
];

String areaLabel(String area) => learningAreaLabels[area] ?? area.humanized;

bool _due(Json t) => t.date('nextRevisionDate')?.isAfter(AppTime.today()) == false;

/// Topics learned in five steps. What counts is what can be done and explained, not the hours spent.
class LearningScreen extends ConsumerStatefulWidget {
  const LearningScreen({super.key});

  @override
  ConsumerState<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends ConsumerState<LearningScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Learning'), actions: [IconButton(tooltip: 'Suggested topics', icon: const Icon(Icons.playlist_add_rounded), onPressed: () => _suggest(context))]),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Add learning topic',
          backgroundColor: context.accentOf(AppModule.career),
          foregroundColor: context.onAccent,
          onPressed: () => openEditor(context, EntityType.learningTopic),
          child: const Icon(Icons.add_rounded),
        ),
        body: AsyncBody(value: ref.watch(snapshotProvider), builder: (s) => _body(context, s)),
      );

  Widget _body(BuildContext context, DataSnapshot s) {
    final topics = s[EntityType.learningTopic];
    final today = AppTime.today();
    final c = context.accentOf(AppModule.career);
    final week = Learning.minutesOn(s, '', from: DateTime(today.year, today.month, today.day - 6));
    final practical = topics.where(Learning.isPractical).length, due = topics.where(_due).length;
    final shown = topics.where((t) => switch (_filter) { 'due' => _due(t), 'open' => !Learning.isPractical(t), 'practical' => Learning.isPractical(t), _ => true }).toList();
    final byArea = <String, List<Json>>{};
    for (final t in shown) {
      (byArea[t.str('area')] ??= []).add(t);
    }
    return ListView(padding: pagePadding(context), children: [
      if (topics.isEmpty)
        EmptyState(
          icon: Icons.school_outlined,
          title: 'Learn it so that you can use it',
          message: 'Each topic goes through five steps: understand, visualize, implement, explain and revise. Start with a suggestion or add your own.',
          actionLabel: 'Choose suggested topics',
          onAction: () => _suggest(context),
        )
      else ...[
        StatGrid(children: [
          StatTile(label: 'Can use and explain', value: '$practical of ${topics.length}', icon: Icons.verified_outlined, color: c, caption: 'Exercise done and explained'),
          StatTile(label: 'Due for revision', value: '$due', icon: Icons.event_repeat_rounded, color: due > 0 ? AppColors.warning : c),
          StatTile(label: 'Studied in 7 days', value: DateFmt.duration(week), icon: Icons.timer_outlined, color: c, caption: 'From study sessions', onTap: () => context.push('/career/study')),
        ]),
        const SizedBox(height: Spacing.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (id, label) in const [('all', 'All'), ('due', 'Due'), ('open', 'Not practised yet'), ('practical', 'Can use')])
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), selected: _filter == id, onSelected: (_) => setState(() => _filter = id))),
          ]),
        ),
        if (shown.isEmpty) const EmptyState(icon: Icons.done_all_rounded, title: 'Nothing here'),
        for (final area in learningAreas)
          if (byArea[area] case final List<Json> list) ...[
            SectionHeader('${areaLabel(area)} · ${list.where(Learning.isPractical).length} of ${list.length}'),
            for (final t in list..sort((a, b) => a.dbl('sortOrder') != b.dbl('sortOrder') ? a.dbl('sortOrder').compareTo(b.dbl('sortOrder')) : a.str('title').compareTo(b.str('title')))) _tile(context, t),
          ],
      ],
      const SizedBox(height: 80),
    ]);
  }

  Widget _tile(BuildContext context, Json t) {
    final next = Learning.next(t);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AppCard(
        onTap: () => context.push('/learning/${t.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(t.str('title'), style: Theme.of(context).textTheme.titleSmall)),
            if (_due(t)) const Pill('Revise', color: AppColors.warning) else if (t['assessmentScore'] != null) Pill('${t['assessmentScore']}%'),
          ]),
          const SizedBox(height: Spacing.sm),
          _StageBar(t),
          const SizedBox(height: 4),
          Text(next == null ? 'All steps done' : 'Next: ${next.label.toLowerCase()} – ${next.hint}', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }

  Future<void> _suggest(BuildContext context) async {
    final own = {for (final t in ref.read(snapshotProvider).value?[EntityType.learningTopic] ?? const <Json>[]) t.str('title').toLowerCase()};
    final open = learningSuggestions.where((x) => !own.contains(x.$2.toLowerCase())).toList();
    final picked = await showModalBottomSheet<Set<int>>(context: context, isScrollControlled: true, builder: (_) => _Suggestions(open));
    if (picked == null || picked.isEmpty) return;
    final store = ref.read(localStoreProvider);
    for (final i in picked) {
      final (area, title, exercise) = open[i];
      await store.save(EntityType.learningTopic, {'title': title, 'area': area, 'exercises': '[ ] $exercise', 'sortOrder': learningSuggestions.indexOf(open[i])});
    }
    if (context.mounted) showSnack(context, '${picked.length} topic${picked.length == 1 ? '' : 's'} added');
  }
}

class _Suggestions extends StatefulWidget {
  const _Suggestions(this.items);

  final List<(String, String, String)> items;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  final _picked = <int>{};

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerLeft, child: Text('Suggested topics', style: Theme.of(context).textTheme.titleLarge))),
            Expanded(
              child: widget.items.isEmpty
                  ? const EmptyState(icon: Icons.done_all_rounded, title: 'You added all suggestions')
                  : ListView(children: [
                      for (final (i, x) in widget.items.indexed) ...[
                        if (i == 0 || widget.items[i - 1].$1 != x.$1) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionHeader(areaLabel(x.$1))),
                        CheckboxListTile(
                          value: _picked.contains(i),
                          title: Text(x.$2),
                          subtitle: Text(x.$3),
                          onChanged: (v) => setState(() => v == true ? _picked.add(i) : _picked.remove(i)),
                        ),
                      ],
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: double.infinity, child: FilledButton(onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, _picked), child: Text(_picked.isEmpty ? 'Choose topics' : 'Add ${_picked.length}'))),
            ),
          ]),
        ),
      );
}

class _StageBar extends StatelessWidget {
  const _StageBar(this.topic);

  final Json topic;

  @override
  Widget build(BuildContext context) {
    final done = Learning.done(topic);
    final c = context.accentOf(AppModule.career);
    return Semantics(
      label: '${done.length} of ${LearningStage.values.length} steps done',
      child: Row(children: [
        for (final s in LearningStage.values)
          Expanded(
            child: Container(height: 6, margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: done.contains(s) ? c : context.borderColor)),
          ),
      ]),
    );
  }
}

/// One topic with its five steps.
class LearningTopicScreen extends ConsumerWidget {
  const LearningTopicScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.learningTopic,
        id: id,
        showGraph: true,
        builder: (context, t, s) {
          final practical = Learning.isPractical(t);
          final exercises = Learning.exercises(t);
          final text = Theme.of(context).textTheme;
          final entries = [for (final e in s?[EntityType.learningEntry] ?? const <Json>[]) if (e['learningTopicId'] == id) e];
          final title = t.str('title').toLowerCase();
          final linked = {for (final l in s?[EntityType.recordLink] ?? const <Json>[]) if (l['fromId'] == id) l['toId'] else if (l['toId'] == id) l['fromId']};
          final sessions = [for (final x in s?[EntityType.studySession] ?? const <Json>[]) if (linked.contains(x.id) || x.str('notes').toLowerCase().contains(title)) x]
            ..sort((a, b) => b.str('startUtc').compareTo(a.str('startUtc')));
          final minutes = sessions.fold(0, (a, x) => a + x.integer('durationMinutes'));
          return [
            ReferenceChips(t, const {'skillId': EntityType.skill, 'roadmapId': EntityType.learningRoadmap, 'projectId': EntityType.project}, leading: [Pill(areaLabel(t.str('area')), icon: Icons.school_outlined)]),
            const SizedBox(height: Spacing.md),
            AppCard(
              accent: practical ? AppColors.success : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(practical ? 'You can use and explain this' : 'Practical understanding is still open', style: text.titleSmall),
                const SizedBox(height: 2),
                Text(practical ? 'You did an exercise and explained it in your own words.' : 'It counts once you did an exercise and explained the topic in your own words.', style: text.bodySmall),
                const SizedBox(height: Spacing.sm),
                _StageBar(t),
              ]),
            ),
            for (final stage in LearningStage.values)
              _Stage(
                topic: t,
                stage: stage,
                children: switch (stage) {
                  LearningStage.understand => [
                      TextSection('Concept', t.strOrNull('concept'), emptyHint: 'What is it, and which problem does it solve?'),
                      TextSection('How it works inside', t.strOrNull('howItWorks'), emptyHint: 'What happens step by step?'),
                    ],
                  LearningStage.visualize => [
                      const SizedBox(height: Spacing.sm),
                      if (t.strOrNull('architecture') == null) Text('Write the parts as "a -> b: label" to get a drawing.', style: text.bodySmall) else DiagramView(t.str('architecture')),
                    ],
                  LearningStage.implement => [
                      TextSection('Practical examples', t.strOrNull('examples')),
                      const SectionHeader('Hands-on exercises'),
                      if (exercises.isEmpty) Text('Add something you can build, break or measure.', style: text.bodySmall),
                      for (final (i, e) in exercises.indexed)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: e.done,
                          title: Text(e.text),
                          onChanged: (v) => _tick(ref, t, exercises, i, v == true),
                        ),
                    ],
                  LearningStage.explain => [TextSection('In my own words', t.strOrNull('ownExplanation'), emptyHint: 'Explain it as if to a colleague who never heard of it.')],
                  LearningStage.revise => [
                      const SizedBox(height: Spacing.sm),
                      if (t['assessmentScore'] != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Spacing.sm),
                          child: Text('Last assessment: ${t['assessmentScore']}%${t.date('assessedOn') == null ? '' : ' on ${DateFmt.date(t.date('assessedOn')!)}'}'),
                        ),
                      RevisionCard(EntityType.learningTopic, t),
                    ],
                },
              ),
            TextSection('Notes', t.strOrNull('notes')),
            SectionHeader('What I learned', action: 'Add', onAction: () => openEditor(context, EntityType.learningEntry, initial: {'learningTopicId': id, 'skillId': ?t['skillId'], 'projectId': ?t['projectId']})),
            if (entries.isEmpty) Text('Write down single insights while you work on the topic.', style: text.bodySmall),
            for (final e in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(leading: const Icon(Icons.lightbulb_outline_rounded), title: e.str('topic'), subtitle: DateFmt.date(e.date('learnedOn')!), onTap: () => openRecord(context, EntityType.learningEntry, e)),
              ),
            SectionHeader('Study time', action: 'Log', onAction: () => openEditor(context, EntityType.studySession, initial: {'skillId': ?t['skillId'], 'roadmapId': ?t['roadmapId'], 'notes': t.str('title')})),
            Text(sessions.isEmpty ? 'Sessions count when they are linked to this topic or name it in their notes.' : '${DateFmt.duration(minutes)} in ${sessions.length} session${sessions.length == 1 ? '' : 's'}', style: text.bodySmall),
            for (final x in sessions.take(5))
              ListTile(contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.timer_outlined), title: Text(recordTitle(EntityType.studySession, x)), onTap: () => openEditor(context, EntityType.studySession, id: x.id)),
            RecordLinksSection(type: EntityType.learningTopic, id: id),
          ];
        },
      );

  Future<void> _tick(WidgetRef ref, Json t, List<Exercise> all, int index, bool done) => ref.read(localStoreProvider).save(EntityType.learningTopic, {
        ...t,
        'exercises': Learning.writeExercises([for (final (i, e) in all.indexed) i == index ? (text: e.text, done: done) : e]),
        // The first finished exercise completes the step.
        if (done) 'implementedOn': t['implementedOn'] ?? AppTime.isoDate(AppTime.today()),
      });
}

class _Stage extends ConsumerWidget {
  const _Stage({required this.topic, required this.stage, required this.children});

  final Json topic;
  final LearningStage stage;
  final List<Widget> children;

  /// What is missing before the step can be marked as done, so that a tick means something.
  String? get _missing => switch (stage) {
        LearningStage.explain when topic.str('ownExplanation').trim().isEmpty => 'Write your explanation first',
        LearningStage.visualize when topic.str('architecture').trim().isEmpty => 'Draw the architecture first',
        LearningStage.implement when !Learning.exercises(topic).any((e) => e.done) && topic.str('examples').trim().isEmpty => 'Do an exercise or write down an example first',
        _ => null,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = topic.date(stage.field);
    final c = context.accentOf(AppModule.career);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.md),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(on == null ? Icons.radio_button_unchecked_rounded : Icons.check_circle_rounded, color: on == null ? context.mutedText : c),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${stage.index + 1}. ${stage.label}', style: text.titleMedium),
                Text(on == null ? stage.hint : 'Done on ${DateFmt.date(on)}', style: text.bodySmall),
              ]),
            ),
            if (stage != LearningStage.revise) TextButton(onPressed: () => _toggle(context, ref, on != null), child: Text(on == null ? 'Mark as done' : 'Undo')),
          ]),
          ...children,
        ]),
      ),
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool done) async {
    if (!done && _missing != null) {
      showSnack(context, _missing!);
      await openEditor(context, EntityType.learningTopic, id: topic.id);
      return;
    }
    await ref.read(localStoreProvider).save(EntityType.learningTopic, {...topic, stage.field: done ? null : AppTime.isoDate(AppTime.today())});
  }
}
