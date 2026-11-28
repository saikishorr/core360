import '../../core/domain/fitness_seed.dart';
import '../../core/domain/exercise_guidance.dart';
import 'illustrations/exercise_illustration.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/fitness.dart';
import '../../core/entities/entity_types.dart';
import '../../core/forms/form_engine.dart';
import '../../core/utils/json.dart';

/// Editors for the home fitness and weight-gain diet entities. Ranges and rules mirror backend Validation/FitnessRules.cs.

const workoutGoals = ['conditioning', 'strength', 'hypertrophy', 'mobility'];
const mealSlotKinds = ['breakfast', 'midMorning', 'lunch', 'preWorkout', 'postWorkout', 'dinner', 'bedtime', 'snack'];
const mealAnchors = ['wake', 'sleepStart', 'workoutStart', 'workoutEnd', 'shiftStart', 'shiftEnd', 'dayStart'];
const mealAnchorLabels = {
  'wake': 'After waking',
  'sleepStart': 'Before the sleep block',
  'workoutStart': 'Workout start',
  'workoutEnd': 'Workout end',
  'shiftStart': 'Shift start',
  'shiftEnd': 'Shift end',
  'dayStart': 'Midnight (fixed time)',
};
const weekdayLabels = {'monday': 'Monday', 'tuesday': 'Tuesday', 'wednesday': 'Wednesday', 'thursday': 'Thursday', 'friday': 'Friday', 'saturday': 'Saturday', 'sunday': 'Sunday'};

/// Loads are stored as integer grams; editors show kilograms.
Json _kgIn(Json d, String grams, String kg) {
  final g = d.intOrNull(grams);
  if (g != null) d[kg] = g / 1000;
  return d;
}

Json _kgOut(Json d, String grams, String kg) {
  if (!d.containsKey(kg)) return d; // saved programmatically with grams already set (import, seed)
  final v = d.remove(kg);
  d[grams] = v is num ? (v * 1000).round() : null;
  return d;
}

Map<String, String> _restErrors(Json d, List<String> keys) => {
  for (final k in keys)
    if (d.intOrNull(k) case final v? when v < 0 || v > 600) k: 'Rest must be between 0 and 600 seconds',
};

Map<String, String> _loadErrors(Json d, String count, String grams) {
  final c = d.intOrNull(count);
  final g = d.intOrNull(grams);
  if ((c == null) != (g == null)) return {count: 'Enter both the number of items and the weight of each, or neither'};
  if (c != null && (c < 1 || c > 10)) return {count: 'Use 1 to 10 items'};
  if (g != null && (g < 1 || g > 200000)) return {count: 'Load must be between 1 g and 200 kg'};
  return const {};
}

Map<String, String> _repErrors(Json d) {
  final lo = d.intOrNull('repMin');
  final hi = d.intOrNull('repMax');
  if ((lo != null && (lo < 1 || lo > 200)) || (hi != null && (hi < 1 || hi > 200)) || (lo != null && hi != null && lo > hi)) {
    return {'repMax': 'Rep range must be between 1 and 200, low to high'};
  }
  return const {};
}

/// Built-in routines are read-only (duplicate to edit) – same rule as the server's WorkoutRoutineValidator.
Future<Map<String, String>> _routineStored(Json r, LocalStore store) async {
  final previous = await store.get(EntityType.workoutRoutine, r['id'] as String?);
  if (previous != null && previous.flag('isBuiltIn')) {
    const fixed = ['name', 'goal', 'getReadySeconds', 'rounds', 'restBetweenExercisesSeconds', 'restBetweenSetsSeconds', 'isBuiltIn'];
    if (fixed.any((k) => previous[k] != r[k])) return {'name': 'Built-in routines are read-only – duplicate it to make an editable copy'};
  }
  return const {};
}

Future<Map<String, String>> _stepStored(Json st, LocalStore store) async {
  final x = await store.get(EntityType.exerciseDefinition, st['exerciseId'] as String?);
  if (x?['kind'] == 'timed' && st['durationSeconds'] == null) return {'durationSeconds': 'Timed exercises need a duration'};
  if (x?['kind'] == 'reps' && st['repMin'] == null) return {'repMin': 'Rep exercises need a target rep range'};
  return const {};
}

/// Conditioning at most twice a week while gaining weight.
Future<Map<String, String>> scheduleSlotStored(Json slot, LocalStore store) async {
  if (slot['kind'] != 'conditioning' || slot['isActive'] == false) return const {};
  final parities = [
    for (final x in await store.all(EntityType.workoutScheduleSlot))
      if (x.id != slot['id'] && x['kind'] == 'conditioning' && x['isActive'] != false) x.integer('weekParity'),
    slot.integer('weekParity'),
  ];
  final a = parities.where((p) => p == 0 || p == 1).length;
  final b = parities.where((p) => p == 0 || p == 2).length;
  return (a > 2 || b > 2) ? {'kind': 'Conditioning is limited to twice a week while gaining weight'} : const {};
}

/// The food must be allowed on the slot's weekday (Saturday → no non-veg, eggs per the setting).
Future<String?> dietRuleProblem(LocalStore store, String? mealSlotId, String? foodId) async {
  final slot = await store.get(EntityType.mealSlot, mealSlotId);
  final day = await store.get(EntityType.mealPlanDay, slot?['mealPlanDayId'] as String?);
  final food = await store.get(EntityType.foodItem, foodId);
  if (day == null || food == null) return null;
  final rules = await store.all(EntityType.dietRule);
  return DietRules.isForbiddenOn(food.str('dietClass'), day.str('dayOfWeek'), rules)
      ? '${food.str('name')} (${dietClassLabels[food['dietClass']] ?? food['dietClass']}) is not allowed on ${weekdayLabels[day['dayOfWeek']]}'
      : null;
}

Future<Map<String, String>> _slotItemStored(Json i, LocalStore store) async {
  final problem = await dietRuleProblem(store, i['mealSlotId'] as String?, i['foodItemId'] as String?);
  return problem == null ? const {} : {'foodItemId': problem};
}

Future<Map<String, String>> _planDayStored(Json d, LocalStore store) async {
  final days = await store.all(EntityType.mealPlanDay, parentId: d['mealPlanId'] as String?);
  if (days.any((x) => x.id != d['id'] && x['dayOfWeek'] == d['dayOfWeek'])) return {'dayOfWeek': 'This plan already has that weekday'};
  if (d['id'] == null) return const {};
  final rules = await store.all(EntityType.dietRule);
  final bad = <String>{};
  for (final slot in await store.all(EntityType.mealSlot, parentId: d.id)) {
    for (final i in await store.all(EntityType.mealSlotItem, parentId: slot.id)) {
      final f = await store.get(EntityType.foodItem, i['foodItemId'] as String?);
      if (f != null && DietRules.isForbiddenOn(f.str('dietClass'), d.str('dayOfWeek'), rules)) bad.add(f.str('name'));
    }
  }
  return bad.isEmpty ? const {} : {'dayOfWeek': '${weekdayLabels[d['dayOfWeek']]} does not allow: ${bad.join(', ')}'};
}

Future<Map<String, String>> _dietRuleStored(Json r, LocalStore store) async {
  if (r['isActive'] == false) return const {};
  final dup = (await store.all(EntityType.dietRule)).any((x) => x.id != r['id'] && x['isActive'] != false && x['dayOfWeek'] == r['dayOfWeek']);
  return dup ? {'dayOfWeek': 'There is already an active rule for this weekday – edit it instead'} : const {};
}

/// Diet setup fields added to the planning profile editor.
const dietProfileFields = <FieldSpec>[
  EnumSpec('sex', 'Sex (for the BMR formula)', ['male', 'female'], required: false),
  IntSpec('birthYear', 'Birth year', min: 1920, max: 2100, helper: 'Age = this year − birth year'),
  IntSpec('heightCm', 'Height', min: 120, max: 230, suffix: 'cm'),
  EnumSpec('activityLevel', 'Activity level', DietMath.activityLevels, required: false, labels: DietMath.activityLabels),
  IntSpec('calorieSurplusKcal', 'Calorie surplus', min: 250, max: 500, suffix: 'kcal', helper: '+250 to +500 above maintenance (default +400)'),
  DecimalSpec('proteinPerKg', 'Protein per kg', suffix: 'g/kg', helper: '1.6–2.2 (default 1.8)'),
  IntSpec('fatPercent', 'Fat share of calories', min: 25, max: 30, suffix: '%'),
  IntSpec('gainRateMinGramsPerWeek', 'Target gain from', min: 0, max: 1500, suffix: 'g/week'),
  IntSpec('gainRateMaxGramsPerWeek', 'Target gain up to', min: 0, max: 1500, suffix: 'g/week'),
];

Map<String, String> dietProfileErrors(Json d) => {
  if (d.intOrNull('calorieSurplusKcal') case final v? when v < 250 || v > 500) 'calorieSurplusKcal': 'The surplus must be between +250 and +500 kcal',
  if ((d['proteinPerKg'] as num?) case final v? when v < 1.6 || v > 2.2) 'proteinPerKg': 'Protein must be between 1.6 and 2.2 g per kg',
  if (d.intOrNull('fatPercent') case final v? when v < 25 || v > 30) 'fatPercent': 'Fat must be 25–30 % of calories',
  if (d.integer('gainRateMinGramsPerWeek', 250) >= d.integer('gainRateMaxGramsPerWeek', 500)) 'gainRateMaxGramsPerWeek': 'The weekly gain range must be low to high',
};

final Map<EntityType, FormDefinition> fitnessForms = {
  EntityType.equipmentItem: FormDefinition(
    title: 'equipment',
    defaults: () => {'type': 'dumbbell', 'quantity': 1},
    prepare: (d) => _kgIn(d, 'loadGrams', '_loadKg'),
    beforeSave: (d) => _kgOut(d, 'loadGrams', '_loadKg'),
    validate: (d) => {
      if (d.integer('quantity', 1) < 1 || d.integer('quantity', 1) > 50) 'quantity': 'Quantity must be between 1 and 50',
      if ((d['type'] == 'dumbbell' || d['type'] == 'kettlebell') && d['_loadKg'] == null && d['loadGrams'] == null) '_loadKg': 'Enter the weight of one item',
    },
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'e.g. Dumbbell 10 kg'),
      EnumSpec('type', 'Type', equipmentTypes, labels: {'pullUpBar': 'Pull-up bar'}),
      DecimalSpec('_loadKg', 'Weight of one item', suffix: 'kg', helper: 'Stored in grams'),
      IntSpec('quantity', 'How many', min: 1, max: 50, required: true),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.exerciseDefinition: FormDefinition(
    title: 'exercise',
    defaults: () => {'kind': 'reps', 'met': 3.5, 'repMin': 10, 'repMax': 15},
    prepare: (d) => _kgIn(d, 'defaultLoadGrams', '_loadKg'),
    beforeSave: (d) => _kgOut(d, 'defaultLoadGrams', '_loadKg'),
    validate: (d) => {
      if (d['kind'] == 'timed' && (d.intOrNull('defaultDurationSeconds') ?? 0) <= 0) 'defaultDurationSeconds': 'Duration must be greater than 0',
      if (d['kind'] == 'reps' && d['repMin'] == null) 'repMin': 'Enter the lowest reps of the range',
      if (((d['met'] as num?) ?? 0) < 1 || ((d['met'] as num?) ?? 0) > 20) 'met': 'MET must be between 1 and 20',
      if ((d.strOrNull('cues') ?? '').split('\n').where((l) => l.trim().isNotEmpty).length > 5) 'cues': 'Use at most 5 cue lines',
      ..._repErrors(d),
    },
    fields: [
      const TextSpec('name', 'Exercise', required: true),
      const EnumSpec('kind', 'Type', ['timed', 'reps'], labels: {'timed': 'Timed', 'reps': 'Reps'}),
      IntSpec('defaultDurationSeconds', 'Default duration', min: 1, max: 3600, suffix: 's', visibleWhen: (d) => d['kind'] == 'timed'),
      IntSpec('repMin', 'Reps from', min: 1, max: 200, visibleWhen: (d) => d['kind'] == 'reps'),
      IntSpec('repMax', 'Reps to', min: 1, max: 200, visibleWhen: (d) => d['kind'] == 'reps'),
      const TextSpec('muscleGroups', 'Muscle groups', hint: 'comma separated, e.g. quads,glutes'),
      const TextSpec('requiredEquipment', 'Equipment needed', hint: 'dumbbell, mat, bench… (empty = body weight)'),
      const IntSpec('defaultLoadCount', 'Usual load: items', min: 1, max: 10),
      const DecimalSpec('_loadKg', 'Usual load: kg each', suffix: 'kg'),
      const DecimalSpec('met', 'MET (calorie estimate)', helper: 'Metabolic equivalent – the calorie figure is an estimate'),
      const TextSpec('cues', 'Cues (one per line, 3–5)', lines: 5, maxLength: 2000),
      const BoolSpec('isPerSide', 'Per side (announce "switch sides")'),
      const RefSpec('harderVariationId', 'Harder variation (progression)', EntityType.exerciseDefinition),
      ThumbnailSpec(
        'illustrationKey',
        'Illustration (optional)',
        options: {
          for (final e in FitnessSeed.exercises) 'exercise:${ExerciseGuidance.baseKey(e.$1)}': FitnessSeed.exercises.firstWhere((x) => x.$1 == ExerciseGuidance.baseKey(e.$1)).$2,
        },
        thumbnail: (context, key) => ExerciseIllustration(illustrationKey: key, size: 120),
      ),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.workoutRoutine: FormDefinition(
    title: 'routine',
    defaults: () => {'goal': 'strength', 'getReadySeconds': 10, 'restBetweenExercisesSeconds': 15, 'restBetweenSetsSeconds': 75, 'rounds': 1, 'isBuiltIn': false},
    validate: (d) => {
      ..._restErrors(d, ['restBetweenExercisesSeconds', 'restBetweenSetsSeconds', 'getReadySeconds']),
      if (d.integer('rounds', 1) < 1 || d.integer('rounds', 1) > 10) 'rounds': 'Rounds must be between 1 and 10',
    },
    validateStored: _routineStored,
    fields: const [
      TextSpec('name', 'Routine', required: true),
      EnumSpec('goal', 'Goal', workoutGoals),
      IntSpec('getReadySeconds', 'Get-ready countdown', min: 0, max: 600, suffix: 's'),
      IntSpec('restBetweenExercisesSeconds', 'Rest between exercises', min: 0, max: 600, suffix: 's', helper: 'Cardio circuits: 15 s'),
      IntSpec(
        'restBetweenSetsSeconds',
        'Rest between sets',
        min: 0,
        max: 600,
        suffix: 's',
        helper: 'Strength sets need longer rest than a cardio circuit (75 s default) so the muscles recover',
      ),
      IntSpec('rounds', 'Rounds', min: 1, max: 10),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.routineStep: FormDefinition(
    title: 'routine step',
    defaults: () => {'sets': 3, 'sortOrder': 0},
    prepare: (d) => _kgIn(d, 'loadGrams', '_loadKg'),
    beforeSave: (d) => _kgOut(d, 'loadGrams', '_loadKg'),
    validate: (d) => {
      if (d.integer('sets', 1) < 1 || d.integer('sets', 1) > 10) 'sets': 'Sets must be between 1 and 10',
      if (d.intOrNull('durationSeconds') case final v? when v <= 0 || v > 3600) 'durationSeconds': 'Duration must be greater than 0 and at most 1 hour',
      ..._restErrors(d, ['restSecondsOverride']),
      ..._repErrors(d),
      ..._loadErrors({...d, if (d['_loadKg'] is num) 'loadGrams': ((d['_loadKg'] as num) * 1000).round()}, 'loadCount', 'loadGrams'),
    },
    validateStored: _stepStored,
    fields: const [
      RefSpec('workoutRoutineId', 'Routine', EntityType.workoutRoutine, required: true),
      RefSpec('exerciseId', 'Exercise', EntityType.exerciseDefinition, required: true),
      IntSpec('sets', 'Sets', min: 1, max: 10, required: true),
      IntSpec('durationSeconds', 'Time per set (timed)', min: 1, max: 3600, suffix: 's'),
      IntSpec('repMin', 'Reps from', min: 1, max: 200),
      IntSpec('repMax', 'Reps to', min: 1, max: 200, helper: 'Progression fires at the top of the range'),
      IntSpec('loadCount', 'Load: number of dumbbells', min: 1, max: 10),
      DecimalSpec('_loadKg', 'Load: kg each', suffix: 'kg', helper: 'Empty = body weight'),
      IntSpec('restSecondsOverride', 'Rest between sets (override)', min: 0, max: 600, suffix: 's'),
      BoolSpec('isPerSide', 'Per side'),
      BoolSpec('slowTempo', 'Slow tempo (3 s down, 1 s pause)'),
      IntSpec('sortOrder', 'Order', min: 0, max: 1000),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.workoutSession: FormDefinition(
    title: 'workout session',
    defaults: () => {'status': 'completed', 'results': '[]', 'activeSeconds': 0, 'estimatedKcal': 0},
    validate: (d) => {
      if (d.intOrNull('rpe') case final v? when v < 1 || v > 10) 'rpe': 'RPE must be between 1 and 10',
      if ((d.utc('endedAtUtc') ?? DateTime(3000)).isBefore(d.utc('startedAtUtc') ?? DateTime(0))) 'endedAtUtc': 'The end must be after the start',
    },
    beforeSave: (d) {
      final start = d.utc('startedAtUtc');
      if (start != null) d['date'] ??= d['startedAtUtc'].toString().substring(0, 10);
      return d;
    },
    fields: const [
      TextSpec('routineName', 'Routine', required: true),
      RefSpec('workoutRoutineId', 'Routine record', EntityType.workoutRoutine),
      DateSpec('date', 'Date', required: true),
      DateTimeSpec('startedAtUtc', 'Started', required: true),
      DateTimeSpec('endedAtUtc', 'Ended', required: true),
      EnumSpec('status', 'Status', ['completed', 'partial', 'abandoned']),
      SliderSpec('rpe', 'Effort (RPE 1–10)', min: 1, max: 10),
      IntSpec('estimatedKcal', 'Calories (estimate)', min: 0, max: 5000, suffix: 'kcal'),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.workoutScheduleSlot: FormDefinition(
    title: 'training day',
    defaults: () => {'dayOfWeek': 'monday', 'weekParity': '0', 'kind': 'strength', 'isOptional': false, 'isActive': true, 'sortOrder': 0},
    validate: (d) => {
      if (d['kind'] != 'walk' && d['workoutRoutineId'] == null) 'workoutRoutineId': 'Choose the routine for this day',
      if (d.intOrNull('durationMinutes') case final v? when v < 5 || v > 240) 'durationMinutes': 'Duration must be between 5 and 240 minutes',
    },
    validateStored: scheduleSlotStored,
    fields: [
      const EnumSpec('dayOfWeek', 'Day', weekdays, labels: weekdayLabels),
      const EnumSpec('weekParity', 'Week', ['0', '1', '2'], labels: {'0': 'Every week', '1': 'Week A', '2': 'Week B'}),
      const EnumSpec(
        'kind',
        'Session',
        ['strength', 'conditioning', 'walk'],
        labels: {'strength': 'Strength', 'conditioning': 'Conditioning (max 2 a week)', 'walk': 'Light walk'},
      ),
      RefSpec('workoutRoutineId', 'Routine', EntityType.workoutRoutine, visibleWhen: (d) => d['kind'] != 'walk'),
      IntSpec('durationMinutes', 'Duration', min: 5, max: 240, suffix: 'min', visibleWhen: (d) => d['kind'] == 'walk'),
      const BoolSpec('isOptional', 'Optional'),
      const BoolSpec('isActive', 'Active'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
    prepare: (d) => d..['weekParity'] = '${d.integer('weekParity')}',
    beforeSave: (d) => d..['weekParity'] = int.tryParse('${d['weekParity']}') ?? 0,
  ),
  EntityType.foodItem: FormDefinition(
    title: 'food',
    defaults: () => {'servingUnit': 'g', 'servingSize': 100, 'dietClass': 'veg', 'isScalable': false, 'notes': 'Approximate – edit to match your home recipes.'},
    validate: (d) => {
      if (((d['servingSize'] as num?) ?? 0) <= 0 || ((d['servingSize'] as num?) ?? 0) > 5000) 'servingSize': 'Serving size must be between 0 and 5000',
      if (((d['kcal'] as num?) ?? -1) < 0 || ((d['kcal'] as num?) ?? 0) > 5000) 'kcal': 'Calories must be between 0 and 5000 per serving',
      for (final k in const ['proteinG', 'carbsG', 'fatG'])
        if (((d[k] as num?) ?? 0) < 0 || ((d[k] as num?) ?? 0) > 500) k: 'Grams must be between 0 and 500 per serving',
    },
    fields: const [
      TextSpec('name', 'Food', required: true),
      EnumSpec('dietClass', 'Diet class', dietClasses, labels: dietClassLabels),
      TextSpec('servingDescription', 'Serving', hint: 'e.g. 1 roti (30 g atta)'),
      DecimalSpec('servingSize', 'Serving size', required: true),
      EnumSpec('servingUnit', 'Unit', ['g', 'ml']),
      DecimalSpec('kcal', 'Calories per serving', required: true, suffix: 'kcal', helper: 'Approximate'),
      DecimalSpec('proteinG', 'Protein', suffix: 'g'),
      DecimalSpec('carbsG', 'Carbs', suffix: 'g'),
      DecimalSpec('fatG', 'Fat', suffix: 'g'),
      BoolSpec('isScalable', 'Portion scales with the calorie target (roti, rice, milk, peanuts)'),
      TextSpec('category', 'Grocery section', hint: 'e.g. Dairy'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.mealPlan: const FormDefinition(
    title: 'meal plan',
    defaults: _activePlan,
    fields: [TextSpec('name', 'Plan', required: true), BoolSpec('isActive', 'Active (used for today’s plate and the planner)'), TextSpec('notes', 'Notes', lines: 3)],
  ),
  EntityType.mealPlanDay: const FormDefinition(
    title: 'plan day',
    defaults: _monday,
    validateStored: _planDayStored,
    fields: [
      RefSpec('mealPlanId', 'Plan', EntityType.mealPlan, required: true),
      EnumSpec('dayOfWeek', 'Day', weekdays, labels: weekdayLabels),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.mealSlot: FormDefinition(
    title: 'meal slot',
    defaults: () => {'kind': 'snack', 'anchor': 'wake', 'offsetMinutes': 0, 'durationMinutes': 20, 'reminderEnabled': false, 'sortOrder': 0},
    validate: (d) => {
      if (d.integer('offsetMinutes') < -1440 || d.integer('offsetMinutes') > 1440) 'offsetMinutes': 'Offset must be within 24 hours of the anchor',
      if (d.integer('durationMinutes', 20) < 5 || d.integer('durationMinutes', 20) > 240) 'durationMinutes': 'Duration must be between 5 and 240 minutes',
    },
    fields: const [
      RefSpec('mealPlanDayId', 'Plan day', EntityType.mealPlanDay, required: true, display: _dayLabel),
      TextSpec('name', 'Slot', required: true, hint: 'e.g. Breakfast'),
      EnumSpec('kind', 'Kind', mealSlotKinds),
      EnumSpec('anchor', 'Timed from', mealAnchors, labels: mealAnchorLabels),
      IntSpec('offsetMinutes', 'Offset', min: -1440, max: 1440, suffix: 'min', helper: 'Negative = before, e.g. −75 for a pre-workout snack, −40 for bedtime milk'),
      IntSpec('durationMinutes', 'Duration', min: 5, max: 240, suffix: 'min'),
      BoolSpec('reminderEnabled', 'Remind me'),
      IntSpec('sortOrder', 'Order', min: 0, max: 100),
    ],
  ),
  EntityType.mealSlotItem: FormDefinition(
    title: 'meal item',
    defaults: () => {'servings': 1, 'sortOrder': 0},
    validate: (d) => ((d['servings'] as num?) ?? 0) < 0.25 || ((d['servings'] as num?) ?? 0) > 20 ? {'servings': 'Servings must be between 0.25 and 20'} : const {},
    validateStored: _slotItemStored,
    fields: const [
      RefSpec('mealSlotId', 'Meal slot', EntityType.mealSlot, required: true),
      RefSpec('foodItemId', 'Food', EntityType.foodItem, required: true),
      DecimalSpec('servings', 'Servings', required: true),
      IntSpec('sortOrder', 'Order', min: 0, max: 100),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.dietRule: FormDefinition(
    title: 'diet rule',
    defaults: () => {'dayOfWeek': 'saturday', 'forbiddenClasses': 'nonVeg', 'treatEggAsNonVeg': true, 'isActive': true},
    validate: (d) {
      final names = (d.strOrNull('forbiddenClasses') ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      if (names.isEmpty) return {'forbiddenClasses': 'Choose at least one food class to avoid'};
      if (names.any((n) => !dietClasses.contains(n))) return {'forbiddenClasses': 'Food classes are veg, egg or nonVeg'};
      return const {};
    },
    validateStored: _dietRuleStored,
    fields: const [
      EnumSpec('dayOfWeek', 'Day', weekdays, labels: weekdayLabels),
      EnumSpec('forbiddenClasses', 'Avoid', ['nonVeg', 'egg', 'nonVeg,egg'], labels: {'nonVeg': 'Non-veg', 'egg': 'Eggs', 'nonVeg,egg': 'Non-veg and eggs'}),
      BoolSpec('treatEggAsNonVeg', 'Treat eggs as non-veg on this day'),
      BoolSpec('isActive', 'Active'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
};

Json _activePlan() => {'isActive': true, 'isBuiltIn': false};

Json _monday() => {'dayOfWeek': 'monday'};

String _dayLabel(Json d) => weekdayLabels[d['dayOfWeek']] ?? d.str('dayOfWeek');
