import 'dart:convert';
import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/capacity.dart';
import 'package:core360/core/domain/fitness.dart';
import 'package:core360/core/domain/fitness_data.dart';
import 'package:core360/core/domain/fitness_insights.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared test vectors with backend/tests/Core360.UnitTests/FitnessTests.cs – keep both in sync.
const timed30 = StepPlan(timed: true, sets: 1, durationSeconds: 30, met: 8.0);

List<WorkoutSegment> burn100() => WorkoutMath.timeline(List.filled(14, timed30), 10, 15, 75, 1);

DateTime utc(int day, int h, [int m = 0, int s = 0]) => DateTime.utc(2026, 11, day, h, m, s);

Future<DataSnapshot> snapshotOf(LocalStore store) async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

void main() {
  setUpAll(() => AppTime.init());

  test('loss target, BMR floor and inclusive trend boundaries', () {
    final target = DietMath.compute(sex: 'male', weightKg: 60, heightCm: 170, age: 25, activity: 'moderate', fitnessGoal: 'lose');
    expect(target.bmr, 1542.5);
    expect(target.targetKcal, 1891);
    expect(target.proteinG, 120);
    final floor = DietMath.compute(sex: 'male', weightKg: 60, heightCm: 170, age: 25, activity: 'sedentary', fitnessGoal: 'lose', adjustmentKcal: -500, conditioningKcal: 100);
    expect(floor.targetKcal, 1543);
    expect(FitnessFeedback.adjustment('gain', 0.18), 150);
    expect(FitnessFeedback.adjustment('gain', 0.6), -100);
    expect(FitnessFeedback.adjustment('lose', -0.25), -100);
    expect(FitnessFeedback.adjustment('lose', -1), 150);
    expect(FitnessFeedback.adjustment('lose', -0.5), 0);
  });

  test('a meal slot without foods is shown empty', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LocalStore(db);
    await FitnessSeed.run(store, 'empty-slot');
    final date = DateTime(2026, 11, 30);
    final day = DayPlate.of(await snapshotOf(store), date).slots.first.slot['mealPlanDayId'];
    await store.save(EntityType.mealSlot, {'mealPlanDayId': day, 'name': 'Late snack', 'timeOfDay': '23:00:00', 'sortOrder': 99});
    final slots = DayPlate.of(await snapshotOf(store), date).slots;
    expect(slots.last.slot['name'], 'Late snack');
    expect(slots.last.items, isEmpty);
  });

  test('goal switching swaps stable plans and schedules and retains history', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LocalStore(db);
    await FitnessSeed.run(store, 'switch');
    await store.save(EntityType.healthRecord, {'id': 'history', 'date': '2026-11-27', 'metric': 'weight', 'value': 60});
    final before = (await store.all(EntityType.mealSlotItem)).length;
    await FitnessSeed.selectGoal(store, 'switch', 'lose');
    var s = await snapshotOf(store);
    expect(activeMealPlan(s[EntityType.mealPlan])!.str('name'), contains('Weight loss'));
    final routine = s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Bodyweight circuit');
    expect(s[EntityType.workoutScheduleSlot].where((r) => r['kind'] == 'strength').every((r) => r['workoutRoutineId'] == routine.id), isTrue);
    expect(EquipmentCheck.missingFor(RoutineSummary.of(s, routine), []), isEmpty);
    await FitnessSeed.run(store, 'switch');
    expect((await store.all(EntityType.mealSlotItem)).length, before);
    await FitnessSeed.selectGoal(store, 'switch', 'gain');
    s = await snapshotOf(store);
    expect(activeMealPlan(s[EntityType.mealPlan])!.str('name'), contains('Weight gain'));
    expect(await store.get(EntityType.healthRecord, 'history'), isNotNull);
  });

  group('shared vectors', () {
    test('1. routine duration: 14 × 30 s + 13 × 15 s = 615 s (10:15)', () {
      final t = burn100();
      expect(WorkoutMath.durationSeconds(t, List.filled(14, timed30)), 615);
      expect(secondsLabel(615), '10:15');
      expect(t.length, 1 + 14 + 13);
      expect(t.first.kind, SegmentKind.getReady);
      expect(t.last.kind, SegmentKind.work);
      expect(WorkoutMath.blockMinutes(t, List.filled(14, timed30), 10), 11);
    });

    test('strength sets rest between sets, then between exercises', () {
      const squat = StepPlan(timed: false, sets: 3, repMax: 15, met: 5);
      const plank = StepPlan(timed: true, sets: 3, durationSeconds: 30, restSecondsOverride: 45, met: 3);
      final t = WorkoutMath.timeline([squat, plank], 10, 15, 75, 1);
      expect(t.map((x) => x.seconds).toList(), [10, null, 75, null, 75, null, 15, 30, 45, 30, 45, 30]);
      expect(WorkoutMath.durationSeconds(t, [squat, plank]), 3 * 45 + 2 * 75 + 15 + 3 * 30 + 2 * 45);
      expect(WorkoutMath.timeline([squat], 0, 15, 75, 1, setsDelta: -1).where((x) => x.kind == SegmentKind.work).length, 2);
    });

    test('2. exercise kcal: MET 8, 60 kg, 420 s → 56', () {
      expect(WorkoutMath.kcal(8.0, 60, 420), 56);
      expect(WorkoutMath.plannedKcal(burn100(), List.filled(14, timed30), 60), 56);
      expect(WorkoutMath.kcal(8, 0, 420), 0);
    });

    test('3. diet target: male 60 kg 170 cm 25 y → 1542.5 → 2391 → 2791 kcal, 108 g protein', () {
      final t = DietMath.compute(sex: 'male', weightKg: 60, heightCm: 170, age: 25, activity: 'moderate');
      expect(t.bmr, 1542.5);
      expect(t.maintenance, 2391);
      expect(t.targetKcal, 2791);
      expect(t.proteinG, 108);
      expect(t.fatG, 78);
      expect(t.carbsG, 414);
      final female = DietMath.compute(sex: 'female', weightKg: 60, heightCm: 170, age: 25, activity: 'moderate', surplusKcal: 250, conditioningKcal: 56);
      expect(female.bmr, 1376.5);
      expect(female.targetKcal, 2134 + 250 + 56);
    });

    test('portions scale to target', () {
      final f = DietMath.scaleFactor(2800, 1400, 2950);
      expect(f, 1.10);
      expect(DietMath.scaleServings(3, f), 3.5);
      expect(DietMath.scaleServings(2, f), 2.0);
      expect(DietMath.scaleFactor(1000, 100, 5000), 2);
      expect(DietMath.scaleFactor(1000, 0, 5000), 1);
    });

    test('4. double progression', () {
      expect(
        Progression.shouldProgress(
          [
            [12, 12, 12],
            [12, 12, 12],
          ],
          3,
          12,
        ),
        isTrue,
      );
      expect(
        Progression.shouldProgress(
          [
            [12, 11, 12],
            [12, 12, 12],
          ],
          3,
          12,
        ),
        isFalse,
      );
      expect(
        Progression.shouldProgress(
          [
            [12, 12, 12],
          ],
          3,
          12,
        ),
        isFalse,
      );
      expect(
        Progression.shouldProgress(
          [
            [12, 12],
            [12, 12, 12],
          ],
          3,
          12,
        ),
        isFalse,
      );
      expect(Progression.next(3, false, true), ProgressionRung.addSet);
      expect(Progression.next(4, false, true), ProgressionRung.slowTempo);
      expect(Progression.next(4, true, true), ProgressionRung.harderVariation);
      expect(Progression.next(4, true, false), ProgressionRung.none);
    });

    test('deload after six weeks or high RPE', () {
      final today = DateTime(2026, 11, 30);
      DateTime ago(int d) => today.subtract(Duration(days: d));
      expect(Progression.deloadReason([(ago(43), 7), (ago(2), 7)], today, null), isNotNull);
      expect(Progression.deloadReason([(ago(43), 7), (ago(2), 7)], today, ago(30)), isNull);
      expect(Progression.deloadReason([(ago(5), 9), (ago(3), 9), (ago(1), 10)], today, null), isNotNull);
      expect(Progression.deloadReason([(ago(5), 8), (ago(3), 9), (ago(1), 9)], today, null), isNull);
    });

    test('5. weight trend: 0.18 kg/week twice → +150 kcal; 0.6 → −100 kcal', () {
      expect(GainFeedback.decide(0.18, 0.18, 0.25, 0.5), GainAdvice.increaseKcal);
      expect(GainFeedback.decide(0.18, 0.30, 0.25, 0.5), GainAdvice.none);
      expect(GainFeedback.decide(0.6, null, 0.25, 0.5), GainAdvice.decreaseKcal);
      expect(GainFeedback.decide(0.4, 0.4, 0.25, 0.5), GainAdvice.none);
      final today = DateTime(2026, 11, 30);
      List<(DateTime, double)> series(double perDay) => [for (var i = 0; i < 28; i++) (today.subtract(Duration(days: 27 - i)), 60 + i * perDay)];
      final slow = GainFeedback.evaluate(series(0.026), today);
      expect(slow.movingAverage, 60.62);
      expect(slow.ratePerWeek, 0.18);
      expect(slow.previousRatePerWeek, 0.18);
      expect(slow.advice, GainAdvice.increaseKcal);
      expect(slow.kcalChange, 150);
      final fast = GainFeedback.evaluate(series(0.09), today);
      expect(fast.ratePerWeek, 0.63);
      expect(fast.kcalChange, -100);
      final sparse = GainFeedback.evaluate([
        (today, 61),
        (today.subtract(const Duration(days: 5)), 60.8),
        (today.subtract(const Duration(days: 12)), 60.5),
        (today.subtract(const Duration(days: 20)), 60),
      ], today);
      expect(sparse.advice, GainAdvice.weighIn);
      expect(sparse.kcalChange, 0);
    });

    test('6. Saturday rule: non-veg rejected, egg only when the setting is on', () {
      expect(DietRules.isForbidden('nonVeg', 'nonVeg', false), isTrue);
      expect(DietRules.isForbidden('egg', 'nonVeg', true), isTrue);
      expect(DietRules.isForbidden('egg', 'nonVeg', false), isFalse);
      expect(DietRules.isForbidden('veg', 'nonVeg', true), isFalse);
      final rules = [
        {'dayOfWeek': 'saturday', 'forbiddenClasses': 'nonVeg', 'treatEggAsNonVeg': true},
      ];
      expect(weekdayOf(DateTime(2026, 11, 28)), 'saturday');
      expect(DietRules.isForbiddenOn('egg', 'saturday', rules), isTrue);
      expect(DietRules.isForbiddenOn('nonVeg', 'friday', rules), isFalse);
    });

    test('7. player timing survives pause, resume and a restart', () {
      final t = burn100();
      final t0 = utc(30, 4, 30);
      var s = PlayerClock.start(t, t0);
      expect(PlayerClock.remainingSeconds(s, t0), 10);
      s = PlayerClock.pause(s, t, t0.add(const Duration(seconds: 50)));
      expect(s.index, 2);
      expect(PlayerClock.remainingSeconds(s, t0.add(const Duration(seconds: 500))), 5);
      s = PlayerClock.resume(s, t0.add(const Duration(seconds: 120)));
      final restored = PlayerState.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>); // process restart
      final now = t0.add(const Duration(seconds: 190));
      final after = PlayerClock.advance(restored, t, now);
      expect(after.index, 5);
      expect(t[after.index].kind, SegmentKind.work);
      expect(t[after.index].stepIndex, 2);
      expect(PlayerClock.remainingSeconds(after, now), 10);
      final skipped = PlayerClock.next(after, t, now);
      expect(t[skipped.index].kind, SegmentKind.rest);
      expect(PlayerClock.remainingSeconds(PlayerClock.addRest(skipped, t, 10), now), 25);
      expect(PlayerClock.previous(skipped, t, now).index, 5);
      expect(PlayerClock.advance(PlayerClock.start(t, t0), t, t0.add(const Duration(seconds: 700))).done, isTrue);
    });

    test('rep sets wait for done set', () {
      final t = WorkoutMath.timeline(const [StepPlan(timed: false, sets: 2, repMax: 12, met: 5)], 0, 15, 75, 1);
      var s = PlayerClock.start(t, utc(30, 4));
      expect(PlayerClock.remainingSeconds(s, utc(30, 5)), isNull);
      expect(PlayerClock.advance(s, t, utc(30, 5)).index, 0);
      s = PlayerClock.next(s, t, utc(30, 4, 1));
      expect(PlayerClock.remainingSeconds(s, utc(30, 4, 1)), 75);
    });

    test('week parity alternates', () {
      expect(TrainingWeek.parity(DateTime(2024, 1, 1)), 1);
      expect(TrainingWeek.parity(DateTime(2024, 1, 8)), 2);
      expect(TrainingWeek.parity(DateTime(2026, 12, 7)), TrainingWeek.parity(DateTime(2026, 11, 30)) == 1 ? 2 : 1);
      expect(TrainingWeek.parity(DateTime(2026, 12, 6)), TrainingWeek.parity(DateTime(2026, 11, 30)));
    });

    test('planner: workout in a shift-free window, meals follow', () {
      final date = DateTime(2026, 11, 30);
      const slotId = '00000000-0000-0000-0000-0000000000a1';
      const mealId = '00000000-0000-0000-0000-0000000000b1';
      final dayShift = (utc(30, 8, 30), utc(30, 16, 30));
      final sleep = [(utc(29, 18), utc(30, 1, 30)), (utc(30, 18), utc(30, 18).add(const Duration(minutes: 450)))];
      const w = ScheduledWorkout(slotId, 'monday', 0, 'strength', '00000000-0000-0000-0000-000000000000', 'Workout: Full Body A', 45, false, 0);
      const meals = [
        PlannedMealSlot(mealId, 'Breakfast', 'wake', 30, 20, true, 0),
        PlannedMealSlot('00000000-0000-0000-0000-0000000000b2', 'Pre-workout', 'workoutStart', -75, 15, false, 1),
        PlannedMealSlot('00000000-0000-0000-0000-0000000000b3', 'Bedtime milk', 'sleepStart', -40, 15, false, 2),
      ];
      final blocks = FitnessPlanner.planDay(date, [w], meals, [dayShift], sleep);
      expect(blocks[0].id, '50af48ef-5ced-59d9-99ef-0fd3d0024e3d');
      expect(blocks[0].startUtc, utc(30, 7, 15));
      expect(blocks[0].reminderMinutesBefore, 15);
      expect(blocks[1].id, '2fd0e785-8a97-58ab-9034-e550cce498ad');
      expect(blocks[1].startUtc, utc(30, 2));
      expect(blocks[1].reminderMinutesBefore, 0);
      expect(blocks[2].startUtc, utc(30, 6));
      expect(blocks[3].startUtc, utc(30, 17, 20));
      expect(blocks[3].reminderMinutesBefore, isNull);
      expect(
        FitnessPlanner.planDay(date, [w], const [], [(utc(30, 16, 30), utc(30, 16, 30).add(const Duration(hours: 8)))], [(utc(30, 2), utc(30, 9))])[0].startUtc,
        utc(30, 15, 15),
      );
      expect(FitnessPlanner.planDay(date, [w], const [], const [], const [])[0].startUtc, utc(30, 8, 30));
      expect(FitnessPlanner.planDay(date, [w.withMinutes(900)], const [], [dayShift], sleep), isEmpty);
      expect(FitnessPlanner.planDay(date, [const ScheduledWorkout(slotId, 'tuesday', 0, 'strength', null, 'x', 45, false, 0)], const [], const [], const []), isEmpty);
    });

    test('session log id matches the server', () {
      expect(FitnessIds.sessionLog('00000000-0000-0000-0000-000000000001'), 'c29fdd11-90c7-5170-a5a7-0d33498d933d'); // Python uuid5(NAMESPACE_URL, …)
    });
  });

  group('seed and device data', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('seeding is idempotent, uses stable ids and respects deletions', () async {
      final added = await FitnessSeed.run(store, 'user-1');
      expect(added, greaterThan(300));
      expect(await FitnessSeed.run(store, 'user-1'), 0);
      expect(FitnessSeed.id('user-1', 'routine:burn-100'), FitnessSeed.id('user-1', 'routine:burn-100'));
      expect(FitnessSeed.id('user-1', 'routine:burn-100'), isNot(FitnessSeed.id('user-2', 'routine:burn-100')));
      final routines = await store.all(EntityType.workoutRoutine);
      expect(routines.map((r) => r.str('name')).toSet(), {'Burn 100 Calories', 'Full Body A', 'Full Body B', 'Bodyweight circuit', for (final t in FitnessSeed.timedRoutines) t.$2, FitnessSeed.kegelRoutine});
      final food = (await store.all(EntityType.foodItem)).first;
      await store.remove(EntityType.foodItem, food.id);
      expect(await FitnessSeed.run(store, 'user-1'), 0);
      expect(await store.get(EntityType.foodItem, food.id), isNull);
    });

    test('Burn 100 Calories is seeded exactly: 14 × 30 s, 15 s rest, 10:15 + 10 s get ready, kcal from body weight', () async {
      await FitnessSeed.run(store, 'u');
      await store.save(EntityType.healthRecord, {'date': '2026-11-29', 'metric': 'weight', 'value': 60, 'unit': 'kg'});
      final s = await snapshotOf(store);
      final r = RoutineSummary.of(s, s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Burn 100 Calories'));
      expect(
        [for (var i = 0; i < 14; i++) r.exerciseName(i)],
        [
          'High Stepping',
          'Jumping Jacks',
          'Mountain Climber',
          'Squats',
          'Push-Ups',
          'Abdominal Crunches',
          'Leg Raises', //
          'High Stepping',
          'Jumping Jacks',
          'Mountain Climber',
          'Squats',
          'Push-Ups',
          'Abdominal Crunches',
          'Leg Raises',
        ],
      );
      expect(r.durationSeconds, 615);
      expect(r.getReadySeconds, 10);
      expect(r.timeline.where((x) => x.kind == SegmentKind.rest).every((x) => x.seconds == 15), isTrue);
      expect(r.kcal, 56); // per-exercise MET × 60 kg – an estimate, not a fixed 100
    });

    test('Full Body A and B only use 1 × 10 kg and 2 × 5 kg dumbbells', () async {
      await FitnessSeed.run(store, 'u');
      final s = await snapshotOf(store);
      final equipment = s[EntityType.equipmentItem];
      for (final name in ['Full Body A', 'Full Body B']) {
        final r = RoutineSummary.of(s, s[EntityType.workoutRoutine].firstWhere((x) => x['name'] == name));
        expect(EquipmentCheck.missingFor(r, equipment), isEmpty, reason: name);
        for (final st in r.steps) {
          expect([null, 5000, 10000], contains(st['loadGrams']));
          expect(st.integer('sets'), 3);
        }
        expect(r.blockMinutes, inInclusiveRange(25, 45));
      }
      // Without the 10 kg dumbbell the routine builder warns.
      final without = equipment.where((e) => e['loadGrams'] != 10000).toList();
      final a = RoutineSummary.of(s, s[EntityType.workoutRoutine].firstWhere((x) => x['name'] == 'Full Body A'));
      expect(EquipmentCheck.missingFor(a, without), contains('Goblet squat needs 1 × 10 kg'));
      final bench = {'name': 'Bench press', 'requiredEquipment': 'bench'};
      expect(EquipmentCheck.canDo(bench, equipment), isFalse);
      // Conditioning is at most twice a week.
      expect(s[EntityType.workoutScheduleSlot].where((x) => x['kind'] == 'conditioning').length, 2);
    });

    test('the seeded Saturday plan is vegetarian and egg-free, weekdays rotate', () async {
      await FitnessSeed.run(store, 'u');
      final s = await snapshotOf(store);
      final rules = s[EntityType.dietRule];
      final foods = s.index(EntityType.foodItem);
      final days = {for (final d in s[EntityType.mealPlanDay]) d.id: d.str('dayOfWeek')};
      final slots = {for (final m in s[EntityType.mealSlot]) m.id: days[m['mealPlanDayId']]!};
      var nonVegWeekdays = 0;
      for (final i in s[EntityType.mealSlotItem]) {
        final day = slots[i['mealSlotId']]!;
        final cls = foods[i['foodItemId']]!.str('dietClass');
        expect(DietRules.isForbiddenOn(cls, day, rules), isFalse, reason: '$day ${foods[i['foodItemId']]!['name']}');
        if (day == 'saturday') expect(cls, 'veg');
        if (cls == 'nonVeg') nonVegWeekdays++;
      }
      expect(nonVegWeekdays, greaterThan(0));
      expect(s[EntityType.mealPlanDay].length, 14);
      expect(s[EntityType.mealSlot].length, 98);
    });

    test('today’s plate explains the target, scales scalable foods and logs to the meal log', () async {
      await FitnessSeed.run(store, 'u');
      final profile = await store.save(EntityType.planningProfile, {
        'sleepTargetMinutes': 480,
        'sex': 'male',
        'birthYear': 2001,
        'heightCm': 170,
        'activityLevel': 'moderate',
        'calorieSurplusKcal': 400,
        'proteinPerKg': 1.8,
        'fatPercent': 25,
      });
      await store.save(EntityType.healthRecord, {'date': '2026-11-29', 'metric': 'weight', 'value': 60, 'unit': 'kg'});
      final s = await snapshotOf(store);
      final plate = DayPlate.of(s, DateTime(2026, 11, 30));
      expect(plate.target!.targetKcal, 2791);
      expect(plate.inputs.map((i) => i.$1), containsAll(['BMR (Mifflin–St Jeor)', 'Activity factor', 'Maintenance', 'Surplus', 'Daily target', 'Protein']));
      expect(plate.slots.length, 7);
      expect(plate.plateKcal, closeTo(2791, 250));
      final roti = plate.slots.expand((x) => x.items).firstWhere((i) => i.food['name'] == 'Roti (whole wheat)');
      expect(roti.scaled, isTrue);
      final log = mealLog(roti.food, roti.servings, DateTime(2026, 11, 30), slotName: 'Lunch');
      expect(log['value'], (95 * roti.servings).round());
      expect(log.str('notes'), contains('g protein'));
      expect(profile['id'], isNotNull);
      final grocery = groceryList(s);
      expect(grocery.firstWhere((g) => g.food['name'] == 'Milk (toned)').quantity, 7 * 550);
      expect(groceryCsv(grocery).split('\n').first, 'Category,Food,Servings,Quantity,Unit');
    });

    test('workout and meal blocks are planned, move with a shift, keep user edits and count towards Fitness capacity', () async {
      await FitnessSeed.run(store, 'u');
      final monday = DateTime(2030, 12, 2);
      await reconcileFitnessDays(store, [monday]);
      var events = (await store.all(EntityType.calendarEvent)).where((e) => e['routineDate'] == '2030-12-02').toList();
      final workout = events.firstWhere((e) => e['routineKind'] == 'workout');
      expect(workout.str('title'), startsWith('Workout: Full Body'));
      expect(events.where((e) => e['routineKind'] == 'meal').length, 7);
      final offStart = workout.utc('startUtc')!;

      final (s0, e0) = (DateTime.utc(2030, 12, 2, 3, 30), DateTime.utc(2030, 12, 2, 11, 30)); // 09:00–17:00 IST
      await store.save(EntityType.workShift, {
        'shiftDate': '2030-12-02',
        'shiftType': 'regular',
        'status': 'scheduled',
        'startUtc': AppTime.isoUtc(s0),
        'endUtc': AppTime.isoUtc(e0),
      });
      events = (await store.all(EntityType.calendarEvent)).where((e) => e['routineDate'] == '2030-12-02').toList();
      final moved = events.firstWhere((e) => e['routineKind'] == 'workout');
      expect(moved.id, workout.id);
      expect(moved.utc('startUtc'), isNot(offStart));
      expect(moved.utc('startUtc')!.isBefore(s0.subtract(const Duration(minutes: 30))) || !moved.utc('startUtc')!.isBefore(e0.add(const Duration(minutes: 30))), isTrue);

      final breakfast = events.firstWhere((e) => e.str('title') == 'Breakfast');
      await store.save(EntityType.calendarEvent, {...breakfast, 'startUtc': AppTime.isoUtc(DateTime.utc(2030, 12, 2, 4)), 'isUserEdited': true});
      await reconcileFitnessDays(store, [monday]);
      expect((await store.get(EntityType.calendarEvent, breakfast.id))!.utc('startUtc'), DateTime.utc(2030, 12, 2, 4));

      final session = await store.save(EntityType.workoutSession, {
        'workoutRoutineId': moved['linkedEntityId'],
        'routineName': 'Full Body A',
        'date': '2030-12-02',
        'status': 'completed',
        'startedAtUtc': AppTime.isoUtc(DateTime.utc(2030, 12, 2, 13)),
        'endedAtUtc': AppTime.isoUtc(DateTime.utc(2030, 12, 2, 13, 36)),
        'activeSeconds': 900,
        'estimatedKcal': 75,
        'results': '[]',
      });
      final log = await store.get(EntityType.healthRecord, FitnessIds.sessionLog(session.id));
      expect(log!['metric'], 'workout');
      expect(log['value'], 36);
      expect((await store.get(EntityType.workoutSession, session.id))!['healthRecordId'], log.id);
      final s = await snapshotOf(store);
      final fitness = Capacity.forWeek(s, monday).$2.firstWhere((c) => c.commitment['kind'] == 'fitness');
      expect(fitness.actualMinutes, 36);
      // Completed workout plans remain historical even after their template is disabled.
      for (final slot in await store.all(EntityType.workoutScheduleSlot)) {
        await store.save(EntityType.workoutScheduleSlot, {...slot, 'isActive': false}, runHooks: false);
      }
      await reconcileFitnessDays(store, [monday]);
      expect((await store.get(EntityType.calendarEvent, moved.id))!.utc('startUtc'), moved.utc('startUtc'));

    });

    test('progression and weight feedback insights carry approval-only actions with their reasons', () async {
      await FitnessSeed.run(store, 'u');
      var s = await snapshotOf(store);
      final routine = s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Full Body A');
      final squat = FitnessData.stepsOf(s[EntityType.routineStep], routine.id).first;
      Future<void> session(String date, List<int> reps) => store.save(EntityType.workoutSession, {
        'workoutRoutineId': routine.id,
        'routineName': 'Full Body A',
        'date': date,
        'status': 'completed',
        'rpe': 7,
        'startedAtUtc': '${date}T12:00:00.000Z',
        'endedAtUtc': '${date}T12:35:00.000Z',
        'activeSeconds': 600,
        'estimatedKcal': 50,
        'results': jsonEncode([
          {'stepId': squat.id, 'reps': reps, 'skipped': false},
        ]),
      });
      await session('2026-11-23', [15, 14, 15]);
      s = await snapshotOf(store);
      expect(fitnessInsights(s, utc(26, 6)).where((i) => i.key.startsWith('progress-')), isEmpty);
      await session('2026-11-25', [15, 15, 15]);
      await session('2026-11-27', [15, 15, 15]);
      s = await snapshotOf(store);
      final insight = fitnessInsights(s, utc(28, 6)).firstWhere((i) => i.key.startsWith('progress-${squat.id}'));
      expect(insight.explanation, contains('15/15/15 on 27 Nov and 15/15/15 on 25 Nov'));
      expect(insight.action!.record['sets'], 4);
      expect((await store.get(EntityType.routineStep, squat.id))!['sets'], 3); // unchanged until approved

      final harder = s.byId(EntityType.exerciseDefinition, s.byId(EntityType.exerciseDefinition, squat.str('exerciseId'))!.str('harderVariationId'))!;
      final rung = progressedStep({...squat, 'sets': 4, 'slowTempo': true}, ProgressionRung.harderVariation, harder);
      expect(rung['exerciseId'], harder.id);
      expect(rung['loadCount'], 2);
      expect(rung['loadGrams'], 5000);

      await store.save(EntityType.planningProfile, {'sleepTargetMinutes': 480, 'sex': 'male', 'birthYear': 2001, 'heightCm': 170, 'calorieSurplusKcal': 400});
      final today = DateTime(2026, 11, 30);
      for (var i = 0; i < 28; i++) {
        await store.save(EntityType.healthRecord, {'date': AppTime.isoDate(today.subtract(Duration(days: 27 - i))), 'metric': 'weight', 'value': 60 + i * 0.026, 'unit': 'kg'});
      }
      s = await snapshotOf(store);
      final gain = fitnessInsights(s, utc(30, 6)).firstWhere((i) => i.key.startsWith('fitness-gain'));
      expect(gain.explanation, contains('0.18 kg/week'));
      expect(gain.explanation, contains('Changes need your approval'));
      expect(gain.action!.record['calorieAdjustmentKcal'], 150);
    });

    test('device schema v1 → v2 adds the parent index and keeps existing records', () async {
      final dir = await Directory.systemTemp.createTemp('core360_mig');
      final file = File('${dir.path}/v1.sqlite');
      // Build a v1 database: same tables, no parent index, user_version 1.
      final v1 = AppDatabase(NativeDatabase(file));
      await LocalStore(v1).save(EntityType.note, {'title': 'kept', 'kind': 'note', 'content': '', 'entryDate': '2026-11-30'});
      await v1.customStatement('DROP INDEX idx_records_type_parent');
      await v1.customStatement('DROP TABLE media_days');
      await v1.customStatement('PRAGMA user_version = 1');
      await v1.close();

      final v2 = AppDatabase(NativeDatabase(file));
      expect(v2.schemaVersion, 5);
      expect((await LocalStore(v2).all(EntityType.note)).single['title'], 'kept');
      final indexes = await v2.customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_records_type_parent'").get();
      expect(indexes, hasLength(1));
      final version = await v2.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.first, 5);
      await v2.close();
      await dir.delete(recursive: true);
    });
  });

  group('notifications', () {
    test('workout and chosen meal reminders, Saturday veg note, each can be turned off and quiet hours apply', () {
      final now = DateTime.utc(2026, 11, 27, 3); // Fri 08:30 IST
      final data = {
        EntityType.calendarEvent: [
          {
            'id': 'w',
            'title': 'Workout: Full Body A',
            'startUtc': '2026-11-27T09:00:00.000Z',
            'endUtc': '2026-11-27T09:35:00.000Z',
            'reminderMinutesBefore': 15,
            'routineItemId': 's',
            'routineKind': 'workout',
            'linkedEntityType': 'WorkoutRoutine',
            'linkedEntityId': 'r',
          },
          {
            'id': 'm',
            'title': 'Dinner',
            'startUtc': '2026-11-27T15:00:00.000Z',
            'endUtc': '2026-11-27T15:30:00.000Z',
            'reminderMinutesBefore': 0,
            'routineItemId': 'ms',
            'routineKind': 'meal',
            'linkedEntityType': 'MealSlot',
            'linkedEntityId': 'ms',
          },
        ],
        EntityType.dietRule: [
          {'id': 'sat', 'dayOfWeek': 'saturday', 'forbiddenClasses': 'nonVeg', 'treatEggAsNonVeg': true, 'isActive': true},
        ],
      };
      final all = planNotifications(data, const NotificationPrefs(), now);
      final workout = all.firstWhere((n) => n.key == 'event-w');
      expect(workout.category, NotifyCategory.workout);
      expect(workout.route, '/life/fitness/routines/r');
      expect(workout.whenUtc, DateTime.utc(2026, 11, 27, 8, 45));
      expect(all.firstWhere((n) => n.key == 'event-m').category, NotifyCategory.meals);
      final veg = all.firstWhere((n) => n.category == NotifyCategory.vegDay);
      expect(AppTime.local(veg.whenUtc).weekday, DateTime.saturday);
      expect(AppTime.local(veg.whenUtc).hour, 8);
      expect(veg.body, contains('non-veg and eggs'));

      final off = planNotifications(data, const NotificationPrefs(disabled: {NotifyCategory.workout, NotifyCategory.meals, NotifyCategory.vegDay}), now);
      expect(off.where((n) => n.category == NotifyCategory.workout || n.category == NotifyCategory.meals || n.category == NotifyCategory.vegDay), isEmpty);

      final quiet = planNotifications(data, const NotificationPrefs(quietStartMinutes: 22 * 60, quietEndMinutes: 9 * 60), now);
      expect(AppTime.local(quiet.firstWhere((n) => n.category == NotifyCategory.vegDay).whenUtc).hour, 9);
    });
  });
}
