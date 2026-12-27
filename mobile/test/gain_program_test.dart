import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/fitness.dart';
import 'package:core360/core/domain/fitness_data.dart';
import 'package:core360/core/domain/fitness_insights.dart';
import 'package:core360/core/domain/fitness_reschedule.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/domain/gain_program.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/fitness/gain_plan_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/GainPlanTests.cs – keep both in sync.
DateTime utc(int month, int day, int h, [int m = 0]) => DateTime.utc(2026, month, day, h, m);

const workoutSlot = '00000000-0000-0000-0000-0000000000a1';
const lunchSlot = '00000000-0000-0000-0000-0000000000c1';

void main() {
  setUpAll(() => AppTime.init());

  group('shared vectors', () {
    test('targets, timeline, projection and progress', () {
      final t = DietMath.compute(sex: 'male', weightKg: 52, heightCm: 165, age: 25, activity: 'sedentary');
      expect([t.bmr, t.maintenance, t.targetKcal, t.proteinG, t.fatG, t.carbsG], [1431.25, 1718, 2118, 94, 59, 303]);
      final g = GainPlanMath.timeline(52, 60, 400, 250, 500);
      expect([g.expectedKgPerWeek, g.expectedWeeks, g.fastestWeeks, g.slowestWeeks], [0.36, 23, 16, 32]);
      expect(GainPlanMath.weeksTo(8, 0), isNull);
      expect(GainPlanMath.weeksTo(-1, 0.3), 0);
      expect(GainPlanMath.projectedDate(53, 60, 0.35, DateTime(2026, 11, 30)), DateTime(2027, 4, 19)); // 140 days
      expect(GainPlanMath.projectedDate(53, 60, -0.1, DateTime(2026, 11, 30)), isNull);
      expect(GainPlanMath.progress(52, 54, 60), 0.25);
      expect(GainPlanMath.progress(52, 51, 60), 0);
      expect(GainPlanMath.progress(52, 61, 60), 1);
    });

    test('intake, consistency and the user’s own gain range', () {
      expect(GainPlanMath.intake([(1500, 60), (1600, 70)], 2100, 94), isNull);
      final low = GainPlanMath.intake([(1500, 60), (1600, 70), (1700, 80)], 2100, 94)!;
      expect([low.avgKcal, low.avgProteinG, low.lowKcal, low.lowProtein], [1600, 70, true, true]);
      final ok = GainPlanMath.intake([(1890, 85), (1890, 85), (1890, 85)], 2100, 94)!;
      expect([ok.lowKcal, ok.lowProtein], [false, false]);
      expect(GainPlanMath.isInconsistent(8, 5), isTrue);
      expect(GainPlanMath.isInconsistent(8, 6), isFalse);
      expect(GainPlanMath.isInconsistent(3, 0), isFalse);
      expect(FitnessFeedback.adjustment('gain', 0.2, minKg: 0.25, maxKg: 0.5), 150);
      expect(FitnessFeedback.adjustment('gain', 0.25, minKg: 0.25, maxKg: 0.5), 0);
      expect(FitnessFeedback.adjustment('gain', 0.51, minKg: 0.25, maxKg: 0.5), -100);
    });

    final date = DateTime(2026, 11, 30);
    const workout = ScheduledWorkout(workoutSlot, 'monday', 0, 'strength', '00000000-0000-0000-0000-000000000000', 'Workout: Upper Body A', 45, false, 0);
    const lunch = PlannedMealSlot(lunchSlot, 'Lunch', 'wake', 300, 30, true, 1);
    const dinner = PlannedMealSlot('00000000-0000-0000-0000-0000000000c2', 'Dinner', 'sleepStart', -150, 30, true, 2);
    // 14:00–23:00 IST, preparation from 12:00, cab 12:45–13:45, return 23:30–00:30.
    final shift = [(utc(11, 30, 8, 30), utc(11, 30, 17, 30))];
    final travel = [(utc(11, 30, 6, 30), utc(11, 30, 7, 15)), (utc(11, 30, 7, 15), utc(11, 30, 8, 15)), (utc(11, 30, 18), utc(11, 30, 19))];

    test('a late shift with cabs: estimated sleep, workout and meals keep clear of travel', () {
      final sleep = FitnessPlanner.withShiftSleep(const [], [(shift.first.$1, travel.first.$1, travel.last.$2)], 480);
      expect(sleep, [(utc(11, 30, 20), utc(12, 1, 4))]);
      final b = FitnessPlanner.planDay(date, [workout], [lunch, dinner], shift, sleep, travel: travel);
      expect(b[0].startUtc, utc(11, 30, 5, 45)); // 11:15 IST, ends as preparation starts
      expect(b[1].startUtc, utc(11, 30, 5, 15)); // lunch before the workout instead of during preparation
      expect(b[2].startUtc, utc(11, 30, 17, 30)); // dinner between the shift and the cab home
      // A planned sleep block wins over the estimate.
      final own = [(utc(11, 30, 19, 30), utc(12, 1, 3))];
      expect(FitnessPlanner.withShiftSleep(own, [(shift.first.$1, travel.first.$1, travel.last.$2)], 480), own);
    });

    test('an early shift: sleep ends before preparation and breakfast fits before it', () {
      final sleep = FitnessPlanner.withShiftSleep(const [], [(utc(12, 1, 0, 30), utc(11, 30, 22, 45), utc(12, 1, 9, 30))], 480);
      expect(sleep, [(utc(11, 30, 14, 15), utc(11, 30, 22, 15))]);
      final b = FitnessPlanner.planDay(
        DateTime(2026, 12, 1),
        const [],
        const [PlannedMealSlot(lunchSlot, 'Breakfast', 'wake', 30, 20, true, 0)],
        [(utc(12, 1, 0, 30), utc(12, 1, 8, 30))],
        sleep,
        travel: [(utc(11, 30, 22, 45), utc(11, 30, 23, 15)), (utc(11, 30, 23, 15), utc(12, 1, 0, 15))],
      );
      expect(b.single.startUtc, utc(11, 30, 22, 25));
    });

    test('moved blocks stay where the user put them and are planned around', () {
      final id = FitnessPlanner.workoutBlockId(date, workoutSlot);
      final sleep = [(utc(11, 30, 20), utc(12, 1, 4))];
      final pinned = FitnessPlanner.planDay(date, [workout], [lunch], shift, sleep, travel: travel, pinned: {id: (utc(11, 30, 4, 30), utc(11, 30, 5, 15))});
      expect([pinned[0].startUtc, pinned[1].startUtc], [utc(11, 30, 4, 30), utc(11, 30, 6)]);
      final away = FitnessPlanner.planDay(date, [workout], [lunch], shift, sleep, travel: travel, movedAway: {id});
      expect(away.single.title, 'Lunch');
    });
  });

  group('program on the device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

    Future<void> profile({int surplus = 400, double protein = 1.8, String sex = 'male'}) async {
      await store.save(EntityType.planningProfile, {
        'id': '00000000-0000-0000-0000-0000000000f1',
        'fitnessGoal': 'gain',
        'sleepTargetMinutes': 480,
        'sex': sex,
        'birthYear': 2001,
        'heightCm': 165,
        'activityLevel': 'sedentary',
        'calorieSurplusKcal': surplus,
        'proteinPerKg': protein,
        'fatPercent': 25,
        'gainRateMinGramsPerWeek': 250,
        'gainRateMaxGramsPerWeek': 500,
      });
    }

    Future<void> weigh(DateTime d, double kg) => store.save(EntityType.healthRecord, {'date': AppTime.isoDate(d), 'metric': 'weight', 'value': kg, 'unit': 'kg'});

    test('built-in foods have consistent calories and macros', () {
      for (final f in GainProgram.foods) {
        expect(f.$7 * 4 + f.$8 * 4 + f.$9 * 9, closeTo(f.$6, f.$6 * 0.1), reason: f.$2);
      }
    });

    test('schedule, meals and targets fit every weekday, and Saturday is vegetarian', () async {
      await FitnessSeed.run(store, 'u');
      await profile();
      await weigh(DateTime(2026, 11, 29), 52);
      await GainProgram.apply(store, 'u');
      final s = await snapshot();
      expect(GainProgram.isActive(s), isTrue);
      final routines = s.index(EntityType.workoutRoutine);
      final days = {
        for (final x in s[EntityType.workoutScheduleSlot])
          if (x['isActive'] != false) x.str('dayOfWeek'): routines[x['workoutRoutineId']]?['name'] ?? x['kind'],
      };
      expect(days, {
        'monday': 'Upper Body A',
        'tuesday': 'Lower Body A',
        'wednesday': 'walk',
        'thursday': 'Upper Body B',
        'friday': 'walk',
        'saturday': 'Lower Body B',
      });
      for (final r in routines.values.where(GainProgram.isProgramRoutine)) {
        final summary = RoutineSummary.of(s, r);
        expect(summary.steps.length, inInclusiveRange(5, 6), reason: r.str('name'));
        expect(EquipmentCheck.missingFor(summary, s[EntityType.equipmentItem]), isEmpty, reason: r.str('name'));
        expect(summary.blockMinutes, inInclusiveRange(25, 60), reason: r.str('name'));
      }
      for (var i = 0; i < 7; i++) {
        final day = DateTime(2026, 11, 30 + i);
        final plate = DayPlate.of(s, day);
        expect(plate.slots.map((x) => x.slot['name']), ['Breakfast', 'Mid-morning snack', 'Lunch', 'Evening snack', 'Dinner', 'Bedtime snack (optional)']);
        expect(plate.plateKcal, closeTo(plate.target!.targetKcal, plate.target!.targetKcal * 0.1), reason: weekdayOf(day));
        expect(plate.plateProtein, greaterThanOrEqualTo(plate.target!.proteinG * 0.95), reason: weekdayOf(day));
        for (final item in plate.slots.expand((x) => x.items)) {
          if (weekdayOf(day) == 'saturday') expect(item.food['dietClass'], 'veg', reason: item.food.str('name'));
          for (final alt in MealGuidance.alternatives(s, item.food, item.servings, weekdayOf(day))) {
            expect(DietRules.isForbiddenOn(alt.$1.str('dietClass'), weekdayOf(day), s[EntityType.dietRule]), isFalse);
            expect(alt.$1.dbl('kcal') * alt.$2, closeTo(item.kcal, 100), reason: '${item.food['name']} → ${alt.$1['name']}');
          }
        }
        expect(plate.slots.expand((x) => x.items).where((x) => MealGuidance.tip(x.food) != null), isNotEmpty);
      }
      expect(s[EntityType.mealPlan].where((p) => p['isActive'] != false).map((p) => p['name']), [GainProgram.planName]);
    });

    test('applying twice changes nothing; edits survive; turning it off restores the earlier plan and schedule', () async {
      await FitnessSeed.run(store, 'u');
      final before = await snapshot();
      final slotsBefore = {for (final x in before[EntityType.workoutScheduleSlot]) if (x['isActive'] != false) x.id};
      final planBefore = activeMealPlan(before[EntityType.mealPlan])!.id;
      await GainProgram.apply(store, 'u');
      final one = await snapshot();
      final routine = one[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Upper Body A');
      final step = FitnessData.stepsOf(one[EntityType.routineStep], routine.id).first;
      await store.save(EntityType.routineStep, {...step, 'sets': 4});
      await GainProgram.apply(store, 'other-namespace'); // e.g. after signing in
      final two = await snapshot();
      for (final t in [EntityType.workoutRoutine, EntityType.routineStep, EntityType.workoutScheduleSlot, EntityType.mealPlan, EntityType.mealSlotItem, EntityType.foodItem]) {
        expect(two[t].length, one[t].length, reason: t.typeName);
      }
      expect(two.byId(EntityType.routineStep, step.id)!['sets'], 4);

      expect(await GainProgram.remove(store, 'u'), isTrue);
      final after = await snapshot();
      expect(GainProgram.isActive(after), isFalse);
      expect({for (final x in after[EntityType.workoutScheduleSlot]) if (x['isActive'] != false) x.id}, slotsBefore);
      expect(activeMealPlan(after[EntityType.mealPlan])!.id, planBefore);
      expect(after[EntityType.workoutRoutine].where(GainProgram.isProgramRoutine), hasLength(4));
      await GainProgram.apply(store, 'u');
      expect(GainProgram.isActive(await snapshot()), isTrue);
    });

    test('loads follow the dumbbells the user owns', () async {
      Json db(double kg, int n) => {'type': 'dumbbell', 'loadGrams': (kg * 1000).round(), 'quantity': n};
      expect(GainProgram.fitLoad([db(5, 2), db(10, 1)], 2, 12500), (2, 5000));
      expect(GainProgram.fitLoad([db(5, 2), db(10, 2)], 2, 7500), (2, 5000));
      expect(GainProgram.fitLoad([db(12, 2)], 2, 7500), (2, 12000)); // nothing lighter
      expect(GainProgram.fitLoad([db(8, 1)], 2, 12500), (1, 8000));
      expect(GainProgram.fitLoad([db(5, 1), db(5, 1)], 2, 12500), (2, 5000));
      expect(GainProgram.fitLoad(const [], 2, 12500), isNull);

      await FitnessSeed.run(store, 'u');
      await GainProgram.apply(store, 'u');
      expect(await GainProgram.refitLoads(store), 0);
      await store.save(EntityType.equipmentItem, {'name': 'Dumbbell 7.5 kg', 'type': 'dumbbell', 'loadGrams': 7500, 'quantity': 2});
      expect(await GainProgram.refitLoads(store), greaterThan(3));
      final s = await snapshot();
      final press = s[EntityType.exerciseDefinition].firstWhere((x) => x['name'] == 'Standing overhead press');
      final steps = s[EntityType.routineStep].where((x) => x['exerciseId'] == press.id);
      expect(steps.map((x) => x['loadGrams']), containsAll([5000, 7500])); // Full Body A is untouched
    });

    test('surplus, protein and fat settings drive the target', () async {
      await profile(surplus: 300, protein: 2.0);
      await weigh(DateTime(2026, 11, 29), 52);
      final t = DayPlate.of(await snapshot(), DateTime(2026, 11, 30)).target!;
      expect([t.targetKcal, t.proteinG], [2018, 104]);
    });

    test('a missed session moves once to a free day, stays there and is not doubled', () async {
      await FitnessSeed.run(store, 'u');
      await GainProgram.apply(store, 'u');
      final monday = DateTime(2030, 12, 2);
      final week = [for (var i = 0; i < 7; i++) DateTime(2030, 12, 2 + i)];
      await reconcileFitnessDays(store, week);
      final missed = missedWorkouts(await snapshot(), DateTime.utc(2030, 12, 2, 17, 20)); // Monday 22:50 IST
      expect(missed.single['title'], 'Workout: Upper Body A');
      final moved = await rescheduleMissedWorkouts(store, nowUtc: DateTime.utc(2030, 12, 2, 17, 20));
      expect(moved.single['routineDate'], '2030-12-04'); // Tuesday already has Lower Body A
      await reconcileFitnessDays(store, week);
      final s = await snapshot();
      final strength = s[EntityType.calendarEvent].where((e) => e['linkedEntityType'] == 'WorkoutRoutine' && week.map(AppTime.isoDate).contains(e['routineDate'])).toList();
      expect(strength.where((e) => e['title'] == 'Workout: Upper Body A').map((e) => e['routineDate']), ['2030-12-04']);
      expect(strength.length, 4);
      final on = s[EntityType.calendarEvent].where((e) => e['routineDate'] == '2030-12-04').toList();
      for (final a in on) {
        for (final b in on.where((b) => b.id != a.id)) {
          expect(a.utc('startUtc')!.isBefore(b.utc('endUtc')!) && b.utc('startUtc')!.isBefore(a.utc('endUtc')!), isFalse, reason: '${a['title']} / ${b['title']}');
        }
      }
      expect(await rescheduleMissedWorkouts(store, nowUtc: DateTime.utc(2030, 12, 2, 17, 30)), isEmpty);
      expect(missedWorkouts(s, DateTime.utc(2030, 12, 4, 18)).where((e) => e['title'] == 'Workout: Upper Body A'), isEmpty); // a make-up is not chased again

      // Earlier the same day there is still time; a finished session is never missed.
      await reconcileFitnessDays(store, week.map((d) => d.add(const Duration(days: 7))));
      final next = await snapshot();
      final block = next[EntityType.calendarEvent].firstWhere((e) => e['routineDate'] == '2030-12-09' && e['routineKind'] == 'workout');
      final later = block.utc('endUtc')!.add(const Duration(hours: 1));
      final at = makeUpTime(next, block, later)!;
      expect(AppTime.isoDate(AppTime.local(at)), '2030-12-09');
      expect(at.isAfter(later), isTrue);
      await store.save(EntityType.workoutSession, {
        'workoutRoutineId': block['linkedEntityId'],
        'routineName': 'Upper Body A',
        'date': '2030-12-09',
        'status': 'completed',
        'startedAtUtc': block['startUtc'],
        'endedAtUtc': block['endUtc'],
        'results': '[]',
      });
      expect(missedWorkouts(await snapshot(), later).map((e) => e.id), isNot(contains(block.id)));
      expect(monday.weekday, DateTime.monday);
    });

    test('missed meals: only the latest is movable, eaten or skipped ones are not reported', () async {
      await FitnessSeed.run(store, 'u');
      await GainProgram.apply(store, 'u');
      final day = DateTime(2030, 12, 2);
      await reconcileFitnessDays(store, [day]);
      final now = DateTime.utc(2030, 12, 2, 8, 30); // 14:00 IST; breakfast 07:30, snack 09:45, lunch 12:00
      var s = await snapshot();
      var missed = missedMeals(s, DayPlate.of(s, day), now);
      expect(missed.map((m) => m.slot.slot['name']), ['Breakfast', 'Mid-morning snack', 'Lunch']);
      expect(missed.where((m) => m.moveTo != null).map((m) => m.slot.slot['name']), ['Lunch']);
      final snack = missed[1].slot;
      await store.save(EntityType.healthRecord, {
        'id': plateLogId(day, snack.items.first.item.id),
        ...mealLog(snack.items.first.food, 1, day),
      });
      await skipBlock(store, missed[0].slot.block!);
      await moveMeal(store, missed[2].slot.block!, missed[2].moveTo!);
      await reconcileFitnessDays(store, [day]);
      s = await snapshot();
      missed = missedMeals(s, DayPlate.of(s, day), now);
      expect(missed, isEmpty);
    });

    test('low intake, low protein, irregular training and stalled weight are explained', () async {
      await FitnessSeed.run(store, 'u');
      await profile();
      final today = DateTime(2026, 11, 30);
      for (var i = 0; i < 28; i++) {
        await weigh(DateTime(2026, 11, 30 - i), 52);
      }
      for (var i = 1; i <= 4; i++) {
        await store.save(EntityType.healthRecord, {
          'date': AppTime.isoDate(DateTime(2026, 11, 30 - i)),
          'metric': 'meal',
          'value': 1500,
          'unit': 'kcal',
          'notes': 'Lunch · 50.0 g protein (estimate)',
        });
      }
      await store.save(EntityType.healthRecord, {'date': AppTime.isoDate(today), 'metric': 'meal', 'value': 100, 'unit': 'kcal'}); // today is unfinished
      for (var i = 1; i <= 6; i++) {
        await store.save(EntityType.calendarEvent, {
          'title': 'Workout: Upper Body A',
          'startUtc': '2026-11-2${i}T09:00:00.000Z',
          'endUtc': '2026-11-2${i}T09:45:00.000Z',
          'routineKind': 'workout',
          'routineDate': '2026-11-2$i',
          'linkedEntityType': 'WorkoutRoutine',
          'linkedEntityId': 'r',
        }, runHooks: false);
      }
      final insights = fitnessInsights(await snapshot(), DateTime.utc(2026, 11, 30, 6));
      LocalInsightView find(String key) {
        final i = insights.firstWhere((i) => i.key.startsWith(key));
        return (i.title, i.explanation);
      }

      expect(find('intake-kcal').$1, 'Eating about 618 kcal a day below target');
      expect(find('intake-kcal').$2, contains('milkshake'));
      expect(find('intake-protein').$1, 'Protein is about 44 g a day short');
      expect(find('training-consistency').$1, 'Workouts are irregular: 0 of 6 done');
      expect(find('fitness-gain').$1, 'Weight gain has stalled: +150 kcal');
      expect(find('fitness-gain').$2, contains('0.25-0.50 kg/week'));
    });

    test('weight series and exercise progress', () async {
      final today = DateTime(2026, 11, 30); // Monday
      final readings = [for (var i = 0; i < 21; i++) (DateTime(2026, 11, 30 - i), 54 - i * 0.1)];
      expect(weightSeries(readings, today, WeightRange.daily).length, 21);
      final weekly = weightSeries(readings, today, WeightRange.weekly);
      expect(weekly.map((p) => p.date), [DateTime(2026, 11, 9), DateTime(2026, 11, 16), DateTime(2026, 11, 23), DateTime(2026, 11, 30)]);
      expect(weekly[2].kg, closeTo(53.6, 1e-9));
      expect(weightSeries(readings, today, WeightRange.monthly).single.kg, closeTo(53, 1e-9));

      for (final (d, reps) in [('2026-11-23', [10, 10, 9]), ('2026-11-26', [12, 12, 12])]) {
        await store.save(EntityType.workoutSession, {
          'routineName': 'x',
          'date': d,
          'status': 'completed',
          'startedAtUtc': '${d}T10:00:00.000Z',
          'endedAtUtc': '${d}T10:30:00.000Z',
          'results': jsonEncode([
            {'exerciseId': 'e', 'name': 'Row', 'reps': reps, 'loadCount': 2, 'loadGrams': 5000, 'skipped': false},
          ]),
        });
      }
      final trend = ExerciseTrend.of(await snapshot()).single;
      expect(trend.change, '+7 reps since the first session');
      expect(ExerciseTrend.describe(trend.last), '12/12/12 reps at 2 × 5 kg');
    });
  });
}

typedef LocalInsightView = (String, String);
