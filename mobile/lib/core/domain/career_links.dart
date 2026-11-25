import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'devdesk.dart';
import 'snapshot.dart';

/// DevDesk → CareerOS: suggestions derived from projects. Nothing is written until the user approves a suggestion.

enum CareerSuggestionKind { journalProject, journalMilestone, addSkills, resumeLine }

final class CareerSuggestion {
  const CareerSuggestion(this.kind, this.title, this.explanation, {this.skills = const [], this.milestone, this.resumeLine});

  final CareerSuggestionKind kind;
  final String title;
  final String explanation;
  final List<String> skills;
  final Json? milestone;
  final String? resumeLine;
}

List<String> techStackOf(Json project) => [for (final t in project.str('techStack').split(RegExp(r'[,;/]'))) if (t.trim().isNotEmpty) t.trim()];

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9#+]'), '');

/// Released versions of a project (status released), newest first.
List<Json> releasedVersions(DataSnapshot s, Json project) => s[EntityType.projectRelease]
    .where((r) => r['projectId'] == project['id'] && (r['status'] ?? 'released') == 'released')
    .toList()
  ..sort((a, b) => b.str('releasedOn').compareTo(a.str('releasedOn')));

/// One resume line for a project, from its records only (no invented figures).
String resumeLine(DataSnapshot s, Json project) {
  final stack = techStackOf(project);
  final releases = releasedVersions(s, project);
  final features = s[EntityType.taskItem].where((t) => t['projectId'] == project['id'] && t['status'] == 'done' && const {'feature', 'userStory', 'epic'}.contains(t['kind'])).length;
  final kind = switch (project['projectType']) {
    'mobileApp' => 'a mobile app',
    'website' => 'a website',
    'api' => 'an API',
    'saas' => 'a SaaS product',
    'desktop' => 'a desktop app',
    'openSource' => 'an open-source project',
    'library' => 'a library',
    _ => 'a software project',
  };
  final parts = <String>[
    'Built ${project.str('name')}, $kind${stack.isEmpty ? '' : ' using ${stack.join(', ')}'}',
    if (features > 0) 'delivered $features feature${features == 1 ? '' : 's'}',
    if (releases.isNotEmpty) 'shipped ${releases.length} release${releases.length == 1 ? '' : 's'} (latest ${releases.first.str('versionName')})',
  ];
  return '${parts.join('; ')}.';
}

/// Suggestions for one project: journal achievements (project completion, completed milestones) without an entry yet,
/// tech-stack items that are not yet skills, and a resume line once something shipped.
List<CareerSuggestion> careerSuggestions(DataSnapshot s, Json project) {
  final out = <CareerSuggestion>[];
  final journal = s[EntityType.workJournalEntry].where((e) => e['projectId'] == project['id']).toList();
  bool journaled(String title) => journal.any((e) => _norm(e.str('title')) == _norm(title));
  final completed = project['status'] == 'completed';
  final released = releasedVersions(s, project);
  final projectTitle = 'Shipped ${project.str('name')}';
  if ((completed || released.isNotEmpty) && !journaled(projectTitle)) {
    out.add(CareerSuggestion(CareerSuggestionKind.journalProject, 'Add "$projectTitle" to your work journal',
        completed ? 'The project is marked completed and has no achievement entry yet.' : 'Version ${released.first.str('versionName')} was released and the project has no achievement entry yet.'));
  }
  for (final m in s[EntityType.projectMilestone].where((m) => m['projectId'] == project['id'] && m['isCompleted'] == true)) {
    final title = 'Milestone: ${m.str('title')} (${project.str('name')})';
    if (!journaled(title)) out.add(CareerSuggestion(CareerSuggestionKind.journalMilestone, 'Record milestone "${m.str('title')}"', 'Completed milestones are achievements for reviews and appraisals.', milestone: m));
  }
  final known = {for (final k in s[EntityType.skill]) _norm(k.str('name'))};
  final missing = [for (final t in techStackOf(project)) if (!known.contains(_norm(t))) t];
  if (missing.isNotEmpty) {
    out.add(CareerSuggestion(CareerSuggestionKind.addSkills, 'Add ${missing.length} skill(s) from the tech stack', 'Not in your skills yet: ${missing.join(', ')}.', skills: missing));
  }
  if (completed || released.isNotEmpty) {
    out.add(CareerSuggestion(CareerSuggestionKind.resumeLine, 'Resume line', 'Built from the project\'s own records – edit before using it.', resumeLine: resumeLine(s, project)));
  }
  return out;
}

String _skillCategory(String name) {
  final n = name.toLowerCase();
  if (RegExp(r'postgres|mysql|sql|mongo|redis|sqlite|oracle|maria').hasMatch(n)) return 'database';
  if (RegExp(r'aws|azure|gcp|cloud|firebase').hasMatch(n)) return 'cloud';
  if (RegExp(r'docker|kubernetes|k8s|ci|github actions|terraform|nginx').hasMatch(n)) return 'devOps';
  if (RegExp(r'flutter|react|angular|vue|asp\.?net|spring|django|laravel|express|next').hasMatch(n)) return 'framework';
  return 'programmingLanguage';
}

/// Applies an approved suggestion. Returns what was created (for the confirmation message).
Future<String> applyCareerSuggestion(LocalStore store, Json project, CareerSuggestion suggestion) async {
  final today = AppTime.isoDate(AppTime.today());
  switch (suggestion.kind) {
    case CareerSuggestionKind.journalProject:
      await store.save(EntityType.workJournalEntry, {
        'date': today,
        'entryType': 'achievement',
        'title': 'Shipped ${project.str('name')}',
        'details': [project.strOrNull('description'), if (techStackOf(project).isNotEmpty) 'Stack: ${techStackOf(project).join(', ')}'].whereType<String>().join('\n'),
        'projectId': project['id'],
        'tags': 'devdesk, project',
      });
      return 'Added to your work journal';
    case CareerSuggestionKind.journalMilestone:
      final m = suggestion.milestone!;
      final completed = m.utc('completedAtUtc');
      await store.save(EntityType.workJournalEntry, {
        'date': completed == null ? today : AppTime.isoDate(AppTime.local(completed)),
        'entryType': 'achievement',
        'title': 'Milestone: ${m.str('title')} (${project.str('name')})',
        'projectId': project['id'],
        'tags': 'devdesk, milestone',
      });
      return 'Milestone recorded in your work journal';
    case CareerSuggestionKind.addSkills:
      for (final name in suggestion.skills) {
        await store.save(EntityType.skill, {'name': name, 'category': _skillCategory(name), 'proficiency': 2, 'targetProficiency': 4, 'notes': 'Used in ${project.str('name')}', 'lastPracticedOn': today});
      }
      return '${suggestion.skills.length} skill(s) added';
    case CareerSuggestionKind.resumeLine:
      return suggestion.resumeLine ?? '';
  }
}

/// Portfolio projects: those the user marked, newest activity first.
List<Json> portfolioProjects(DataSnapshot s) => s[EntityType.project].where((p) => p['showInPortfolio'] == true).toList()
  ..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));

/// Markdown portfolio for sharing (projects, stack, releases, live link, resume line).
String portfolioMarkdown(DataSnapshot s) {
  final b = StringBuffer('# Portfolio\n');
  for (final p in portfolioProjects(s)) {
    b.write('\n## ${p.str('name')}\n\n');
    if (p.strOrNull('description') != null) b.write('${p.str('description')}\n\n');
    final stack = techStackOf(p);
    if (stack.isNotEmpty) b.write('**Stack:** ${stack.join(', ')}\n\n');
    final releases = releasedVersions(s, p);
    if (releases.isNotEmpty) b.write('**Releases:** ${releases.length} (latest ${releases.first.str('versionName')})\n\n');
    if (p.strOrNull('deploymentUrl') != null) b.write('**Live:** ${p.str('deploymentUrl')}\n\n');
    if (p.strOrNull('repositoryUrl') != null) b.write('**Code:** ${p.str('repositoryUrl')}\n\n');
    b.write('- ${resumeLine(s, p)}\n');
    final progress = DevDeskMath.progressPercent(s[EntityType.taskItem].where((t) => t['projectId'] == p['id']));
    if (p['status'] != 'completed' && progress != null) b.write('- In progress: $progress% of tracked work done.\n');
  }
  return b.toString();
}
