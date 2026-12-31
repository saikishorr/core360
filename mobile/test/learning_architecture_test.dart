import 'package:core360/core/domain/architecture.dart';
import 'package:core360/core/domain/learning.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/timeline.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(AppTime.init);

  group('diagram text', () {
    test('parses nodes, kinds, labels and chains', () {
      final d = Diagram.parse('# shop\ndb [database]: Orders DB\nweb: Web app\nload balancer -> web -> db: SQL\r\nlonely');
      expect(d.nodes.keys, ['db', 'web', 'load balancer', 'lonely']);
      expect((d.nodes['db']!.kind, d.nodes['db']!.label), ('database', 'Orders DB'));
      expect(d.nodes['web']!.label, 'Web app');
      expect(d.edges, [(from: 'load balancer', to: 'web', label: null), (from: 'web', to: 'db', label: 'SQL')]);
      expect(Diagram.parse('a -> : x\n-> b\n').edges, isEmpty);
    });

    test('layout follows the longest path and survives cycles', () {
      final p = Diagram.parse('a -> b\nb -> c\na -> c\nc -> a\nc -> c').layout();
      expect([p['a']!.layer, p['b']!.layer, p['c']!.layer], [0, 1, 2]);
      final wide = Diagram.parse('a -> b\na -> c').layout();
      expect({wide['b']!.column, wide['c']!.column}, {0, 1});
    });

    test('every template parses, has unique places and exports to Mermaid', () {
      expect(diagramTemplates.keys.toSet(), diagramKinds.toSet());
      for (final t in diagramTemplates.entries) {
        final d = Diagram.parse(t.value);
        expect(d.edges, isNotEmpty, reason: t.key);
        expect(d.layout().values.toSet().length, d.nodes.length, reason: t.key);
        expect(d.toMermaid(), startsWith('flowchart TD\n'));
      }
      expect(Diagram.parse('a: say "hi" -> b').toMermaid(), isNot(contains('"hi"')));
    });
  });

  group('learning', () {
    test('steps, practical understanding and exercises', () {
      final t = {'understoodOn': '2026-01-01', 'implementedOn': '2026-01-03', 'exercises': '[x] Launch an instance\n- [ ] Attach a volume\nStop it'};
      expect(Learning.next(t), LearningStage.visualize);
      expect(Learning.isPractical(t), isFalse);
      expect(Learning.isPractical({...t, 'explainedOn': '2026-01-04'}), isTrue);
      final e = Learning.exercises(t);
      expect(e, [(text: 'Launch an instance', done: true), (text: 'Attach a volume', done: false), (text: 'Stop it', done: false)]);
      expect(Learning.exercises({'exercises': Learning.writeExercises(e)}), e);
    });

    test('revision interval grows with success and resets after a low score', () {
      final today = DateTime(2026, 3, 10);
      expect(Learning.nextRevision(today, null, 90), DateTime(2026, 3, 13));
      expect(Learning.nextRevision(today, DateTime(2026, 3, 1), 60), DateTime(2026, 3, 28));
      expect(Learning.nextRevision(today, DateTime(2026, 3, 1), 59), DateTime(2026, 3, 13));
      expect(Learning.nextRevision(today, DateTime(2025, 3, 1), 100), DateTime(2026, 7, 8));
    });

    test('study minutes about a term use names and notes', () {
      final s = DataSnapshot({
        EntityType.skill: [{'id': 'k1', 'name': 'AWS'}, {'id': 'k2', 'name': 'SQL'}],
        EntityType.studySession: [
          {'id': '1', 'skillId': 'k1', 'startUtc': '2026-03-01T06:00:00Z', 'durationMinutes': 40},
          {'id': '2', 'skillId': 'k2', 'startUtc': '2026-03-02T06:00:00Z', 'durationMinutes': 30, 'notes': 'RDS on aws'},
          {'id': '3', 'skillId': 'k2', 'startUtc': '2026-03-03T06:00:00Z', 'durationMinutes': 25},
        ],
      });
      expect(Learning.minutesOn(s, 'AWS'), 70);
      expect(Learning.minutesOn(s, 'aws', from: DateTime(2026, 3, 2)), 30);
      expect(Learning.minutesOn(s, ''), 95);
    });

    test('job description analysis matches whole technology names', () {
      final skills = [{'id': '1', 'name': 'C#', 'proficiency': 4}, {'id': '2', 'name': 'Postgres', 'proficiency': 2}, {'id': '3', 'name': 'Java', 'proficiency': 5}];
      final m = analyseJob('3-5 years with C# and ASP.NET, PostgreSQL, k8s and JavaScript.', skills);
      expect(m.strong, ['C#']); // Java is not matched inside JavaScript
      expect(m.weak, ['Postgres']);
      expect(m.missing, unorderedEquals(['.NET', 'Kubernetes', 'JavaScript']));
      expect((m.coveragePercent, m.experience), (20, '3-5 years'));
      expect(analyseJob('We are a friendly team.', skills).coveragePercent, isNull);
    });

    test('skill matrix orders by gap, then demand', () {
      final s = DataSnapshot({
        EntityType.skill: [
          {'id': 'a', 'name': 'Linux', 'proficiency': 3, 'targetProficiency': 4},
          {'id': 'b', 'name': 'AWS', 'proficiency': 3, 'targetProficiency': 4, 'lastPracticedOn': '2026-01-01'},
          {'id': 'c', 'name': 'C#', 'proficiency': 5, 'targetProficiency': 4},
        ],
        EntityType.jobApplication: [{'id': 'j', 'stage': 'applied', 'requiredSkills': 'AWS, C#'}, {'id': 'k', 'stage': 'rejected', 'requiredSkills': 'Linux'}],
      });
      final r = SkillMatrix.rows(s, DateTime(2026, 3, 10));
      expect(r.map((x) => x.skill['name']), ['AWS', 'Linux', 'C#']);
      expect(r.first.reasons, ['1 level below target', 'asked for in 1 open application', 'not practised for 68 days', 'no hands-on topic yet']);
      expect(r.last.gap, 0);
    });
  });

  test('timeline and yearly events', () {
    final s = DataSnapshot({
      EntityType.lifeEvent: [
        {'id': 'b', 'title': 'Leap birthday', 'eventDate': '2000-02-29', 'kind': 'family', 'repeatsYearly': true},
        {'id': 'x', 'title': 'Trip', 'eventDate': '2026-02-20', 'kind': 'travel'},
      ],
      EntityType.employment: [{'id': 'e', 'companyName': 'Acme', 'role': 'Dev', 'startDate': '2024-01-01'}],
      EntityType.salaryRecord: [{'id': 's', 'effectiveDate': '2025-01-01', 'annualMinor': 12345600}],
    });
    final t = buildTimeline(s);
    expect(t.map((e) => e.id), ['x', 's', 'e', 'b']);
    expect(t.map((e) => '${e.title}${e.detail}').join(), isNot(contains('123456')));
    final up = upcomingLifeEvents(s, DateTime(2026, 2, 10));
    expect(up.map((e) => (e.event['id'], e.date, e.years)), [('x', DateTime(2026, 2, 20), null), ('b', DateTime(2026, 2, 28), 26)]);
  });
}
