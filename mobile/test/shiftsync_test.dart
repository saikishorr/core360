import 'package:core360/features/shiftwork/shiftsync_panel.dart';
import 'package:core360/core/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/shiftsync.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime at(int h, [int m = 0]) => DateTime.utc(2026, 12, 14, h, m);
Json shift() => {
  'id': '11111111-1111-1111-1111-111111111111',
  'shiftDate': '2026-12-14',
  'status': 'scheduled',
  'startUtc': at(12).toIso8601String(),
  'endUtc': at(22).toIso8601String(),
  'cabPickupUtc': at(10, 30).toIso8601String(),
  'preparationMinutes': 45,
};
void main() {
  setUp(() => AppTime.init());
  test('completed routine reminders are removed from the next plan', () {
    final data = <EntityType, List<Json>>{
      EntityType.calendarEvent: [{'id': 'completed', 'title': 'Meal', 'startUtc': at(12).toIso8601String(), 'endUtc': at(13).toIso8601String(), 'reminderMinutesBefore': 15}],
    };
    expect(planNotifications(data, const NotificationPrefs(), at(10)), hasLength(1));
    data[EntityType.routineLog] = [{'calendarEventId': 'completed', 'status': 'done'}];
    expect(planNotifications(data, const NotificationPrefs(), at(10)), isEmpty);
  });
  test('shared planning energy vectors', () {
    expect(ShiftSyncCalc.planningEnergy(null, null, 480, 480), 3);
    expect(ShiftSyncCalc.planningEnergy(4, 240, 480, 660), 2);
    expect(ShiftSyncCalc.planningEnergy(1, 120, 480, 720), 1);
    expect(ShiftSyncCalc.planningEnergy(5, 480, 480, 480), 5);
  });
  test('elapsed generated task is replanned; completed and locked work stays fixed', () {
    final task = <String, dynamic>{'id': 'task', 'title': 'Study', 'status': 'todo', 'estimatedMinutes': 30, 'dueAtUtc': at(8).toIso8601String()};
    final event = <String, dynamic>{'id': 'event', 'taskId': 'task', 'title': 'Study', 'description': 'ShiftSync plan', 'startUtc': at(7).toIso8601String(), 'endUtc': at(8).toIso8601String()};
    final p = proposeShiftDay([], [event], [task], at(10));
    expect(p.taskIds, contains('task'));
    expect(p.plan.blocks.single.startUtc, at(10));
    expect(isMovableShiftTask({...event, 'isUserEdited': true}, {task.id: task}, at(10)), isFalse);
    expect(isMovableShiftTask(event, {task.id: {...task, 'status': 'done'}}, at(10)), isFalse);
    expect(isMovableShiftTask(event, {task.id: task}, at(7,30)), isFalse);
  });
  test('task fixed on another day is not proposed today', () {
    final tomorrow = at(10).add(const Duration(days: 2));
    final proposal = proposeShiftDay(
      [],
      [
        {
          'id': 'event',
          'title': 'Reserved tomorrow',
          'taskId': 'task',
          'startUtc': tomorrow.toIso8601String(),
          'endUtc': tomorrow.add(const Duration(minutes: 30)).toIso8601String(),
        },
      ],
      [
        {
          'id': 'task',
          'title': 'Reserved tomorrow',
          'status': 'todo',
          'estimatedMinutes': 30,
        },
      ],
      at(10),
    );
    expect(proposal.plan.blocks, isEmpty);
    expect(proposal.plan.unscheduled, isEmpty);
  });
  test('shared return default advances calendar date across fall back', () {
    AppTime.setZone('America/New_York');
    final defaults = ShiftSyncCalc.cabDefaults(
      {'cabReturnTime': '00:00:00'},
      DateTime(2026, 11, 1),
      DateTime.utc(2026, 11, 1, 4, 30),
    );
    expect(defaults.utc('cabReturnUtc'), DateTime.utc(2026, 11, 2, 5));
  });
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'ShiftSync keeps phone overview simple and reveals settings $brightness',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final store = LocalStore(db);
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(() async {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await db.close();
        });
        final now = AppTime.nowUtc();
        final s = {
          ...shift(),
          'cabPickupUtc': now
              .add(const Duration(minutes: 30))
              .toIso8601String(),
          'startUtc': now.add(const Duration(hours: 2)).toIso8601String(),
          'endUtc': now.add(const Duration(hours: 10)).toIso8601String(),
        };
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              localStoreProvider.overrideWithValue(store),
            ],
            child: MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ShiftSyncPanel(
                    shifts: [s],
                    events: const [],
                    tasks: const [],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('ShiftSync'), findsOneWidget);
        expect(find.textContaining('Daily capacity score:'), findsNothing);
        expect(find.text('Delay 15 min'), findsNothing);
        expect(find.text('Approve task plan'), findsNothing);
        expect(find.textContaining('Cab in '), findsOneWidget);
        expect(find.text('Edit shift'), findsOneWidget);
        await tester.tap(find.text('Cab changes'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Delay 15 min'), findsOneWidget);
        await tester.tap(find.text('Cab changes'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.ensureVisible(find.text('Planning & settings'));
        await tester.tap(find.text('Planning & settings'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Daily capacity score: incomplete'), findsOneWidget);
        expect(find.text('Approve task plan'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('compact overview shows saved tasks without planning controls', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final now = AppTime.nowUtc();
    await tester.pumpWidget(ProviderScope(overrides: [databaseProvider.overrideWithValue(db)], child: MaterialApp(home: Scaffold(body: ShiftSyncPanel(
      compact: true, shifts: const [],
      tasks: const [{'id': 'saved-task', 'title': 'Saved study', 'status': 'todo', 'estimatedMinutes': 30}],
      events: [{'id': 'saved-event', 'title': 'Saved study', 'taskId': 'saved-task', 'description': 'ShiftSync plan', 'startUtc': now.subtract(const Duration(minutes: 1)).toIso8601String(), 'endUtc': now.add(const Duration(minutes: 29)).toIso8601String()}],
    )))));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Saved study'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Open ShiftSync'), findsOneWidget);
    expect(find.text('Planning & settings'), findsNothing);
    expect(find.text('Edit shift'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('stale task duration rejects an approved proposal', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    addTearDown(db.close);
    await store.save(EntityType.calendarEvent, {
      'id': 'sleep',
      'title': 'Sleep',
      'routineKind': 'sleep',
      'startUtc': at(0).toIso8601String(),
      'endUtc': at(8).toIso8601String(),
    }, runHooks: false);
    final task = await store.save(EntityType.taskItem, {
      'id': 'task',
      'title': 'Study',
      'status': 'todo',
      'estimatedMinutes': 30,
    }, runHooks: false);
    final proposal = proposeShiftDay(
      [],
      await store.all(EntityType.calendarEvent),
      [task],
      at(9),
    );
    await store.save(EntityType.taskItem, {
      ...task,
      'estimatedMinutes': 60,
    }, runHooks: false);
    await expectLater(
      applyShiftPlan(
        store,
        proposal.plan,
        proposal.taskIds,
        '2026-12-14',
        nowUtc: at(9),
      ),
      throwsStateError,
    );
    expect(await store.all(EntityType.calendarEvent), hasLength(1));
  });
  test('shared capacity score marks unknown inputs incomplete', () {
    expect(ShiftSyncCalc.capacityScore(null, 480, 4, 240, 480), isNull);
    expect(ShiftSyncCalc.capacityScore(480, 480, 4, 240, 480), 92);
    expect(ShiftSyncCalc.capacityScore(240, 480, 2, 180, 630), 46);
  });
  test('approved task plans undo and preserve actuals', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    addTearDown(db.close);
    await store.save(EntityType.calendarEvent, {
      'id': 'sleep',
      'title': 'Sleep',
      'routineKind': 'sleep',
      'startUtc': at(0).toIso8601String(),
      'endUtc': at(8).toIso8601String(),
    }, runHooks: false);
    await store.save(EntityType.taskItem, {
      'id': 'task',
      'title': 'Study',
      'status': 'todo',
      'priority': 'high',
      'estimatedMinutes': 30,
    }, runHooks: false);
    final proposal = proposeShiftDay(
      [],
      await store.all(EntityType.calendarEvent),
      await store.all(EntityType.taskItem),
      at(9),
    );
    await applyShiftPlan(
      store,
      proposal.plan,
      proposal.taskIds,
      '2026-12-14',
      nowUtc: at(9),
    );
    expect(await store.all(EntityType.calendarEvent), hasLength(2));
    expect(await undoShiftPlan(store), isTrue);
    expect(await store.all(EntityType.calendarEvent), hasLength(1));
    expect((await store.get(EntityType.taskItem, 'task'))!['status'], 'todo');
  });
  test('shared cab example and countdown boundaries', () {
    expect(ShiftSyncCalc.reminder(at(10, 30), 30), at(10));
    expect(
      ShiftSyncCalc.protected(shift())
          .singleWhere((b) => b.id == 'preparation')
          .startUtc,
      at(9, 45),
    );
    expect(ShiftSyncCalc.countdownSeconds(at(10, 30), at(10)), 1800);
    expect(ShiftSyncCalc.countdownSeconds(at(10, 30), at(11)), 0);
    expect(ShiftSyncCalc.countdownSeconds(at(10, 30), at(10, 30)), 0);
    expect(ShiftSyncCalc.reminder(at(10, 45), 30), at(10, 15));
    expect(
      ShiftSyncCalc.cabConflicts({
        ...shift(),
        'cabPickupUtc': at(23).toIso8601String(),
      }),
      hasLength(1),
    );
    expect(
      ShiftSyncCalc.cabConflicts({...shift(), 'cabCancelled': true}),
      isEmpty,
    );
    expect(
      ShiftSyncCalc.protected({...shift(), 'cabCancelled': true}),
      hasLength(1),
    );
    expect(ShiftSyncCalc.protected({...shift(), 'status': 'off'}), isEmpty);
  });
  test('shared capacity protects sleep and fixed blocks', () {
    final blocks = [
      ScheduleBlock('sleep', 'Sleep', at(0), at(8)),
      ScheduleBlock('work', 'Work', at(9), at(17)),
      ScheduleBlock('interview', 'Interview', at(16), at(18)),
    ];
    final plan = ShiftSyncCalc.plan(at(0), at(23), blocks, [
      ScheduleRequest('a', 'Study', 30, 4, deadlineUtc: at(9)),
      const ScheduleRequest('b', 'Too long', 600, 1),
    ]);
    expect(plan.conflicts, hasLength(1));
    expect(plan.unscheduled, ['b']);
    expect(plan.blocks.singleWhere((b) => b.id == 'a').startUtc, at(8, 10));
    expect(plan.blocks.singleWhere((b) => b.id == 'sleep').endUtc, at(8));
    expect(
      ShiftSyncCalc.plan(at(0), at(23), blocks, [
        const ScheduleRequest('a', 'Study', 30, 4, minEnergy: 5),
      ], energy: 2).unscheduled,
      ['a'],
    );
  });
  test(
    'reminders replace stable identity, respect quiet hours and cancellation',
    () {
      List<PlannedNotification> cab(
        Json s, [
        NotificationPrefs prefs = const NotificationPrefs(),
      ]) => planNotifications(
        {
          EntityType.workShift: [s],
        },
        prefs,
        at(8),
      ).where((n) => n.category == NotifyCategory.cab).toList();
      final original = cab(shift()).single;
      expect(original.whenUtc, at(10));
      expect(original.body, contains('30 minutes'));
      final delayed = cab({
        ...shift(),
        'cabPickupUtc': at(10, 45).toIso8601String(),
      }).single;
      expect(delayed.id, original.id);
      expect(delayed.whenUtc, at(10, 15));
      expect(cab({...shift(), 'cabCancelled': true}), isEmpty);
      expect(cab({...shift(), 'cabReminderEnabled': false}), isEmpty);
      const quiet = NotificationPrefs(
        quietStartMinutes: 15 * 60,
        quietEndMinutes: 17 * 60,
      );
      expect(cab(shift(), quiet), isEmpty);
      expect(
        cab({...shift(), 'cabQuietHoursException': true}, quiet),
        hasLength(1),
      );
    },
  );
  test('offline cab hooks are idempotent and cancellation removes generated blocks', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    addTearDown(db.close);
    await reconcileCab(store, shift());
    await reconcileCab(store, shift());
    expect(await store.all(EntityType.calendarEvent), hasLength(2));
    await reconcileCab(store, {
      ...shift(),
      'cabPickupUtc': at(10, 45).toIso8601String(),
    });
    final blocks = await store.all(EntityType.calendarEvent);
    expect(blocks, hasLength(2));
    expect(
      blocks
          .singleWhere((b) => b.str('title') == 'Preparation')
          .utc('startUtc'),
      at(10),
    );
    await reconcileCab(store, {...shift(), 'cabCancelled': true});
    expect(await store.all(EntityType.calendarEvent), isEmpty);
  });
}
