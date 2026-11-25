import 'package:core360/core/domain/dev_insights.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Same scenario as backend/tests/Core360.IntegrationTests/DevDeskInsightTests.cs, plus the stale-project rule and actions.
void main() {
  setUpAll(() => AppTime.init());

  test('DevDesk rules: titles, explanations and approval-only actions', () {
    final now = AppTime.nowUtc();
    final today = AppTime.today();
    String iso(DateTime d) => AppTime.isoUtc(d);
    String date(DateTime d) => AppTime.isoDate(d);
    final shiftDay = today.add(const Duration(days: 2));
    final s = DataSnapshot({
      EntityType.project: [
        {'id': 'p', 'name': 'Cinebook', 'status': 'active', 'budgetMinor': 100000, 'createdAtUtc': iso(now), 'updatedAtUtc': iso(now)},
        {'id': 'old', 'name': 'Old app', 'status': 'active', 'createdAtUtc': iso(now.subtract(const Duration(days: 60))), 'updatedAtUtc': iso(now.subtract(const Duration(days: 40)))},
      ],
      EntityType.devIssue: [
        {'id': 'b1', 'projectId': 'p', 'title': 'Payments fail', 'severity': 'critical', 'status': 'open', 'reportedAtUtc': iso(now.subtract(const Duration(days: 5)))},
        {'id': 'b2', 'projectId': 'p', 'title': 'Fresh critical', 'severity': 'critical', 'status': 'open', 'reportedAtUtc': iso(now.subtract(const Duration(hours: 3)))},
      ],
      EntityType.transaction: [
        {'transactionType': 'expense', 'status': 'cleared', 'amountMinor': 95000, 'projectId': 'p'},
      ],
      EntityType.infraAsset: [
        {'id': 'd1', 'kind': 'domain', 'name': 'cinebook.in', 'renewalDate': date(today.add(const Duration(days: 5))), 'reminderDaysBefore': 30, 'autoRenew': false},
        {'id': 'd2', 'kind': 'domain', 'name': 'auto.in', 'renewalDate': date(today.add(const Duration(days: 5))), 'reminderDaysBefore': 30, 'autoRenew': true},
      ],
      EntityType.taskItem: [
        {'id': 't1', 'title': 'Seat map', 'projectId': 'p', 'estimatedMinutes': 60, 'status': 'inProgress'},
        for (final n in ['Booking', 'Refunds', 'Offers']) {'id': n, 'title': n, 'projectId': 'p', 'kind': 'feature', 'status': 'done'},
        {'id': 't2', 'title': 'Migrate payments', 'projectId': 'p', 'estimatedMinutes': 180, 'status': 'todo', 'dueAtUtc': iso(AppTime.toUtc(DateTime(shiftDay.year, shiftDay.month, shiftDay.day, 15, 30)))},
      ],
      EntityType.devTimeEntry: [
        {'projectId': 'p', 'taskItemId': 't1', 'state': 'stopped', 'startedAtUtc': iso(now.subtract(const Duration(hours: 3))), 'accumulatedSeconds': 5400},
      ],
      EntityType.backupSchedule: [
        {'id': 'bk', 'name': 'Nightly', 'frequency': 'daily', 'lastSucceededOn': date(today.subtract(const Duration(days: 4)))},
      ],
      EntityType.databaseInstance: [
        {'id': 'db', 'name': 'prod-db', 'engine': 'postgreSql', 'environmentKind': 'production'},
      ],
      EntityType.workShift: [
        {'shiftDate': date(shiftDay), 'status': 'scheduled'},
      ],
    });
    final list = devInsights(s, now);
    final byTitle = {for (final i in list) i.title: i};
    expect(byTitle.keys.toSet(), {
      'No activity on Old app for 40 days',
      'Critical bug still open: Payments fail',
      'Cinebook has used 95% of its budget',
      'cinebook.in renews in 5 day(s)',
      'Seat map is over its estimate',
      'Backup overdue: Nightly',
      'No backup schedule for prod-db',
      '3 finished item(s) in Cinebook are not released',
      'Migrate payments is due on a shift day',
    });
    expect(byTitle['No activity on Old app for 40 days']!.action!.record['status'], 'onHold');
    expect(byTitle['Critical bug still open: Payments fail']!.action!.record['title'], 'Fix: Payments fail');
    expect(byTitle['Seat map is over its estimate']!.action!.record['estimatedMinutes'], 120); // 90 × 1.25 = 112.5 → 120
    expect(byTitle['3 finished item(s) in Cinebook are not released']!.action!.record['versionName'], '0.1.0');
    final moved = byTitle['Migrate payments is due on a shift day']!.action!.record;
    expect(AppTime.dateOnly(AppTime.local(DateTime.parse(moved['dueAtUtc'] as String))), shiftDay.add(const Duration(days: 1)));
    expect(byTitle['Cinebook has used 95% of its budget']!.action, isNull, reason: 'information only');
    expect(list.every((i) => i.explanation.isNotEmpty), isTrue);
    expect([reEstimate(90), reEstimate(61), reEstimate(15)], [120, 90, 30]);
  });
}
