import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/analytics.dart';
import 'package:core360/core/domain/knowledge_graph.dart';
import 'package:core360/core/domain/review.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(AppTime.init);

  group('review facts', () {
    // Week of Monday 8 June 2026.
    final today = DateTime(2026, 6, 14);
    final from = DateTime(2026, 6, 8);
    Json done(String id, String at, {String priority = 'medium', String? project}) =>
        {'id': id, 'title': 'Task $id', 'status': 'done', 'priority': priority, 'completedAtUtc': at, 'projectId': project};
    final s = DataSnapshot({
      EntityType.taskItem: [
        done('a', '2026-06-08T06:00:00Z'),
        done('b', '2026-06-14T10:00:00Z', priority: 'urgent', project: 'p'),
        done('before', '2026-06-07T06:00:00Z'),
        done('after', '2026-06-15T06:00:00Z'),
        {'id': 'late', 'title': 'Late task', 'status': 'todo', 'priority': 'medium', 'dueAtUtc': '2026-06-10T06:00:00Z'},
        {'id': 'soon', 'title': 'Next week task', 'status': 'todo', 'priority': 'medium', 'dueAtUtc': '2026-06-17T06:00:00Z'},
        {'id': 'far', 'title': 'Far task', 'status': 'todo', 'priority': 'medium', 'dueAtUtc': '2026-06-30T06:00:00Z'},
      ],
      EntityType.goal: [
        {'id': 'g', 'title': 'Run 5 km', 'status': 'completed', 'completedAtUtc': '2026-06-12T06:00:00Z'},
        {'id': 'g2', 'title': 'Certification', 'status': 'inProgress', 'targetDate': '2026-06-20'},
      ],
      EntityType.project: [
        {'id': 'p', 'name': 'Portal', 'status': 'active', 'targetDate': '2026-06-21'},
        {'id': 'quiet', 'name': 'Quiet project', 'status': 'active', 'targetDate': '2026-09-01'},
      ],
      EntityType.devIssue: [{'id': 'i', 'projectId': 'p', 'status': 'fixed', 'resolvedAtUtc': '2026-06-11T06:00:00Z'}],
      EntityType.devTimeEntry: [
        {'id': 't', 'projectId': 'p', 'state': 'stopped', 'startedAtUtc': '2026-06-11T06:00:00Z', 'stoppedAtUtc': '2026-06-11T08:00:00Z', 'accumulatedSeconds': 5400},
      ],
      EntityType.learningEntry: [
        {'id': 'l', 'topic': 'DNS records', 'learnedOn': '2026-06-09'},
        {'id': 'l2', 'topic': 'Old topic', 'learnedOn': '2026-06-01'},
      ],
      EntityType.studySession: [{'id': 'st', 'startUtc': '2026-06-09T14:00:00Z', 'durationMinutes': 45}, {'id': 'st2', 'startUtc': '2026-06-01T14:00:00Z', 'durationMinutes': 45}],
      EntityType.financialCategory: [{'id': 'food', 'name': 'Food'}],
      EntityType.transaction: [
        for (final (id, type, minor, at) in [('1', 'income', 500000, '2026-06-08'), ('2', 'expense', 120000, '2026-06-09'), ('3', 'expense', 100000, '2026-06-02'), ('4', 'expense', 7, '2026-06-16')])
          {'id': id, 'transactionType': type, 'status': 'cleared', 'amountMinor': minor, 'categoryId': type == 'expense' ? 'food' : null, 'occurredAtUtc': '${at}T06:00:00Z'},
      ],
      EntityType.signalDay: [{'id': 'd', 'date': '2026-06-10', 'distractionMinutes': 95}, {'id': 'd2', 'date': '2026-06-01', 'distractionMinutes': 300}],
    });

    test('only the period counts, most important first', () {
      final f = ReviewFacts.of(s, PeriodKind.week, from, today);
      expect(f.completed, ['Goal: Run 5 km', 'Task b', 'Task a']);
      expect((f.income, f.expense), (500000, 120000));
      expect(f.learningMinutes, 45);
      expect(f.learned, ['DNS records']);
      expect([for (final p in f.projects) (p.project.id, p.tasksDone, p.bugsFixed, p.minutes)], [('p', 1, 1, 90)]);
      expect(f.timeLost, ['1h 35m in the apps you marked as distracting, on 1 recorded day']);
      expect(f.unfinished.any((u) => u.contains('Late task')), isTrue);
      expect(f.next, ['Project Portal is due on 21 Jun', 'Goal Certification is due on 20 Jun', 'Next week task']);
    });

    test('an empty period has no facts and invents none', () {
      final f = ReviewFacts.of(DataSnapshot(const {}), PeriodKind.month, DateTime(2026, 6), today);
      expect([f.completed, f.unfinished, f.improved, f.declined, f.timeLost, f.learned, f.projects, f.next].every((l) => l.isEmpty), isTrue);
      expect((f.income, f.expense, f.learningMinutes), (0, 0, 0));
    });

    test('spending is compared with the same part of the period before', () {
      final rows = ReviewFacts.spending(s, PeriodKind.week, from, today);
      expect([for (final r in rows) (r.name, r.minor, r.previousMinor)], [('Food', 120000, 100000)]);
    });

    test('time use lists recorded activities, longest first', () {
      expect([for (final t in ReviewFacts.timeUse(s, from, DateTime(2026, 6, 15), today)) (t.label, t.minutes)], [('Development', 90), ('Study', 45)]);
    });
  });

  group('knowledge graph', () {
    final s = DataSnapshot({
      EntityType.note: [
        {'id': 'n1', 'title': 'DNS', 'content': 'see [[Linux]] and [[Missing page]]', 'updatedAtUtc': '2026-01-01', 'projectId': 'p'},
        {'id': 'n2', 'title': 'linux', 'content': '[[DNS]]', 'updatedAtUtc': '2026-01-02'},
        {'id': 'n3', 'title': 'Alone', 'content': 'nothing'},
        {'id': 'old', 'title': 'Linux', 'content': '', 'updatedAtUtc': '2025-01-01'},
      ],
      EntityType.project: [{'id': 'p', 'name': 'Portal'}],
      EntityType.skill: [{'id': 'sk', 'name': 'Networking'}],
      EntityType.learningEntry: [{'id': 'e', 'topic': 'Records', 'details': 'uses [[dns]]', 'skillId': 'sk'}],
      EntityType.recordLink: [
        {'id': 'l1', 'fromType': 'Skill', 'fromId': 'sk', 'toType': 'Project', 'toId': 'p'},
        {'id': 'l2', 'fromType': 'Skill', 'fromId': 'sk', 'toType': 'Goal', 'toId': 'deleted'},
      ],
      EntityType.taskItem: [{'id': 't', 'title': 'Task of the project', 'projectId': 'p'}],
    });

    test('connects links in text, links by hand and references', () {
      final g = KnowledgeGraph.build(s);
      expect(g.nodes.keys.toSet(), {'n1', 'n2', 'p', 'sk', 'e'});
      expect({for (final e in g.edges) '${e.a}-${e.b}'}, {'n1-n2', 'n1-p', 'e-n1', 'e-sk', 'p-sk'});
      expect(g.neighbours('n1'), {'n2', 'p', 'e'});
      expect(g.neighbours('t'), isEmpty, reason: 'tasks only appear when linked by hand');
      expect(g.unlinkedNotes, 2); // "Alone" and the older note with a duplicate title
      expect(g.nodes['e']!.title, 'Records');
    });

    test('focus shows the surroundings of one record, the limit keeps the best connected', () {
      expect(KnowledgeGraph.build(s, focus: 'n2', depth: 1).nodes.keys.toSet(), {'n2', 'n1'});
      expect(KnowledgeGraph.build(s, focus: 'n2', depth: 2).nodes.keys.toSet(), {'n2', 'n1', 'p', 'e'});
      expect(KnowledgeGraph.build(s, focus: 'n3').nodes.keys, ['n3'], reason: 'an unconnected record is still shown when it is the focus');
      final small = KnowledgeGraph.build(s, limit: 2);
      expect((small.nodes.length, small.hidden), (2, 3));
      expect(small.nodes.keys, contains('n1'));
    });

    test('the layout is stable and stays inside the picture', () {
      final g = KnowledgeGraph.build(s);
      final a = g.layout(), b = KnowledgeGraph.build(s).layout();
      expect(a, b);
      expect(a.keys.toSet(), g.nodes.keys.toSet());
      expect(a.values.every((p) => p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1), isTrue);
      expect({for (final p in a.values) '${p.x.toStringAsFixed(3)},${p.y.toStringAsFixed(3)}'}, hasLength(a.length), reason: 'no two records on the same spot');
      expect(KnowledgeGraph.build(DataSnapshot(const {})).layout(), isEmpty);
    });

    test('a large graph is laid out quickly', () {
      final many = DataSnapshot({
        EntityType.note: [for (var i = 0; i < 2000; i++) {'id': 'n$i', 'title': 'Note $i', 'content': '[[Note ${i ~/ 3}]] [[Note ${(i * 7) % 2000}]]'}],
      });
      final watch = Stopwatch()..start();
      final g = KnowledgeGraph.build(many);
      g.layout();
      expect(g.nodes, hasLength(120));
      expect(watch.elapsedMilliseconds, lessThan(2500));
    });
  });

  test('every record has a readable title', () {
    expect(recordTitle(EntityType.note, {'id': '1', 'title': '', 'content': '\n\n  First line\nsecond'}), 'First line');
    expect(recordTitle(EntityType.clientInteraction, {'id': '1', 'summary': 'x' * 200}).length, 80);
    expect(recordTitle(EntityType.skill, {'id': '1'}), EntityType.skill.label);
    expect(recordTitle(EntityType.studySession, {'id': '1', 'startUtc': '2026-06-09T14:00:00Z', 'durationMinutes': 45}), 'Studied 45m on 9 Jun');
  });
}
