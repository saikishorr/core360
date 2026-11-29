import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/time_tracking.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/time_screens.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/TimeTrackingTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final t0 = DateTime.utc(2026, 3, 10, 18); // 23:30 IST
  const p = '00000000-0000-0000-0000-0000000000a1';

  test('start, pause, resume, stop', () {
    var e = TimeTracking.start(p, null, t0);
    expect((e['state'], e['accumulatedSeconds']), ('running', 0));
    expect(TimeTracking.elapsedSeconds(e, t0.add(const Duration(milliseconds: 90700))), 90);
    e = TimeTracking.pause(e, t0.add(const Duration(minutes: 10)));
    expect((e['state'], e['accumulatedSeconds'], e['lastResumedAtUtc']), ('paused', 600, null));
    expect(TimeTracking.elapsedSeconds(e, t0.add(const Duration(hours: 3))), 600);
    e = TimeTracking.pause(e, t0.add(const Duration(minutes: 11)));
    e = TimeTracking.resume(e, t0.add(const Duration(minutes: 15)));
    expect(TimeTracking.elapsedSeconds(e, t0.add(const Duration(minutes: 20))), 900);
    e = TimeTracking.stop(e, t0.add(const Duration(minutes: 25)));
    expect((e['state'], e['accumulatedSeconds'], e['stoppedAtUtc']), ('stopped', 1200, AppTime.isoUtc(t0.add(const Duration(minutes: 25)))));
    e = TimeTracking.resume(e, t0.add(const Duration(minutes: 30)));
    expect((e['state'], TimeTracking.minutes(e, t0.add(const Duration(hours: 5)))), ('stopped', 20));
    expect(TimeTracking.validate(e, t0.add(const Duration(hours: 1))), isEmpty);
  });

  test('validation vectors', () {
    final manual = TimeTracking.manual(p, null, t0, 45);
    expect((manual['accumulatedSeconds'], manual['stoppedAtUtc'], manual['isManual']), (2700, AppTime.isoUtc(t0.add(const Duration(minutes: 45))), true));
    expect(TimeTracking.validate(manual, t0.add(const Duration(hours: 1))), isEmpty);
    expect(TimeTracking.validate({...manual, 'accumulatedSeconds': 2701}, t0.add(const Duration(hours: 1))).keys, ['accumulatedSeconds']);
    expect(TimeTracking.validate(TimeTracking.manual(p, null, t0.add(const Duration(hours: 2)), 10), t0).keys, ['startedAtUtc']);
    expect(TimeTracking.validate({'state': 'running', 'startedAtUtc': AppTime.isoUtc(t0)}, t0).keys, ['lastResumedAtUtc']);
    expect(TimeTracking.validate({'state': 'stopped', 'startedAtUtc': AppTime.isoUtc(t0), 'stoppedAtUtc': AppTime.isoUtc(t0.subtract(const Duration(minutes: 1)))}, t0).keys, ['stoppedAtUtc']);
    expect(TimeTracking.validate({'state': 'paused', 'startedAtUtc': AppTime.isoUtc(t0), 'accumulatedSeconds': maxEntrySeconds + 1}, t0).keys, ['accumulatedSeconds']);
  });

  test('summary by local start day, project and task; task actuals', () {
    const p2 = '00000000-0000-0000-0000-0000000000a2';
    final task = {'id': '00000000-0000-0000-0000-0000000000b1', 'actualMinutes': 999};
    final entries = [
      TimeTracking.manual(p, task['id'] as String, t0, 45),
      TimeTracking.manual(p2, null, t0.subtract(const Duration(hours: 10)), 90),
      TimeTracking.start(p, task['id'] as String, t0.add(const Duration(hours: 1))),
      {'projectId': p, 'state': 'stopped', 'startedAtUtc': AppTime.isoUtc(t0), 'stoppedAtUtc': AppTime.isoUtc(t0.add(const Duration(minutes: 5))), 'accumulatedSeconds': 300, 'isDeleted': true},
      {'projectId': p, 'state': 'stopped', 'startedAtUtc': AppTime.isoUtc(t0), 'stoppedAtUtc': AppTime.isoUtc(t0.add(const Duration(seconds: 119))), 'accumulatedSeconds': 119},
    ];
    final now = t0.add(const Duration(hours: 1, minutes: 30));
    final s = TimeTracking.summarize(entries, now);
    expect((s.totalMinutes, s.entries), (45 + 90 + 30 + 1, 4));
    expect(s.byDay.entries.map((e) => (e.key, e.value)), [(DateTime(2026, 3, 10), 136), (DateTime(2026, 3, 11), 30)]);
    expect((s.byProject[p], s.byProject[p2]), (76, 90));
    expect(s.byTask[task['id']], 75);
    expect(TimeTracking.taskActualMinutes(task, entries, now), 75);
    expect(TimeTracking.taskActualMinutes(task, const [], now), 999);
    expect(TimeTracking.taskActualMinutes(const {'id': 'x'}, const [], now), isNull);
    expect([formatElapsed(65), formatElapsed(3725)], ['01:05', '1:02:05']);
  });

  test('manual entry form derives the stop time and duration', () {
    final def = entityForms[EntityType.devTimeEntry]!;
    final d = {...def.defaults!(), 'projectId': p, 'startedAtUtc': AppTime.isoUtc(t0), 'durationMinutes': 30};
    expect(def.validate!(d), isEmpty);
    final saved = def.beforeSave!(d);
    expect((saved['state'], saved['accumulatedSeconds'], saved['stoppedAtUtc'], saved.containsKey('durationMinutes')), ('stopped', 1800, AppTime.isoUtc(t0.add(const Duration(minutes: 30))), false));
    expect(def.prepare!(saved)['durationMinutes'], 30);
    expect(def.validate!({...d, 'startedAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(hours: 2)))}).keys, ['startedAtUtc']);
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('only one timer can be active', () async {
      final first = await startTimer(store, p);
      expect(first.started, isNotNull);
      final second = await startTimer(store, p, taskId: 't');
      expect((second.started, second.blockedBy?['id']), (null, first.started!['id']));
      await store.save(EntityType.devTimeEntry, TimeTracking.stop(first.started!, AppTime.nowUtc()));
      expect((await startTimer(store, p)).started, isNotNull);
    });

    Widget app(Widget home) => ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(theme: AppTheme.light(), home: home),
        );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('active timer card pauses and stops; the report counts the session', (tester) async {
      final project = await tester.runAsync(() => store.save(EntityType.project, {'name': 'Cinebook', 'status': 'active'}));
      await tester.runAsync(() => store.save(EntityType.devTimeEntry, TimeTracking.start(project!['id'] as String, null, AppTime.nowUtc().subtract(const Duration(minutes: 42)))));
      await tester.runAsync(() => store.save(EntityType.devTimeEntry, TimeTracking.manual(project!['id'] as String, null, AppTime.nowUtc().subtract(const Duration(hours: 3)), 60)));
      await tester.pumpWidget(app(const TimeReportScreen()));
      await settle(tester);
      expect(find.textContaining('42:'), findsOneWidget); // live clock
      await tester.tap(find.byTooltip('Pause timer'));
      await settle(tester);
      expect(find.byTooltip('Resume timer'), findsOneWidget);
      await tester.tap(find.byTooltip('Stop timer'));
      await settle(tester);
      expect(find.byTooltip('Stop timer'), findsNothing);
      final entries = (await tester.runAsync(() => store.all(EntityType.devTimeEntry)))!;
      expect(entries.every((e) => e['state'] == 'stopped'), isTrue);
      final s = DataSnapshot({EntityType.devTimeEntry: entries});
      expect(TimeTracking.summarize(s[EntityType.devTimeEntry], AppTime.nowUtc()).totalMinutes, 102);
      // The default report is this week; recent sessions can belong to last week
      // when this test runs just after Monday midnight in the user's zone.
      final today = AppTime.today();
      final weekStart = AppTime.startOfDayUtc(today.subtract(Duration(days: today.weekday - 1)));
      final weekSeconds = entries
          .where((entry) => !DateTime.parse(entry['startedAtUtc'] as String).isBefore(weekStart))
          .fold<int>(0, (seconds, entry) => seconds + (entry['accumulatedSeconds'] as int));
      expect(
        weekSeconds == 0 ? find.text('Nothing tracked in this period') : find.text(DateFmt.duration(weekSeconds ~/ 60)),
        findsWidgets,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
