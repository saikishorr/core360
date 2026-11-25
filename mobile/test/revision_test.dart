import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/revision.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/RevisionTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final d = DateTime(2026, 3, 1);
  DateTime day(int n) => DateTime(2026, 3, 1 + n);

  test('SM-2 sequence of reviews', () {
    var s = CardSchedule(0, 0, Sm2.defaultEase, 0, d);
    s = Sm2.review(s, 4, d);
    expect(s, CardSchedule(1, 1, 2500, 0, day(1)));
    s = Sm2.review(s, 5, day(1));
    expect(s, CardSchedule(2, 6, 2600, 0, day(7)));
    s = Sm2.review(s, 4, day(7));
    expect(s, CardSchedule(3, 16, 2600, 0, day(23)));
    s = Sm2.review(s, 2, day(23));
    expect(s, CardSchedule(0, 1, 2280, 1, day(24)));
    s = Sm2.review(s, 3, day(24));
    expect(s, CardSchedule(1, 1, 2140, 1, day(25)));
  });

  test('SM-2 rounding and minimum ease', () {
    expect(Sm2.review(CardSchedule(3, 5, 2300, 0, d), 4, d), CardSchedule(4, 12, 2300, 0, day(12)));
    expect(Sm2.review(CardSchedule(5, 30, 1400, 2, d), 0, d).easePermille, 1300);
    expect(Sm2.review(CardSchedule(5, 30, 1300, 2, d), 3, d).easePermille, 1300);
    expect(Sm2.estimatedMinutes(20), 7);
    expect(Sm2.estimatedMinutes(0), 0);
  });

  Map<String, dynamic> exam() => {'id': 'ex', 'name': 'Bank PO', 'examDate': '2026-04-30'};
  List<Map<String, dynamic>> topics() {
    Map<String, dynamic> t(String id, String? parent, String title, int weight, String status, [String? on, double sort = 0]) =>
        {'id': id, 'examId': 'ex', 'parentTopicId': ?parent, 'title': title, 'marksWeight': weight, 'status': status, 'coveredOn': ?on, 'sortOrder': sort};
    return [
      t('q', null, 'Quant', 0, 'inProgress', null, 0),
      t('q1', 'q', 'Percentages', 10, 'covered', '2026-03-25'),
      t('q2', 'q', 'Time & work', 15, 'notStarted'),
      t('q3', 'q', 'Data interpretation', 25, 'inProgress'),
      t('r', null, 'Reasoning', 0, 'inProgress', null, 1),
      t('r1', 'r', 'Puzzles', 30, 'revised', '2026-03-01'),
      t('r2', 'r', 'Syllogism', 20, 'covered'),
      {'id': 'del', 'examId': 'ex', 'title': 'Deleted', 'marksWeight': 100, 'isDeleted': true},
    ];
  }

  final reviews = [
    for (final (topic, grade) in [('q1', 5), ('q1', 4), ('q1', 2), ('q3', 1), ('q3', 3), ('r1', 5), ('r1', 5), ('q', 0)]) {'syllabusTopicId': topic, 'grade': grade},
  ];
  final mocks = [
    for (final (date, score) in [('2026-03-10', 120), ('2026-03-20', 130), ('2026-03-28', 155.5), ('2026-03-01', 100)]) {'examId': 'ex', 'takenOn': date, 'score': score, 'maxScore': 200},
  ];

  test('exam coverage, pace, accuracy and mocks', () {
    final p = ExamMath.progress(exam(), topics(), reviews, mocks, DateTime(2026, 3, 31));
    expect((p.totalWeight, p.coveredWeight, p.coveragePercent, p.daysLeft, p.remainingWeight), (100, 60, 60, 30, 40));
    expect((p.requiredPerWeekTenths, p.actualPerWeekTenths, p.onTrack), (94, 50, false));
    expect(p.subjects.map((a) => '${a.title}:${a.reviews}:${a.correct}:${a.percent}'), ['Quant:6:3:50', 'Reasoning:2:2:100']);
    expect(p.topics.map((a) => '${a.title}:${a.percent}'), ['Data interpretation:50', 'Percentages:67', 'Puzzles:100']);
    expect((p.latestMockPercent, p.mockAveragePercent, p.mockCount), (78, 68, 4));
    expect(tenths(94), '9.4');
  });

  test('exam day and unweighted syllabus', () {
    final onDay = ExamMath.progress(exam(), topics(), const [], const [], DateTime(2026, 4, 30));
    expect((onDay.daysLeft, onDay.requiredPerWeekTenths, onDay.onTrack), (0, null, null));
    expect((onDay.mockCount, onDay.latestMockPercent, onDay.mockAveragePercent), (0, null, null));
    final plain = [
      {'id': 'a', 'examId': 'ex', 'title': 'A', 'status': 'covered'},
      {'id': 'b', 'examId': 'ex', 'title': 'B'},
      {'id': 'c', 'examId': 'ex', 'title': 'C'},
    ];
    final p = ExamMath.progress(exam(), plain, const [], const [], DateTime(2026, 4, 23));
    expect((p.totalWeight, p.coveredWeight, p.coveragePercent, p.daysLeft, p.requiredPerWeekTenths), (3, 1, 33, 7, 20));
  });

  test('due cards per deck skip archived decks and suspended cards', () {
    final today = DateTime(2026, 3, 10);
    final s = DataSnapshot({
      EntityType.reviewDeck: [
        {'id': 'd1', 'name': 'Quant'},
        {'id': 'd2', 'name': 'Old', 'isArchived': true},
        {'id': 'd3', 'name': 'Interview'},
      ],
      EntityType.reviewCard: [
        {'id': 'c1', 'deckId': 'd1', 'dueDate': '2026-03-09'},
        {'id': 'c2', 'deckId': 'd1', 'dueDate': '2026-03-10'},
        {'id': 'c3', 'deckId': 'd1', 'dueDate': '2026-03-11'},
        {'id': 'c4', 'deckId': 'd1', 'dueDate': '2026-03-01', 'isSuspended': true},
        {'id': 'c5', 'deckId': 'd2', 'dueDate': '2026-03-01'},
        {'id': 'c6', 'deckId': 'd3', 'dueDate': '2026-03-10'},
      ],
    });
    final due = Revision.due(s, today);
    expect(due.map((x) => '${x.deck['name']}:${x.due.length}/${x.total}'), ['Quant:2/3', 'Interview:1/1']);
    expect(Revision.dueCount(s, today), 3);
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('saving a review reschedules the card offline and queues both for sync', () async {
      final deck = await store.save(EntityType.reviewDeck, {'name': 'Quant', 'kind': 'exam'});
      final card = await store.save(EntityType.reviewCard, Revision.newCard(deck['id'] as String, question: '20% of 150?', answer: '30'));
      final at = DateTime.utc(2026, 3, 10, 20); // 01:30 IST on 11 March
      await store.save(EntityType.cardReview, Revision.reviewOf(card, reviewGrades['good']!, atUtc: at));
      final updated = (await store.get(EntityType.reviewCard, card['id'] as String))!;
      expect((updated['repetitions'], updated['intervalDays'], updated['dueDate'], updated['lastReviewedOn']), (1, 1, '2026-03-12', '2026-03-11'));
      final outbox = (await db.select(db.outbox).get()).map((o) => o.entityType).toList();
      expect(outbox, containsAll(['ReviewDeck', 'ReviewCard', 'CardReview']));
      expect(outbox.where((t) => t == 'ReviewCard').length, 1); // coalesced create + reschedule
    });
  });
}
