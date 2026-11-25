import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/career_links.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => AppTime.init());
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<DataSnapshot> snap() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

  test('suggestions come from records and disappear once approved; nothing is written before approval', () async {
    final p = await store.save(EntityType.project, {'name': 'ChitLAN', 'status': 'active', 'projectType': 'mobileApp', 'techStack': 'Flutter, Dart; WebRTC / postgres'});
    await store.save(EntityType.skill, {'name': 'flutter', 'category': 'framework', 'proficiency': 3, 'targetProficiency': 4});
    var s = await snap();
    var sug = careerSuggestions(s, p);
    expect(sug.map((x) => x.kind), [CareerSuggestionKind.addSkills], reason: 'not completed or released yet');
    expect(sug.single.skills, ['Dart', 'WebRTC', 'postgres']);

    await store.save(EntityType.taskItem, {'title': 'Group chat', 'projectId': p['id'], 'kind': 'feature', 'status': 'done'});
    await store.save(EntityType.projectRelease, {'projectId': p['id'], 'versionName': '1.0.0', 'releasedOn': '2026-03-01', 'status': 'released'});
    await store.save(EntityType.projectRelease, {'projectId': p['id'], 'versionName': '1.1.0', 'releasedOn': '2026-04-01', 'status': 'released'});
    await store.save(EntityType.projectMilestone, {'projectId': p['id'], 'title': 'Beta', 'isCompleted': true});
    s = await snap();
    sug = careerSuggestions(s, p);
    expect(sug.map((x) => x.kind), [CareerSuggestionKind.journalProject, CareerSuggestionKind.journalMilestone, CareerSuggestionKind.addSkills, CareerSuggestionKind.resumeLine]);
    expect(sug.last.resumeLine, 'Built ChitLAN, a mobile app using Flutter, Dart, WebRTC, postgres; delivered 1 feature; shipped 2 releases (latest 1.1.0).');
    expect(await store.all(EntityType.workJournalEntry), isEmpty);

    for (final x in sug.where((x) => x.kind != CareerSuggestionKind.resumeLine)) {
      await applyCareerSuggestion(store, p, x);
    }
    s = await snap();
    expect(s[EntityType.workJournalEntry].map((e) => e['title']).toSet(), {'Shipped ChitLAN', 'Milestone: Beta (ChitLAN)'});
    expect(s[EntityType.skill].map((k) => '${k['name']}:${k['category']}').toSet(), {'flutter:framework', 'Dart:programmingLanguage', 'WebRTC:programmingLanguage', 'postgres:database'});
    expect(careerSuggestions(s, p).map((x) => x.kind), [CareerSuggestionKind.resumeLine], reason: 'applied suggestions are not offered again');
  });

  test('portfolio lists marked projects as Markdown', () async {
    final p = await store.save(EntityType.project, {'name': 'Cinebook', 'status': 'completed', 'projectType': 'saas', 'techStack': 'ASP.NET Core', 'showInPortfolio': true, 'deploymentUrl': 'https://cinebook.example'});
    await store.save(EntityType.project, {'name': 'Hidden', 'status': 'completed'});
    final md = portfolioMarkdown(await snap());
    expect(md, contains('## Cinebook'));
    expect(md, contains('**Live:** https://cinebook.example'));
    expect(md, contains('- Built Cinebook, a SaaS product using ASP.NET Core.'));
    expect(md, isNot(contains('Hidden')));
    expect(portfolioProjects(await snap()).single['id'], p['id']);
  });
}
