import 'package:core360/core/domain/insights.dart';
import 'package:core360/core/domain/personal_insights.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/timeline.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(AppTime.init);

  test('due reviews, follow-ups, incidents, revisions, dates and instalments become recommendations', () {
    final s = DataSnapshot({
      EntityType.decisionEntry: [
        {'id': 'd1', 'title': 'Move to containers', 'reviewOn': '2026-02-10', 'expectedOutcome': 'Faster releases'},
        {'id': 'd2', 'title': 'Already reviewed', 'reviewOn': '2026-02-10', 'actualOutcome': 'Fine'},
        {'id': 'd3', 'title': 'Later', 'reviewOn': '2026-02-11'},
      ],
      EntityType.client: [
        {'id': 'c', 'name': 'Acme'},
      ],
      EntityType.clientInteraction: [
        {'id': 'i1', 'clientId': 'c', 'summary': 'Send the estimate', 'followUpOn': '2026-02-09'},
        {'id': 'i2', 'clientId': 'c', 'summary': 'Done', 'followUpOn': '2026-02-09', 'followUpDone': true},
      ],
      EntityType.serviceIncident: [
        {'id': 's1', 'title': 'Portal down', 'severity': 'high', 'status': 'investigating', 'startedAtUtc': '2026-02-10T02:00:00Z'},
        {'id': 's2', 'title': 'Old outage', 'severity': 'high', 'status': 'resolved', 'startedAtUtc': '2026-02-01T02:00:00Z'},
      ],
      EntityType.learningTopic: [
        {'id': 't1', 'title': 'VPC routing', 'nextRevisionDate': '2026-02-10'},
      ],
      EntityType.lifeEvent: [
        {'id': 'e1', 'title': 'Anniversary', 'eventDate': '2022-02-13', 'repeatsYearly': true},
        {'id': 'e2', 'title': 'Far away', 'eventDate': '2026-03-02'},
      ],
      EntityType.loan: [
        {'id': 'l', 'name': 'Bike loan'},
      ],
      EntityType.loanPayment: [
        {'id': 'p1', 'loanId': 'l', 'dueDate': '2026-02-09', 'amountMinor': 460000, 'status': 'due'},
        {'id': 'p2', 'loanId': 'l', 'dueDate': '2026-02-13', 'amountMinor': 460000, 'status': 'due'},
        {'id': 'p3', 'loanId': 'l', 'dueDate': '2026-02-14', 'amountMinor': 460000, 'status': 'due'},
      ],
      EntityType.jobApplication: [
        {'id': 'a1', 'jobTitle': 'Platform engineer', 'stage': 'applied', 'followUpAtUtc': '2026-02-10T12:00:00Z'},
        {'id': 'a2', 'jobTitle': 'Closed role', 'stage': 'rejected', 'followUpAtUtc': '2026-02-10T12:00:00Z'},
        {'id': 'a3', 'jobTitle': 'Tomorrow in India', 'stage': 'applied', 'followUpAtUtc': '2026-02-10T19:00:00Z'},
      ],
    });
    final now = DateTime.utc(2026, 2, 10, 4);
    final out = personalInsights(s, now);
    expect([for (final i in out) i.title], [
      'Open incident: Portal down',
      'EMI not marked as paid: Bike loan',
      'EMI due: Bike loan',
      'Follow up with Acme',
      'Follow up on your application: Platform engineer',
      'Look back on: Move to containers',
      'Time to revise: VPC routing',
      'Anniversary on 13 Feb 2026',
    ]);
    expect(out.first.level, InsightLevel.warning);
    expect(out.last.explanation, startsWith('4 year(s) since'));
    expect(out[5].explanation, contains('Faster releases'));
    expect(computeInsights(s, now).map((i) => i.title), containsAll([for (final i in out) i.title]));
  });

  // Shared vectors with backend LifeDatesTests.
  for (final (first, yearly, day, expected) in [
    ('2023-02-22', true, '2026-02-10', '2026-02-22'),
    ('2023-02-05', true, '2026-02-10', '2027-02-05'),
    ('2024-02-29', true, '2026-02-10', '2026-02-28'),
    ('2024-02-29', true, '2027-03-01', '2028-02-29'),
    ('2023-01-02', true, '2026-12-30', '2027-01-02'),
    ('2026-02-10', false, '2026-02-10', '2026-02-10'),
    ('2026-02-09', false, '2026-02-10', null),
    ('2028-05-01', true, '2026-02-10', '2028-05-01'),
  ]) {
    test('$first after $day is $expected', () {
      final s = DataSnapshot({EntityType.lifeEvent: [{'id': 'e', 'title': 'Event', 'eventDate': first, 'repeatsYearly': yearly}]});
      final next = upcomingLifeEvents(s, DateTime.parse(day), days: 1100).firstOrNull;
      expect(next == null ? null : AppTime.isoDate(next.date), expected);
    });
  }
}
