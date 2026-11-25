import 'package:core360/core/domain/dev_analytics.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/analytics_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());
  final today = DateTime(2026, 3, 20);
  final now = DateTime.utc(2026, 3, 20, 6);

  DataSnapshot data() => DataSnapshot({
        EntityType.project: [
          {'id': 'p', 'name': 'Core360', 'status': 'active'},
          {'id': 'q', 'name': 'Old', 'status': 'archived'},
        ],
        EntityType.taskItem: [
          {'id': 't1', 'title': 'Seat map', 'projectId': 'p', 'kind': 'feature', 'status': 'done', 'estimatedMinutes': 60, 'completedAtUtc': '2026-03-05T10:00:00Z'},
          {'id': 't2', 'projectId': 'p', 'kind': 'task', 'status': 'done', 'estimatedMinutes': 120, 'actualMinutes': 90, 'completedAtUtc': '2026-02-05T10:00:00Z'},
          {'id': 't3', 'projectId': 'p', 'kind': 'techDebt', 'status': 'todo', 'estimatedMinutes': 240},
          {'id': 't4', 'projectId': 'p', 'kind': 'techDebt', 'status': 'inProgress'},
          {'id': 't5', 'projectId': 'p', 'kind': 'task', 'status': 'done', 'estimatedMinutes': 30}, // no actual: not in accuracy
        ],
        EntityType.devTimeEntry: [
          {'projectId': 'p', 'taskItemId': 't1', 'state': 'stopped', 'startedAtUtc': '2026-03-04T10:00:00Z', 'accumulatedSeconds': 5400},
          {'projectId': 'p', 'state': 'stopped', 'startedAtUtc': '2026-01-10T10:00:00Z', 'accumulatedSeconds': 1800},
        ],
        EntityType.devIssue: [
          {'projectId': 'p', 'title': 'Crash', 'severity': 'critical', 'status': 'resolved', 'reportedAtUtc': '2026-03-01T00:00:00Z', 'resolvedAtUtc': '2026-03-01T02:00:00Z'},
          {'projectId': 'p', 'title': 'Typo', 'severity': 'low', 'status': 'closed', 'reportedAtUtc': '2026-02-01T00:00:00Z', 'resolvedAtUtc': '2026-02-02T00:00:00Z'},
          {'projectId': 'p', 'title': 'Slow', 'severity': 'high', 'status': 'resolved', 'reportedAtUtc': '2026-02-01T00:00:00Z', 'resolvedAtUtc': '2026-02-01T10:00:00Z'},
          {'projectId': 'p', 'title': 'Open one', 'severity': 'medium', 'status': 'open', 'reportedAtUtc': '2026-03-10T00:00:00Z'},
        ],
        EntityType.projectRelease: [
          {'projectId': 'p', 'versionName': '1.0.0', 'releasedOn': '2026-01-15', 'status': 'released'},
          {'projectId': 'p', 'versionName': '1.1.0', 'releasedOn': '2026-03-10', 'status': 'released'},
          {'projectId': 'p', 'versionName': '1.2.0', 'releasedOn': '2026-04-10', 'status': 'planned'},
        ],
        EntityType.projectMilestone: [
          {'projectId': 'p', 'title': 'Beta', 'isCompleted': true, 'completedAtUtc': '2026-03-02T00:00:00Z'},
        ],
      });

  test('analytics from records, with "no data" kept apart from zero', () {
    final a = DevAnalytics.compute(data(), today, now, projectId: 'p');
    expect((a.tasksDone, a.tasksPending), (3, 2));
    expect(a.medianResolutionMinutes, 600); // 120, 600, 1440 → 600
    expect(a.bugs.averageResolutionMinutes, 720);
    expect(a.severityAll, {'low': 1, 'medium': 1, 'high': 1, 'critical': 1});
    // t1: est 60, tracked 90 (over); t2: est 120, manual 90. t5 has no actual.
    expect((a.estimates.tasks, a.estimates.estimatedMinutes, a.estimates.actualMinutes, a.estimates.overruns, a.estimates.ratioPercent), (2, 180, 180, 1, 100));
    expect(a.releasesByMonth!.values.toList(), [0, 0, 0, 1, 0, 1]); // Oct..Mar; planned 1.2.0 not counted
    expect(a.minutesByMonth!.values.toList(), [0, 0, 0, 30, 0, 90]);
    expect((a.techDebtOpen, a.techDebtEstimateMinutes), (2, 240));
    expect([a.achievements.milestones, a.achievements.releases, a.achievements.majorBugsFixed, a.achievements.featuresShipped], [['Beta'], ['1.1.0'], ['Crash'], ['Seat map']]);
    expect(a.projects.single.trackedMinutes, 120);
    expect(a.projects.single.progressPercent, 60);

    final empty = DevAnalytics.compute(DataSnapshot({EntityType.project: [{'id': 'x', 'name': 'New', 'status': 'active'}]}), today, now);
    expect((empty.releasesByMonth, empty.minutesByMonth, empty.medianResolutionMinutes, empty.estimates.ratioPercent, empty.techDebtEstimateMinutes, empty.deployments.successRatePercent), (null, null, null, null, null, null));
    expect(empty.projects.single.progressPercent, isNull);
    expect(empty.projects.single.trackedMinutes, isNull);
    expect(DevAnalytics.median([5, 1, 3, 2]), 2);
  });

  testWidgets('analytics screen shows figures and "no data" labels', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [snapshotProvider.overrideWith((ref) => Stream.value(data()))],
      child: MaterialApp(theme: AppTheme.light(), home: const DevAnalyticsScreen()),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Engineering analytics'), findsOneWidget);
    expect(find.text('10h'), findsOneWidget); // median fix time
    expect(find.text('100%'), findsOneWidget); // estimate accuracy
    expect(find.text('No finished deployments recorded yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
