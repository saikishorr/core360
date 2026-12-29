import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/fitness.dart';
import 'package:core360/core/domain/fitness_data.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/domain/gain_program.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/timed_splits.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/fitness/fitness_screens.dart';
import 'package:core360/features/fitness/player_screen.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});
  Future<Set<String>> activeSlots() async => {
    for (final x in await store.all(EntityType.workoutScheduleSlot))
      if (x['isActive'] != false) x.id,
  };
  Future<Map<String, String>> plan() async {
    final s = await snapshot();
    final routines = s.index(EntityType.workoutRoutine);
    return {
      for (final x in s[EntityType.workoutScheduleSlot])
        if (x['isActive'] != false) x.str('dayOfWeek'): routines[x['workoutRoutineId']]?.str('name') ?? 'walk',
    };
  }

  /// A device set up before the timed workouts existed.
  Future<void> removeTimed() async {
    for (final r in await store.all(EntityType.workoutRoutine)) {
      if (r.str('tags').contains(FitnessSeed.timedTag)) await (db.delete(db.records)..where((x) => x.id.equals(r.id) | x.parentId.equals(r.id))).go();
    }
    for (final x in FitnessSeed.exercises.where((e) => e.$3 == 'timed' && (e.$6 != 30 || e.$1 == 'kegel-bridge'))) {
      await (db.delete(db.records)..where((r) => r.id.equals(FitnessSeed.id('u', 'exercise:${x.$1}')))).go();
    }
  }

  test('every timed routine runs on the clock with the built-in equipment', () async {
    await FitnessSeed.run(store, 'u');
    final s = await snapshot();
    for (final t in FitnessSeed.timedRoutines) {
      final r = RoutineSummary.of(s, s[EntityType.workoutRoutine].firstWhere((x) => x['name'] == t.$2));
      expect(r.steps.length, t.$5.length, reason: t.$2);
      expect(r.exercises.every((x) => x?['kind'] == 'timed'), isTrue, reason: t.$2);
      expect(r.timeline.where((x) => x.kind == SegmentKind.work).every((x) => (x.seconds ?? 0) >= 40), isTrue, reason: t.$2);
      expect(EquipmentCheck.missingFor(r, s[EntityType.equipmentItem]), isEmpty, reason: t.$2);
      expect(r.blockMinutes, inInclusiveRange(15, 25), reason: t.$2);
    }
  });

  test('the Kegel routine alternates short squeezes and rests on the timer', () async {
    await FitnessSeed.run(store, 'u');
    final s = await snapshot();
    final r = RoutineSummary.of(s, s[EntityType.workoutRoutine].firstWhere((x) => x['name'] == FitnessSeed.kegelRoutine));
    final first = r.timeline.skip(1).take(4).map((x) => (x.kind, x.seconds)).toList();
    expect(first, [(SegmentKind.work, 5), (SegmentKind.rest, 5), (SegmentKind.work, 5), (SegmentKind.rest, 5)]);
    expect(r.exercises.every((x) => x!.str('muscleGroups').startsWith('pelvic floor')), isTrue);
    expect(EquipmentCheck.missingFor(r, const []), isEmpty);
    expect(r.blockMinutes, inInclusiveRange(5, 8));
    expect([for (final x in r.timeline.skip(1).take(2)) shortCue(x)], ['Go', 'Relax']);
    expect(shortCue(r.timeline.firstWhere((x) => x.seconds == 30)), isNull);
  });

  test('an existing setup gets the timed routines once, with stable ids, and removed ones stay removed', () async {
    expect(await FitnessSeed.addTimedRoutines(store), 0, reason: 'fitness is not set up');
    await FitnessSeed.run(store, 'u');
    await db.setValue('fitness.seedNamespace', 'u');
    await removeTimed();
    final before = await activeSlots();
    expect(await FitnessSeed.addTimedRoutines(store), 23 + 7 + 37);
    expect(await activeSlots(), before, reason: 'the weekly plan is not changed');
    expect(await store.get(EntityType.workoutRoutine, FitnessSeed.id('u', 'routine:push-day')), isNotNull);
    expect(await FitnessSeed.run(store, 'u'), 0);
    await store.remove(EntityType.workoutRoutine, FitnessSeed.id('u', 'routine:push-day'));
    expect(await FitnessSeed.addTimedRoutines(store), 0);
    expect(await store.get(EntityType.workoutRoutine, FitnessSeed.id('u', 'routine:push-day')), isNull);
  });

  test('a step is left out when the user deleted its exercise', () async {
    await FitnessSeed.run(store, 'u');
    await db.setValue('fitness.seedNamespace', 'u');
    await removeTimed();
    await store.remove(EntityType.exerciseDefinition, FitnessSeed.id('u', 'exercise:push-ups-timed'));
    await FitnessSeed.addTimedRoutines(store);
    expect((await store.all(EntityType.routineStep, parentId: FitnessSeed.id('u', 'routine:chest-day'))).length, 4);
  });

  test('a split gives one workout a day, switches, and restores the earlier plan', () async {
    await FitnessSeed.run(store, 'u');
    final before = await activeSlots();
    final mealPlan = activeMealPlan(await store.all(EntityType.mealPlan))!.id;
    expect(TimedSplits.active(await snapshot()), isNull);

    await TimedSplits.apply(store, 'u', 'body-part');
    expect(await plan(), {'monday': 'Chest Day', 'tuesday': 'Back Day', 'wednesday': 'Leg Day', 'thursday': 'Arm Day', 'friday': 'Burn 100 Calories', 'saturday': 'walk'});
    expect(await activeSlots(), hasLength(6));
    expect(TimedSplits.active(await snapshot()), 'body-part');

    await TimedSplits.apply(store, 'u', 'push-pull-legs');
    expect(await plan(), {'monday': 'Push Day', 'tuesday': 'Pull Day', 'wednesday': 'Leg Day', 'thursday': 'walk', 'friday': 'Push Day', 'saturday': 'Pull Day'});
    final rows = (await store.all(EntityType.workoutScheduleSlot)).length;
    await TimedSplits.apply(store, 'u', 'body-part');
    await TimedSplits.apply(store, 'u', 'push-pull-legs');
    expect((await store.all(EntityType.workoutScheduleSlot)).length, rows, reason: 'switching never duplicates days');

    await TimedSplits.restore(store, 'u');
    expect(await activeSlots(), before);
    expect(TimedSplits.active(await snapshot()), isNull);
    expect(activeMealPlan(await store.all(EntityType.mealPlan))!.id, mealPlan);
  });

  test('a split can replace the weight-gain program and hand back to it', () async {
    await FitnessSeed.run(store, 'u');
    await GainProgram.apply(store, 'u');
    await TimedSplits.apply(store, 'u', 'push-pull-legs');
    expect(GainProgram.isActive(await snapshot()), isFalse);
    await TimedSplits.restore(store, 'u');
    expect(GainProgram.isActive(await snapshot()), isTrue);
    expect(TimedSplits.active(await snapshot()), isNull);
  });

  test('the server limit of two conditioning days is never exceeded on the way', () async {
    await FitnessSeed.run(store, 'u');
    await db.delete(db.outbox).go();
    await TimedSplits.apply(store, 'u', 'body-part');
    final sent = [
      for (final o in await (db.select(db.outbox)).get())
        if (o.entityType == EntityType.workoutScheduleSlot.typeName) (await store.get(EntityType.workoutScheduleSlot, o.entityId))!,
    ];
    final firstOn = sent.indexWhere((x) => x['kind'] == 'conditioning' && x['isActive'] != false);
    final lastOff = sent.lastIndexWhere((x) => x['kind'] == 'conditioning' && x['isActive'] == false);
    expect(firstOn, greaterThan(lastOff));
  });

  test('library filters find the right exercises', () {
    List<String> of(BodyArea a) => [
      for (final e in FitnessSeed.exercises)
        if (a.matches({'muscleGroups': e.$4})) e.$1,
    ];
    expect(of(BodyArea.chest), contains('wide-push-ups'));
    expect(of(BodyArea.back), containsAll(['superman', 'timed-rdl']));
    expect(of(BodyArea.legs), containsAll(['squats', 'timed-calf-raise']));
    expect(of(BodyArea.arms), containsAll(['timed-hammer-curl', 'close-grip-push-ups']));
    expect(of(BodyArea.push), isNot(contains('jumping-jacks')));
    expect(of(BodyArea.pull), allOf(contains('timed-one-arm-row'), isNot(contains('timed-rdl'))));
  });

  testWidgets('the hub lists the timed workouts and the sheet applies a split', (tester) async {
    await tester.runAsync(() async {
      await FitnessSeed.run(store, 'u');
      await db.setValue('fitness.seedNamespace', 'u');
      await store.save(EntityType.planningProfile, {'fitnessGoal': 'gain', 'sleepTargetMinutes': 480});
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: const FitnessHubScreen()),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Plan one workout a day'), 250, scrollable: list);
    await tester.ensureVisible(find.text('Plan one workout a day'));
    await tester.pump();
    await tester.tap(find.text('Plan one workout a day'));
    await settle();
    expect(find.text('Back to my previous plan'), findsNothing);
    await tester.tap(find.text('One body part a day'));
    await settle();
    expect(TimedSplits.active((await tester.runAsync(snapshot))!), 'body-part');
    await tester.scrollUntilVisible(find.text('Chest Day'), 250, scrollable: list);
    expect(find.text('Chest Day'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });
}
