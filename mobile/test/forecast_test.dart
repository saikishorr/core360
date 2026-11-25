import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/forecast.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/widgets.dart';
import 'package:core360/features/shiftwork/forecast_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/ForecastTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  final sleeps = [
    (DateTime(2026, 3, 10), 450), // crosses midnight, counted once on the wake-up date
    (DateTime(2026, 3, 11), 300),
    (DateTime(2026, 3, 11), 60), // nap on the same wake-up date
    (DateTime(2026, 3, 12), 540),
    (DateTime(2026, 3, 5), 100), // outside the window
  ];

  test('sleep debt sums by wake date and lets oversleep repay', () {
    final r = SleepDebt.compute(sleeps, DateTime(2026, 3, 12), 480);
    expect((r.debtMinutes, r.loggedDays, r.sleptMinutes), (90, 3, 1350));
  });

  test('sleep debt treats missing days as unknown', () {
    final later = SleepDebt.compute(sleeps, DateTime(2026, 3, 16), 480);
    expect((later.debtMinutes, later.loggedDays), (90, 3));
    final edge = SleepDebt.compute(sleeps, DateTime(2026, 3, 17), 480);
    expect((edge.debtMinutes, edge.loggedDays), (60, 2));
    expect(SleepDebt.compute([(DateTime(2026, 3, 12), 600)], DateTime(2026, 3, 12), 480).debtMinutes, 0);
    expect(SleepDebt.compute(const [], DateTime(2026, 3, 12), 480).loggedDays, 0);
  });

  String points(ForecastResult r) => r.reasons.map((x) => '${x.key}:${x.points}').join(',');

  test('forecast rule vectors', () {
    final vectors = <(int?, int, int, int?, int?, int, int?, ForecastLevel, int, String)>[
      (470, 30, 7, 600, 900, 4, 38, ForecastLevel.high, 3, 'lastSleep:1,sleepDebt:1,awake:0,recovery:0,history:1'),
      (280, 320, 7, 1140, 420, 3, 22, ForecastLevel.low, -9, 'lastSleep:-2,sleepDebt:-2,awake:-2,recovery:-2,history:-1'),
      (430, 90, 5, 800, 600, 2, 30, ForecastLevel.medium, -1, 'lastSleep:0,sleepDebt:0,awake:0,recovery:-1,history:0'),
      (null, 0, 1, null, null, 0, null, ForecastLevel.medium, 0, 'lastSleep:0,sleepDebt:0'),
      (450, 60, 7, 840, 660, 3, 36, ForecastLevel.high, 2, 'lastSleep:1,sleepDebt:0,awake:0,recovery:0,history:1'),
      (419, 120, 4, null, null, 0, null, ForecastLevel.low, -2, 'lastSleep:-1,sleepDebt:-1'),
    ];
    for (final (last, debt, logged, awake, gap, count, avg, level, score, expected) in vectors) {
      final r = EnergyForecast.evaluate(ForecastInput(
        sleepTargetMinutes: 480,
        lastSleepMinutes: last,
        debtMinutes: debt,
        loggedDays: logged,
        awakeAtShiftEndMinutes: awake,
        recoveryGapMinutes: gap,
        similarCount: count,
        similarAverageTenths: avg,
      ));
      expect((r.level, r.score, points(r)), (level, score, expected));
    }
  });

  test('forecast reasons show the numbers', () {
    final r = EnergyForecast.evaluate(const ForecastInput(
        sleepTargetMinutes: 480, lastSleepMinutes: 470, debtMinutes: 30, loggedDays: 7, awakeAtShiftEndMinutes: 600, recoveryGapMinutes: 900, similarCount: 4, similarAverageTenths: 38));
    expect(r.reasons.map((x) => x.text), [
      'Last sleep 7h 50m vs your 8h target',
      '7-day sleep debt 30m (7 of 7 days logged)',
      'About 10h awake by the end of the shift',
      '15h since your previous shift ended',
      'Your 4 check-ins after similar sleep averaged 3.8/5',
    ]);
    expect(EnergyForecast.evaluate(const ForecastInput(sleepTargetMinutes: 480, debtMinutes: 0, loggedDays: 1)).reasons[1].text, 'Sleep logged on only 1 of the last 7 days');
  });

  test('similar history uses the sleep band and integer average', () {
    expect(EnergyForecast.similar([(280, 2), (290, 1), (450, 4), (200, 3)], 250), (3, 20));
    expect(EnergyForecast.similar([(480, 4), (500, 3), (430, 4)], 470), (3, 37));
    expect(EnergyForecast.similar([(480, 4)], null), (0, null));
    expect(EnergyForecast.similar([(480, 4)], 200), (0, null));
  });

  test('forecast for an overnight shift after day sleep', () {
    Map<String, dynamic> sleep(String date, String start, String end) => {
          'date': date,
          'metric': 'sleep',
          'value': DateTime.parse(end).difference(DateTime.parse(start)).inMinutes,
          'startUtc': start,
          'endUtc': end,
        };
    final previous = {'id': 'p', 'status': 'scheduled', 'startUtc': '2026-03-11T15:30:00Z', 'endUtc': '2026-03-11T23:30:00Z'};
    final shift = {'id': 's', 'status': 'scheduled', 'startUtc': '2026-03-12T15:30:00Z', 'endUtc': '2026-03-12T23:30:00Z'};
    final cancelled = {'id': 'c', 'status': 'cancelled', 'startUtc': '2026-03-12T05:00:00Z', 'endUtc': '2026-03-12T09:00:00Z'};
    final health = [
      sleep('2026-03-10', '2026-03-10T00:00:00Z', '2026-03-10T08:00:00Z'),
      sleep('2026-03-11', '2026-03-11T01:00:00Z', '2026-03-11T07:40:00Z'),
      sleep('2026-03-12', '2026-03-12T01:30:00Z', '2026-03-12T08:30:00Z'),
      {'date': '2026-03-12', 'metric': 'weight', 'value': 70},
    ];
    final checkIns = [
      {'atUtc': '2026-03-10T18:00:00Z', 'level': 4},
      {'atUtc': '2026-03-10T22:00:00Z', 'level': 3},
      {'atUtc': '2026-03-11T20:00:00Z', 'level': 2},
      {'atUtc': '2026-03-12T12:00:00Z', 'level': 4},
      {'atUtc': '2026-03-12T16:00:00Z', 'level': 1},
    ];
    final r = EnergyForecast.forShift(shift, [previous, shift, cancelled], health, checkIns, 480, DateTime(2026, 3, 12));
    expect(points(r), 'lastSleep:0,sleepDebt:-1,awake:-1,recovery:0,history:1');
    expect(r.level, ForecastLevel.medium);
    expect(r.reasons[1].text, '7-day sleep debt 2h 20m (3 of 7 days logged)');
    expect(r.reasons[3].text, '16h since your previous shift ended');
  });

  group('device', () {
    final (start, end) = ShiftCalc.interval(DateTime(2030, 1, 10), '21:00:00', '05:00:00');
    final shift = {'id': 'sh', 'shiftDate': '2030-01-10', 'status': 'scheduled', 'startUtc': AppTime.isoUtc(start), 'endUtc': AppTime.isoUtc(end)};
    final sleepEnd = start.subtract(const Duration(hours: 11));
    final shortSleep = {
      'id': 'sl', 'date': AppTime.isoDate(AppTime.dateOnly(AppTime.local(sleepEnd))), 'metric': 'sleep', 'value': 240,
      'startUtc': AppTime.isoUtc(sleepEnd.subtract(const Duration(hours: 4))), 'endUtc': AppTime.isoUtc(sleepEnd),
    };
    final data = {EntityType.workShift: [shift], EntityType.healthRecord: [shortSleep], EntityType.planningProfile: [{'id': 'pp', 'sleepTargetMinutes': 450}]};
    final now = start.subtract(const Duration(hours: 3));

    test('pre-shift forecast notification is opt-in, 90 minutes before, with the reasons', () {
      expect(planNotifications(data, const NotificationPrefs(), now).where((n) => n.category == NotifyCategory.forecast), isEmpty);
      final n = planNotifications(data, const NotificationPrefs(enabledOptIn: {NotifyCategory.forecast}), now).singleWhere((n) => n.category == NotifyCategory.forecast);
      expect(n.whenUtc.isAtSameMomentAs(start.subtract(const Duration(minutes: 90))), isTrue);
      expect(n.title, 'Energy forecast: low'); // 4h vs 7h 30m target (−2), 19h awake by shift end (−2)
      expect(n.body, 'Last sleep 4h vs your 7h 30m target · About 19h awake by the end of the shift');
      expect(n.route, '/forecast');
      final far = planNotifications(data, const NotificationPrefs(enabledOptIn: {NotifyCategory.forecast}), start.subtract(const Duration(hours: 40)));
      expect(far.where((n) => n.category == NotifyCategory.forecast), isEmpty); // recomputed closer to the shift
    });

    testWidgets('dashboard card shows the level and every reason, hidden without shifts', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ForecastCard(snapshot: DataSnapshot(data), nowUtc: now))));
      expect(find.text('Low energy expected'), findsOneWidget);
      expect(find.text('Last sleep 4h vs your 7h 30m target'), findsOneWidget);
      expect(find.text('−2'), findsNWidgets(2));
      expect(find.textContaining('Sleep debt 3h 30m'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ForecastCard(snapshot: DataSnapshot({}), nowUtc: now))));
      expect(find.byType(AppCard), findsNothing);
    });

    test('planning profile is stored and queued for sync like any record', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final store = LocalStore(db);
      await store.save(EntityType.planningProfile, {'sleepTargetMinutes': 420, 'commuteMinutes': 50});
      expect((await db.select(db.outbox).get()).map((o) => o.entityType), ['PlanningProfile']);
      final all = await store.all(EntityType.planningProfile);
      expect(Planning.sleepTarget(DataSnapshot({EntityType.planningProfile: all})), 420);
      expect(Planning.sleepTarget(DataSnapshot({})), 480);
      await db.close();
    });
  });
}
