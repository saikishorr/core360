import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/learning_plan.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/domain/learning.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/core/widgets/diagram_view.dart';
import 'package:core360/features/career/career_screens.dart';
import 'package:core360/features/career/learning_screens.dart';
import 'package:core360/features/career/skill_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/personal_seed.dart';
import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<Json> read(WidgetTester tester, EntityType type, String id) async => (await tester.runAsync<Json?>(() => store.get(type, id)))!;

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 4200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Map<String, Widget> screens(Map<String, String> ids) => {
        'learning': const LearningScreen(),
        'topic': LearningTopicScreen(id: ids['topic'] ?? 'none'),
        'skill matrix': const SkillMatrixScreen(),
        'skill': SkillScreen(id: ids['k8s'] ?? 'none'),
        'job check': const JobAnalysisScreen(),
        'application': ApplicationDetailScreen(id: ids['application'] ?? 'none'),
      };

  for (final dark in [false, true]) {
    testWidgets('career screens are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(() => seedPersonal(store)))!;
      await checkScreens(tester, db, store, screens(ids), dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('career screens work without any record', (tester) async => checkScreens(tester, db, store, screens(const {}), dark: true, size: const Size(320, 640)));

  test('suggested topics use known areas and are unique', () {
    expect({for (final s in learningSuggestions) s.$2}, hasLength(learningSuggestions.length));
    expect([for (final s in learningSuggestions) if (!learningAreas.contains(s.$1)) s.$2], isEmpty);
    expect({for (final s in learningSuggestions) s.$1}, containsAll(['aws', 'ec2', 'linux', 'networking', 'dns', 'http', 'webServers', 'databaseArchitecture', 'cloudArchitecture', 'systemDesign', 'deploymentArchitecture', 'applicationSecurity', 'ciCd', 'monitoring']));
  });

  testWidgets('chosen suggestions become topics with an open exercise', (tester) async {
    await showScreen(tester, db, store, const LearningScreen());
    await tester.tap(find.text('Choose suggested topics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How IAM decides about a request'));
    await tester.pump();
    await tester.tap(find.text('Add 1'));
    await settle(tester);
    final topics = (await tester.runAsync(() => store.all(EntityType.learningTopic)))!;
    expect(topics.single, containsPair('area', 'aws'));
    expect(topics.single.str('exercises'), startsWith('[ ] Write a policy'));
    expect(find.text('0 of 1'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('steps need proof: exercise, explanation and assessment', (tester) async {
    tall(tester);
    final topic = (await tester.runAsync(() => store.save(EntityType.learningTopic, {'title': 'DNS lookups', 'area': 'dns', 'exercises': '[ ] Trace a lookup\n[ ] Lower a TTL', 'architecture': 'client -> resolver -> root'})))!;
    await showScreen(tester, db, store, LearningTopicScreen(id: topic.id));
    expect(find.byType(DiagramView), findsOneWidget);
    expect(find.text('Practical understanding is still open'), findsOneWidget);

    // Explaining without a text opens the editor instead of ticking the step.
    await tester.tap(find.text('Mark as done').at(3));
    await settle(tester);
    expect(find.textContaining('opened /edit/LearningTopic?id='), findsOneWidget);
    expect((await read(tester, EntityType.learningTopic, topic.id))['explainedOn'], isNull);

    await tester.runAsync(() => store.save(EntityType.learningTopic, {...topic, 'ownExplanation': 'The resolver asks the root, then the zone.'}));
    await showScreen(tester, db, store, LearningTopicScreen(id: topic.id));
    await tester.tap(find.text('Trace a lookup'));
    await settle(tester);
    var t = await read(tester, EntityType.learningTopic, topic.id);
    expect(t['exercises'], '[x] Trace a lookup\n[ ] Lower a TTL');
    expect(t['implementedOn'], AppTime.isoDate(AppTime.today()));
    await tester.tap(find.text('Mark as done').last);
    await settle(tester);
    expect(find.text('You can use and explain this'), findsOneWidget);

    await tester.tap(find.text('Test yourself'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save result')).onPressed, isNull);
    for (final (i, answer) in ['Yes', 'Yes', 'Partly', 'Yes', 'No'].indexed) {
      await tester.tap(find.widgetWithText(ChoiceChip, answer).at(i));
      await tester.pump();
    }
    await tester.tap(find.text('Save result'));
    await settle(tester);
    t = await read(tester, EntityType.learningTopic, topic.id);
    expect(t, containsPair('assessmentScore', 70));
    expect(t.date('nextRevisionDate')!.isAfter(AppTime.today()), isTrue);
    await closeScreen(tester);
  });

  testWidgets('the matrix explains what to improve and a skill shows its evidence', (tester) async {
    tall(tester);
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, const SkillMatrixScreen());
    expect(find.text('0 of 2 skills are at their target.'), findsOneWidget);
    expect(find.textContaining('3 levels below target · asked for in 1 open application'), findsOneWidget);

    await showScreen(tester, db, store, SkillScreen(id: ids['csharp']!));
    expect(find.text('Level 4 of 5 · target 5'), findsOneWidget);
    expect(find.text('Platform engineer'), findsOneWidget);
    await tester.tap(find.text('Raise to level 5'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Raise the level only if you can show it'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await read(tester, EntityType.skill, ids['csharp']!), containsPair('proficiency', 4));
    await closeScreen(tester);
  });

  testWidgets('a job description is compared with the skills and adds one only after confirmation', (tester) async {
    tall(tester);
    await tester.runAsync(() => seedPersonal(store));
    await showScreen(tester, db, store, const JobAnalysisScreen());
    await tester.enterText(find.byType(TextField), 'We need 5+ years of C#, some Kubernetes, and Terraform.');
    await settle(tester);
    expect(find.text('You cover 33% of the named technologies'), findsOneWidget);
    expect(find.text('Experience asked for: 5+ years'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'Terraform'));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => store.all(EntityType.skill)))!, hasLength(2), reason: 'nothing is added before the answer');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester);
    final skills = (await tester.runAsync(() => store.all(EntityType.skill)))!;
    expect(skills.where((k) => k['name'] == 'Terraform').single, containsPair('targetProficiency', 3));
    expect(find.text('To refresh · 2'), findsOneWidget);
    await closeScreen(tester);
  });
}
