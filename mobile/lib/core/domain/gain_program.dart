import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/json.dart';
import 'fitness.dart';
import 'fitness_data.dart';
import 'fitness_seed.dart';
import 'snapshot.dart';

/// Optional lean-gain program: a four-day upper/lower dumbbell split and a budget Indian meal plan (six meals, vegetarian Saturday).
/// It is ordinary routine, schedule and meal-plan data, so every set, portion and time stays editable. Turning it on pauses the
/// previous schedule and plan; turning it off restores them. Rows that already exist are reused, never overwritten.
abstract final class GainProgram {
  static const routineTag = 'upper-lower-split';
  static const planName = 'Lean gain – budget Indian meals';
  static const _previousKey = 'fitness.program.previous';
  static const recoveryNote = 'Recovery day – an easy walk is optional';

  /// (key, name, [(exerciseKey, sets, seconds, repMin, repMax, dumbbells, heaviest suitable grams, note)])
  static const routines = <(String, String, List<(String, int, int?, int?, int?, int?, int?, String?)>)>[
    (
      'upper-a',
      'Upper Body A',
      [
        ('floor-press', 3, null, 10, 15, 2, 12500, 'Stop with 1–2 reps in reserve'),
        ('bent-over-row', 3, null, 12, 15, 2, 12500, null),
        ('overhead-press', 3, null, 8, 12, 2, 7500, null),
        ('biceps-curl', 3, null, 10, 15, 2, 7500, null),
        ('overhead-triceps-extension', 3, null, 10, 15, 1, 10000, null),
        ('plank', 3, 30, null, null, null, null, 'Build up to 45 s'),
      ],
    ),
    (
      'lower-a',
      'Lower Body A',
      [
        ('goblet-squat', 3, null, 10, 15, 1, 20000, null),
        ('rdl', 3, null, 12, 15, 2, 15000, null),
        ('reverse-lunge', 3, null, 8, 12, 2, 7500, 'Per side'),
        ('calf-raise', 3, null, 15, 20, 1, 20000, null),
        ('leg-raises', 3, 30, null, null, null, null, null),
      ],
    ),
    (
      'upper-b',
      'Upper Body B',
      [
        ('push-ups-slow', 3, null, 8, 20, null, null, 'Hands on a bed or chair if 8 clean reps are too hard'),
        ('one-arm-row', 3, null, 10, 12, 1, 15000, 'Per side'),
        ('single-arm-press', 3, null, 8, 12, 1, 10000, 'Per side'),
        ('lateral-raise', 3, null, 10, 15, 2, 5000, null),
        ('hammer-curl', 3, null, 10, 15, 2, 7500, null),
        ('plank', 3, 30, null, null, null, null, 'Build up to 45 s'),
      ],
    ),
    (
      'lower-b',
      'Lower Body B',
      [
        ('bulgarian-split-squat', 3, null, 8, 12, 2, 7500, 'Per side'),
        ('single-leg-rdl', 3, null, 8, 12, 1, 10000, 'Per side'),
        ('glute-bridge', 3, null, 12, 20, 1, 20000, null),
        ('calf-raise', 3, null, 15, 20, 1, 20000, null),
        ('crunches', 3, 30, null, null, null, null, null),
      ],
    ),
  ];

  /// (weekday, routine key or null for an optional recovery walk). Sunday is a full rest day.
  static const schedule = [
    ('monday', 'upper-a'),
    ('tuesday', 'lower-a'),
    ('wednesday', null),
    ('thursday', 'upper-b'),
    ('friday', null),
    ('saturday', 'lower-b'),
  ];

  /// Same layout as [FitnessSeed.foods]; values are approximate.
  static const foods = <(String, String, String, double, String, double, double, double, double, String, bool, String)>[
    ('soya-curry', 'Soya chunk curry', '40 g dry soya', 200, 'g', 205, 21, 16, 6, 'veg', false, 'Pulses'),
    ('chikki', 'Peanut chikki', '1 piece (30 g)', 30, 'g', 150, 4.5, 15, 8, 'veg', false, 'Nuts'),
    ('khichdi', 'Dal khichdi', '1 bowl', 250, 'g', 290, 10, 48, 6, 'veg', false, 'Grains'),
  ];

  /// (key, name, kind, anchor, offset, duration, reminder). Anchored to waking and sleep, so shifts move them.
  static const slots = [
    ('breakfast', 'Breakfast', 'breakfast', 'wake', 30, 20, true),
    ('mid-morning', 'Mid-morning snack', 'midMorning', 'wake', 165, 15, false),
    ('lunch', 'Lunch', 'lunch', 'wake', 300, 30, true),
    ('evening', 'Evening snack', 'snack', 'wake', 570, 15, true),
    ('dinner', 'Dinner', 'dinner', 'sleepStart', -150, 30, true),
    ('bedtime', 'Bedtime snack (optional)', 'bedtime', 'sleepStart', -45, 15, false),
  ];

  /// One entry per weekday (0 = Monday), items in [slots] order. Base ≈ 2 100–2 300 kcal; roti, rice, milk and peanuts then scale to
  /// the calculated target.
  static const days = <List<List<(String, double)>>>[
    [
      [('egg-omelette', 3), ('roti', 2)],
      [('banana', 1), ('roasted-chana', 1)],
      [('rice', 1.5), ('dal', 1), ('sabzi', 1), ('curd', 1)],
      [('milk', 2), ('peanuts', 0.5)],
      [('roti', 3), ('chicken-curry', 1), ('sabzi', 1)],
      [('milk', 2)],
    ],
    [
      [('poha', 1), ('boiled-egg', 2)],
      [('banana', 1), ('peanuts', 0.5)],
      [('rice', 1.5), ('soya-curry', 1), ('curd', 1), ('salad', 1)],
      [('sprouts-chaat', 1), ('milk', 2)],
      [('roti', 3), ('dal', 1), ('paneer', 0.5), ('sabzi', 1)],
      [('milk', 2)],
    ],
    [
      [('oats', 2), ('milk', 2.5), ('banana', 1), ('peanut-butter', 1)],
      [('boiled-egg', 2)],
      [('roti', 3), ('rajma', 1), ('sabzi', 1), ('curd', 1)],
      [('roasted-chana', 1), ('banana', 1)],
      [('rice', 1), ('egg-omelette', 2), ('dal', 1), ('salad', 1)],
      [('milk', 2)],
    ],
    [
      [('besan-chilla', 3), ('curd', 1)],
      [('banana', 1), ('peanuts', 0.5)],
      [('rice', 1.5), ('chicken-curry', 1), ('sabzi', 1), ('curd', 1)],
      [('boiled-egg', 2)],
      [('roti', 3), ('dal', 1), ('sabzi', 1)],
      [('milk', 2)],
    ],
    [
      [('egg-omelette', 3), ('bread', 2)],
      [('banana', 1), ('roasted-chana', 1)],
      [('rice', 1.5), ('chole', 1), ('curd', 1), ('salad', 1)],
      [('milk', 2), ('chikki', 1)],
      [('roti', 3), ('chicken-curry', 1), ('salad', 1)],
      [('milk', 2)],
    ],
    [
      [('paneer-paratha', 1), ('curd', 1), ('milk', 2)],
      [('banana', 1), ('peanuts', 0.5)],
      [('rice', 1.5), ('soya-curry', 1), ('sabzi', 1), ('curd', 1)],
      [('roasted-chana', 1), ('banana', 1)],
      [('roti', 3), ('dal', 1), ('paneer', 0.5), ('sabzi', 1)],
      [('milk', 2)],
    ],
    [
      [('egg-omelette', 3), ('roti', 2)],
      [('sprouts-chaat', 1), ('banana', 1)],
      [('rice', 1.5), ('chicken-curry', 1), ('curd', 1), ('salad', 1)],
      [('milk', 2), ('peanuts', 0.5)],
      [('khichdi', 1), ('roti', 1), ('paneer', 0.5), ('curd', 1)],
      [('milk', 2)],
    ],
  ];

  static bool isProgramRoutine(Json? r) => r != null && r.str('tags').split(',').contains(routineTag);

  /// The split is on when any active training day uses one of its routines.
  static bool isActive(DataSnapshot s) {
    final ids = {
      for (final r in s[EntityType.workoutRoutine])
        if (isProgramRoutine(r)) r.id,
    };
    return s[EntityType.workoutScheduleSlot].any((x) => x['isActive'] != false && ids.contains(x['workoutRoutineId']));
  }

  /// Dumbbells to use: the heaviest owned load up to [maxGrams], otherwise the lightest owned; one instead of two when only single
  /// dumbbells exist. Null when no dumbbell with a known weight is owned.
  static (int, int)? fitLoad(Iterable<Json> equipment, int count, int maxGrams) {
    final owned = <int, int>{};
    for (final e in equipment) {
      final g = e.intOrNull('loadGrams');
      if (e['type'] == 'dumbbell' && g != null) owned[g] = (owned[g] ?? 0) + e.integer('quantity', 1);
    }
    for (final c in [count, if (count > 1) 1]) {
      final loads = [
        for (final e in owned.entries)
          if (e.value >= c) e.key,
      ]..sort();
      if (loads.isEmpty) continue;
      return (c, loads.where((g) => g <= maxGrams).lastOrNull ?? loads.first);
    }
    return null;
  }

  static Map<String, Json> _byName(Iterable<Json> rows) => {for (final r in rows) r.str('name').trim().toLowerCase(): r};

  /// Turns the program on. Needs the built-in fitness data ([FitnessSeed.run]). Safe to run again.
  static Future<void> apply(LocalStore store, String namespace) => store.db.transaction(() async {
    String k(String key) => FitnessSeed.id(namespace, 'gain-program:$key');
    final foodNames = {for (final f in [...FitnessSeed.foods, ...foods]) f.$1: f.$2.toLowerCase()};
    final exerciseNames = {for (final e in FitnessSeed.exercises) e.$1: e.$2.toLowerCase()};

    var known = _byName(await store.all(EntityType.foodItem));
    for (final f in foods) {
      if (known.containsKey(f.$2.toLowerCase()) || await store.getWithDeleted(EntityType.foodItem, k('food:${f.$1}')) != null) continue;
      await store.save(EntityType.foodItem, {
        'id': k('food:${f.$1}'),
        'name': f.$2,
        'servingDescription': f.$3,
        'servingSize': f.$4,
        'servingUnit': f.$5,
        'kcal': f.$6,
        'proteinG': f.$7,
        'carbsG': f.$8,
        'fatG': f.$9,
        'dietClass': f.$10,
        'isScalable': f.$11,
        'category': f.$12,
        'isBuiltIn': true,
        'notes': FitnessSeed.foodNote,
      }, runHooks: false);
    }
    known = _byName(await store.all(EntityType.foodItem));

    // Routines: editable copies, with loads picked from the dumbbells the user owns.
    final exercises = _byName(await store.all(EntityType.exerciseDefinition));
    final equipment = await store.all(EntityType.equipmentItem);
    final existing = await store.all(EntityType.workoutRoutine);
    final routineIds = <String, String>{};
    for (final (key, name, steps) in routines) {
      final found = existing.where((r) => r['name'] == name && isProgramRoutine(r)).firstOrNull;
      if (found != null) {
        routineIds[key] = found.id;
        continue;
      }
      final id = routineIds[key] = k('routine:$key');
      await store.save(EntityType.workoutRoutine, {
        'id': id,
        'name': name,
        'goal': 'hypertrophy',
        'getReadySeconds': 10,
        'restBetweenExercisesSeconds': 60,
        'restBetweenSetsSeconds': 75,
        'rounds': 1,
        'tags': 'strength,dumbbells,weight gain,$routineTag',
        'isBuiltIn': false,
        'notes': 'Reach the top of the rep range on every set in two sessions running and Core360 suggests the next step.',
      }, runHooks: false);
      for (final (i, st) in steps.indexed) {
        final x = exercises[exerciseNames[st.$1]];
        if (x == null) continue;
        final load = st.$6 == null ? null : fitLoad(equipment, st.$6!, st.$7!) ?? (st.$6!, x.integer('defaultLoadGrams', 5000));
        await store.save(EntityType.routineStep, {
          'id': k('step:$key:$i'),
          'workoutRoutineId': id,
          'exerciseId': x.id,
          'sortOrder': i,
          'sets': st.$2,
          'durationSeconds': st.$3,
          'repMin': st.$4,
          'repMax': st.$5,
          'loadCount': load?.$1,
          'loadGrams': load?.$2,
          'isPerSide': x.flag('isPerSide'),
          'slowTempo': false,
          'notes': st.$8,
        }, runHooks: false);
      }
    }

    // Weekly schedule: program days on, everything else paused (remembered for [remove]).
    final slotRows = await store.all(EntityType.workoutScheduleSlot);
    final mine = <String>{};
    for (final (i, (day, key)) in schedule.indexed) {
      final routineId = key == null ? null : routineIds[key];
      final id = k('slot:$day');
      final row =
          slotRows.where((r) => r.id == id).firstOrNull ??
          slotRows.where((r) => r['dayOfWeek'] == day && (routineId == null ? r['notes'] == recoveryNote : r['workoutRoutineId'] == routineId)).firstOrNull;
      mine.add(row?.id ?? id);
      if (row != null && row['isActive'] != false) continue;
      await store.save(EntityType.workoutScheduleSlot, {
        ...?row,
        'id': row?.id ?? id,
        if (row == null) ...{
          'dayOfWeek': day,
          'weekParity': 0,
          'kind': routineId == null ? 'walk' : 'strength',
          'workoutRoutineId': routineId,
          'isOptional': routineId == null,
          'durationMinutes': routineId == null ? 20 : null,
          'sortOrder': i,
          'notes': routineId == null ? recoveryNote : null,
        },
        'isActive': true,
      }, runHooks: false);
    }
    final paused = <String>[];
    for (final r in slotRows.where((r) => r['isActive'] != false && !mine.contains(r.id))) {
      paused.add(r.id);
      await store.save(EntityType.workoutScheduleSlot, {...r, 'isActive': false}, runHooks: false);
    }

    // Meal plan.
    final plans = await store.all(EntityType.mealPlan);
    final previousPlan = activeMealPlan(plans);
    final plan = plans.where((p) => p['name'] == planName).firstOrNull;
    if (plan == null) {
      final planId = k('plan');
      final rules = await store.all(EntityType.dietRule);
      await store.save(EntityType.mealPlan, {
        'id': planId,
        'name': planName,
        'isActive': true,
        'isBuiltIn': true,
        'notes': 'Everyday Indian food. Portions of roti, rice, milk and peanuts scale to your calculated target. All values are estimates.',
      }, runHooks: false);
      for (final (d, meals) in days.indexed) {
        await store.save(EntityType.mealPlanDay, {'id': k('day:$d'), 'mealPlanId': planId, 'dayOfWeek': weekdays[d]}, runHooks: false);
        for (final (j, slot) in slots.indexed) {
          final slotId = k('day:$d:${slot.$1}');
          await store.save(EntityType.mealSlot, {
            'id': slotId,
            'mealPlanDayId': k('day:$d'),
            'name': slot.$2,
            'kind': slot.$3,
            'anchor': slot.$4,
            'offsetMinutes': slot.$5,
            'durationMinutes': slot.$6,
            'reminderEnabled': slot.$7,
            'sortOrder': j,
          }, runHooks: false);
          for (final (n, (food, servings)) in meals[j].indexed) {
            final row = known[foodNames[food]];
            // A deleted food, or one the user's own diet rules exclude that day, is left out.
            if (row == null || DietRules.isForbiddenOn(row.str('dietClass'), weekdays[d], rules)) continue;
            await store.save(EntityType.mealSlotItem, {
              'id': k('day:$d:${slot.$1}:$n'),
              'mealSlotId': slotId,
              'foodItemId': row.id,
              'servings': servings,
              'sortOrder': n,
            }, runHooks: false);
          }
        }
      }
    }
    for (final p in plans) {
      final active = p.id == plan?.id;
      if ((p['isActive'] != false) != active) await store.save(EntityType.mealPlan, {...p, 'isActive': active}, runHooks: false);
    }
    if (paused.isNotEmpty || previousPlan?.id != plan?.id) {
      await store.db.setValue(_previousKey, jsonEncode({'slots': paused, 'plan': previousPlan?.id}));
    }
    await refreshUpcomingFitness(store);
  });

  /// Turns the program off and restores the schedule and meal plan that were active before it. Its routines, plan and all logged
  /// history are kept. Returns false when there was no earlier meal plan to go back to.
  static Future<bool> remove(LocalStore store, String namespace) => store.db.transaction(() async {
    final routineIds = {
      for (final r in await store.all(EntityType.workoutRoutine))
        if (isProgramRoutine(r)) r.id,
    };
    final previous = jsonDecodeSafe(await store.db.getValue(_previousKey) ?? '{}');
    // Without the note (e.g. a new phone) the built-in training days come back.
    final slots = {...?(previous['slots'] as List?)?.cast<String>()};
    if (slots.isEmpty) slots.addAll([for (final x in FitnessSeed.schedule) FitnessSeed.id(namespace, 'slot:${x.$1}')]);
    for (final r in await store.all(EntityType.workoutScheduleSlot)) {
      final own = routineIds.contains(r['workoutRoutineId']) || r['notes'] == recoveryNote;
      final active = !own && (r['isActive'] != false || slots.contains(r.id));
      if ((r['isActive'] != false) != active) await store.save(EntityType.workoutScheduleSlot, {...r, 'isActive': active}, runHooks: false);
    }
    final plans = await store.all(EntityType.mealPlan);
    final back = plans.where((p) => p.id == previous['plan'] && p['name'] != planName).firstOrNull;
    if (back != null) {
      for (final p in plans) {
        if ((p['isActive'] != false) != (p.id == back.id)) await store.save(EntityType.mealPlan, {...p, 'isActive': p.id == back.id}, runHooks: false);
      }
    }
    await store.db.removeValue(_previousKey);
    await refreshUpcomingFitness(store);
    return back != null;
  });

  /// Sets every loaded step of the split to the best-fitting dumbbells the user owns now. Returns how many steps changed.
  static Future<int> refitLoads(LocalStore store) => store.db.transaction(() async {
    final equipment = await store.all(EntityType.equipmentItem);
    final names = {for (final x in await store.all(EntityType.exerciseDefinition)) x.id: x.str('name').toLowerCase()};
    final wanted = {
      for (final e in FitnessSeed.exercises)
        for (final r in routines)
          for (final st in r.$3)
            if (st.$1 == e.$1 && st.$6 != null) e.$2.toLowerCase(): (st.$6!, st.$7!),
    };
    var changed = 0;
    for (final r in (await store.all(EntityType.workoutRoutine)).where(isProgramRoutine)) {
      for (final st in await store.all(EntityType.routineStep, parentId: r.id)) {
        final count = st.intOrNull('loadCount');
        if (count == null) continue;
        final (c, max) = wanted[names[st['exerciseId']]] ?? (count, 10000);
        final load = fitLoad(equipment, c, max);
        if (load == null || (load.$1 == count && load.$2 == st.intOrNull('loadGrams'))) continue;
        await store.save(EntityType.routineStep, {...st, 'loadCount': load.$1, 'loadGrams': load.$2}, runHooks: false);
        changed++;
      }
    }
    return changed;
  });
}

/// Preparation tips and cheaper swaps. A tip the user writes in a meal item's notes wins over the built-in one.
abstract final class MealGuidance {
  static const _tips = <String, String>{
    'roti (whole wheat)': 'Knead dough for two days and keep it covered in the fridge.',
    'rice (cooked)': 'Cook once for lunch and dinner; cool quickly, refrigerate and reheat until steaming.',
    'whole-wheat bread': 'Toast it dry or with a little ghee.',
    'poha': 'Rinse, drain 5 minutes, then toss with onion, peas and peanuts.',
    'upma': 'Dry-roast a week’s rava in advance so it cooks in 10 minutes.',
    'oats': 'Simmer in the milk for 5 minutes, or soak overnight before an early shift.',
    'aloo paratha': 'Boil the potatoes the night before.',
    'paneer paratha': 'Crumble and season the paneer the night before.',
    'besan chilla': 'Whisk besan with water, onion and chilli; rest 10 minutes.',
    'egg (omelette / bhurji)': 'Cook with onion and tomato in 1 tsp oil.',
    'boiled egg': 'Boil 10 minutes. Keeps 3 days unpeeled in the fridge.',
    'dal (cooked)': 'Pressure-cook two days’ worth and temper each portion fresh.',
    'rajma (cooked)': 'Soak overnight, then pressure-cook until soft.',
    'chole (cooked)': 'Soak overnight, then pressure-cook until soft.',
    'sprouts chaat': 'Steam 5 minutes, then add lemon, onion and tomato.',
    'roasted chana': 'No cooking – carry a box to work.',
    'soya chunks chaat': 'Boil 5 minutes, squeeze out the water, toss with lemon and spices.',
    'soya chunk curry': 'Boil and squeeze the chunks, then simmer 10 minutes in onion-tomato gravy.',
    'mixed sabzi': 'Chop two days’ vegetables together; use what is in season.',
    'curd': 'Set at home from the day’s milk.',
    'milk (toned)': 'Have it warm, or carry it chilled.',
    'paneer': 'Add at the end so it stays soft.',
    'chicken curry': 'Cook two portions and refrigerate the second for up to 2 days.',
    'fish curry': 'Simmer gently 8–10 minutes; eat the same day.',
    'dal khichdi': 'One pot: equal rice and moong dal, pressure-cooked.',
    'peanuts (roasted)': 'Dry-roast a week’s batch and store airtight.',
    'banana–peanut milkshake (homemade)': 'Blend cold and drink fresh.',
  };

  /// Low-cost staples (compared with paneer, fish or nuts).
  static const _budget = {
    'roti (whole wheat)', 'rice (cooked)', 'poha', 'upma', 'oats', 'besan chilla', 'egg (omelette / bhurji)', 'boiled egg', 'dal (cooked)', 'rajma (cooked)', //
    'chole (cooked)', 'sprouts chaat', 'roasted chana', 'soya chunks chaat', 'soya chunk curry', 'curd', 'milk (toned)', 'banana', 'peanuts (roasted)', 'peanut chikki', 'dal khichdi',
  };

  static bool isBudget(Json food) => _budget.contains(food.str('name').toLowerCase());

  static String? tip(Json food, [Json? item]) => item?.strOrNull('notes') ?? _tips[food.str('name').toLowerCase()];

  static String _role(Json f) {
    final kcal = f.dbl('kcal');
    if (kcal <= 0) return 'other';
    if (f['category'] == 'Vegetables') return 'vegetable';
    if (f.dbl('proteinG') * 4 >= kcal * 0.2) return 'protein';
    return f.dbl('carbsG') * 4 >= kcal * 0.6 ? 'carb' : 'energy';
  }

  /// Up to [limit] budget foods with the same role that the weekday's diet rules allow, closest protein (or energy) per kcal first,
  /// with servings that match the calories.
  static List<(Json, double)> alternatives(DataSnapshot s, Json food, double servings, String weekday, {int limit = 2}) {
    final role = _role(food);
    final kcal = food.dbl('kcal') * servings;
    if (kcal <= 0 || role == 'vegetable' || role == 'other') return const [];
    double density(Json f) => f.dbl('proteinG') / f.dbl('kcal');
    final rules = s[EntityType.dietRule];
    final options =
        [
          for (final f in s[EntityType.foodItem])
            if (f.id != food.id && f.str('name') != food.str('name') && isBudget(f) && _role(f) == role && !DietRules.isForbiddenOn(f.str('dietClass'), weekday, rules)) f,
        ]..sort((a, b) {
          final c = (density(a) - density(food)).abs().compareTo((density(b) - density(food)).abs());
          return c != 0 ? c : a.str('name').compareTo(b.str('name'));
        });
    return [for (final f in options.take(limit)) (f, DietMath.scaleServings(kcal / f.dbl('kcal'), 1))];
  }

  /// Affordable foods that add the most energy per serving and are allowed on [weekday].
  static List<Json> calorieDense(DataSnapshot s, String weekday, {int limit = 3}) {
    final rules = s[EntityType.dietRule];
    return ([
      for (final f in s[EntityType.foodItem])
        if ((f['category'] == 'Add-on' || (isBudget(f) && f['category'] != 'Grains' && f['category'] != 'Pulses')) && !DietRules.isForbiddenOn(f.str('dietClass'), weekday, rules)) f,
    ]..sort((a, b) => b.dbl('kcal').compareTo(a.dbl('kcal')))).take(limit).toList();
  }

  static List<Json> proteinRich(DataSnapshot s, String weekday, {int limit = 3}) {
    final rules = s[EntityType.dietRule];
    return ([
      for (final f in s[EntityType.foodItem])
        if (isBudget(f) && _role(f) == 'protein' && !DietRules.isForbiddenOn(f.str('dietClass'), weekday, rules)) f,
    ]..sort((a, b) => b.dbl('proteinG').compareTo(a.dbl('proteinG')))).take(limit).toList();
  }
}
