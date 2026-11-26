import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/revision.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/widgets.dart';
import 'package:core360/features/revision/revision_import.dart';
import 'package:core360/features/revision/revision_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Initialize the user zone before constructing date-relative import fixtures.
  AppTime.init();
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  final file = jsonEncode({
    'format': 'core360-revision',
    'exams': [
      {
        'name': 'IBPS PO',
        'examDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 40))),
        'maxScore': 100,
        'syllabus': [
          {
            'subject': 'Quant',
            'topics': [
              {'title': 'Percentages', 'marks': 5, 'status': 'Covered'},
              {'title': 'Data interpretation', 'marks': 15},
            ],
          },
          {'subject': 'Reasoning', 'topics': [{'title': 'Puzzles', 'marks': 20}]},
        ],
      },
      {'name': 'Broken exam'},
      {'name': 'Example', 'examDate': '2030-01-01', 'example': true},
    ],
    'decks': [
      {
        'name': 'Quant PYQs',
        'mode': 'exam',
        'exam': 'IBPS PO',
        'cards': [
          {'question': '20% of 150?', 'answer': '30', 'topic': 'Percentages', 'source': 'previous year', 'year': 2024},
          {'question': 'Ratio 3:5 of 64?', 'answer': '24 and 40'},
          {'answer': 'no question'},
        ],
      },
      {'name': 'System design', 'mode': 'Interview', 'cards': [{'front': 'CAP theorem?', 'back': 'Pick two of three'}]},
    ],
  });

  test('JSON import creates exams, syllabus trees, decks and linked cards once', () async {
    final report = await RevisionImport.run(store, file);
    // An exam without a date gets the editor's default (60 days ahead), like a new exam in the app.
    expect(report.added, {'Exam': 2, 'Syllabus topic': 5, 'Deck': 2, 'Card': 3});
    expect(report.examplesSkipped, 1);
    expect(report.problems, ['Card without a question in "Quant PYQs"']);
    final cards = await store.all(EntityType.reviewCard);
    final pyq = cards.singleWhere((c) => c['question'] == '20% of 150?');
    final topic = (await store.all(EntityType.syllabusTopic)).singleWhere((t) => t['title'] == 'Percentages');
    expect((pyq['source'], pyq['year'], pyq['syllabusTopicId'], pyq['easePermille']), ('previousYear', 2024, topic['id'], 2500));
    expect(topic['coveredOn'], AppTime.isoDate(AppTime.today()));
    final decks = await store.all(EntityType.reviewDeck);
    expect(decks.map((d) => d['kind']).toSet(), {'exam', 'interview'});

    final again = await RevisionImport.run(store, file);
    expect(again.addedTotal, 0);
    expect(again.alreadyThere, 12);
    expect(() => RevisionImport.run(store, '{"format": "core360-starter"}'), throwsFormatException);
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
    }
  }

  testWidgets('review session: show answer, grade, card rescheduled, done', (tester) async {
    final deck = await tester.runAsync(() => store.save(EntityType.reviewDeck, {'name': 'Quant', 'kind': 'general'}));
    final card = await tester.runAsync(() => store.save(EntityType.reviewCard, Revision.newCard(deck!['id'] as String, question: '20% of 150?', answer: '30')));
    await tester.pumpWidget(app(const ReviewSessionScreen()));
    await settle(tester);
    expect(find.text('20% of 150?'), findsOneWidget);
    await tester.tap(find.text('Show answer'));
    await tester.pump();
    expect(find.text('30'), findsOneWidget);
    expect(find.text('6 days'), findsNothing); // first review: Good = 1 day
    await tester.tap(find.text('Good'));
    await settle(tester);
    expect(find.text('Done – 1 reviewed'), findsOneWidget);
    final updated = await tester.runAsync(() => store.get(EntityType.reviewCard, card!['id'] as String));
    expect(updated!['repetitions'], 1);
    expect((await tester.runAsync(() => store.all(EntityType.cardReview)))!.single['grade'], 4);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('exam screen shows countdown, coverage and pace', (tester) async {
    await tester.runAsync(() => RevisionImport.run(store, file));
    final exam = (await tester.runAsync(() => store.all(EntityType.exam)))!.singleWhere((e) => e['name'] == 'IBPS PO');
    await tester.pumpWidget(app(ExamScreen(id: exam['id'] as String)));
    await settle(tester);
    expect(find.text('40 days left'), findsOneWidget);
    expect(find.text('12%'), findsOneWidget); // 5 of 40 marks
    expect(find.textContaining('Behind pace'), findsOneWidget);
    expect(find.text('Percentages'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('due reviews card only appears when cards are due', (tester) async {
    final today = DateTime(2026, 3, 10);
    final due = DataSnapshot({
      EntityType.reviewDeck: [{'id': 'd', 'name': 'Quant'}],
      EntityType.reviewCard: [for (var i = 0; i < 4; i++) {'id': 'c$i', 'deckId': 'd', 'dueDate': '2026-03-10'}],
    });
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: DueReviewsCard(snapshot: due, day: today))));
    expect(find.text('4 reviews due'), findsOneWidget);
    expect(find.textContaining('About 2 min'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: DueReviewsCard(snapshot: DataSnapshot({}), day: today))));
    expect(find.byType(AppCard), findsNothing);
  });
}
