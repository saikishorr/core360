import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/monitoring.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/monitor_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/MonitorTests.cs (MonitorMath).
void main() {
  setUpAll(() => AppTime.init());

  test('is up, due, incident evaluation and uptime', () {
    const up = [(200, null, true), (301, null, true), (404, null, false), (503, null, false), (204, 204, true), (200, 204, false), (null, null, false)];
    for (final (s, e, expected) in up) {
      expect(MonitorMath.isUp(s, e), expected, reason: '$s/$e');
    }
    final now = DateTime.utc(2026, 3, 10, 12);
    expect(MonitorMath.isDue(null, 15, now), isTrue);
    expect(MonitorMath.isDue(now.subtract(const Duration(minutes: 14)), 15, now), isFalse);
    expect(MonitorMath.isDue(now.subtract(const Duration(minutes: 15)), 15, now), isTrue);
    expect(MonitorMath.isDue(now.subtract(const Duration(minutes: 5)), 1, now), isTrue);
    expect(MonitorMath.isDue(now.subtract(const Duration(minutes: 4)), 1, now), isFalse);
    expect(MonitorMath.evaluate(0, false, 3, false), (1, false, false));
    expect(MonitorMath.evaluate(2, false, 3, false), (3, true, false));
    expect(MonitorMath.evaluate(3, false, 3, true), (4, false, false));
    expect(MonitorMath.evaluate(4, true, 3, true), (0, false, true));
    expect(MonitorMath.evaluate(0, true, 3, false), (0, false, false));
    expect(MonitorMath.evaluate(0, false, 0, false), (1, true, false));
    expect([MonitorMath.uptimePermille(0, 0), MonitorMath.uptimePermille(5, 5), MonitorMath.uptimePermille(2, 3)], [null, 1000, 666]);
    expect([uptimeLabel(null), uptimeLabel(666), uptimeLabel(1000)], ['No data', '66.6%', '100.0%']);
    expect([monitorUrlError('https://ok.example.com'), monitorUrlError('http://localhost:3000'), monitorUrlError('https://a:b@x.com'), monitorUrlError('x.com')], [null, isNotNull, isNotNull, isNotNull]);
  });

  final now = AppTime.nowUtc();
  String ago(int minutes) => AppTime.isoUtc(now.subtract(Duration(minutes: minutes)));
  final ep = {'id': 'm', 'name': 'Cinebook API', 'targetUrl': 'https://api.example.com/health', 'isEnabled': true, 'intervalMinutes': 15, 'failureThreshold': 2};
  final results = [
    {'endpointId': 'm', 'checkedAtUtc': ago(5), 'isUp': false, 'error': 'Timed out', 'durationMs': 15000},
    {'endpointId': 'm', 'checkedAtUtc': ago(20), 'isUp': false, 'statusCode': 503, 'durationMs': 300},
    {'endpointId': 'm', 'checkedAtUtc': ago(35), 'isUp': true, 'statusCode': 200, 'durationMs': 100, 'sslExpiresAtUtc': AppTime.isoUtc(now.add(const Duration(days: 10, hours: 1)))},
    {'endpointId': 'm', 'checkedAtUtc': ago(50), 'isUp': true, 'statusCode': 200, 'durationMs': 200},
    {'endpointId': 'other', 'checkedAtUtc': ago(5), 'isUp': true, 'statusCode': 200, 'durationMs': 1},
  ];
  final incidents = [
    {'endpointId': 'm', 'startedAtUtc': ago(5), 'failedChecks': 2, 'reason': 'Timed out'},
  ];

  test('status comes only from recorded checks', () {
    final st = monitorStatus(ep, results, incidents, now);
    expect((st.state, st.uptime24hPermille, st.averageMs, st.sslDaysLeft, st.recent.length), (MonitorState.down, 500, 150, 10, 4));
    expect(monitorStatus(ep, results, const [], now).state, MonitorState.failing);
    expect(st.longWindowLabel(now), startsWith('since '), reason: 'only 50 minutes of checks are kept here');
    expect(monitorStatus(ep, [{'endpointId': 'm', 'checkedAtUtc': AppTime.isoUtc(now.subtract(const Duration(days: 8))), 'isUp': true}], const [], now).longWindowLabel(now), '7 days');
    expect(monitorStatus(ep, const [], const [], now).state, MonitorState.noData);
    expect(monitorStatus({...ep, 'isEnabled': false}, results, incidents, now).state, MonitorState.paused);
  });

  test('an old result is not shown as the current state', () {
    Json check(int minutes, bool up) => {'endpointId': 'm', 'checkedAtUtc': ago(minutes), 'isUp': up};
    final old = monitorStatus({...ep, 'intervalMinutes': 15}, [check(61, true)], const [], now);
    expect((old.state, old.lastKnown), (MonitorState.stale, MonitorState.up));
    expect(monitorStatus({...ep, 'intervalMinutes': 15}, [check(59, true)], const [], now).state, MonitorState.up);
    expect(monitorStatus({...ep, 'intervalMinutes': 60}, [check(179, false)], const [], now).state, MonitorState.failing);
    final down = monitorStatus({...ep, 'intervalMinutes': 60}, [check(181, false)], incidents, now);
    expect((down.state, down.lastKnown, down.openIncident != null), (MonitorState.stale, MonitorState.down, true));
    expect(monitorStatus({...ep, 'isEnabled': false}, [check(500, true)], const [], now).state, MonitorState.paused);
  });

  test('down and SSL reminders after sync', () {
    final planned = planNotifications({
      EntityType.monitoredEndpoint: [ep],
      EntityType.monitorResult: results,
      EntityType.monitorIncident: incidents,
    }, const NotificationPrefs(), now, horizon: const Duration(days: 2));
    final m = planned.where((n) => n.category == NotifyCategory.monitoring).toList();
    expect(m.map((n) => n.title).toList()..sort(), ['Cinebook API is down', 'SSL certificate for Cinebook API expires in 10 day(s)']);
    expect(m.every((n) => n.route == '/dev/monitors/m'), isTrue);
  });

  testWidgets('monitor tile shows real status and uptime', (tester) async {
    final s = DataSnapshot({EntityType.monitoredEndpoint: [ep], EntityType.monitorResult: results, EntityType.monitorIncident: incidents});
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: MonitorTile(endpoint: ep, snapshot: s))));
    expect(find.text('Cinebook API'), findsOneWidget);
    expect(find.textContaining('Down · checked'), findsOneWidget);
    expect(find.textContaining('24 h 50.0%'), findsOneWidget);
    expect(find.textContaining('SSL expires in 10 d'), findsOneWidget);
    final none = DataSnapshot({EntityType.monitoredEndpoint: [ep]});
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: MonitorTile(endpoint: ep, snapshot: none))));
    expect(find.text('No checks yet'), findsOneWidget);
  });
}
