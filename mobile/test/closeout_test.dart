import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/adherence.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/shiftwork/closeout_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String g(int n) => 'cccccccc-0000-0000-0000-${n.toString().padLeft(12, '0')}';

/// Shared vectors with backend/tests/Core360.UnitTests/AdherenceTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final d1 = DateTime(2026, 3, 9);
  DateTime d(int n) => d1.add(Duration(days: n));
  final blocks = [
    AdherenceBlock(g(1), d1, 'sleep', 420),
    AdherenceBlock(g(2), d1, 'meal', 30),
    AdherenceBlock(g(3), d1, 'study', 60),
    AdherenceBlock(g(4), d(1), 'meal', 30),
    AdherenceBlock(g(5), d(1), 'study', 90),
    AdherenceBlock(g(6), d(1), 'workout', 45),
    AdherenceBlock(g(7), d(9), 'study', 60),
  ];
  Json log(int block, String status, [int? actual]) => {'calendarEventId': g(block), 'status': status, 'actualMinutes': actual};

  test('weekly adherence counts planned vs actual', () {
    final s = Adherence.summarize(
      blocks,
      [log(1, 'done'), log(2, 'partial'), log(3, 'done', 45), log(5, 'partial'), log(6, 'skipped')],
      [d1, d(1), d(3), d(5), d(6)],
      [d(4), d(5), d(6)],
      d1,
      d(6),
    );
    expect(s.plannedItems, 6);
    expect((s.done, s.partial, s.skipped), (2, 2, 1));
    expect(s.completedPercent, 50);
    expect(s.studyPlannedMinutes, 150);
    expect(s.studyActualMinutes, 90);
    expect((s.mealsPlanned, s.mealsCompleted), (2, 1));
    expect((s.days, s.daysWithSpending), (7, 5));
    expect((s.closeOutStreak, s.spendingStreak), (3, 2));
  });

  test('nothing planned gives no percentage; rounding is half up', () {
    final empty = Adherence.summarize(const [], const [], const [], const [], d1, d1);
    expect(empty.completedPercent, isNull);
    expect(empty.hasData, isFalse);
    expect(Adherence.summarize(blocks.take(3), [log(1, 'partial')], const [], const [], d1, d1).completedPercent, 17);
  });

  group('close-out on the device', () {
    late AppDatabase db;
    late LocalStore store;
    final block = {
      'id': 'ev1',
      'title': 'Study',
      'routineItemId': 'it1',
      'routineKind': 'study',
      'routineDate': '2026-03-10',
      'startUtc': '2026-03-11T08:30:00Z',
      'endUtc': '2026-03-11T09:30:00Z',
    };

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('only marked items are saved and repeating a close-out updates instead of duplicating', () async {
      final date = DateTime(2026, 3, 10);
      final blocks = {'ev1': block, 'ev2': {...block, 'id': 'ev2', 'title': 'Dinner', 'routineKind': 'meal'}};
      await CloseOut.save(store, date, {'ev1': ('partial', 35)}, blocks);
      await CloseOut.save(store, date, {'ev1': ('done', 60)}, blocks, expenses: 2);

      final logs = await store.all(EntityType.routineLog);
      expect(logs, hasLength(1), reason: 'the unmarked dinner creates nothing');
      expect(logs.single['status'], 'done');
      expect(logs.single['actualMinutes'], 60);
      expect(logs.single['plannedMinutes'], 60);
      final days = await store.all(EntityType.dayCloseOut);
      expect(days.single['date'], '2026-03-10');
      expect(days.single['expensesLogged'], 2);
    });

    testWidgets('leaving the close-out screen without finishing records nothing', (tester) async {
      await store.save(EntityType.calendarEvent, block, runHooks: false);
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: CloseOutScreen(date: DateTime(2026, 3, 10))),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump();
      expect(find.text('Study'), findsOneWidget);
      expect(find.text('Finish close-out'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(await store.all(EntityType.routineLog), isEmpty);
      expect(await store.all(EntityType.dayCloseOut), isEmpty);
    });
  });

  test('close-out reminders are opt-in and skip days already closed out', () {
    final (s, e) = ShiftCalc.interval(DateTime(2030, 1, 10), '21:00:00', '05:00:00');
    final shift = {'id': 'sh', 'shiftDate': '2030-01-10', 'status': 'scheduled', 'startUtc': AppTime.isoUtc(s), 'endUtc': AppTime.isoUtc(e)};
    final now = s.subtract(const Duration(hours: 1));
    final data = {EntityType.workShift: [shift]};
    expect(planNotifications(data, const NotificationPrefs(), now).where((n) => n.category == NotifyCategory.closeOut), isEmpty);

    const on = NotificationPrefs(enabledOptIn: {NotifyCategory.closeOut});
    final planned = planNotifications(data, on, now).firstWhere((n) => n.key == 'closeout-sh');
    expect(planned.whenUtc.isAtSameMomentAs(e.add(const Duration(minutes: 20))), isTrue);
    expect(planned.route, '/closeout?date=2030-01-10');

    final closed = {...data, EntityType.dayCloseOut: [{'date': '2030-01-10'}]};
    expect(planNotifications(closed, on, now).where((n) => n.key == 'closeout-sh'), isEmpty);
  });
}
