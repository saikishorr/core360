import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/fitness.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:core360/features/life/workout_habit_card.dart';
import 'package:core360/core/providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());
  const hid = '11111111-1111-4111-8111-111111111111';
  const lid = 'b8b2da21-517a-5c89-ae5c-2b8f070c3d47';
  Json habit({int mask = 0, bool archived = false, String frequency = 'daily'}) => {
    'id': hid,
    'name': 'Exercise',
    'startDate': '2026-11-01',
    'autoCompleteSource': 'workout',
    'autoCompleteMinMinutes': 10,
    'targetCount': 2,
    'frequency': frequency,
    'daysOfWeekMask': mask,
    'isArchived': archived,
  };
  Json session({int minutes = 32, String status = 'completed'}) => {
    'routineName': 'Full Body A',
    'date': '2026-11-29',
    'startedAtUtc': '2026-11-29T20:00:00Z',
    'endedAtUtc': DateTime.utc(2026, 11, 29, 20).add(Duration(minutes: minutes)).toIso8601String(),
    'status': status,
    'activeSeconds': 600,
    'results': '[]',
  };
  // Same vectors as WorkoutHabitTests and WorkoutHabitApiTests.
  for (final v in [
    (0, 10, false, 'daily', true),
    (1, 10, false, 'weekly', true),
    (2, 32, false, 'monthly', false),
    (0, 9, false, 'daily', false),
    (0, 32, true, 'daily', false),
  ]) {
    test('shared eligibility and device hook $v', () async {
      final h = habit(mask: v.$1, archived: v.$3, frequency: v.$4);
      expect(WorkoutHabitRules.logId(hid, '2026-11-30'), lid);
      expect(WorkoutHabitRules.eligible(h, DateTime(2026, 11, 30), v.$2), v.$5);
      await store.save(EntityType.habit, h);
      await store.save(EntityType.workoutSession, session(minutes: v.$2));
      expect((await store.get(EntityType.habitLog, lid)) != null, v.$5);
    });
  }
  test('replays, cap, delete, uncomplete, date move, mirror and manual ownership', () async {
    await store.save(EntityType.habit, habit());
    var first = await store.save(EntityType.workoutSession, session());
    Future<int?> count() async => (await store.get(EntityType.habitLog, lid))?['count'] as int?;
    expect(await count(), 1);
    first = await store.save(EntityType.workoutSession, first);
    expect(await count(), 1);
    final mirror = await store.get(EntityType.healthRecord, FitnessIds.sessionLog(first.id));
    await store.save(EntityType.healthRecord, mirror!);
    expect(await count(), 1);
    final second = await store.save(EntityType.workoutSession, session());
    final third = await store.save(EntityType.workoutSession, session());
    expect(await count(), 2);
    await store.remove(EntityType.workoutSession, third.id);
    expect(await count(), 2);
    await store.remove(EntityType.workoutSession, second.id);
    expect(await count(), 1);
    await store.save(EntityType.workoutSession, {...first, 'status': 'abandoned'});
    expect(await count(), 0);
    await store.save(EntityType.workoutSession, first);
    expect(await count(), 1);
    await store.save(EntityType.workoutSession, {...first, 'startedAtUtc': '2026-11-30T20:00:00Z', 'endedAtUtc': '2026-11-30T20:32:00Z'});
    expect(await count(), 0);
    final log = (await store.get(EntityType.habitLog, lid))!;
    await store.save(EntityType.habitLog, {...log, 'count': 1, 'note': 'Manual'});
    await store.save(EntityType.workoutSession, first);
    expect(await count(), 1);
    expect((await store.get(EntityType.habitLog, lid))!['note'], 'Manual');
  });
  test('manual health, duration correction and deletion', () async {
    await store.save(EntityType.habit, habit());
    final h = await store.save(EntityType.healthRecord, {'date': '2026-11-30', 'metric': 'workout', 'value': 10, 'unit': 'min', 'source': 'manual'});
    expect((await store.get(EntityType.habitLog, lid))!['count'], 1);
    await store.save(EntityType.healthRecord, {...h, 'value': 9});
    expect((await store.get(EntityType.habitLog, lid))!['count'], 0);
    await store.save(EntityType.healthRecord, h);
    await store.remove(EntityType.healthRecord, h.id);
    expect((await store.get(EntityType.habitLog, lid))!['count'], 0);
  });
  test('habit form round trips switch and defaults for old habits', () {
    final form = entityForms[EntityType.habit]!;
    final d = form.prepare!(habit());
    expect(d['autoWorkout'], true);
    expect(form.beforeSave!(d)['autoCompleteSource'], 'workout');
    final old = form.prepare!({'name': 'Gym'});
    expect(old['autoCompleteMinMinutes'], 10);
    expect(form.beforeSave!({...old, 'autoWorkout': false})['autoCompleteSource'], null);
    expect(form.fields.any((f) => f.label == 'Complete automatically when I finish a workout'), true);
  });
  for (final link in [false, true]) {
    testWidgets('discoverability ${link ? 'links' : 'dismisses'} once', (tester) async {
      final h = await store.save(EntityType.habit, {...habit(), 'autoCompleteSource': null});
      expect(suggestsWorkoutLink(h), true);
      Widget app() => ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          home: Scaffold(body: WorkoutHabitCard(habit: h)),
        ),
      );
      await tester.pumpWidget(app());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text("Tick 'Exercise' automatically after workouts?"), findsOneWidget);
      await tester.tap(find.text(link ? 'Link' : 'Dismiss'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text('Link'), findsNothing);
      expect((await tester.runAsync(() => store.get(EntityType.habit, hid)))!['autoCompleteSource'], link ? 'workout' : null);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text('Link'), findsNothing);
    });
  }
}
