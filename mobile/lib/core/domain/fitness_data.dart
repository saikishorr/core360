import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'fitness.dart';
import 'routine.dart';
import 'snapshot.dart';
import 'wellbeing.dart';

/// Device-side glue for the home fitness and diet features: routine summaries, equipment checks, the planner (same blocks as the
/// server's FitnessPlanSync), today's plate and the grocery list. Pure maths lives in fitness.dart.

int _grams(Object? v) => (v as num?)?.round() ?? 0;

String loadLabel(int? count, int? grams) {
  if (count == null || grams == null) return 'Body weight';
  final kg = grams / 1000;
  return '$count × ${kg == kg.roundToDouble() ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1)} kg';
}

/// The weekly gain range from the diet setup in kg, or null when it was never set.
(double, double)? gainRangeKg(Json? profile) {
  final lo = profile?.intOrNull('gainRateMinGramsPerWeek');
  final hi = profile?.intOrNull('gainRateMaxGramsPerWeek');
  return lo == null || hi == null || lo >= hi ? null : (lo / 1000, hi / 1000);
}

String secondsLabel(int seconds) => '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

abstract final class FitnessData {
  static List<Json> stepsOf(Iterable<Json> steps, String routineId) => steps.where((s) => s['workoutRoutineId'] == routineId && s['isDeleted'] != true).toList()
    ..sort((a, b) {
      final c = a.dbl('sortOrder').compareTo(b.dbl('sortOrder'));
      return c != 0 ? c : a.id.compareTo(b.id);
    });

  static StepPlan plan(Json step, Json? exercise) => StepPlan(
    timed: (exercise?['kind'] ?? (step['durationSeconds'] != null ? 'timed' : 'reps')) == 'timed',
    sets: step.integer('sets', 1),
    durationSeconds: step.intOrNull('durationSeconds'),
    repMax: step.intOrNull('repMax'),
    restSecondsOverride: step.intOrNull('restSecondsOverride'),
    isPerSide: step.flag('isPerSide'),
    slowTempo: step.flag('slowTempo'),
    met: exercise?.dbl('met', 3.5) ?? 3.5,
  );

  /// Latest logged body weight (kg), or null.
  static double? latestWeightKg(Iterable<Json> health) {
    final readings = WeightTrend.readings(health)..sort((a, b) => b.$1.compareTo(a.$1));
    return readings.firstOrNull?.$2;
  }

  static Json? profile(DataSnapshot s) => s[EntityType.planningProfile].firstOrNull;

  /// −1 set per exercise while an approved deload week runs.
  static int setsDelta(Json? profile, DateTime today) {
    final until = profile?.date('deloadUntil');
    return until != null && !today.isAfter(until) ? -1 : 0;
  }

  /// Why today should be a lighter session (one set fewer per exercise), or null. Same thresholds as ShiftSync planning.
  static String? lowReadiness(DataSnapshot s, DateTime nowUtc) {
    final now = AppTime.local(nowUtc);
    final iso = AppTime.isoDate(now);
    final checks = s[EntityType.energyCheckIn].where((e) => e.utc('atUtc') != null && !e.utc('atUtc')!.isAfter(nowUtc) && AppTime.sameDay(AppTime.local(e.utc('atUtc')!), now)).toList()
      ..sort((a, b) => b.str('atUtc').compareTo(a.str('atUtc')));
    final sleeps = s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep' && r['date'] == iso).toList();
    final slept = sleeps.isEmpty ? null : sleeps.fold(0, (a, r) => a + r.integer('value'));
    final energy = checks.firstOrNull?.intOrNull('level');
    final target = profile(s)?.integer('sleepTargetMinutes', 480) ?? 480;
    if (ShiftSyncCalc.planningEnergy(energy, slept, target, 0) > 2) return null;
    return [if (slept != null && slept < target - 120) 'you slept ${DateFmt.duration(slept)}', if (energy != null && energy <= 2) 'your energy is $energy/5'].join(' and ');
  }

  static bool isSetUp(DataSnapshot s) => s[EntityType.workoutRoutine].isNotEmpty;
}

/// A routine with its play order, planned time and calorie estimate.
final class RoutineSummary {
  RoutineSummary(this.routine, this.steps, Map<String, Json> exercises, {double? bodyKg, int setsDelta = 0}) {
    this.exercises = [for (final st in steps) exercises[st['exerciseId']]];
    plans = [for (var i = 0; i < steps.length; i++) FitnessData.plan(steps[i], this.exercises[i])];
    getReadySeconds = routine.integer('getReadySeconds', 10);
    timeline = WorkoutMath.timeline(
      plans,
      getReadySeconds,
      routine.integer('restBetweenExercisesSeconds', 15),
      routine.integer('restBetweenSetsSeconds', 75),
      routine.integer('rounds', 1),
      setsDelta: setsDelta,
    );
    durationSeconds = WorkoutMath.durationSeconds(timeline, plans);
    blockMinutes = WorkoutMath.blockMinutes(timeline, plans, getReadySeconds);
    kcal = bodyKg == null ? null : WorkoutMath.plannedKcal(timeline, plans, bodyKg);
  }

  factory RoutineSummary.of(DataSnapshot s, Json routine, {DateTime? today}) => RoutineSummary(
    routine,
    FitnessData.stepsOf(s[EntityType.routineStep], routine.id),
    s.index(EntityType.exerciseDefinition),
    bodyKg: FitnessData.latestWeightKg(s[EntityType.healthRecord]),
    setsDelta: FitnessData.setsDelta(FitnessData.profile(s), today ?? AppTime.today()),
  );

  final Json routine;
  final List<Json> steps;
  late final List<Json?> exercises;
  late final List<StepPlan> plans;
  late final int getReadySeconds;
  late final List<WorkoutSegment> timeline;

  /// Planned time without the get-ready countdown (Burn 100 Calories: 615 s).
  late final int durationSeconds;
  late final int blockMinutes;

  /// Estimate from the latest weight log; null without one.
  late final int? kcal;

  String exerciseName(int stepIndex) => exercises[stepIndex]?.str('name', 'Exercise') ?? 'Exercise';
}

/// Equipment a routine or exercise needs that the user does not own (a mat and body weight are always available).
abstract final class EquipmentCheck {
  static const alwaysAvailable = {'mat'};

  static Set<String> ownedTypes(Iterable<Json> equipment) => {...alwaysAvailable, for (final e in equipment) e.str('type')};

  static List<String> requiredTypes(Json? exercise) => (exercise?.str('requiredEquipment') ?? '').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  /// Can the user do this exercise with what they own? (equipment types only)
  static bool canDo(Json exercise, Iterable<Json> equipment) {
    final owned = ownedTypes(equipment);
    return requiredTypes(exercise).every(owned.contains) && hasLoad(exercise.intOrNull('defaultLoadCount'), exercise.intOrNull('defaultLoadGrams'), equipment);
  }

  /// [count] items of [grams] each are owned (dumbbells/kettlebells of that weight, enough of them).
  static bool hasLoad(int? count, int? grams, Iterable<Json> equipment) {
    if (count == null || grams == null) return true;
    final owned = equipment.where((e) => _grams(e['loadGrams']) == grams).fold(0, (a, e) => a + e.integer('quantity', 1));
    return owned >= count;
  }

  /// Human-readable problems for a routine ("Needs a bench", "Needs 2 × 10 kg").
  static List<String> missingFor(RoutineSummary r, Iterable<Json> equipment) {
    final owned = ownedTypes(equipment);
    final out = <String>{};
    for (var i = 0; i < r.steps.length; i++) {
      final x = r.exercises[i];
      for (final t in requiredTypes(x)) {
        if (!owned.contains(t)) out.add('${r.exerciseName(i)} needs a ${t == 'pullUpBar' ? 'pull-up bar' : t}');
      }
      final st = r.steps[i];
      if (!hasLoad(st.intOrNull('loadCount'), st.intOrNull('loadGrams'), equipment)) {
        out.add('${r.exerciseName(i)} needs ${loadLabel(st.intOrNull('loadCount'), st.intOrNull('loadGrams'))}');
      }
    }
    return out.toList();
  }
}

/// Weekly-template slots with their resolved routine and block length.
List<ScheduledWorkout> scheduledWorkouts(Iterable<Json> slots, Iterable<Json> routines, Iterable<Json> steps, Map<String, Json> exercises) {
  final byId = {for (final r in routines) r.id: r};
  final out = <ScheduledWorkout>[];
  for (final slot in slots.where((s) => s['isActive'] != false && s['isDeleted'] != true)) {
    final routine = byId[slot['workoutRoutineId']];
    if (slot['kind'] != 'walk' && routine == null) continue;
    var minutes = slot.integer('durationMinutes', 30);
    var title = 'Light walk';
    if (routine != null) {
      minutes = RoutineSummary(routine, FitnessData.stepsOf(steps, routine.id), exercises).blockMinutes;
      title = '${slot['kind'] == 'conditioning' ? 'Conditioning' : 'Workout'}: ${routine.str('name')}';
    }
    out.add(
      ScheduledWorkout(
        slot.id,
        slot.str('dayOfWeek'),
        slot.integer('weekParity'),
        slot.str('kind'),
        routine?.id,
        slot.flag('isOptional') ? '$title (optional)' : title,
        minutes,
        slot.flag('isOptional'),
        slot.dbl('sortOrder'),
      ),
    );
  }
  return out;
}

/// The active meal plan (ties broken by id, as on the server).
Json? activeMealPlan(Iterable<Json> plans) => (plans.where((p) => p['isActive'] != false && p['isDeleted'] != true).toList()..sort((a, b) => a.id.compareTo(b.id))).firstOrNull;

/// Regenerates the workout and meal blocks of [dates]; user-edited blocks are never changed. Device twin of FitnessPlanSync.
Future<void> reconcileFitnessDays(LocalStore store, Iterable<DateTime> dates) async {
  final slots = await store.all(EntityType.workoutScheduleSlot);
  final plan = activeMealPlan(await store.all(EntityType.mealPlan));
  final events = await store.all(EntityType.calendarEvent);
  final isoDates = {for (final d in dates) AppTime.isoDate(d)};
  bool isFitness(Json e) => e['routineItemId'] != null && e['routineShiftId'] == null && e['linkedEntityType'] != null;
  if (slots.isEmpty && plan == null && !events.any(isFitness)) return;

  final workouts = scheduledWorkouts(slots, await store.all(EntityType.workoutRoutine), await store.all(EntityType.routineStep), {
    for (final x in await store.all(EntityType.exerciseDefinition)) x.id: x,
  });
  final days = plan == null ? const <Json>[] : await store.all(EntityType.mealPlanDay, parentId: plan.id);
  final mealSlots = <Json>[for (final d in days) ...await store.all(EntityType.mealSlot, parentId: d.id)];
  final shifts = (await store.all(EntityType.workShift)).where((s) => RoutinePlanner.isActiveShift(s) && s.utc('startUtc') != null && s.utc('endUtc') != null).toList();
  final planned = <TimeSpanUtc>[
    for (final e in events)
      if (e['routineKind'] == 'sleep' && e.utc('startUtc') != null && e.utc('endUtc') != null) (e.utc('startUtc')!, e.utc('endUtc')!),
  ];
  final shiftSpans = <TimeSpanUtc>[
    for (final s in shifts) (s.utc('startUtc')!, s.utc('endUtc')!.add(Duration(minutes: s.integer('overtimeMinutes')))),
  ];

  final sleepTarget = (await store.all(EntityType.planningProfile)).firstOrNull?.integer('sleepTargetMinutes', 480) ?? 480;
  final (travel, sleep) = shiftRecovery(shifts, planned, sleepTarget);

  for (final iso in isoDates) {
    final date = DateTime.parse(iso);
    final pinned = {
      for (final e in events)
        if (isFitness(e) && e['routineDate'] == iso && e.flag('isUserEdited') && e.utc('startUtc') != null && e.utc('endUtc') != null) e.id: (e.utc('startUtc')!, e.utc('endUtc')!),
    };
    final ownIds = {for (final w in workouts) FitnessPlanner.workoutBlockId(date, w.slotId)};
    final otherWorkouts = [
      for (final e in events)
        if (e['routineKind'] == 'workout' && pinned.containsKey(e.id) && !ownIds.contains(e.id)) pinned[e.id]!,
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final dayRow = days.where((d) => d['dayOfWeek'] == weekdayOf(date)).firstOrNull;
    final meals = [
      for (final m in mealSlots.where((m) => dayRow != null && m['mealPlanDayId'] == dayRow.id))
        PlannedMealSlot(m.id, m.str('name'), m.str('anchor', 'wake'), m.integer('offsetMinutes'), m.integer('durationMinutes', 20), m.flag('reminderEnabled'), m.dbl('sortOrder')),
    ];
    final desired = FitnessPlanner.planDay(
      date,
      workouts,
      meals,
      shiftSpans,
      sleep,
      travel: travel,
      pinned: pinned,
      movedAway: {
        for (final e in events)
          if (isFitness(e) && e['routineDate'] != iso) e.id,
      },
      otherWorkouts: otherWorkouts,
    );
    await _applyFitness(store, events.where((e) => isFitness(e) && e['routineDate'] == iso).toList(), desired, iso);
  }
}

/// Cab preparation/travel spans of active [shifts], and [sleep] plus an estimated window for shifts without a planned sleep block.
(List<TimeSpanUtc>, List<TimeSpanUtc>) shiftRecovery(Iterable<Json> shifts, List<TimeSpanUtc> sleep, int sleepMinutes) {
  final travel = <TimeSpanUtc>[];
  final frames = <(DateTime, DateTime, DateTime)>[];
  for (final s in shifts) {
    final blocks = ShiftSyncCalc.protected(s);
    if (blocks.isEmpty) continue;
    var first = blocks.first.startUtc;
    var home = blocks.first.endUtc;
    for (final b in blocks) {
      if (b.id != 'shift') travel.add((b.startUtc, b.endUtc));
      if (b.startUtc.isBefore(first)) first = b.startUtc;
      if (b.endUtc.isAfter(home)) home = b.endUtc;
    }
    frames.add((s.utc('startUtc')!, first, home));
  }
  return (travel, FitnessPlanner.withShiftSleep(sleep, frames, sleepMinutes));
}

/// Re-plans today and the next [days] − 1 days (start-up, template and meal-plan edits).
Future<void> refreshUpcomingFitness(LocalStore store, {int days = 7, DateTime? today}) {
  final start = today ?? AppTime.today();
  return reconcileFitnessDays(store, [for (var i = 0; i < days; i++) start.add(Duration(days: i))]);
}

Future<void> _applyFitness(LocalStore store, List<Json> existing, List<FitnessBlock> desired, String iso) async {
  final protected = (await store.all(EntityType.routineLog)).where((l) => l['status'] != 'skipped').map((l) => l['calendarEventId']).toSet();
  final sessions = (await store.all(EntityType.workoutSession)).where((w) => w['date'] == iso && const {'completed', 'partial'}.contains(w['status'])).toList();
  for (final e in existing) {
    if (e['linkedEntityType'] == 'WorkoutRoutine' && sessions.any((w) => w['workoutRoutineId'] == e['linkedEntityId'])) protected.add(e.id);
  }
  final wanted = desired.map((d) => d.id).toSet();
  for (final e in existing) {
    if (e.flag('isUserEdited') || protected.contains(e.id) || wanted.contains(e.id)) continue;
    await store.remove(EntityType.calendarEvent, e.id, runHooks: false);
  }
  for (final b in desired) {
    final found = await store.getWithDeleted(EntityType.calendarEvent, b.id);
    final current = found?.$1;
    if (protected.contains(b.id) || (current != null && current.flag('isUserEdited'))) continue;
    final unchanged =
        current != null &&
        found!.$2 == false &&
        current['title'] == b.title &&
        current.utc('startUtc') == b.startUtc &&
        current.utc('endUtc') == b.endUtc &&
        current['reminderMinutesBefore'] == b.reminderMinutesBefore;
    if (unchanged) continue;
    await store.save(EntityType.calendarEvent, {
      ...?current,
      'id': b.id,
      'title': b.title,
      'eventType': 'timeBlock',
      'startUtc': AppTime.isoUtc(b.startUtc),
      'endUtc': AppTime.isoUtc(b.endUtc),
      'allDay': false,
      'reminderMinutesBefore': b.reminderMinutesBefore,
      'routineItemId': b.sourceId,
      'routineShiftId': null,
      'routineDate': iso,
      'routineKind': b.kind,
      'isUserEdited': false,
      'linkedEntityType': b.routineId == null ? b.sourceType : 'WorkoutRoutine',
      'linkedEntityId': b.routineId ?? b.sourceId,
      'description': b.kind == 'workout' ? 'From your training plan' : 'From your meal plan',
    }, runHooks: false);
  }
}

/// One food on today's plate, with its scaled servings.
final class PlateItem {
  const PlateItem(this.item, this.food, this.servings, this.scaled);

  final Json item;
  final Json food;
  final double servings;

  /// True when the portion moved with the calorie target.
  final bool scaled;

  double get kcal => food.dbl('kcal') * servings;
  double get protein => food.dbl('proteinG') * servings;
  double get carbs => food.dbl('carbsG') * servings;
  double get fat => food.dbl('fatG') * servings;
}

final class PlateSlot {
  const PlateSlot(this.slot, this.items, this.block);

  final Json slot;
  final List<PlateItem> items;

  /// Planner block for the slot on that day (time), if planned.
  final Json? block;

  double get kcal => items.fold(0, (a, i) => a + i.kcal);
  double get protein => items.fold(0, (a, i) => a + i.protein);
  double get carbs => items.fold(0, (a, i) => a + i.carbs);
  double get fat => items.fold(0, (a, i) => a + i.fat);
}

/// The day's diet: target with every input, plate scaled to the target, and what was already logged.
final class DayPlate {
  DayPlate._(this.date, this.target, this.inputs, this.slots, this.factor, this.loggedKcal, this.loggedProtein, this.planKcal, this.missing);

  final DateTime date;

  /// Null until the diet setup (sex, birth year, height, weight) is complete.
  final DietTarget? target;

  /// Human-readable inputs ("Weight 60.0 kg (log of 30 Nov)").
  final List<(String, String)> inputs;
  final List<PlateSlot> slots;
  final double factor;
  final double loggedKcal;
  final double loggedProtein;
  final double planKcal;

  /// Setup fields still missing.
  final List<String> missing;

  static DayPlate of(DataSnapshot s, DateTime date) {
    final profile = FitnessData.profile(s);
    final weight = FitnessData.latestWeightKg(s[EntityType.healthRecord]);
    final missing = [
      if (profile?['sex'] == null) 'sex',
      if (profile?['birthYear'] == null) 'birth year',
      if (profile?['heightCm'] == null) 'height',
      if (weight == null) 'a weight log',
    ];
    final iso = AppTime.isoDate(date);
    final routines = s.index(EntityType.workoutRoutine);
    final conditioning = s[EntityType.workoutSession]
        .where((w) => w['date'] == iso && routines[w['workoutRoutineId']]?['goal'] == 'conditioning')
        .fold(0, (a, w) => a + w.integer('estimatedKcal'));
    DietTarget? target;
    final inputs = <(String, String)>[];
    if (missing.isEmpty) {
      final age = date.year - profile!.integer('birthYear');
      target = DietMath.compute(
        sex: profile.str('sex'),
        weightKg: weight!,
        heightCm: profile.integer('heightCm'),
        age: age,
        activity: profile.strOrNull('activityLevel'),
        fitnessGoal: profile.str('fitnessGoal', 'gain'),
        surplusKcal: profile.integer('calorieSurplusKcal', 400),
        adjustmentKcal: profile.integer('calorieAdjustmentKcal'),
        proteinPerKg: profile.dbl('proteinPerKg', 1.8),
        fatPercent: profile.integer('fatPercent', 25),
        conditioningKcal: conditioning,
      );
      final w = WeightTrend.readings(s[EntityType.healthRecord])..sort((a, b) => b.$1.compareTo(a.$1));
      inputs.addAll([
        ('Sex', profile.str('sex').capitalized),
        ('Age', '$age (born ${profile.integer('birthYear')})'),
        ('Height', '${profile.integer('heightCm')} cm'),
        ('Weight', '${weight.toStringAsFixed(1)} kg (log of ${DateFmt.shortDate(w.first.$1)})'),
        ('BMR (Mifflin–St Jeor)', '${_fmt(target.bmr)} kcal'),
        ('Activity factor', '× ${target.activityFactor}'),
        ('Maintenance', '${target.maintenance} kcal'),
        (profile['fitnessGoal'] == 'lose' ? 'Deficit (BMR floor)' : 'Surplus', '${target.surplusKcal} kcal'),
        if (target.adjustmentKcal != 0) ('Approved adjustment', '${target.adjustmentKcal > 0 ? '+' : ''}${target.adjustmentKcal} kcal'),
        if (target.conditioningKcal != 0) ('Conditioning today (added back)', '+${target.conditioningKcal} kcal'),
        ('Daily target', '${target.targetKcal} kcal'),
        ('Protein', '${target.proteinPerKg} g/kg → ${target.proteinG} g'),
        ('Fat', '${target.fatPercent} % → ${target.fatG} g'),
        ('Carbs (the rest)', '${target.carbsG} g'),
      ]);
    }

    final plan = activeMealPlan(s[EntityType.mealPlan]);
    final day = plan == null ? null : s[EntityType.mealPlanDay].where((d) => d['mealPlanId'] == plan.id && d['dayOfWeek'] == weekdayOf(date)).firstOrNull;
    final foods = s.index(EntityType.foodItem);
    final slotRows = day == null
        ? <Json>[]
        : (s[EntityType.mealSlot].where((m) => m['mealPlanDayId'] == day.id).toList()..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder'))));
    final itemsBySlot = <String, List<Json>>{};
    for (final i in s[EntityType.mealSlotItem]) {
      (itemsBySlot[i.str('mealSlotId')] ??= []).add(i);
    }
    var planKcal = 0.0;
    var scalableKcal = 0.0;
    for (final slot in slotRows) {
      for (final i in itemsBySlot[slot.id] ?? const <Json>[]) {
        final f = foods[i['foodItemId']];
        if (f == null) continue;
        final k = f.dbl('kcal') * i.dbl('servings', 1);
        planKcal += k;
        if (f.flag('isScalable')) scalableKcal += k;
      }
    }
    final factor = target == null ? 1.0 : DietMath.scaleFactor(planKcal, scalableKcal, target.targetKcal);
    final blocks = {
      for (final e in s[EntityType.calendarEvent].where((e) => e['routineDate'] == iso && e['linkedEntityType'] == FitnessPlanner.mealSource)) e.str('routineItemId'): e,
    };
    final slots = [
      for (final slot in slotRows)
        PlateSlot(slot, [
          for (final i in (itemsBySlot[slot.id] ?? const <Json>[])..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder'))))
            if (foods[i['foodItemId']] case final f?)
              PlateItem(i, f, f.flag('isScalable') ? DietMath.scaleServings(i.dbl('servings', 1), factor) : i.dbl('servings', 1), f.flag('isScalable') && factor != 1),
        ], blocks[slot.id]),
    ];
    final logs = s[EntityType.healthRecord].where((r) => r['metric'] == 'meal' && r['date'] == iso);
    return DayPlate._(date, target, inputs, slots, factor, logs.fold(0.0, (a, r) => a + r.dbl('value')), logs.fold(0.0, (a, r) => a + _protein(r)), planKcal, missing);
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// Protein is kept in the meal log's notes as "… · 12 g protein".
  static double _protein(Json r) => loggedProteinG(r);

  double get plateKcal => slots.fold(0, (a, s) => a + s.kcal);
  double get plateProtein => slots.fold(0, (a, s) => a + s.protein);
}

/// Meal-log id for ticking a plan item on a date: ticking twice never logs twice; unticking removes the log.
String plateLogId(DateTime date, String mealSlotItemId) =>
    const Uuid().v5(Namespace.url.value, 'core360:fitness:meal-log:${AppTime.isoDate(date)}:$mealSlotItemId');

/// Protein grams a meal log carries in its notes (0 when it has none).
double loggedProteinG(Json r) => double.tryParse(RegExp(r'([\d.]+) g protein').firstMatch(r.str('notes'))?.group(1) ?? '') ?? 0;

/// Meal-log record for eating [servings] of [food] (kcal value, protein in the notes so the plate rings can sum it).
Json mealLog(Json food, double servings, DateTime date, {String? slotName, String? mealSlotItemId}) {
  final kcal = (food.dbl('kcal') * servings).round();
  final protein = food.dbl('proteinG') * servings;
  return {
    'date': AppTime.isoDate(date),
    'metric': 'meal',
    'value': kcal,
    'unit': 'kcal',
    'source': 'manual',
    'notes':
        '${slotName == null ? '' : '$slotName: '}${food.str('name')} × ${_servings(servings)} · ${protein.toStringAsFixed(1)} g protein (estimate)'
        '${mealSlotItemId == null ? '' : ' #$mealSlotItemId'}',
  };
}

String _servings(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Weekly grocery list from the active plan: quantity per food summed over the 7 days (portions scaled to today's target).
final class GroceryLine {
  const GroceryLine(this.food, this.servings, this.quantity, this.unit);

  final Json food;
  final double servings;
  final double quantity;
  final String unit;

  String get category => food.str('category', 'Other');
}

List<GroceryLine> groceryList(DataSnapshot s, {double factor = 1}) {
  final plan = activeMealPlan(s[EntityType.mealPlan]);
  if (plan == null) return const [];
  final foods = s.index(EntityType.foodItem);
  final days = s[EntityType.mealPlanDay].where((d) => d['mealPlanId'] == plan.id).map((d) => d.id).toSet();
  final slots = s[EntityType.mealSlot].where((m) => days.contains(m['mealPlanDayId'])).map((m) => m.id).toSet();
  final totals = <String, double>{};
  for (final i in s[EntityType.mealSlotItem].where((i) => slots.contains(i['mealSlotId']))) {
    final f = foods[i['foodItemId']];
    if (f == null) continue;
    final servings = f.flag('isScalable') ? DietMath.scaleServings(i.dbl('servings', 1), factor) : i.dbl('servings', 1);
    totals[f.id] = (totals[f.id] ?? 0) + servings;
  }
  final lines = [for (final e in totals.entries) GroceryLine(foods[e.key]!, e.value, e.value * foods[e.key]!.dbl('servingSize'), foods[e.key]!.str('servingUnit', 'g'))]
    ..sort((a, b) {
      final c = a.category.compareTo(b.category);
      return c != 0 ? c : a.food.str('name').compareTo(b.food.str('name'));
    });
  return lines;
}

String groceryCsv(List<GroceryLine> lines) {
  String q(String v) => '"${v.replaceAll('"', '""')}"';
  return [
    'Category,Food,Servings,Quantity,Unit',
    for (final l in lines) [q(l.category), q(l.food.str('name')), _servings(l.servings), l.quantity.toStringAsFixed(0), l.unit].join(','),
  ].join('\n');
}

/// Today's planned workout block (earliest not yet finished), with its routine.
(Json, Json?)? todaysWorkout(DataSnapshot s, DateTime nowUtc) {
  final iso = AppTime.isoDate(AppTime.dateOnly(AppTime.local(nowUtc)));
  final blocks = s[EntityType.calendarEvent].where((e) => e['routineKind'] == 'workout' && e['routineDate'] == iso).toList()
    ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
  final block = blocks.firstOrNull;
  if (block == null) return null;
  return (block, block['linkedEntityType'] == 'WorkoutRoutine' ? s.byId(EntityType.workoutRoutine, block['linkedEntityId'] as String?) : null);
}

/// Water target: 2.5 l plus 500 ml on days with a workout (planned or done).
int waterTargetMl(DataSnapshot s, DateTime date) {
  final iso = AppTime.isoDate(date);
  final workoutDay = s[EntityType.workoutSession].any((w) => w['date'] == iso) || s[EntityType.calendarEvent].any((e) => e['routineKind'] == 'workout' && e['routineDate'] == iso);
  return 2500 + (workoutDay ? 500 : 0);
}

/// Fitness section of the weekly/monthly reviews (null without fitness data in the period).
final class FitnessReview {
  FitnessReview._(
    this.sessionsDone,
    this.sessionsPlanned,
    this.trainingMinutes,
    this.progressionEvents,
    this.avgKcal,
    this.avgProtein,
    this.targetKcal,
    this.targetProtein,
    this.weightChange,
  );

  final int sessionsDone;
  final int sessionsPlanned;
  final int trainingMinutes;

  /// Steps that reached the top of the rep range on every set in a session of the period.
  final int progressionEvents;
  final double? avgKcal;
  final double? avgProtein;
  final int? targetKcal;
  final int? targetProtein;

  /// Last minus first weigh-in in the period (kg).
  final double? weightChange;

  static FitnessReview? of(DataSnapshot s, DateTime from, DateTime to) {
    bool inPeriod(String? iso) {
      final d = iso == null ? null : DateTime.tryParse(iso);
      return d != null && !d.isBefore(from) && d.isBefore(to);
    }

    final today = AppTime.today();
    final sessions = s[EntityType.workoutSession].where((w) => inPeriod(w.strOrNull('date')) && w['status'] != 'abandoned').toList();
    final planned = s[EntityType.calendarEvent]
        .where((e) => e['routineKind'] == 'workout' && e['linkedEntityType'] == 'WorkoutRoutine' && inPeriod(e.strOrNull('routineDate')) && !e.str('title').endsWith('(optional)'))
        .where((e) => !DateTime.parse(e.str('routineDate')).isAfter(today))
        .length;
    final meals = s[EntityType.healthRecord].where((r) => r['metric'] == 'meal' && inPeriod(r.strOrNull('date'))).toList();
    final weights = WeightTrend.readings(s[EntityType.healthRecord].where((r) => inPeriod(r.strOrNull('date'))))..sort((a, b) => a.$1.compareTo(b.$1));
    if (sessions.isEmpty && planned == 0 && meals.isEmpty && weights.isEmpty) return null;
    if (!FitnessData.isSetUp(s) && sessions.isEmpty) return null;

    final steps = s.index(EntityType.routineStep);
    var events = 0;
    for (final w in sessions) {
      for (final r in sessionResultsOf(w)) {
        final step = steps[r['stepId']];
        final reps = [for (final x in (r['reps'] as List? ?? const [])) (x as num).toInt()];
        if (step != null && step['repMax'] != null && Progression.hitTop(reps, step.integer('sets', 1), step.integer('repMax'))) events++;
      }
    }
    final byDay = <String, (double, double)>{};
    for (final m in meals) {
      final prev = byDay[m.str('date')] ?? (0, 0);
      byDay[m.str('date')] = (prev.$1 + m.dbl('value'), prev.$2 + loggedProteinG(m));
    }
    final target = DayPlate.of(s, today).target;
    return FitnessReview._(
      sessions.length,
      planned,
      sessions.fold(0, (a, w) => a + ((w.utc('endedAtUtc') ?? DateTime(0)).difference(w.utc('startedAtUtc') ?? DateTime(0)).inMinutes).clamp(0, 600)),
      events,
      byDay.isEmpty ? null : byDay.values.fold(0.0, (a, v) => a + v.$1) / byDay.length,
      byDay.isEmpty ? null : byDay.values.fold(0.0, (a, v) => a + v.$2) / byDay.length,
      target?.targetKcal,
      target?.proteinG,
      weights.length < 2 ? null : weights.last.$2 - weights.first.$2,
    );
  }

  List<(String, String)> rows() => [
    ('Workouts done / planned', '$sessionsDone / $sessionsPlanned'),
    ('Training time', DateFmt.duration(trainingMinutes)),
    ('Progression events', '$progressionEvents'),
    ('Average kcal vs target', avgKcal == null ? 'Not logged' : '≈ ${avgKcal!.round()}${targetKcal == null ? '' : ' / $targetKcal'}'),
    ('Average protein vs target', avgProtein == null ? 'Not logged' : '≈ ${avgProtein!.round()} g${targetProtein == null ? '' : ' / $targetProtein g'}'),
    ('Weight change', weightChange == null ? 'Need 2 weigh-ins' : '${weightChange! >= 0 ? '+' : ''}${weightChange!.toStringAsFixed(1)} kg'),
  ];

  List<String> attention() => [
    if (sessionsPlanned > 0 && sessionsDone < sessionsPlanned) '${sessionsPlanned - sessionsDone} planned workout(s) missed',
    if (avgKcal != null && targetKcal != null && avgKcal! < targetKcal! * 0.85) 'Eating well below the calorie target (estimate)',
  ];
}

List<Json> sessionResultsOf(Json session) {
  try {
    final v = jsonDecode(session.str('results', '[]'));
    return v is List
        ? [
            for (final e in v)
              if (e is Map) e.cast<String, dynamic>(),
          ]
        : const [];
  } on FormatException {
    return const [];
  }
}
