import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Revision engine: SM-2 scheduling and exam progress. Mirrors backend Domain/Common/RevisionServices.cs – same vectors.

int _dayNo(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

final class CardSchedule {
  const CardSchedule(this.repetitions, this.intervalDays, this.easePermille, this.lapses, this.dueDate);

  final int repetitions;
  final int intervalDays;

  /// SM-2 ease ×1000 (2500 = 2.5).
  final int easePermille;
  final int lapses;
  final DateTime dueDate;

  static CardSchedule of(Json card) => CardSchedule(card.integer('repetitions'), card.integer('intervalDays'), card.intOrNull('easePermille') ?? Sm2.defaultEase,
      card.integer('lapses'), card.date('dueDate') ?? AppTime.today());

  @override
  bool operator ==(Object other) =>
      other is CardSchedule &&
      other.repetitions == repetitions &&
      other.intervalDays == intervalDays &&
      other.easePermille == easePermille &&
      other.lapses == lapses &&
      _dayNo(other.dueDate) == _dayNo(dueDate);

  @override
  int get hashCode => Object.hash(repetitions, intervalDays, easePermille, lapses, _dayNo(dueDate));

  @override
  String toString() => 'CardSchedule($repetitions, $intervalDays, $easePermille, $lapses, ${AppTime.isoDate(dueDate)})';
}

/// Review buttons: grade sent for each.
const reviewGrades = {'again': 1, 'hard': 3, 'good': 4, 'easy': 5};

abstract final class Sm2 {
  static const defaultEase = 2500;
  static const minEase = 1300;

  static CardSchedule review(CardSchedule s, int grade, DateTime today) {
    final q = grade.clamp(0, 5);
    final miss = 5 - q;
    final e = s.easePermille + 100 - miss * (80 + miss * 20);
    final ease = e < minEase ? minEase : e;
    if (q < 3) return CardSchedule(0, 1, ease, s.lapses + 1, _addDays(today, 1));
    var interval = switch (s.repetitions) {
      0 => 1,
      1 => 6,
      _ => (s.intervalDays * ease + 500) ~/ 1000,
    };
    if (interval < 1) interval = 1;
    return CardSchedule(s.repetitions + 1, interval, ease, s.lapses, _addDays(today, interval));
  }

  /// Card fields after a review on [today].
  static Json apply(Json card, CardSchedule s, DateTime today) => {
        ...card,
        'repetitions': s.repetitions,
        'intervalDays': s.intervalDays,
        'easePermille': s.easePermille,
        'lapses': s.lapses,
        'dueDate': AppTime.isoDate(s.dueDate),
        'lastReviewedOn': AppTime.isoDate(today),
      };

  static bool isDue(Json card, DateTime today) {
    if (card['isSuspended'] == true) return false;
    final due = card.date('dueDate');
    return due == null || _dayNo(due) <= _dayNo(today);
  }

  /// About 20 seconds per card.
  static int estimatedMinutes(int cards) => (cards + 2) ~/ 3;
}

final class DeckDue {
  const DeckDue(this.deck, this.due, this.total);

  final Json deck;
  final List<Json> due;
  final int total;
}

abstract final class Revision {
  /// Due cards per non-archived deck, most due first.
  static List<DeckDue> due(DataSnapshot s, DateTime today) {
    final cards = s[EntityType.reviewCard];
    final rows = [
      for (final d in s[EntityType.reviewDeck].where((d) => d['isArchived'] != true))
        () {
          final mine = cards.where((c) => c['deckId'] == d.id && c['isSuspended'] != true).toList();
          final due = mine.where((c) => Sm2.isDue(c, today)).toList()..sort((a, b) => (a.str('dueDate')).compareTo(b.str('dueDate')));
          return DeckDue(d, due, mine.length);
        }(),
    ]..sort((a, b) {
        final o = b.due.length.compareTo(a.due.length);
        return o != 0 ? o : a.deck.str('name').compareTo(b.deck.str('name'));
      });
    return rows;
  }

  static int dueCount(DataSnapshot s, DateTime today) => due(s, today).fold(0, (a, d) => a + d.due.length);

  /// Fields for a new card: due immediately with the default ease.
  static Json newCard(String deckId, {required String question, String? answer, String? topic, String? tags, String? syllabusTopicId, String source = 'manual', int? year}) => {
        'deckId': deckId,
        'question': question,
        'answer': ?answer,
        'topic': ?topic,
        'tags': ?tags,
        'syllabusTopicId': ?syllabusTopicId,
        'source': source,
        'year': ?year,
        'repetitions': 0,
        'intervalDays': 0,
        'easePermille': Sm2.defaultEase,
        'lapses': 0,
        'dueDate': AppTime.isoDate(AppTime.today()),
        'isSuspended': false,
      };

  /// The review record for [card]; saving it reschedules the card (local hook / server hook).
  static Json reviewOf(Json card, int grade, {DateTime? atUtc, int? durationSeconds}) => {
        'cardId': card.id,
        'deckId': card['deckId'],
        'syllabusTopicId': ?card['syllabusTopicId'],
        'grade': grade,
        'reviewedAtUtc': AppTime.isoUtc(atUtc ?? AppTime.nowUtc()),
        'durationSeconds': ?durationSeconds,
      };
}

final class TopicAccuracy {
  const TopicAccuracy(this.topic, this.reviews, this.correct, this.percent);

  final Json topic;
  final int reviews;
  final int correct;

  /// Correct (grade ≥ 3) of reviews, rounded half up; null without reviews.
  final int? percent;

  String get title => topic.str('title');
}

final class ExamProgress {
  const ExamProgress({
    required this.totalWeight,
    required this.coveredWeight,
    required this.coveragePercent,
    required this.daysLeft,
    required this.remainingWeight,
    required this.requiredPerWeekTenths,
    required this.actualPerWeekTenths,
    required this.onTrack,
    required this.subjects,
    required this.topics,
    required this.latestMockPercent,
    required this.mockAveragePercent,
    required this.mockCount,
  });

  final int totalWeight;
  final int coveredWeight;
  final int coveragePercent;
  final int daysLeft;
  final int remainingWeight;

  /// Weight still to cover per week ×10 (rounded up); null on/after exam day.
  final int? requiredPerWeekTenths;

  /// Weight covered in the last 14 days, per week ×10.
  final int actualPerWeekTenths;
  final bool? onTrack;
  final List<TopicAccuracy> subjects;

  /// Leaf topics with reviews, weakest first.
  final List<TopicAccuracy> topics;
  final int? latestMockPercent;
  final int? mockAveragePercent;
  final int mockCount;
}

String tenths(int t) => '${t ~/ 10}.${t % 10}';

abstract final class ExamMath {
  static const paceWindowDays = 14;

  static int _halfUpPercent(int part, int whole) => whole == 0 ? 0 : (part * 200 + whole) ~/ (2 * whole);

  static int mockPercent(Json m) {
    final max = m.dbl('maxScore');
    return max <= 0 ? 0 : (m.dbl('score') * 100 / max).round();
  }

  static bool _covered(Json t) => t['status'] == 'covered' || t['status'] == 'revised';

  static int _sortCmp(Json a, Json b) {
    final o = a.dbl('sortOrder').compareTo(b.dbl('sortOrder'));
    return o != 0 ? o : a.str('title').compareTo(b.str('title'));
  }

  static ExamProgress progress(Json exam, Iterable<Json> topics, Iterable<Json> reviews, Iterable<Json> mocks, DateTime today) {
    final live = topics.where((t) => t['examId'] == exam.id && t['isDeleted'] != true).toList();
    final parents = {for (final t in live) if (t['parentTopicId'] != null) t.str('parentTopicId')};
    final leaves = live.where((t) => !parents.contains(t.id)).toList();
    final anyWeight = leaves.fold(0, (a, t) => a + (t.integer('marksWeight') < 0 ? 0 : t.integer('marksWeight'))) > 0;
    int weight(Json t) => anyWeight ? (t.integer('marksWeight') < 0 ? 0 : t.integer('marksWeight')) : 1;

    final total = leaves.fold(0, (a, t) => a + weight(t));
    final covered = leaves.where(_covered).fold(0, (a, t) => a + weight(t));
    final remaining = total - covered;
    final examDay = exam.date('examDate');
    final dl = examDay == null ? 0 : _dayNo(examDay) - _dayNo(today);
    final daysLeft = dl < 0 ? 0 : dl;
    final int? required = daysLeft > 0 ? (remaining * 70 + daysLeft - 1) ~/ daysLeft : null;
    final t0 = _dayNo(today);
    final recent = leaves.where((t) {
      final on = t.date('coveredOn');
      return _covered(t) && on != null && _dayNo(on) >= t0 - (paceWindowDays - 1) && _dayNo(on) <= t0;
    }).fold(0, (a, t) => a + weight(t));
    final actual = recent * 70 ~/ paceWindowDays;

    final byId = {for (final t in live) t.id: t};
    final counts = <String, (int, int)>{};
    for (final r in reviews.where((r) => r['syllabusTopicId'] != null && r['isDeleted'] != true)) {
      String? id = r.str('syllabusTopicId');
      var guard = 0;
      while (id != null && byId.containsKey(id) && guard++ < 32) {
        final (n, c) = counts[id] ?? (0, 0);
        counts[id] = (n + 1, c + (r.integer('grade') >= 3 ? 1 : 0));
        id = byId[id]!.strOrNull('parentTopicId');
      }
    }
    TopicAccuracy acc(Json t) {
      final (n, c) = counts[t.id] ?? (0, 0);
      return TopicAccuracy(t, n, c, n == 0 ? null : _halfUpPercent(c, n));
    }

    final subjects = (live.where((t) => t['parentTopicId'] == null || !byId.containsKey(t['parentTopicId'])).toList()..sort(_sortCmp)).map(acc).toList();
    final weakest = leaves.map(acc).where((a) => a.reviews > 0).toList()
      ..sort((a, b) {
        final o = a.percent!.compareTo(b.percent!);
        return o != 0 ? o : a.title.compareTo(b.title);
      });

    final mockList = mocks.where((m) => m['examId'] == exam.id && m['isDeleted'] != true && m.date('takenOn') != null).toList()
      ..sort((a, b) => a.date('takenOn')!.compareTo(b.date('takenOn')!));
    final latest = mockList.isEmpty ? null : mockPercent(mockList.last);
    final last3 = mockList.skip(mockList.length > 3 ? mockList.length - 3 : 0).map(mockPercent).toList();
    final average = last3.isEmpty ? null : (last3.fold(0, (a, b) => a + b) * 2 + last3.length) ~/ (2 * last3.length);

    return ExamProgress(
      totalWeight: total,
      coveredWeight: covered,
      coveragePercent: total == 0 ? 0 : covered * 100 ~/ total,
      daysLeft: daysLeft,
      remainingWeight: remaining,
      requiredPerWeekTenths: required,
      actualPerWeekTenths: actual,
      onTrack: required == null ? null : actual >= required,
      subjects: subjects,
      topics: weakest,
      latestMockPercent: latest,
      mockAveragePercent: average,
      mockCount: mockList.length,
    );
  }

  static ExamProgress of(DataSnapshot s, Json exam, DateTime today) =>
      progress(exam, s[EntityType.syllabusTopic], s[EntityType.cardReview], s[EntityType.mockTest], today);
}
