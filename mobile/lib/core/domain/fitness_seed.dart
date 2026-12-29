import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/json.dart';
import 'fitness_data.dart';
import 'exercise_guidance.dart';

/// Built-in home fitness and weight-gain diet data. Every row has a stable id derived from a per-user namespace and a fixed key,
/// so seeding twice – or on two devices of the same account – never creates duplicates, and a row the user deleted stays deleted.
/// Nutrition values are approximate (labelled in the app) and meant to be edited to match home recipes.
abstract final class FitnessSeed {
  static const version = 3;
  static const commonMistakes = ExerciseGuidance.mistakes;
  static const foodNote = 'Approximate – edit to match your home recipes.';

  static String id(String namespace, String key) => const Uuid().v5(Namespace.url.value, 'core360:fitness-seed:$namespace:$key');

  static const _kg10 = 10000;
  static const _kg5 = 5000;

  /// (key, name, type, loadGrams, quantity)
  static const equipment = [('dumbbell-10', 'Dumbbell 10 kg', 'dumbbell', _kg10, 1), ('dumbbell-5', 'Dumbbell 5 kg', 'dumbbell', _kg5, 2), ('mat', 'Exercise mat', 'mat', null, 1)];

  /// (key, name, kind, muscles, equipment, seconds, repMin, repMax, met, cues, perSide, loadCount, loadGrams, harderKey)
  static const exercises = <(String, String, String, String, String, int?, int?, int?, double, String, bool, int?, int?, String?)>[
    (
      'high-stepping',
      'High Stepping',
      'timed',
      'cardio,hip flexors',
      '',
      30,
      null,
      null,
      8.0,
      'Drive knees to hip height\nPump your arms\nStay on the balls of your feet',
      false,
      null,
      null,
      null,
    ),
    (
      'jumping-jacks',
      'Jumping Jacks',
      'timed',
      'cardio,shoulders',
      '',
      30,
      null,
      null,
      8.0,
      'Arms overhead as feet go wide\nLand softly\nKeep a steady rhythm',
      false,
      null,
      null,
      null,
    ),
    (
      'mountain-climber',
      'Mountain Climber',
      'timed',
      'core,cardio',
      'mat',
      30,
      null,
      null,
      8.0,
      'Hands under shoulders\nDrive knees to chest one at a time\nKeep hips level',
      false,
      null,
      null,
      null,
    ),
    (
      'squats',
      'Squats',
      'timed',
      'quads,glutes',
      '',
      30,
      null,
      null,
      8.0,
      'Feet shoulder-width\nSit back and down\nKnees track over toes\nStand tall at the top',
      false,
      null,
      null,
      null,
    ),
    (
      'push-ups-timed',
      'Push-Ups',
      'timed',
      'chest,triceps,shoulders',
      'mat',
      30,
      null,
      null,
      8.0,
      'Body in a straight line\nLower chest towards the floor\nPush the floor away\nDrop to knees if needed',
      false,
      null,
      null,
      null,
    ),
    (
      'crunches',
      'Abdominal Crunches',
      'timed',
      'abs',
      'mat',
      30,
      null,
      null,
      8.0,
      'Lower back on the mat\nLift shoulders, not the neck\nBreathe out on the way up',
      false,
      null,
      null,
      null,
    ),
    (
      'leg-raises',
      'Leg Raises',
      'timed',
      'abs,hip flexors',
      'mat',
      30,
      null,
      null,
      8.0,
      'Hands under hips\nLegs straight, lower slowly\nKeep lower back pressed down',
      false,
      null,
      null,
      null,
    ),
    (
      'goblet-squat',
      'Goblet squat',
      'reps',
      'quads,glutes',
      'dumbbell',
      null,
      10,
      15,
      5.0,
      'Hold the dumbbell at your chest\nSit between your heels\nChest up, knees out\nDrive through the whole foot',
      false,
      1,
      _kg10,
      'bulgarian-split-squat',
    ),
    (
      'bulgarian-split-squat',
      'Bulgarian split squat',
      'reps',
      'quads,glutes',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'Rear foot on a chair or bed\nDumbbells at your sides\nDrop the back knee straight down\nFront knee over mid-foot',
      true,
      2,
      _kg5,
      'bulgarian-split-squat-goblet',
    ),
    (
      'bulgarian-split-squat-goblet',
      'Bulgarian split squat (goblet)',
      'reps',
      'quads,glutes',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'Hold one dumbbell at your chest\nRear foot elevated\nControl the way down',
      true,
      1,
      _kg10,
      null,
    ),
    (
      'floor-press',
      'Dumbbell floor press',
      'reps',
      'chest,triceps',
      'dumbbell,mat',
      null,
      10,
      15,
      5.0,
      'Lie on the mat, knees bent\nElbows at about 45°\nPause when upper arms touch the floor',
      false,
      2,
      _kg5,
      'floor-press-1-5',
    ),
    (
      'floor-press-1-5',
      '1½-rep floor press',
      'reps',
      'chest,triceps',
      'dumbbell,mat',
      null,
      8,
      12,
      5.0,
      'Press halfway, lower, then press all the way\nThat is one rep\nMove slowly',
      false,
      2,
      _kg5,
      null,
    ),
    (
      'one-arm-row',
      'One-arm dumbbell row',
      'reps',
      'back,biceps',
      'dumbbell',
      null,
      10,
      12,
      5.0,
      'Hand and knee on a bed or chair\nPull the dumbbell to your hip\nSqueeze the shoulder blade',
      true,
      1,
      _kg10,
      null,
    ),
    (
      'rdl',
      'Romanian deadlift',
      'reps',
      'hamstrings,glutes,back',
      'dumbbell',
      null,
      12,
      15,
      5.0,
      'Soft knees\nPush hips back, dumbbells close to legs\nFlat back\nStand up by squeezing glutes',
      false,
      2,
      _kg5,
      'single-leg-rdl',
    ),
    (
      'single-leg-rdl',
      'Single-leg RDL',
      'reps',
      'hamstrings,glutes',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'Hold the dumbbell opposite the standing leg\nHinge, back leg straight behind\nHips square to the floor',
      true,
      1,
      _kg10,
      null,
    ),
    (
      'overhead-press',
      'Standing overhead press',
      'reps',
      'shoulders,triceps',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'Brace your core\nPress straight up\nDo not lean back',
      false,
      2,
      _kg5,
      'single-arm-press',
    ),
    (
      'single-arm-press',
      'Single-arm press',
      'reps',
      'shoulders,core',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'One dumbbell at the shoulder\nPress without leaning sideways\nFree hand on your hip',
      true,
      1,
      _kg10,
      null,
    ),
    (
      'biceps-curl',
      'Biceps curl',
      'reps',
      'biceps',
      'dumbbell',
      null,
      10,
      15,
      3.5,
      'Elbows by your sides\nCurl without swinging\nLower under control',
      false,
      2,
      _kg5,
      'slow-eccentric-curl',
    ),
    ('slow-eccentric-curl', 'Slow-eccentric curl', 'reps', 'biceps', 'dumbbell', null, 8, 12, 3.5, 'Curl up normally\nLower for 4 seconds\nNo swinging', false, 2, _kg5, null),
    ('plank', 'Plank', 'timed', 'core', 'mat', 30, null, null, 3.8, 'Elbows under shoulders\nStraight line from head to heels\nSqueeze glutes, breathe', false, null, null, null),
    (
      'reverse-lunge',
      'Reverse lunge',
      'reps',
      'quads,glutes',
      'dumbbell',
      null,
      8,
      12,
      5.0,
      'Dumbbells at your sides\nStep back, drop the back knee\nPush through the front heel',
      true,
      2,
      _kg5,
      null,
    ),
    (
      'push-ups-slow',
      'Push-ups (slow, 3 s down)',
      'reps',
      'chest,triceps,shoulders',
      'mat',
      null,
      8,
      20,
      3.8,
      'Lower for 3 seconds\nStraight body line\nStop 1–2 reps before failure',
      false,
      null,
      null,
      'feet-elevated-push-ups',
    ),
    (
      'feet-elevated-push-ups',
      'Feet-elevated push-ups',
      'reps',
      'chest,shoulders,triceps',
      'mat',
      null,
      8,
      15,
      3.8,
      'Feet on a chair or bed\nHands a little wider than shoulders\nKeep hips in line',
      false,
      null,
      null,
      null,
    ),
    (
      'bent-over-row',
      'Bent-over row',
      'reps',
      'back,biceps',
      'dumbbell',
      null,
      12,
      15,
      5.0,
      'Hinge to about 45°\nPull elbows back past your ribs\nFlat back',
      false,
      2,
      _kg5,
      null,
    ),
    (
      'glute-bridge',
      'Glute bridge (dumbbell on hips)',
      'reps',
      'glutes,hamstrings',
      'dumbbell,mat',
      null,
      12,
      20,
      3.5,
      'Dumbbell on your hips\nDrive through heels\nPause and squeeze at the top',
      false,
      1,
      _kg10,
      null,
    ),
    (
      'lateral-raise',
      'Lateral raise',
      'reps',
      'shoulders',
      'dumbbell',
      null,
      10,
      15,
      3.5,
      'Slight bend in the elbows\nRaise to shoulder height\nLower slowly',
      false,
      2,
      _kg5,
      null,
    ),
    (
      'overhead-triceps-extension',
      'Overhead triceps extension',
      'reps',
      'triceps',
      'dumbbell',
      null,
      10,
      15,
      3.5,
      'Hold one dumbbell with both hands\nElbows point up\nLower behind your head, then extend',
      false,
      1,
      _kg10,
      null,
    ),
    ('hammer-curl', 'Hammer curl', 'reps', 'biceps,forearms', 'dumbbell', null, 10, 15, 3.5, 'Palms face each other\nElbows still\nControl the way down', false, 2, _kg5, null),
    (
      'calf-raise',
      'Calf raise (holding dumbbell)',
      'reps',
      'calves',
      'dumbbell',
      null,
      15,
      20,
      3.5,
      'Hold the dumbbell at your side\nRise high on your toes\nPause, lower slowly',
      false,
      1,
      _kg10,
      null,
    ),
    // Timed versions for the body-part and push/pull routines. Pictures are shared through [ExerciseGuidance.aliases].
    ('wide-push-ups', 'Wide push-ups', 'timed', 'chest,shoulders,triceps', 'mat', 40, null, null, 3.8, 'Hands wider than your shoulders\nLower your chest between your hands\nDrop to your knees if needed', false, null, null, null),
    ('close-grip-push-ups', 'Close-grip push-ups', 'timed', 'triceps,chest', 'mat', 40, null, null, 3.8, 'Hands under your chest\nElbows close to your ribs\nDrop to your knees if needed', false, null, null, null),
    ('timed-feet-elevated-push-ups', 'Timed feet-elevated push-ups', 'timed', 'chest,shoulders,triceps', 'mat', 40, null, null, 3.8, 'Feet on a sturdy chair or bed\nKeep your hips in line\nPut your feet on the floor when form breaks', false, null, null, null),
    ('timed-floor-press', 'Timed floor press', 'timed', 'chest,triceps', 'dumbbell,mat', 40, null, null, 5.0, 'Lie on the mat, knees bent\nElbows at about 45°\nSteady rhythm, no bouncing', false, 2, _kg5, null),
    ('squeeze-press', 'Dumbbell squeeze press', 'timed', 'chest,triceps', 'dumbbell,mat', 40, null, null, 5.0, 'Press the dumbbells together above your chest\nKeep squeezing as you lower\nPush up slowly', false, 2, _kg5, null),
    ('timed-bent-over-row', 'Timed bent-over row', 'timed', 'back,biceps', 'dumbbell', 40, null, null, 5.0, 'Hinge to about 45°, flat back\nPull your elbows past your ribs\nLower under control', false, 2, _kg5, null),
    ('wide-elbow-row', 'Wide-elbow row', 'timed', 'back,shoulders', 'dumbbell', 40, null, null, 5.0, 'Hinge to about 45°, flat back\nPull your elbows out wide\nSqueeze your shoulder blades', false, 2, _kg5, null),
    ('timed-one-arm-row', 'Timed one-arm row', 'timed', 'back,biceps', 'dumbbell', 60, null, null, 5.0, 'Hand and knee on a bed or chair\nPull the dumbbell to your hip\nSwitch sides at half time', true, 1, _kg10, null),
    ('timed-rdl', 'Timed Romanian deadlift', 'timed', 'hamstrings,glutes,back', 'dumbbell', 40, null, null, 5.0, 'Soft knees, flat back\nPush your hips back\nStand up by squeezing your glutes', false, 2, _kg5, null),
    ('superman', 'Superman raises', 'timed', 'back,glutes', 'mat', 40, null, null, 3.5, 'Lie face down, arms ahead\nLift your arms, chest and legs together\nHold one second, lower slowly\nLook at the floor', false, null, null, null),
    ('timed-goblet-squat', 'Timed goblet squat', 'timed', 'quads,glutes', 'dumbbell', 40, null, null, 5.0, 'Hold the dumbbell at your chest\nSit between your heels\nDrive through the whole foot', false, 1, _kg10, null),
    ('timed-reverse-lunge', 'Timed reverse lunge', 'timed', 'quads,glutes', 'dumbbell', 40, null, null, 5.0, 'Step back, drop the back knee\nPush through the front heel\nAlternate legs', false, 2, _kg5, null),
    ('timed-glute-bridge', 'Timed glute bridge', 'timed', 'glutes,hamstrings', 'dumbbell,mat', 40, null, null, 3.5, 'Dumbbell on your hips\nDrive through your heels\nSqueeze at the top', false, 1, _kg10, null),
    ('timed-calf-raise', 'Timed calf raise', 'timed', 'calves', 'dumbbell', 40, null, null, 3.5, 'Rise high on your toes\nPause at the top\nLower slowly', false, 1, _kg10, null),
    ('timed-overhead-press', 'Timed overhead press', 'timed', 'shoulders,triceps', 'dumbbell', 40, null, null, 5.0, 'Brace your core\nPress straight up\nDo not lean back', false, 2, _kg5, null),
    ('timed-lateral-raise', 'Timed lateral raise', 'timed', 'shoulders', 'dumbbell', 40, null, null, 3.5, 'Slight bend in your elbows\nRaise to shoulder height\nLower slowly', false, 2, _kg5, null),
    ('timed-triceps-extension', 'Timed triceps extension', 'timed', 'triceps', 'dumbbell', 40, null, null, 3.5, 'Hold one dumbbell with both hands\nElbows point up\nLower behind your head, then extend', false, 1, _kg10, null),
    ('timed-biceps-curl', 'Timed biceps curl', 'timed', 'biceps', 'dumbbell', 40, null, null, 3.5, 'Elbows by your sides\nCurl without swinging\nLower under control', false, 2, _kg5, null),
    ('timed-hammer-curl', 'Timed hammer curl', 'timed', 'biceps,forearms', 'dumbbell', 40, null, null, 3.5, 'Palms face each other\nKeep your elbows still\nLower under control', false, 2, _kg5, null),
    ('kegel-hold', 'Kegel holds', 'timed', 'pelvic floor,core', 'mat', 5, null, null, 2.0, 'Lie down, knees bent\nSqueeze and lift the pelvic floor, as if stopping urine\nRelax fully during the rest\nKeep breathing; stomach, thighs and buttocks stay loose', false, null, null, null),
    ('kegel-quick', 'Quick Kegels', 'timed', 'pelvic floor,core', 'mat', 20, null, null, 2.0, 'Squeeze for one second, relax for one second\nLet go completely every time\nKeep breathing', false, null, null, null),
    ('kegel-long-hold', 'Long Kegel holds', 'timed', 'pelvic floor,core', 'mat', 10, null, null, 2.0, 'Squeeze slowly and hold steady\nBreathe normally, do not push down\nHold for less time if the squeeze fades', false, null, null, null),
    ('kegel-bridge', 'Kegel bridge', 'timed', 'pelvic floor,glutes,core', 'mat', 30, null, null, 3.0, 'Squeeze the pelvic floor, then lift your hips\nHold for two seconds at the top\nLower and relax', false, null, null, null),
  ];

  static const burn100Order = ['high-stepping', 'jumping-jacks', 'mountain-climber', 'squats', 'push-ups-timed', 'crunches', 'leg-raises'];

  /// (exerciseKey, sets, seconds, repMin, repMax, loadCount, loadGrams, note)
  static const fullBodyA = <(String, int, int?, int?, int?, int?, int?, String?)>[
    ('goblet-squat', 3, null, 10, 15, 1, _kg10, null),
    ('floor-press', 3, null, 10, 15, 2, _kg5, null),
    ('one-arm-row', 3, null, 10, 12, 1, _kg10, 'Per side'),
    ('rdl', 3, null, 12, 15, 2, _kg5, null),
    ('overhead-press', 3, null, 8, 12, 2, _kg5, null),
    ('biceps-curl', 3, null, 10, 15, 2, _kg5, null),
    ('plank', 3, 30, null, null, null, null, 'Build up to 45 s'),
  ];

  static const fullBodyB = <(String, int, int?, int?, int?, int?, int?, String?)>[
    ('reverse-lunge', 3, null, 8, 12, 2, _kg5, 'Per side'),
    ('push-ups-slow', 3, null, 8, 20, null, null, 'Max reps, leave 1–2 in reserve'),
    ('bent-over-row', 3, null, 12, 15, 2, _kg5, null),
    ('glute-bridge', 3, null, 12, 20, 1, _kg10, null),
    ('lateral-raise', 3, null, 10, 15, 2, _kg5, null),
    ('overhead-triceps-extension', 3, null, 10, 15, 1, _kg10, null),
    ('hammer-curl', 3, null, 10, 15, 2, _kg5, null),
    ('calf-raise', 3, null, 15, 20, 1, _kg10, null),
  ];

  /// Marks the built-in time-based routines (one body part a day, or push/pull/legs).
  static const timedTag = 'timed-split';
  static const timedSets = 3;
  static const timedRestSeconds = 30;

  /// (key, name, tag, note, exercise keys). Every exercise runs for its default time, [timedSets] times.
  static const timedRoutines = <(String, String, String, String, List<String>)>[
    ('chest-day', 'Chest Day', 'chest', 'Push-ups and dumbbell presses.', ['push-ups-timed', 'timed-floor-press', 'wide-push-ups', 'squeeze-press', 'timed-feet-elevated-push-ups']),
    ('back-day', 'Back Day', 'back', 'Rows, a hip hinge and a floor raise.', ['timed-bent-over-row', 'timed-one-arm-row', 'wide-elbow-row', 'timed-rdl', 'superman']),
    ('leg-day', 'Leg Day', 'legs', 'Squats, lunges, hinge, glutes and calves.', ['squats', 'timed-goblet-squat', 'timed-reverse-lunge', 'timed-rdl', 'timed-glute-bridge', 'timed-calf-raise']),
    (
      'arm-day',
      'Arm Day',
      'arms',
      'Biceps, triceps and shoulders.',
      ['timed-biceps-curl', 'timed-triceps-extension', 'timed-hammer-curl', 'close-grip-push-ups', 'timed-lateral-raise'],
    ),
    (
      'push-day',
      'Push Day',
      'push',
      'Everything that pushes: chest, shoulders and triceps.',
      ['push-ups-timed', 'timed-overhead-press', 'timed-floor-press', 'timed-lateral-raise', 'timed-triceps-extension', 'close-grip-push-ups'],
    ),
    (
      'pull-day',
      'Pull Day',
      'pull',
      'Everything that pulls: back, rear shoulders and biceps.',
      ['timed-bent-over-row', 'timed-one-arm-row', 'wide-elbow-row', 'timed-biceps-curl', 'superman', 'timed-hammer-curl'],
    ),
  ];

  static const kegelRoutine = 'Kegel Exercises';

  /// (exercise key, sets, seconds, rest between sets): the timer itself says when to squeeze and when to relax.
  static const kegelSteps = [('kegel-hold', 10, 5, 5), ('kegel-quick', 2, 20, 15), ('kegel-long-hold', 5, 10, 10), ('kegel-bridge', 2, 30, 20)];

  /// (key, name, serving, size, unit, kcal, protein, carbs, fat, class, scalable, category)
  static const foods = <(String, String, String, double, String, double, double, double, double, String, bool, String)>[
    ('roti', 'Roti (whole wheat)', '1 roti (30 g atta)', 40, 'g', 95, 3, 18, 1.5, 'veg', true, 'Grains'),
    ('rice', 'Rice (cooked)', '1 cup', 150, 'g', 180, 3.5, 40, 0.4, 'veg', true, 'Grains'),
    ('bread', 'Whole-wheat bread', '1 slice', 30, 'g', 70, 2.7, 12, 1, 'veg', false, 'Grains'),
    ('poha', 'Poha', '1 plate', 200, 'g', 300, 6, 52, 8, 'veg', false, 'Grains'),
    ('upma', 'Upma', '1 plate', 200, 'g', 310, 7, 48, 10, 'veg', false, 'Grains'),
    ('oats', 'Oats', '30 g', 30, 'g', 115, 4, 20, 2, 'veg', false, 'Grains'),
    ('aloo-paratha', 'Aloo paratha', '1 paratha', 100, 'g', 280, 6, 40, 11, 'veg', false, 'Grains'),
    ('paneer-paratha', 'Paneer paratha', '1 paratha', 110, 'g', 320, 12, 36, 14, 'veg', false, 'Grains'),
    ('besan-chilla', 'Besan chilla', '1 chilla', 60, 'g', 140, 7, 16, 5, 'veg', false, 'Pulses'),
    ('egg-omelette', 'Egg (omelette / bhurji)', '1 egg, cooked', 55, 'g', 90, 6.3, 0.6, 7, 'egg', false, 'Eggs'),
    ('boiled-egg', 'Boiled egg', '1 egg', 50, 'g', 78, 6.3, 0.6, 5.3, 'egg', false, 'Eggs'),
    ('dal', 'Dal (cooked)', '1 katori', 150, 'g', 120, 7, 18, 2.5, 'veg', false, 'Pulses'),
    ('rajma', 'Rajma (cooked)', '1 cup', 180, 'g', 220, 12, 36, 3, 'veg', false, 'Pulses'),
    ('chole', 'Chole (cooked)', '1 cup', 180, 'g', 260, 12, 38, 7, 'veg', false, 'Pulses'),
    ('sprouts-chaat', 'Sprouts chaat', '1 cup', 100, 'g', 100, 7, 15, 1, 'veg', false, 'Pulses'),
    ('roasted-chana', 'Roasted chana', '30 g', 30, 'g', 110, 6.5, 17, 1.8, 'veg', false, 'Pulses'),
    ('soya-chaat', 'Soya chunks chaat', '30 g dry soya', 30, 'g', 120, 15.5, 11, 0.5, 'veg', false, 'Pulses'),
    ('sabzi', 'Mixed sabzi', '1 katori', 100, 'g', 90, 2.5, 9, 5, 'veg', false, 'Vegetables'),
    ('salad', 'Salad (cucumber, tomato, onion)', '1 bowl', 100, 'g', 25, 1, 5, 0.2, 'veg', false, 'Vegetables'),
    ('curd', 'Curd', '1 katori', 100, 'g', 60, 3.5, 4.5, 3, 'veg', false, 'Dairy'),
    ('raita', 'Cucumber raita', '1 katori', 150, 'g', 80, 5, 8, 3, 'veg', false, 'Dairy'),
    ('milk', 'Milk (toned)', '100 ml', 100, 'ml', 58, 3.1, 4.7, 3, 'veg', true, 'Dairy'),
    ('paneer', 'Paneer', '100 g', 100, 'g', 265, 18, 1.2, 21, 'veg', false, 'Dairy'),
    ('chicken-curry', 'Chicken curry', '150 g', 150, 'g', 230, 26, 6, 11, 'nonVeg', false, 'Meat & fish'),
    ('fish-curry', 'Fish curry', '150 g', 150, 'g', 210, 24, 5, 10, 'nonVeg', false, 'Meat & fish'),
    ('banana', 'Banana', '1 medium', 120, 'g', 105, 1.3, 27, 0.4, 'veg', false, 'Fruit'),
    ('dates', 'Dates', '1 date', 8, 'g', 23, 0.2, 6, 0, 'veg', false, 'Fruit'),
    ('peanuts', 'Peanuts (roasted)', '30 g', 30, 'g', 170, 7.5, 5, 14.5, 'veg', true, 'Nuts'),
    ('peanut-butter', 'Peanut butter', '1 tbsp', 16, 'g', 95, 3.5, 3, 8, 'veg', false, 'Nuts'),
    ('almonds', 'Almonds / walnuts', '4–5 pieces', 7, 'g', 40, 1.4, 1.5, 3.5, 'veg', false, 'Nuts'),
    ('milkshake', 'Banana–peanut milkshake (homemade)', '300 ml milk + banana + 1 tbsp peanut butter + 30 g oats', 450, 'ml', 500, 18.8, 64, 19.4, 'veg', false, 'Add-on'),
  ];

  /// (key, name, kind, anchor, offset, duration, reminder)
  static const slots = [
    ('breakfast', 'Breakfast', 'breakfast', 'wake', 30, 20, true),
    ('mid-morning', 'Mid-morning', 'midMorning', 'wake', 150, 15, false),
    ('lunch', 'Lunch', 'lunch', 'wake', 300, 30, true),
    ('pre-workout', 'Pre-workout', 'preWorkout', 'workoutStart', -75, 15, false),
    ('post-workout', 'Post-workout / evening', 'postWorkout', 'workoutEnd', 15, 20, false),
    ('dinner', 'Dinner', 'dinner', 'sleepStart', -150, 30, true),
    ('bedtime', 'Bedtime milk', 'bedtime', 'sleepStart', -40, 15, false),
  ];

  static const _breakfasts = [
    [('egg-omelette', 3.0), ('roti', 2.0)],
    [('poha', 1.0), ('boiled-egg', 2.0)],
    [('aloo-paratha', 2.0), ('curd', 1.0)],
  ];

  /// Items per slot for one weekday (0 = Monday). Mon–Fri & Sun rotate the options; Saturday is vegetarian.
  static Map<String, List<(String, double)>> day(int weekday) {
    if (weekday == 5) {
      return {
        'breakfast': [('paneer-paratha', 2.0), ('curd', 1.0)],
        'mid-morning': [('banana', 2.0), ('peanuts', 1.0)],
        'lunch': [('roti', 3.0), ('rice', 1.0), ('dal', 1.0), ('rajma', 1.0), ('sabzi', 1.0), ('curd', 1.0)],
        'pre-workout': [('banana', 1.0), ('bread', 1.0), ('peanut-butter', 1.0)],
        'post-workout': [('milk', 3.0), ('dates', 2.0), ('soya-chaat', 1.0)],
        'dinner': [('roti', 3.0), ('dal', 1.0), ('paneer', 1.0), ('sabzi', 1.0)],
        'bedtime': [('milk', 2.5), ('almonds', 1.0)],
      };
    }
    final rotation = weekday == 6 ? 5 : weekday; // Sun continues the Mon–Fri rotation
    final lunchProtein = const [('chicken-curry', 1.0), ('fish-curry', 1.0), ('egg-omelette', 3.0)][rotation % 3];
    final dinnerProtein = rotation.isEven ? ('paneer', 1.0) : ('chicken-curry', 1.0);
    return {
      'breakfast': _breakfasts[rotation % 3],
      'mid-morning': [('banana', 2.0), ('peanuts', 1.0)],
      'lunch': [('roti', 3.0), ('rice', 1.0), ('dal', 1.0), ('sabzi', 1.0), ('curd', 1.0), lunchProtein],
      'pre-workout': [('banana', 1.0), ('bread', 1.0), ('peanut-butter', 1.0)],
      'post-workout': [('milk', 3.0), ('dates', 2.0), rotation.isEven ? ('sprouts-chaat', 1.0) : ('roasted-chana', 1.0)],
      'dinner': [('roti', 3.0), ('dal', 1.0), ('sabzi', 1.0), dinnerProtein, ('salad', 1.0)],
      'bedtime': [('milk', 2.5), ('almonds', 1.0)],
    };
  }

  /// (key, weekday, parity, kind, routineKey, optional, minutes)
  static const schedule = [
    ('mon-a', 'monday', 1, 'strength', 'full-body-a', false, null),
    ('wed-a', 'wednesday', 1, 'strength', 'full-body-b', false, null),
    ('fri-a', 'friday', 1, 'strength', 'full-body-a', false, null),
    ('mon-b', 'monday', 2, 'strength', 'full-body-b', false, null),
    ('wed-b', 'wednesday', 2, 'strength', 'full-body-a', false, null),
    ('fri-b', 'friday', 2, 'strength', 'full-body-b', false, null),
    ('tue-cardio', 'tuesday', 0, 'conditioning', 'burn-100', true, null),
    ('thu-cardio', 'thursday', 0, 'conditioning', 'burn-100', true, null),
    ('sat-walk', 'saturday', 0, 'walk', null, true, 30),
    ('sun-walk', 'sunday', 0, 'walk', null, true, 30),
  ];

  /// Records in parent-before-child order: equipment, exercises (variations first), routines and steps, schedule, foods, rule, plan.
  static List<(EntityType, Json)> records(String ns) {
    String k(String key) => id(ns, key);
    final out = <(EntityType, Json)>[];
    for (final (key, name, type, grams, qty) in equipment) {
      out.add((EntityType.equipmentItem, {'id': k('equipment:$key'), 'name': name, 'type': type, 'loadGrams': grams, 'quantity': qty, 'isBuiltIn': true}));
    }
    // Variations are referenced by harderVariationId, so the ladder's last rungs are written first.
    final ordered = [...exercises.where((e) => e.$14 == null), ...exercises.where((e) => e.$14 != null).toList().reversed];
    for (final e in ordered) {
      out.add((
        EntityType.exerciseDefinition,
        {
          'id': k('exercise:${e.$1}'),
          'name': e.$2,
          'kind': e.$3,
          'muscleGroups': e.$4,
          'requiredEquipment': e.$5,
          'defaultDurationSeconds': e.$6,
          'repMin': e.$7,
          'repMax': e.$8,
          'met': e.$9,
          'cues': e.$10,
          'isPerSide': e.$11,
          'defaultLoadCount': e.$12,
          'defaultLoadGrams': e.$13,
          'harderVariationId': e.$14 == null ? null : k('exercise:${e.$14}'),
          'illustrationKey': 'exercise:${ExerciseGuidance.baseKey(e.$1)}',
          'notes': 'Common mistakes: ${commonMistakes[ExerciseGuidance.baseKey(e.$1)]}',
          'isBuiltIn': true,
        },
      ));
    }

    out.add((
      EntityType.workoutRoutine,
      {
        'id': k('routine:burn-100'),
        'name': 'Burn 100 Calories',
        'goal': 'conditioning',
        'getReadySeconds': 10,
        'restBetweenExercisesSeconds': 15,
        'restBetweenSetsSeconds': 15,
        'rounds': 1,
        'tags': 'cardio,no equipment',
        'isBuiltIn': true,
        'notes': '14 × 30 s with 15 s rest. Optional conditioning, at most twice a week while gaining weight. Calories are an estimate from your weight.',
      },
    ));
    for (var i = 0; i < 14; i++) {
      final key = burn100Order[i % 7];
      out.add((
        EntityType.routineStep,
        {'id': k('step:burn-100:$i'), 'workoutRoutineId': k('routine:burn-100'), 'exerciseId': k('exercise:$key'), 'sortOrder': i, 'sets': 1, 'durationSeconds': 30},
      ));
    }
    for (final (rk, name, steps) in [('full-body-a', 'Full Body A', fullBodyA), ('full-body-b', 'Full Body B', fullBodyB)]) {
      out.add((
        EntityType.workoutRoutine,
        {
          'id': k('routine:$rk'),
          'name': name,
          'goal': 'hypertrophy',
          'getReadySeconds': 10,
          'restBetweenExercisesSeconds': 15,
          'restBetweenSetsSeconds': 75,
          'rounds': 1,
          'tags': 'strength,dumbbells,weight gain',
          'isBuiltIn': true,
          'notes': 'Uses only 1 × 10 kg and 2 × 5 kg dumbbells. Strength sets rest 75 s so your muscles recover between sets; the cardio circuit only needs 15 s.',
        },
      ));
      for (var i = 0; i < steps.length; i++) {
        final st = steps[i];
        final ex = exercises.firstWhere((e) => e.$1 == st.$1);
        out.add((
          EntityType.routineStep,
          {
            'id': k('step:$rk:$i'),
            'workoutRoutineId': k('routine:$rk'),
            'exerciseId': k('exercise:${st.$1}'),
            'sortOrder': i,
            'sets': st.$2,
            'durationSeconds': st.$3,
            'repMin': st.$4,
            'repMax': st.$5,
            'loadCount': st.$6,
            'loadGrams': st.$7,
            'isPerSide': ex.$11,
            'slowTempo': false,
            'notes': st.$8,
          },
        ));
      }
    }
    out.add((
      EntityType.workoutRoutine,
      {
        'id': k('routine:bodyweight'),
        'name': 'Bodyweight circuit',
        'goal': 'strength',
        'getReadySeconds': 10,
        'restBetweenExercisesSeconds': 15,
        'restBetweenSetsSeconds': 60,
        'rounds': 1,
        'isBuiltIn': true,
        'tags': 'strength,weight loss',
      },
    ));
    for (final (i, key) in ['push-ups-slow', 'squats', 'reverse-lunge', 'glute-bridge', 'plank', 'mountain-climber'].indexed) {
      final ex = exercises.firstWhere((e) => e.$1 == key);
      final bodyKey = 'bodyweight-$key';
      if (key != 'plank') {
        out.add((
          EntityType.exerciseDefinition,
          {
            'id': k('exercise:$bodyKey-harder'),
            'name': 'Pause ${ex.$2.replaceAll(' (dumbbell on hips)', '')} (bodyweight)',
            'kind': 'reps',
            'requiredEquipment': '',
            'muscleGroups': ex.$4,
            'illustrationKey': 'exercise:${ExerciseGuidance.baseKey(key)}',
            'notes': 'Common mistakes: ${commonMistakes[ExerciseGuidance.baseKey(key)]}',
            'cues': 'Pause for two seconds at the hardest point\nKeep controlled form\nStop before form breaks',
            'repMin': 8,
            'repMax': 12,
            'met': ex.$9,
            'isBuiltIn': true,
          },
        ));
      }
      out.add((
        EntityType.exerciseDefinition,
        {
          'id': k('exercise:$bodyKey'),
          'harderVariationId': key == 'plank' ? null : k('exercise:$bodyKey-harder'),
          'name': 'Bodyweight ${ex.$2.replaceAll(' (dumbbell on hips)', '')}',
          'kind': key == 'plank' ? 'timed' : 'reps',
          'requiredEquipment': '',
          'muscleGroups': ex.$4,
          'illustrationKey': 'exercise:${ExerciseGuidance.baseKey(key)}',
          'notes': 'Common mistakes: ${commonMistakes[ExerciseGuidance.baseKey(key)]}',
          'cues': ex.$10.replaceAll('Dumbbell on your hips', 'Arms by your sides').replaceAll('Dumbbells at your sides', 'Hands on hips'),
          'repMin': key == 'plank' ? null : 8,
          'repMax': key == 'plank' ? null : 12,
          'defaultDurationSeconds': key == 'plank' ? 30 : null,
          'met': ex.$9,
          'isBuiltIn': true,
        },
      ));
      out.add((
        EntityType.routineStep,
        {
          'id': k('step:bodyweight:$i'),
          'workoutRoutineId': k('routine:bodyweight'),
          'exerciseId': k('exercise:$bodyKey'),
          'sortOrder': i,
          'sets': 3,
          'durationSeconds': key == 'plank' ? 30 : null,
          'repMin': key == 'plank' ? null : 8,
          'repMax': key == 'plank' ? null : 12,
        },
      ));
    }
    out.addAll(_timedRoutineRows(ns));
    for (final (i, s) in schedule.indexed) {
      out.add((
        EntityType.workoutScheduleSlot,
        {
          'id': k('slot:${s.$1}'),
          'dayOfWeek': s.$2,
          'weekParity': s.$3,
          'kind': s.$4,
          'workoutRoutineId': s.$5 == null ? null : k('routine:${s.$5}'),
          'isOptional': s.$6,
          'durationMinutes': s.$7,
          'isActive': true,
          'sortOrder': i,
          'notes': s.$4 == 'walk' ? 'Rest day – an easy walk is optional' : null,
        },
      ));
    }
    for (final f in foods) {
      out.add((
        EntityType.foodItem,
        {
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
          'notes': foodNote,
        },
      ));
    }
    out.add((
      EntityType.dietRule,
      {'id': k('rule:saturday'), 'dayOfWeek': 'saturday', 'forbiddenClasses': 'nonVeg', 'treatEggAsNonVeg': true, 'isActive': true, 'notes': 'Saturday is a vegetarian day'},
    ));
    final plan = k('plan:weight-gain');
    out.add((
      EntityType.mealPlan,
      {
        'id': plan,
        'name': 'Weight gain – Indian home food',
        'isActive': true,
        'isBuiltIn': true,
        'notes': 'Portions of roti, rice, milk and peanuts scale to your calculated target.',
      },
    ));
    for (var d = 0; d < 7; d++) {
      final dayId = k('plan:weight-gain:day:$d');
      out.add((
        EntityType.mealPlanDay,
        {
          'id': dayId,
          'mealPlanId': plan,
          'dayOfWeek': const ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'][d],
        },
      ));
      final items = day(d);
      for (final (j, s) in slots.indexed) {
        final slotId = k('plan:weight-gain:day:$d:slot:${s.$1}');
        out.add((
          EntityType.mealSlot,
          {
            'id': slotId,
            'mealPlanDayId': dayId,
            'name': s.$2,
            'kind': s.$3,
            'anchor': s.$4,
            'offsetMinutes': s.$5,
            'durationMinutes': s.$6,
            'reminderEnabled': s.$7,
            'sortOrder': j,
          },
        ));
        for (final (n, (food, servings)) in (items[s.$1] ?? const <(String, double)>[]).indexed) {
          out.add((
            EntityType.mealSlotItem,
            {'id': k('plan:weight-gain:day:$d:slot:${s.$1}:item:$n'), 'mealSlotId': slotId, 'foodItemId': k('food:$food'), 'servings': servings, 'sortOrder': n},
          ));
        }
      }
    }
    // Both catalogs have distinct stable ids. Only the selected plan is activated.
    final gainRows = out.where((r) => {EntityType.mealPlan, EntityType.mealPlanDay, EntityType.mealSlot, EntityType.mealSlotItem}.contains(r.$1)).toList();
    final ids = {for (final r in gainRows) r.$2.id: id(ns, 'loss:${r.$2.id}')};
    final foodKeys = {for (final f in foods) k('food:${f.$1}'): f.$1};
    for (final (type, row) in gainRows) {
      final copy = <String, dynamic>{for (final e in row.entries) e.key: ids[e.value] ?? e.value};
      if (type == EntityType.mealPlan) {
        copy['name'] = 'Weight loss - Indian home food';
        copy['isActive'] = false;
        copy['notes'] = 'Dal, sabzi, controlled roti/rice, curd raita and fruit. Portions follow the target, never below BMR.';
      }
      if (type == EntityType.mealSlotItem) {
        final food = foodKeys[row['foodItemId']];
        if (food == 'milkshake' || food == 'dates' || food == 'peanut-butter' || food == 'almonds') continue;
        if (food == 'curd') copy['foodItemId'] = k('food:raita');
        if (food == 'milk') copy['servings'] = 1.5;
        if (food == 'aloo-paratha' || food == 'paneer-paratha') copy['servings'] = 1.0;
        if (food == 'roti' || food == 'rice') copy['servings'] = food == 'roti' ? 2.0 : 0.5;
        if (food == 'peanuts' || food == 'banana') copy['servings'] = 1.0;
      }
      out.add((type, copy));
    }
    return out;
  }

  static List<(EntityType, Json)> _timedRoutineRows(String ns) {
    String k(String key) => id(ns, key);
    return [
      for (final (rk, name, tag, note, keys) in timedRoutines) ...[
        (
          EntityType.workoutRoutine,
          {
            'id': k('routine:$rk'),
            'name': name,
            'goal': 'hypertrophy',
            'getReadySeconds': 10,
            'restBetweenExercisesSeconds': timedRestSeconds,
            'restBetweenSetsSeconds': timedRestSeconds,
            'rounds': 1,
            'tags': 'timed,$tag,$timedTag',
            'isBuiltIn': true,
            'notes': '$note $timedSets timed sets of each exercise with $timedRestSeconds s rest – no counting reps. Leave a day or two before training the same muscles again.',
          },
        ),
        for (final (i, key) in keys.indexed)
          if (exercises.firstWhere((e) => e.$1 == key) case final ex)
            (
              EntityType.routineStep,
              {
                'id': k('step:$rk:$i'),
                'workoutRoutineId': k('routine:$rk'),
                'exerciseId': k('exercise:$key'),
                'sortOrder': i,
                'sets': timedSets,
                'durationSeconds': ex.$6! < 40 ? 40 : ex.$6,
                'loadCount': ex.$12,
                'loadGrams': ex.$13,
                'isPerSide': ex.$11,
              },
            ),
      ],
      (
        EntityType.workoutRoutine,
        {
          'id': k('routine:kegel'),
          'name': kegelRoutine,
          'goal': 'conditioning',
          'getReadySeconds': 10,
          'restBetweenExercisesSeconds': 15,
          'restBetweenSetsSeconds': 5,
          'rounds': 1,
          'tags': 'timed,pelvic floor,core,$timedTag',
          'isBuiltIn': true,
          'notes': 'Pelvic floor and core. Squeeze while the timer works, relax completely while it rests. Once a day is enough; stop if it hurts.',
        },
      ),
      for (final (i, (key, sets, seconds, rest)) in kegelSteps.indexed)
        (
          EntityType.routineStep,
          {
            'id': k('step:kegel:$i'),
            'workoutRoutineId': k('routine:kegel'),
            'exerciseId': k('exercise:$key'),
            'sortOrder': i,
            'sets': sets,
            'durationSeconds': seconds,
            'restSecondsOverride': rest,
            'isPerSide': false,
          },
        ),
    ];
  }

  static const _timedAddedKey = 'fitness.timedRoutinesAdded';

  /// Adds the timed routines, once, to a device that was set up before they existed. Returns how many rows were added.
  static Future<int> addTimedRoutines(LocalStore store) async {
    if (await store.db.getValue(_timedAddedKey) != null) return 0;
    final routines = await store.all(EntityType.workoutRoutine);
    if (!routines.any((r) => r.flag('isBuiltIn'))) return 0; // Not set up yet: the setup adds everything.
    return store.db.transaction(() async {
      var added = 0;
      // Another device of this account may have added (or the user may have removed some of) them already.
      if (!routines.any((r) => r.flag('isBuiltIn') && r.str('tags').split(',').contains(timedTag))) {
        final user = jsonDecodeSafe(await store.db.getValue('session.user') ?? '{}').strOrNull('id');
        final ns = user ?? await store.db.getValue('fitness.seedNamespace');
        if (ns == null) return 0;
        final rows = _timedRoutineRows(ns);
        final used = {for (final (_, r) in rows) r['exerciseId']};
        added = await _write(store, [
          for (final row in records(ns))
            if (row.$1 == EntityType.exerciseDefinition && used.contains(row.$2.id)) row,
          ...rows,
        ]);
      }
      await store.db.setValue(_timedAddedKey, '1');
      return added;
    });
  }

  /// Writes the missing built-in rows (never overwrites, never re-creates a deleted row), adds a "Fitness" commitment for weekly
  /// capacity when none exists, then plans the coming week. Returns how many rows were added.
  static Future<void> selectGoal(LocalStore store, String namespace, String goal) async {
    if (goal != 'gain' && goal != 'lose') throw ArgumentError.value(goal);
    final gainPlan = id(namespace, 'plan:weight-gain');
    final lossPlan = id(namespace, 'loss:$gainPlan');
    final plans = await store.all(EntityType.mealPlan);
    final selected =
        plans.where((p) => p.id == (goal == 'lose' ? lossPlan : gainPlan)).firstOrNull ??
        plans.where((p) => p.str('name') == (goal == 'lose' ? 'Weight loss - Indian home food' : 'Weight gain \u2013 Indian home food')).firstOrNull;
    if (selected == null) throw StateError('The selected built-in meal plan is unavailable.');
    for (final plan in plans) {
      final active = plan.id == selected.id;
      if (plan['isActive'] != active) await store.save(EntityType.mealPlan, {...plan, 'isActive': active}, runHooks: false);
    }
    final routines = await store.all(EntityType.workoutRoutine);
    for (final slot in schedule.where((s) => s.$4 == 'strength')) {
      final row = await store.get(EntityType.workoutScheduleSlot, id(namespace, 'slot:${slot.$1}'));
      final name = goal == 'lose'
          ? 'Bodyweight circuit'
          : slot.$5 == 'full-body-a'
          ? 'Full Body A'
          : 'Full Body B';
      final routine = routines.where((r) => r.str('name') == name).firstOrNull;
      if (row != null && routine != null) await store.save(EntityType.workoutScheduleSlot, {...row, 'workoutRoutineId': routine.id}, runHooks: false);
    }
    await refreshUpcomingFitness(store);
  }

  static final _illustrationsByName = {
    for (final (type, row) in records('illustration-catalog'))
      if (type == EntityType.exerciseDefinition) row.str('name'): row.str('illustrationKey'),
  };

  /// Old generated bodyweight records had no key. Display their art without
  /// mutating records whose illustration field is not an unchanged muscle key.
  static String? illustrationKeyFor(Json? row) => row == null ? null : row.strOrNull('illustrationKey') ?? (row.flag('isBuiltIn') ? _illustrationsByName[row.str('name')] : null);

  /// Only legacy built-ins are upgraded; custom choices and deleted rows survive.
  /// Names also recognize seed records imported under a different namespace.
  static Future<int> upgradeIllustrations(LocalStore store, String namespace) async {
    final namespaces = {namespace, ?await store.db.getValue('fitness.seedNamespace'), ?jsonDecodeSafe(await store.db.getValue('session.user') ?? '{}').strOrNull('id')};
    final seeds = [
      for (final ns in namespaces)
        for (final (type, row) in records(ns))
          if (type == EntityType.exerciseDefinition) row,
    ];
    final byId = {for (final row in seeds) row.id: row};
    final byName = {for (final row in seeds) row.str('name'): row};
    var changed = 0;
    await store.db.transaction(() async {
      for (final row in await store.all(EntityType.exerciseDefinition)) {
        if (!row.flag('isBuiltIn')) continue;
        final old = row.strOrNull('illustrationKey');
        final seed = byId[row.id] ?? byName[row.str('name')];
        if (seed == null || old == null || !old.startsWith('muscle:') || old != 'muscle:${seed.str('muscleGroups').split(',').first}') continue;
        await store.save(EntityType.exerciseDefinition, {...row, 'illustrationKey': seed['illustrationKey']}, runHooks: false);
        changed++;
      }
    });
    return changed;
  }

  static Future<int> run(LocalStore store, String namespace) async {
    await upgradeIllustrations(store, namespace);
    var added = await _write(store, records(namespace));
    final commitments = await store.all(EntityType.commitment);
    if (!commitments.any((c) => c['kind'] == 'fitness')) {
      final fitnessId = id(namespace, 'commitment:fitness');
      if (await store.getWithDeleted(EntityType.commitment, fitnessId) == null) {
        await store.save(EntityType.commitment, {
          'id': fitnessId,
          'name': 'Fitness',
          'kind': 'fitness',
          'weeklyMinutes': 150,
          'isActive': true,
          'sortOrder': 50,
          'notes': 'Home strength and conditioning',
        });
        added++;
      }
    }
    await refreshUpcomingFitness(store);
    return added;
  }

  /// Saves the [rows] that do not exist yet (deleted ones stay deleted) and returns how many were added.
  static Future<int> _write(LocalStore store, List<(EntityType, Json)> rows) async {
    var added = 0;
    // A same-named record (e.g. from the starter import) or an active rule for the same weekday is reused, and references to the
    // built-in id are pointed at it, so importing and seeding in any order never duplicates anything.
    final remap = <String, String>{};
    final named = <EntityType, Map<String, String>>{};
    Future<String?> sameName(EntityType type, Json record) async {
      final byName = named[type] ??= {
        for (final r in await store.all(type))
          if (type == EntityType.dietRule ? r['isActive'] != false : true) (type == EntityType.dietRule ? r.str('dayOfWeek') : r.str('name').trim().toLowerCase()): r.id,
      };
      return byName[type == EntityType.dietRule ? record.str('dayOfWeek') : record.str('name').trim().toLowerCase()];
    }

    // Children of a reused routine or plan are not added to it.
    final skipped = <String>{};
    const parentOf = {
      EntityType.routineStep: 'workoutRoutineId',
      EntityType.mealPlanDay: 'mealPlanId',
      EntityType.mealSlot: 'mealPlanDayId',
      EntityType.mealSlotItem: 'mealSlotId',
    };
    for (final (type, raw) in rows) {
      if (parentOf[type] case final field? when skipped.contains(raw[field])) {
        skipped.add(raw.id);
        continue;
      }
      final record = {for (final e in raw.entries) e.key: e.value is String && remap.containsKey(e.value) ? remap[e.value] : e.value};
      if (await store.getWithDeleted(type, record.id) != null) continue;
      if (const {
        EntityType.equipmentItem,
        EntityType.exerciseDefinition,
        EntityType.workoutRoutine,
        EntityType.foodItem,
        EntityType.mealPlan,
        EntityType.dietRule,
      }.contains(type)) {
        final existing = await sameName(type, record);
        if (existing != null && existing != record.id) {
          remap[record.id] = existing;
          if (type == EntityType.workoutRoutine || type == EntityType.mealPlan) skipped.add(record.id);
          continue;
        }
      }
      // A step cannot use an exercise the user deleted.
      if (type == EntityType.routineStep && await store.get(EntityType.exerciseDefinition, record.str('exerciseId')) == null) continue;
      await store.save(type, record, runHooks: false);
      added++;
    }
    return added;
  }
}
