import 'package:core360/core/domain/dev_analytics.dart';
import 'package:core360/core/domain/dev_insights.dart';
import 'package:core360/core/domain/devdesk.dart';
import 'package:core360/core/domain/monitoring.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Worst-case personal scale: the DevDesk dashboard, rules and analytics stay well under a frame budget per change.
void main() {
  setUpAll(() => AppTime.init());

  test('summary, insights and analytics on a large dataset', () {
    final now = AppTime.nowUtc();
    String iso(DateTime d) => AppTime.isoUtc(d);
    final s = DataSnapshot({
      EntityType.project: [for (var p = 0; p < 50; p++) {'id': 'p$p', 'name': 'Project $p', 'status': 'active', 'budgetMinor': 100000, 'createdAtUtc': iso(now.subtract(const Duration(days: 90))), 'updatedAtUtc': iso(now)}],
      EntityType.taskItem: [
        for (var t = 0; t < 5000; t++)
          {'id': 't$t', 'title': 'Task $t', 'projectId': 'p${t % 50}', 'kind': t.isEven ? 'feature' : 'task', 'status': t % 3 == 0 ? 'done' : 'todo', 'estimatedMinutes': 60, 'dueAtUtc': iso(now.add(Duration(hours: t % 300))), 'updatedAtUtc': iso(now)},
      ],
      EntityType.devIssue: [for (var i = 0; i < 2000; i++) {'id': 'b$i', 'projectId': 'p${i % 50}', 'title': 'Bug $i', 'severity': i % 7 == 0 ? 'critical' : 'low', 'status': i.isEven ? 'open' : 'resolved', 'reportedAtUtc': iso(now.subtract(Duration(days: i % 30))), 'resolvedAtUtc': i.isEven ? null : iso(now)}],
      EntityType.devTimeEntry: [for (var e = 0; e < 3000; e++) {'projectId': 'p${e % 50}', 'taskItemId': 't${e % 5000}', 'state': 'stopped', 'startedAtUtc': iso(now.subtract(Duration(hours: e))), 'accumulatedSeconds': 1800}],
      EntityType.monitoredEndpoint: [for (var m = 0; m < 25; m++) {'id': 'm$m', 'name': 'Mon $m', 'isEnabled': true}],
      EntityType.monitorResult: [for (var r = 0; r < 7500; r++) {'endpointId': 'm${r % 25}', 'checkedAtUtc': iso(now.subtract(Duration(minutes: r))), 'isUp': r % 10 != 0, 'durationMs': 100}],
    });
    final watch = Stopwatch()..start();
    DevDeskMath.summary(s, AppTime.today(), now);
    final summaryMs = watch.elapsedMilliseconds;
    devInsights(s, now);
    final insightsMs = watch.elapsedMilliseconds - summaryMs;
    DevAnalytics.compute(s, AppTime.today(), now);
    for (final m in s[EntityType.monitoredEndpoint]) {
      monitorStatus(m, s[EntityType.monitorResult], const [], now);
    }
    final total = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print('DevDesk perf: summary ${summaryMs}ms, insights ${insightsMs}ms, total ${total}ms');
    expect(total, lessThan(2000));
  });
}
