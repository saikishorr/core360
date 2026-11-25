import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/revision.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../documents/documents_screen.dart';
import '../forms/entity_forms.dart';
import '../life/life_screens.dart';
import '../shell/app_shell.dart';

final careerRoutes = <RouteBase>[
  GoRoute(path: '/career/applications', builder: (_, _) => const ApplicationsScreen()),
  GoRoute(path: '/career/applications/:id', builder: (_, s) => ApplicationDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/interviews', builder: (_, _) => const InterviewsScreen()),
  GoRoute(path: '/career/skills', builder: (_, _) => const SkillsScreen()),
  GoRoute(path: '/career/roadmaps', builder: (_, _) => const RoadmapsScreen()),
  GoRoute(path: '/career/roadmaps/:id', builder: (_, s) => RoadmapDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/projects', builder: (_, _) => const ProjectsScreen()),
  GoRoute(path: '/career/projects/:id', builder: (_, s) => ProjectDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/career/journal', builder: (_, _) => const WorkJournalScreen()),
  GoRoute(path: '/career/employment', builder: (_, _) => const EmploymentScreen()),
  GoRoute(path: '/career/certifications', builder: (_, _) => const CertificationsScreen()),
  GoRoute(path: '/career/companies', builder: (_, _) => const CompaniesScreen()),
  GoRoute(path: '/career/study', builder: (_, _) => const StudySessionsScreen()),
  GoRoute(path: '/career/documents', builder: (_, _) => const DocumentsScreen()),
];

String stageLabel(String? s) => switch (s) {
      'interviewScheduled' => 'Interview scheduled',
      'interviewCompleted' => 'Interview done',
      'offerReceived' => 'Offer',
      _ => (s ?? '').humanized,
    };

Color stageColor(String? s) => switch (s) {
      'accepted' || 'offerReceived' => AppColors.success,
      'rejected' => AppColors.danger,
      'withdrawn' => AppColors.mutedLight,
      'interviewScheduled' || 'interviewCompleted' => AppColors.careerPurple,
      'shortlisted' => AppColors.info,
      _ => AppColors.lifeBlue,
    };

class CareerHubScreen extends ConsumerWidget {
  const CareerHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final c = context.accentOf(AppModule.career);
    final apps = s?[EntityType.jobApplication] ?? [];
    final applied = apps.where((a) => a['stage'] != 'saved').length;
    final interviewed = s?[EntityType.applicationStageChange].where((x) => x['toStage'] == 'interviewScheduled').map((x) => x['jobApplicationId']).toSet().length ?? 0;
    final offers = apps.where((a) => a['stage'] == 'offerReceived' || a['stage'] == 'accepted').length;
    final current = s?[EntityType.employment].where((e) => e.flag('isCurrent')).firstOrNull;
    final gaps = (s?[EntityType.skill] ?? []).where((k) => k.integer('targetProficiency') > k.integer('proficiency')).length;
    final nowUtc = AppTime.nowUtc();
    final nextInterview = (s?[EntityType.interview] ?? []).where((i) => i['outcome'] == 'pending' && i.utc('scheduledAtUtc')!.isAfter(nowUtc)).toList()
      ..sort((a, b) => a.str('scheduledAtUtc').compareTo(b.str('scheduledAtUtc')));

    final tiles = [
      ('Applications', Icons.send_outlined, '/career/applications', '${apps.length} tracked'),
      ('Interviews', Icons.record_voice_over_outlined, '/career/interviews', nextInterview.isEmpty ? 'None upcoming' : 'Next ${DateFmt.relative(nextInterview.first.utc('scheduledAtUtc')!)}'),
      ('Skills', Icons.psychology_outlined, '/career/skills', '$gaps skill gap(s)'),
      ('Learning roadmaps', Icons.route_outlined, '/career/roadmaps', '${s?[EntityType.learningRoadmap].length ?? 0} roadmaps'),
      ('Study sessions', Icons.timer_outlined, '/career/study', 'Log learning time'),
      ('Revision', Icons.style_outlined, '/career/revision', s == null ? 'Decks, exams, PYQs' : '${Revision.dueCount(s, AppTime.today())} due today'),
      ('Projects', Icons.code_rounded, '/career/projects', '${s?[EntityType.project].where((p) => p['status'] == 'active').length ?? 0} active'),
      ('Work journal', Icons.edit_note_rounded, '/career/journal', 'Achievements & reviews'),
      ('Employment & salary', Icons.badge_outlined, '/career/employment', current == null ? 'Add your job' : current.str('role')),
      ('Certifications', Icons.workspace_premium_outlined, '/career/certifications', '${s?[EntityType.certification].length ?? 0} recorded'),
      ('Companies', Icons.apartment_outlined, '/career/companies', '${s?[EntityType.company].length ?? 0} companies'),
      ('Documents', Icons.folder_outlined, '/career/documents', 'Resumes, letters, certificates'),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('CareerOS'), actions: const [TopActions()]),
      body: ListView(padding: Spacing.page, children: [
        ModuleHeader(module: AppModule.career, title: current == null ? 'Grow your career' : current.str('role'), subtitle: current?.str('companyName') ?? 'Applications, skills, projects and achievements'),
        const SizedBox(height: Spacing.lg),
        StatGrid(children: [
          StatTile(label: 'Applied', value: '$applied', icon: Icons.send_outlined, color: c),
          StatTile(label: 'Interview rate', value: applied == 0 ? '—' : '${(interviewed / applied * 100).round()}%', icon: Icons.record_voice_over_outlined, color: c, caption: '$interviewed reached interviews'),
          StatTile(label: 'Offers', value: '$offers', icon: Icons.celebration_outlined, color: AppColors.success, caption: applied == 0 ? null : 'Offer rate ${(offers / applied * 100).round()}%'),
          StatTile(label: 'Skill gaps', value: '$gaps', icon: Icons.psychology_outlined, color: AppColors.warning),
        ]),
        const SizedBox(height: Spacing.lg),
        StatGrid(children: [for (final t in tiles) HubTile(icon: t.$2, label: t.$1, caption: t.$4, color: c, onTap: () => context.push(t.$3))]),
        const SizedBox(height: 24),
      ]),
    );
  }
}

// ----------------------------------------------------------------------------------------------- applications

class ApplicationsScreen extends ConsumerStatefulWidget {
  const ApplicationsScreen({super.key});

  @override
  ConsumerState<ApplicationsScreen> createState() => _ApplicationsScreenState();
}

class _ApplicationsScreenState extends ConsumerState<ApplicationsScreen> {
  bool _kanban = true;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(snapshotProvider).value;
    final companies = s?.index(EntityType.company) ?? {};
    final apps = [...?s?[EntityType.jobApplication]];
    Widget card(Json a) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.str('jobTitle'), style: Theme.of(context).textTheme.titleSmall),
          Text(companies[a['companyId']]?.str('name') ?? '', style: Theme.of(context).textTheme.bodySmall),
          if (a.utc('followUpAtUtc') != null) Text('Follow up ${DateFmt.relative(a.utc('followUpAtUtc')!)}', style: Theme.of(context).textTheme.bodySmall),
        ]);

    return Scaffold(
      appBar: AppBar(title: const Text('Applications'), actions: [
        IconButton(tooltip: _kanban ? 'List view' : 'Kanban view', icon: Icon(_kanban ? Icons.view_list_rounded : Icons.view_kanban_outlined), onPressed: () => setState(() => _kanban = !_kanban)),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add application',
        backgroundColor: context.accentOf(AppModule.career),
        foregroundColor: Colors.white,
        onPressed: () => companies.isEmpty ? _needCompany(context) : openEditor(context, EntityType.jobApplication),
        child: const Icon(Icons.add),
      ),
      body: apps.isEmpty
          ? EmptyState(icon: Icons.send_outlined, title: 'No applications yet', message: 'Track every role from saved to offer.', actionLabel: 'Add application', onAction: () => companies.isEmpty ? _needCompany(context) : openEditor(context, EntityType.jobApplication))
          : _kanban
              ? KanbanBoard(
                  columns: [for (final st in applicationStages) KanbanColumn(st, stageLabel(st), apps.where((a) => a['stage'] == st).toList())],
                  cardBuilder: card,
                  accentFor: (a) => stageColor(a['stage'] as String?),
                  onTap: (a) => context.push('/career/applications/${a.id}'),
                  onMove: (a, stage) => ref.read(localStoreProvider).save(EntityType.jobApplication, {...a, 'stage': stage, if (stage != 'saved' && a['appliedOn'] == null) 'appliedOn': AppTime.isoDate(AppTime.today())}),
                )
              : ListView(padding: Spacing.page, children: [
                  for (final a in apps..sort((x, y) => y.str('updatedAtUtc').compareTo(x.str('updatedAtUtc'))))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: RecordTile(
                        accent: stageColor(a['stage'] as String?),
                        title: a.str('jobTitle'),
                        subtitle: [companies[a['companyId']]?.str('name') ?? '', if (a.strOrNull('location') != null) a.str('location'), if (a.date('appliedOn') != null) 'Applied ${DateFmt.shortDate(a.date('appliedOn')!)}'].join(' · '),
                        trailing: Pill(stageLabel(a['stage'] as String?), color: stageColor(a['stage'] as String?)),
                        onTap: () => context.push('/career/applications/${a.id}'),
                      ),
                    ),
                  const SizedBox(height: 80),
                ]),
    );
  }

  Future<void> _needCompany(BuildContext context) async {
    showSnack(context, 'Add the company first');
    await openEditor(context, EntityType.company);
  }
}

class ApplicationDetailScreen extends ConsumerWidget {
  const ApplicationDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(entityProvider((EntityType.jobApplication, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Application'), actions: [IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.jobApplication, id: id))]),
      body: AsyncBody(
        value: app,
        builder: (a) {
          if (a == null) return const EmptyState(icon: Icons.delete_outline, title: 'This application was deleted');
          final company = s?.byId(EntityType.company, a['companyId'] as String?);
          final interviews = (s?[EntityType.interview].where((i) => i['jobApplicationId'] == id).toList() ?? [])..sort((x, y) => x.str('scheduledAtUtc').compareTo(y.str('scheduledAtUtc')));
          final history = (s?[EntityType.applicationStageChange].where((x) => x['jobApplicationId'] == id).toList() ?? [])..sort((x, y) => x.str('changedAtUtc').compareTo(y.str('changedAtUtc')));
          final prep = s?[EntityType.taskItem].where((t) => t['jobApplicationId'] == id).toList() ?? [];
          return ListView(padding: Spacing.page, children: [
            Text(a.str('jobTitle'), style: Theme.of(context).textTheme.headlineSmall),
            Text([company?.str('name') ?? '', if (a.strOrNull('location') != null) a.str('location'), if (a.strOrNull('workMode') != null) a.str('workMode').humanized].join(' · ')),
            const SizedBox(height: Spacing.md),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(stageLabel(a['stage'] as String?), color: stageColor(a['stage'] as String?)),
              if (a['expectedSalaryMinor'] != null) Pill('Expected ${MoneyFmt.format(a.integer('expectedSalaryMinor'), compact: true)}', icon: Icons.currency_rupee),
              if (a.date('appliedOn') != null) Pill('Applied ${DateFmt.date(a.date('appliedOn')!)}', icon: Icons.send),
            ]),
            const SizedBox(height: Spacing.md),
            DropdownButtonFormField<String>(
              initialValue: a['stage'] as String?,
              decoration: const InputDecoration(labelText: 'Move to stage'),
              items: [for (final st in applicationStages) DropdownMenuItem(value: st, child: Text(stageLabel(st)))],
              onChanged: (v) => ref.read(localStoreProvider).save(EntityType.jobApplication, {...a, 'stage': v}),
            ),
            if (a.strOrNull('requiredSkills') != null) ...[const SectionHeader('Required skills'), Text(a.str('requiredSkills'))],
            if (a.strOrNull('recruiterName') != null || a.strOrNull('recruiterEmail') != null) ...[
              const SectionHeader('Recruiter'),
              Text([a.strOrNull('recruiterName'), a.strOrNull('recruiterEmail'), a.strOrNull('recruiterPhone')].whereType<String>().join(' · ')),
            ],
            SectionHeader('Interviews', action: 'Add', onAction: () => openEditor(context, EntityType.interview, initial: {'jobApplicationId': id})),
            for (final i in interviews)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  title: i.str('roundName'),
                  subtitle: '${DateFmt.relative(i.utc('scheduledAtUtc')!)} · ${i.str('roundType').humanized} · ${i.str('mode')}',
                  trailing: Pill(i.str('outcome').humanized, color: i['outcome'] == 'passed' ? AppColors.success : i['outcome'] == 'failed' ? AppColors.danger : null),
                  onTap: () => openEditor(context, EntityType.interview, id: i.id),
                ),
              ),
            SectionHeader('Preparation tasks', action: 'Add', onAction: () => openEditor(context, EntityType.taskItem, initial: {'jobApplicationId': id, 'kind': 'interviewPrep', 'priority': 'high', 'category': 'Career'})),
            for (final t in prep) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
            if (history.isNotEmpty) ...[
              const SectionHeader('Stage history'),
              for (final h in history)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.timeline, size: 18), title: Text(stageLabel(h['toStage'] as String?)), subtitle: Text(DateFmt.dateTime(AppTime.local(h.utc('changedAtUtc')!)))),
            ],
            AttachmentsSection(entityType: 'JobApplication', entityId: id, category: 'resume'),
            if (a.strOrNull('jobDescription') != null) ...[const SectionHeader('Job description'), Text(a.str('jobDescription'))],
            if (a.strOrNull('notes') != null) ...[const SectionHeader('Notes'), Text(a.str('notes'))],
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}

class InterviewsScreen extends ConsumerWidget {
  const InterviewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apps = ref.watch(snapshotProvider).value?.index(EntityType.jobApplication) ?? {};
    final now = AppTime.nowUtc();
    return EntityListScreen(
      type: EntityType.interview,
      title: 'Interviews',
      emptyIcon: Icons.record_voice_over_outlined,
      emptyMessage: 'Scheduling an interview automatically creates a preparation task and reminder.',
      filters: [ListFilter('Upcoming', (i) => i['outcome'] == 'pending' && i.utc('scheduledAtUtc')!.isAfter(now)), ListFilter('Past', (i) => !i.utc('scheduledAtUtc')!.isAfter(now) || i['outcome'] != 'pending')],
      sort: (a, b) => a.str('scheduledAtUtc').compareTo(b.str('scheduledAtUtc')),
      tileBuilder: (context, i) => RecordTile(
        accent: context.accentOf(AppModule.career),
        title: '${i.str('roundName')} · ${apps[i['jobApplicationId']]?.str('jobTitle') ?? ''}',
        subtitle: '${DateFmt.relative(i.utc('scheduledAtUtc')!)} · ${i.str('roundType').humanized} · ${DateFmt.duration(i.integer('durationMinutes', 60))}',
        trailing: Pill(i.str('outcome').humanized),
        onTap: () => openEditor(context, EntityType.interview, id: i.id),
      ),
    );
  }
}

// ----------------------------------------------------------------------------------------------- skills & learning

class SkillsScreen extends StatelessWidget {
  const SkillsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.skill,
        title: 'Skills',
        emptyIcon: Icons.psychology_outlined,
        emptyMessage: 'Rate your current and target level to see skill gaps.',
        filters: [
          const ListFilter('All', _all),
          ListFilter('Gaps', (k) => k.integer('targetProficiency') > k.integer('proficiency')),
          for (final c in const ['programmingLanguage', 'framework', 'database', 'cloud', 'devOps', 'systemDesign', 'dataStructuresAlgorithms', 'communication'])
            ListFilter(c == 'devOps' ? 'DevOps' : c == 'dataStructuresAlgorithms' ? 'DSA' : c.humanized, (k) => k['category'] == c),
        ],
        sort: (a, b) => (b.integer('targetProficiency') - b.integer('proficiency')).compareTo(a.integer('targetProficiency') - a.integer('proficiency')),
        tileBuilder: (context, k) {
          final p = k.integer('proficiency');
          final t = k.integer('targetProficiency');
          return AppCard(
            onTap: () => openEditor(context, EntityType.skill, id: k.id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(k.str('name'), style: Theme.of(context).textTheme.titleSmall)),
                if (t > p) Pill('Gap ${t - p}', color: AppColors.warning),
              ]),
              const SizedBox(height: Spacing.sm),
              Row(children: [
                for (var i = 1; i <= 5; i++)
                  Expanded(
                    child: Container(
                      height: 8,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: i <= p ? context.accentOf(AppModule.career) : i <= t ? context.accentOf(AppModule.career).withValues(alpha: 0.25) : context.borderColor,
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 4),
              Text('${k.str('category').humanized} · level $p of 5 · target $t', style: Theme.of(context).textTheme.bodySmall),
            ]),
          );
        },
      );
}

bool _all(Json _) => true;

class RoadmapsScreen extends ConsumerWidget {
  const RoadmapsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(entityListProvider(EntityType.roadmapTopic)).value ?? [];
    return EntityListScreen(
      type: EntityType.learningRoadmap,
      title: 'Learning roadmaps',
      emptyIcon: Icons.route_outlined,
      emptyMessage: 'Plan technologies, exams and certifications as topics with hours and deadlines.',
      tileBuilder: (context, r) {
        final mine = topics.where((t) => t['roadmapId'] == r.id).toList();
        final total = mine.fold<num>(0, (s, t) => s + ((t['estimatedHours'] as num?) ?? 0));
        final done = mine.where((t) => t['status'] == 'completed').fold<num>(0, (s, t) => s + ((t['estimatedHours'] as num?) ?? 0));
        return AppCard(
          accent: context.accentOf(AppModule.career),
          onTap: () => context.push('/career/roadmaps/${r.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.str('title'), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            ProgressLine(value: total == 0 ? 0 : done / total, color: context.accentOf(AppModule.career), label: 'Roadmap progress'),
            const SizedBox(height: 4),
            Text('${mine.length} topics · ${done.toStringAsFixed(0)}/${total.toStringAsFixed(0)} h${r.date('targetDate') == null ? '' : ' · target ${DateFmt.date(r.date('targetDate')!)}'}', style: Theme.of(context).textTheme.bodySmall),
          ]),
        );
      },
    );
  }
}

class RoadmapDetailScreen extends ConsumerWidget {
  const RoadmapDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roadmap = ref.watch(entityProvider((EntityType.learningRoadmap, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Roadmap'), actions: [IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.learningRoadmap, id: id))]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.career),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Topic'),
        onPressed: () => openEditor(context, EntityType.roadmapTopic, initial: {'roadmapId': id}),
      ),
      body: AsyncBody(
        value: roadmap,
        builder: (r) {
          if (r == null) return const EmptyState(icon: Icons.delete_outline, title: 'This roadmap was deleted');
          final topics = (s?[EntityType.roadmapTopic].where((t) => t['roadmapId'] == id).toList() ?? [])..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
          final sessions = s?[EntityType.studySession].where((x) => x['roadmapId'] == id).toList() ?? [];
          final studied = sessions.fold(0, (sum, x) => sum + x.integer('durationMinutes'));
          final total = topics.fold<num>(0, (sum, t) => sum + ((t['estimatedHours'] as num?) ?? 0));
          final done = topics.where((t) => t['status'] == 'completed').fold<num>(0, (sum, t) => sum + ((t['estimatedHours'] as num?) ?? 0));
          final today = AppTime.today();
          final roots = topics.where((t) => t['parentTopicId'] == null).toList();
          return ListView(padding: Spacing.page, children: [
            Text(r.str('title'), style: Theme.of(context).textTheme.headlineSmall),
            if (r.strOrNull('description') != null) Text(r.str('description')),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Completed', value: '${total == 0 ? 0 : (done / total * 100).round()}%', icon: Icons.donut_large, color: context.accentOf(AppModule.career), caption: '${done.toStringAsFixed(0)} of ${total.toStringAsFixed(0)} h'),
              StatTile(label: 'Studied', value: DateFmt.duration(studied), icon: Icons.timer_outlined, color: context.accentOf(AppModule.career), caption: '${sessions.length} sessions'),
            ]),
            const SizedBox(height: Spacing.sm),
            OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.studySession, initial: {'roadmapId': id}), icon: const Icon(Icons.timer_outlined), label: const Text('Log study session')),
            const SectionHeader('Topics'),
            for (final t in roots) ...[
              _topic(context, ref, t, today),
              for (final sub in topics.where((x) => x['parentTopicId'] == t.id)) Padding(padding: const EdgeInsets.only(left: 24), child: _topic(context, ref, sub, today)),
            ],
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }

  Widget _topic(BuildContext context, WidgetRef ref, Json t, DateTime today) {
    final overdue = t['status'] != 'completed' && (t.date('dueDate')?.isBefore(today) ?? false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RecordTile(
        leading: Checkbox(value: t['status'] == 'completed', onChanged: (v) => ref.read(localStoreProvider).save(EntityType.roadmapTopic, {...t, 'status': v == true ? 'completed' : 'inProgress'})),
        title: t.str('title'),
        subtitle: ['${(t['estimatedHours'] as num?)?.toStringAsFixed(1) ?? 0} h', if (t.date('dueDate') != null) 'due ${DateFmt.shortDate(t.date('dueDate')!)}', if (t['assessmentScore'] != null) 'score ${t['assessmentScore']}'].join(' · '),
        trailing: overdue ? const Pill('Overdue', color: AppColors.danger) : null,
        onTap: () => openEditor(context, EntityType.roadmapTopic, id: t.id),
      ),
    );
  }
}

class StudySessionsScreen extends StatelessWidget {
  const StudySessionsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.studySession,
        title: 'Study sessions',
        emptyIcon: Icons.timer_outlined,
        sort: (a, b) => b.str('startUtc').compareTo(a.str('startUtc')),
        groupBy: (x) => DateFmt.month(AppTime.local(x.utc('startUtc')!)),
        tileBuilder: (context, x) => RecordTile(
          leading: Icon(Icons.timer_outlined, color: context.accentOf(AppModule.career)),
          title: DateFmt.duration(x.integer('durationMinutes')),
          subtitle: '${DateFmt.relative(x.utc('startUtc')!)}${x.strOrNull('notes') == null ? '' : ' · ${x.str('notes')}'}',
          onTap: () => openEditor(context, EntityType.studySession, id: x.id),
        ),
      );
}

// ----------------------------------------------------------------------------------------------- projects

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(entityListProvider(EntityType.taskItem)).value ?? [];
    return EntityListScreen(
      type: EntityType.project,
      title: 'Projects',
      emptyIcon: Icons.code_rounded,
      emptyMessage: 'Your personal software projects: features, bugs, milestones and releases.',
      filters: [ListFilter('Active', (p) => const {'active', 'planning', 'idea'}.contains(p['status'])), ListFilter('All', (p) => true)],
      tileBuilder: (context, p) {
        final mine = tasks.where((t) => t['projectId'] == p.id).toList();
        return AppCard(
          accent: context.accentOf(AppModule.career),
          onTap: () => context.push('/career/projects/${p.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(p.str('name'), style: Theme.of(context).textTheme.titleSmall)), Pill(p.str('status').humanized)]),
            if (p.strOrNull('techStack') != null) Text(p.str('techStack'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: Spacing.sm),
            ProgressLine(value: TaskCalc.progress(mine), color: context.accentOf(AppModule.career), label: 'Project progress'),
            const SizedBox(height: 4),
            Text('${mine.where(TaskCalc.isOpen).length} open · ${mine.where((t) => t['kind'] == 'bug' && TaskCalc.isOpen(t)).length} bugs', style: Theme.of(context).textTheme.bodySmall),
          ]),
        );
      },
    );
  }
}

class ProjectDetailScreen extends ConsumerWidget {
  const ProjectDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(entityProvider((EntityType.project, id)));
    final s = ref.watch(snapshotProvider).value;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(project.value?.str('name') ?? 'Project'),
          actions: [IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.project, id: id))],
          bottom: const TabBar(tabs: [Tab(text: 'Work'), Tab(text: 'Milestones'), Tab(text: 'Details')]),
        ),
        body: AsyncBody(
          value: project,
          builder: (p) {
            if (p == null) return const EmptyState(icon: Icons.delete_outline, title: 'This project was deleted');
            final tasks = (s?[EntityType.taskItem].where((t) => t['projectId'] == id).toList() ?? [])..sort(TaskCalc.compare);
            final milestones = (s?[EntityType.projectMilestone].where((m) => m['projectId'] == id).toList() ?? [])..sort((a, b) => (a['dueDate'] as String? ?? '9').compareTo(b['dueDate'] as String? ?? '9'));
            final releases = (s?[EntityType.projectRelease].where((r) => r['projectId'] == id).toList() ?? [])..sort((a, b) => b.str('releasedOn').compareTo(a.str('releasedOn')));
            return TabBarView(children: [
              ListView(padding: Spacing.page, children: [
                Wrap(spacing: 8, children: [
                  for (final k in const ['feature', 'task', 'bug'])
                    ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(k.capitalized), onPressed: () => openEditor(context, EntityType.taskItem, initial: {'projectId': id, 'kind': k, 'category': p.str('name')})),
                ]),
                const SizedBox(height: Spacing.sm),
                ProgressLine(value: TaskCalc.progress(tasks), color: context.accentOf(AppModule.career), label: 'Project progress'),
                for (final group in const [('Open', true), ('Done', false)]) ...[
                  SectionHeader(group.$1),
                  for (final t in tasks.where((t) => TaskCalc.isOpen(t) == group.$2))
                    Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
                ],
              ]),
              ListView(padding: Spacing.page, children: [
                SectionHeader('Milestones', action: 'Add', onAction: () => openEditor(context, EntityType.projectMilestone, initial: {'projectId': id})),
                for (final m in milestones)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: m.flag('isCompleted'),
                    title: Text(m.str('title')),
                    subtitle: m.date('dueDate') == null ? null : Text(DateFmt.date(m.date('dueDate')!)),
                    onChanged: (v) => ref.read(localStoreProvider).save(EntityType.projectMilestone, {...m, 'isCompleted': v == true}),
                  ),
                SectionHeader('Releases', action: 'Add', onAction: () => openEditor(context, EntityType.projectRelease, initial: {'projectId': id})),
                for (final r in releases)
                  RecordTile(title: r.str('versionName'), subtitle: '${DateFmt.date(r.date('releasedOn')!)}${r.strOrNull('notes') == null ? '' : ' · ${r.str('notes')}'}', onTap: () => openEditor(context, EntityType.projectRelease, id: r.id)),
              ]),
              ListView(padding: Spacing.page, children: [
                if (p.strOrNull('description') != null) Text(p.str('description')),
                const SizedBox(height: Spacing.md),
                for (final (label, key) in const [('Tech stack', 'techStack'), ('Repository', 'repositoryUrl'), ('Deployment', 'deploymentUrl')])
                  if (p.strOrNull(key) != null) ListTile(contentPadding: EdgeInsets.zero, title: Text(label), subtitle: SelectableText(p.str(key))),
                if (p.strOrNull('requirements') != null) ...[const SectionHeader('Features & requirements'), Text(p.str('requirements'))],
                if (p.strOrNull('developmentNotes') != null) ...[const SectionHeader('Development notes'), Text(p.str('developmentNotes'))],
              ]),
            ]);
          },
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------------------------- journal, employment, certifications

class WorkJournalScreen extends ConsumerWidget {
  const WorkJournalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EntityListScreen(
        type: EntityType.workJournalEntry,
        title: 'Work journal',
        emptyIcon: Icons.edit_note_rounded,
        emptyMessage: 'Log what you did, fixed and achieved. Summaries help with appraisals and resume updates.',
        actions: [IconButton(tooltip: 'Achievement summary', icon: const Icon(Icons.summarize_outlined), onPressed: () => _summary(context, ref))],
        filters: [
          const ListFilter('All', _all),
          for (final t in const ['achievement', 'issueResolved', 'assignment', 'learning', 'feedback', 'activity']) ListFilter(t.humanized, (e) => e['entryType'] == t),
        ],
        sort: (a, b) => b.str('date').compareTo(a.str('date')),
        groupBy: (e) => DateFmt.month(e.date('date')!),
        tileBuilder: (context, e) => RecordTile(
          leading: Icon(e['entryType'] == 'achievement' ? Icons.emoji_events_outlined : e['entryType'] == 'issueResolved' ? Icons.bug_report_outlined : Icons.notes, color: context.accentOf(AppModule.career)),
          title: e.str('title'),
          subtitle: '${DateFmt.day(e.date('date')!)} · ${e.str('entryType').humanized}${e.strOrNull('impact') == null ? '' : ' · ${e.str('impact')}'}',
          onTap: () => openEditor(context, EntityType.workJournalEntry, id: e.id),
        ),
      );

  /// Monthly / quarterly / annual achievement summary for performance reviews.
  Future<void> _summary(BuildContext context, WidgetRef ref) async {
    final entries = await ref.read(localStoreProvider).all(EntityType.workJournalEntry);
    if (!context.mounted) return;
    var period = 'quarter';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final today = AppTime.today();
        final from = switch (period) {
          'month' => DateTime(today.year, today.month),
          'quarter' => DateTime(today.year, ((today.month - 1) ~/ 3) * 3 + 1),
          _ => DateTime(today.year),
        };
        final inRange = entries.where((e) => !e.date('date')!.isBefore(from)).toList();
        final byType = <String, List<Json>>{};
        for (final e in inRange) {
          (byType[e.str('entryType')] ??= []).add(e);
        }
        final text = StringBuffer('Work summary since ${DateFmt.date(from)}\n');
        for (final type in const ['achievement', 'issueResolved', 'assignment', 'responsibility', 'learning', 'feedback', 'activity']) {
          final list = byType[type];
          if (list == null) continue;
          text.writeln('\n${type.humanized} (${list.length})');
          for (final e in list) {
            text.writeln('• ${e.str('title')}${e.strOrNull('impact') == null ? '' : ' – ${e.str('impact')}'}');
          }
        }
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (c, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'month', label: Text('Month')), ButtonSegment(value: 'quarter', label: Text('Quarter')), ButtonSegment(value: 'year', label: Text('Year'))],
              selected: {period},
              onSelectionChanged: (v) => set(() => period = v.first),
            ),
            const SizedBox(height: 16),
            Text('${inRange.length} entries · ${byType['achievement']?.length ?? 0} achievements', style: Theme.of(c).textTheme.titleSmall),
            const SizedBox(height: 8),
            SelectableText(text.toString()),
          ]),
        );
      }),
    );
  }
}

class EmploymentScreen extends ConsumerWidget {
  const EmploymentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final jobs = [...?s?[EntityType.employment]]..sort((a, b) => b.str('startDate').compareTo(a.str('startDate')));
    final salary = s?[EntityType.salaryRecord] ?? [];
    final txs = s?[EntityType.transaction] ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Employment & salary')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.career),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Employment'),
        onPressed: () => openEditor(context, EntityType.employment),
      ),
      body: jobs.isEmpty
          ? EmptyState(icon: Icons.badge_outlined, title: 'No employment history', message: 'Add your roles, salary revisions, promotions and bonuses.', actionLabel: 'Add employment', onAction: () => openEditor(context, EntityType.employment))
          : ListView(padding: Spacing.page, children: [
              for (final j in jobs) ...[
                RecordTile(
                  accent: context.accentOf(AppModule.career),
                  title: '${j.str('role')} · ${j.str('companyName')}',
                  subtitle: '${DateFmt.date(j.date('startDate')!)} – ${j.flag('isCurrent') ? 'present' : j.date('endDate') == null ? '?' : DateFmt.date(j.date('endDate')!)} · ${j.str('employmentType').humanized}',
                  onTap: () => openEditor(context, EntityType.employment, id: j.id),
                ),
                for (final r in salary.where((r) => r['employmentId'] == j.id).toList()..sort((a, b) => b.str('effectiveDate').compareTo(a.str('effectiveDate'))))
                  Padding(
                    padding: const EdgeInsets.only(left: 16, top: 4),
                    child: RecordTile(
                      title: '${r.str('kind').humanized}${r.strOrNull('title') == null ? '' : ' · ${r.str('title')}'}',
                      subtitle: [
                        DateFmt.date(r.date('effectiveDate')!),
                        if (r['annualCtcMinor'] != null) 'CTC ${MoneyFmt.format(r.integer('annualCtcMinor'), compact: true)}',
                        if (r['monthlyNetMinor'] != null) 'In-hand ${MoneyFmt.format(r.integer('monthlyNetMinor'), compact: true)}/mo',
                        if (r['amountMinor'] != null) MoneyFmt.format(r.integer('amountMinor')),
                      ].join(' · '),
                      trailing: const {'bonus', 'incentive', 'payout'}.contains(r['kind']) && r['amountMinor'] != null
                          ? _LinkToFinance(record: r, linked: txs.any((t) => t['sourceType'] == 'SalaryRecord' && t['sourceId'] == r.id))
                          : null,
                      onTap: () => openEditor(context, EntityType.salaryRecord, id: r.id),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(onPressed: () => openEditor(context, EntityType.salaryRecord, initial: {'employmentId': j.id}), icon: const Icon(Icons.add, size: 16), label: const Text('Salary record')),
                ),
                const SizedBox(height: Spacing.md),
              ],
              const SizedBox(height: 80),
            ]),
    );
  }
}

/// Records a salary payout / bonus as FinTrack income exactly once (deterministic id + source link).
class _LinkToFinance extends ConsumerWidget {
  const _LinkToFinance({required this.record, required this.linked});

  final Json record;
  final bool linked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (linked) return const Pill('In FinTrack', color: AppColors.success, icon: Icons.check);
    return TextButton(
      onPressed: () async {
        final store = ref.read(localStoreProvider);
        final accounts = await store.all(EntityType.financialAccount);
        final categories = await store.all(EntityType.financialCategory);
        final account = accounts.where((a) => a['accountType'] == 'bank').firstOrNull ?? accounts.firstOrNull;
        if (account == null) {
          if (context.mounted) showSnack(context, 'Add a FinTrack account first', error: true);
          return;
        }
        final cat = categories.where((c) => c['kind'] == 'income' && c['name'] == (record['kind'] == 'payout' ? 'Salary' : 'Bonus & Incentives')).firstOrNull;
        final d = record.date('effectiveDate')!;
        await store.save(EntityType.transaction, {
          'id': const Uuid().v5(Namespace.url.value, 'core360:salary:${record.id}'),
          'transactionType': 'income',
          'status': 'cleared',
          'amountMinor': record['amountMinor'],
          'currency': 'INR',
          'accountId': account.id,
          'categoryId': cat?.id,
          'occurredAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(d.year, d.month, d.day, 10))),
          'merchant': 'Salary – ${record.str('kind').humanized}',
          'sourceType': 'SalaryRecord',
          'sourceId': record.id,
        });
        if (context.mounted) showSnack(context, 'Recorded as income in ${account.str('name')}');
      },
      child: const Text('Add to FinTrack'),
    );
  }
}

class CertificationsScreen extends StatelessWidget {
  const CertificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.certification,
        title: 'Certifications',
        emptyIcon: Icons.workspace_premium_outlined,
        emptyMessage: 'Track credentials and get renewal reminders before they expire.',
        sort: (a, b) => (a['expiresOn'] as String? ?? '9999').compareTo(b['expiresOn'] as String? ?? '9999'),
        tileBuilder: (context, c) {
          final exp = c.date('expiresOn');
          final days = exp?.difference(AppTime.today()).inDays;
          return RecordTile(
            leading: Icon(Icons.workspace_premium_outlined, color: context.accentOf(AppModule.career)),
            title: c.str('name'),
            subtitle: '${c.str('issuingOrganization')}${c.date('issuedOn') == null ? '' : ' · issued ${DateFmt.date(c.date('issuedOn')!)}'}',
            trailing: days == null
                ? null
                : days < 0
                    ? const Pill('Expired', color: AppColors.danger)
                    : days <= c.integer('reminderDaysBefore', 30)
                        ? Pill('$days d left', color: AppColors.warning)
                        : Pill('Valid to ${DateFmt.shortDate(exp!)}'),
            onTap: () => openEditor(context, EntityType.certification, id: c.id),
          );
        },
      );
}

class CompaniesScreen extends StatelessWidget {
  const CompaniesScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.company,
        title: 'Companies',
        emptyIcon: Icons.apartment_outlined,
        sort: (a, b) => a.str('name').compareTo(b.str('name')),
        tileBuilder: (context, c) => RecordTile(
          leading: const Icon(Icons.apartment_outlined),
          title: c.str('name'),
          subtitle: [c.strOrNull('industry'), c.strOrNull('location')].whereType<String>().join(' · '),
          onTap: () => openEditor(context, EntityType.company, id: c.id),
        ),
      );
}
