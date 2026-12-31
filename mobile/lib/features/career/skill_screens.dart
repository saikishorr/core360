import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/knowledge_graph.dart';
import '../../core/domain/learning.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../common/record_sections.dart';
import '../life/timeline_screen.dart';
import '../search/search_screen.dart';

final skillRoutes = <RouteBase>[
  GoRoute(path: '/career/skill-matrix', builder: (_, _) => const SkillMatrixScreen()),
  GoRoute(path: '/career/skills/:id', builder: (_, s) => SkillScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/job-analysis', builder: (_, _) => const JobAnalysisScreen()),
  GoRoute(path: '/career/timeline', builder: (_, _) => const TimelineScreen(career: true)),
];

String skillCategoryLabel(String c) => switch (c) { 'devOps' => 'DevOps', 'dataStructuresAlgorithms' => 'Data structures & algorithms', _ => c.humanized };

/// Five segments: filled up to the current level, light up to the target.
class LevelBar extends StatelessWidget {
  const LevelBar(this.level, this.target, {super.key});

  final int level;
  final int target;

  @override
  Widget build(BuildContext context) {
    final c = context.accentOf(AppModule.career);
    return Semantics(
      label: 'Level $level of 5, target $target',
      child: Row(children: [
        for (var i = 1; i <= 5; i++)
          Expanded(
            child: Container(
              height: 8,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: i <= level ? c : i <= target ? c.withValues(alpha: 0.3) : context.borderColor),
            ),
          ),
      ]),
    );
  }
}

/// All skills against their targets, with the ones that need attention first.
class SkillMatrixScreen extends ConsumerWidget {
  const SkillMatrixScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Skill matrix'), actions: [IconButton(tooltip: 'Check a job description', icon: const Icon(Icons.fact_check_outlined), onPressed: () => context.push('/career/job-analysis'))]),
        floatingActionButton: FloatingActionButton(tooltip: 'Add skill', backgroundColor: context.accentOf(AppModule.career), foregroundColor: context.onAccent, onPressed: () => openEditor(context, EntityType.skill), child: const Icon(Icons.add_rounded)),
        body: AsyncBody(value: ref.watch(snapshotProvider), builder: (s) => _body(context, s)),
      );

  Widget _body(BuildContext context, DataSnapshot s) {
    final rows = SkillMatrix.rows(s, AppTime.today());
    if (rows.isEmpty) {
      return EmptyState(
        icon: Icons.grid_view_rounded,
        title: 'No skills yet',
        message: 'Add your skills with a current and a target level. The matrix then shows what to work on next and why.',
        actionLabel: 'Add skill',
        onAction: () => openEditor(context, EntityType.skill),
      );
    }
    final text = Theme.of(context).textTheme;
    final next = rows.where((r) => r.gap > 0).take(3).toList();
    final byCategory = <String, List<SkillRow>>{};
    for (final r in rows) {
      (byCategory[r.skill.str('category')] ??= []).add(r);
    }
    final reached = rows.where((r) => r.gap == 0).length;
    return ListView(padding: pagePadding(context), children: [
      Text('$reached of ${rows.length} skills are at their target.', style: text.bodySmall),
      if (next.isNotEmpty) ...[
        const SectionHeader('Next to improve'),
        for (final r in next)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AppCard(
              onTap: () => context.push('/career/skills/${r.skill.id}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(r.skill.str('name'), style: text.titleSmall),
                Text(r.reasons.join(' · '), style: text.bodySmall),
                const SizedBox(height: Spacing.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => openEditor(context, EntityType.learningTopic, initial: {'skillId': r.skill.id}),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Plan a hands-on topic'),
                  ),
                ),
              ]),
            ),
          ),
      ],
      for (final e in byCategory.entries) ...[
        SectionHeader(skillCategoryLabel(e.key)),
        for (final r in e.value)
          InkWell(
            onTap: () => context.push('/career/skills/${r.skill.id}'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    flex: 3,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.skill.str('name'), maxLines: 2, overflow: TextOverflow.ellipsis),
                      if (r.practicalTopics > 0) Text('${r.practicalTopics} topic${r.practicalTopics == 1 ? '' : 's'} practised', style: text.bodySmall),
                    ]),
                  ),
                  const SizedBox(width: Spacing.sm),
                  Expanded(flex: 4, child: LevelBar(r.skill.integer('proficiency'), r.skill.integer('targetProficiency'))),
                  SizedBox(width: 40, child: Text('${r.skill.integer('proficiency')}/${r.skill.integer('targetProficiency')}', textAlign: TextAlign.end)),
                ]),
              ),
            ),
          ),
      ],
      const SizedBox(height: Spacing.md),
      Text('Filled: your current level. Light: up to your target. The order follows the distance to the target, then demand in your open applications, then time without practice.', style: text.bodySmall),
      const SizedBox(height: 80),
    ]);
  }
}

/// One skill with the evidence for its level: topics, projects, study time and job demand.
class SkillScreen extends ConsumerWidget {
  const SkillScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecordScaffold(
        type: EntityType.skill,
        id: id,
        showGraph: true,
        builder: (context, k, s) {
          final text = Theme.of(context).textTheme;
          final row = s == null ? null : SkillMatrix.rows(s, AppTime.today()).where((r) => r.skill.id == id).firstOrNull;
          final name = k.str('name');
          final topics = [for (final t in s?[EntityType.learningTopic] ?? const <Json>[]) if (t['skillId'] == id) t];
          final projects = [for (final p in s?[EntityType.project] ?? const <Json>[]) if (mentionsTerm(p.str('techStack'), name)) p];
          final jobs = [for (final a in s?[EntityType.jobApplication] ?? const <Json>[]) if (mentionsTerm('${a.str('requiredSkills')} ${a.str('jobDescription')}', name)) a];
          final certificates = [for (final c in s?[EntityType.certification] ?? const <Json>[]) if (c['skillId'] == id) c];
          final sessions = [for (final x in s?[EntityType.studySession] ?? const <Json>[]) if (x['skillId'] == id) x];
          final resources = [for (final r in k.str('resources').split('\n')) if (r.trim().isNotEmpty) r.trim()];
          Widget list(EntityType type, Json r, {String? subtitle}) => Padding(padding: const EdgeInsets.only(bottom: 6), child: RecordTile(title: recordTitle(type, r), subtitle: subtitle, onTap: () => openRecord(context, type, r)));
          return [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Level ${k.integer('proficiency')} of 5 · target ${k.integer('targetProficiency')}', style: text.titleSmall),
                const SizedBox(height: Spacing.sm),
                LevelBar(k.integer('proficiency'), k.integer('targetProficiency')),
                const SizedBox(height: Spacing.sm),
                Text(row == null || row.reasons.isEmpty ? 'At your target.' : '${row.reasons.join(' · ').capitalized}.', style: text.bodySmall),
                const SizedBox(height: Spacing.sm),
                Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
                  OutlinedButton(onPressed: () => _practised(context, ref, k), child: const Text('Practised today')),
                  if (k.integer('proficiency') < 5) OutlinedButton(onPressed: () => _levelUp(context, ref, k, row), child: Text('Raise to level ${k.integer('proficiency') + 1}')),
                ]),
              ]),
            ),
            SectionHeader('Learning topics', action: 'Add', onAction: () => openEditor(context, EntityType.learningTopic, initial: {'skillId': id})),
            if (topics.isEmpty) Text('Plan a topic with a hands-on exercise to have proof for this skill.', style: text.bodySmall),
            for (final t in topics) list(EntityType.learningTopic, t, subtitle: Learning.isPractical(t) ? 'Can use and explain' : 'Next: ${Learning.next(t)?.label.toLowerCase() ?? 'revise'}'),
            if (projects.isNotEmpty) const SectionHeader('Used in projects'),
            for (final p in projects) list(EntityType.project, p, subtitle: p.str('status').humanized),
            if (certificates.isNotEmpty) const SectionHeader('Certificates'),
            for (final c in certificates) list(EntityType.certification, c, subtitle: c.str('issuingOrganization')),
            if (jobs.isNotEmpty) const SectionHeader('Asked for in applications'),
            for (final a in jobs) list(EntityType.jobApplication, a, subtitle: a.str('stage').humanized),
            const SectionHeader('Study time'),
            Text(sessions.isEmpty ? 'No study session is linked to this skill.' : '${DateFmt.duration(sessions.fold(0, (a, x) => a + x.integer('durationMinutes')))} in ${sessions.length} session${sessions.length == 1 ? '' : 's'}', style: text.bodySmall),
            if (resources.isNotEmpty) const SectionHeader('Resources'),
            for (final r in resources) r.startsWith(RegExp('https?://')) ? LinkRow(r) : Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(r)),
            TextSection('Notes', k.strOrNull('notes')),
            RecordLinksSection(type: EntityType.skill, id: id),
          ];
        },
      );

  Future<void> _practised(BuildContext context, WidgetRef ref, Json k) async {
    await ref.read(localStoreProvider).save(EntityType.skill, {...k, 'lastPracticedOn': AppTime.isoDate(AppTime.today())});
    if (context.mounted) showSnack(context, 'Saved');
  }

  Future<void> _levelUp(BuildContext context, WidgetRef ref, Json k, SkillRow? row) async {
    final next = k.integer('proficiency') + 1;
    final proof = row?.practicalTopics ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Raise ${k.str('name')} to level $next?'),
        content: Text(proof == 0 ? 'No topic of this skill is practised and explained yet. Raise the level only if you can show it in another way.' : '$proof topic${proof == 1 ? ' is' : 's are'} practised and explained.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Raise')),
        ],
      ),
    );
    if (ok == true) await ref.read(localStoreProvider).save(EntityType.skill, {...k, 'proficiency': next, 'lastPracticedOn': AppTime.isoDate(AppTime.today())});
  }
}

/// Compares a job description with the user's skills. Works on the phone; the text is not sent anywhere.
class JobMatchCard extends ConsumerWidget {
  const JobMatchCard(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skills = ref.watch(snapshotProvider).value?[EntityType.skill];
    if (skills == null) return const SizedBox.shrink();
    final m = analyseJob(text, skills);
    final style = Theme.of(context).textTheme;
    if (m.coveragePercent == null) return Text('No known technology was found in this text.', style: style.bodySmall);
    Widget group(String title, String hint, List<String> names, {IconData? icon, Color? color, void Function(String)? onTap}) => names.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: Spacing.md),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$title · ${names.length}', style: style.titleSmall),
              Text(hint, style: style.bodySmall),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final n in names)
                  if (onTap == null) Pill(n, icon: icon, color: color) else ActionChip(avatar: Icon(icon, size: 16), label: Text(n), tooltip: 'Add $n to your skills', onPressed: () => onTap(n)),
              ]),
            ]),
          );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('You cover ${m.coveragePercent}% of the named technologies', style: style.titleSmall),
        const SizedBox(height: Spacing.sm),
        ProgressLine(value: m.coveragePercent! / 100, color: context.accentOf(AppModule.career), label: 'Covered technologies'),
        if (m.experience != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text('Experience asked for: ${m.experience}', style: style.bodySmall)),
        group('Strong', 'Level 3 or higher in your skills', m.strong, icon: Icons.check_rounded, color: AppColors.success),
        group('To refresh', 'In your skills, below level 3', m.weak, icon: Icons.trending_up_rounded, color: AppColors.warning),
        group('Missing', 'Not in your skills. Tap to add one.', m.missing, icon: Icons.add_rounded, onTap: (n) => _addSkill(context, ref, n)),
        const SizedBox(height: Spacing.md),
        Text('Found by comparing words on your phone. It does not judge how important each point is.', style: style.bodySmall),
      ]),
    );
  }

  Future<void> _addSkill(BuildContext context, WidgetRef ref, String name) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Add $name to your skills?'),
        content: const Text('It starts at level 0 with target 3, so it shows up as a gap. You can also plan a learning topic for it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, 'topic'), child: const Text('Add and plan a topic')),
          FilledButton(onPressed: () => Navigator.pop(c, 'skill'), child: const Text('Add')),
        ],
      ),
    );
    if (choice == null) return;
    final skill = await ref.read(localStoreProvider).save(EntityType.skill, {'name': name, 'category': 'other', 'proficiency': 0, 'targetProficiency': 3});
    if (choice == 'topic' && context.mounted) await openEditor(context, EntityType.learningTopic, initial: {'title': name, 'skillId': skill.id});
  }
}

/// Paste a job description to see the match before applying.
class JobAnalysisScreen extends ConsumerStatefulWidget {
  const JobAnalysisScreen({super.key});

  @override
  ConsumerState<JobAnalysisScreen> createState() => _JobAnalysisScreenState();
}

class _JobAnalysisScreenState extends ConsumerState<JobAnalysisScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _saveAsApplication() async {
    if ((ref.read(snapshotProvider).value?[EntityType.company] ?? const []).isEmpty) {
      showSnack(context, 'Add the company first');
      if (await openEditor(context, EntityType.company) != true || !mounted) return;
    }
    await openEditor(context, EntityType.jobApplication, initial: {'jobDescription': _input.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final text = _input.text.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Check a job description')),
      body: ListView(padding: pagePadding(context), children: [
        TextField(
          controller: _input,
          minLines: 6,
          maxLines: 14,
          maxLength: 20000,
          decoration: const InputDecoration(labelText: 'Job description', hintText: 'Paste the text of the job offer', alignLabelWithHint: true, counterText: ''),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Spacing.md),
        if (text.isEmpty) Text('The text stays on your phone. It is compared with your skill list.', style: Theme.of(context).textTheme.bodySmall) else JobMatchCard(text),
        if (text.isNotEmpty) ...[
          const SizedBox(height: Spacing.md),
          FilledButton.icon(onPressed: _saveAsApplication, icon: const Icon(Icons.send_outlined, size: 18), label: const Text('Save as application')),
        ],
        const SizedBox(height: 40),
      ]),
    );
  }
}
